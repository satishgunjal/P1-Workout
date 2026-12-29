import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 4 — THE TOOL `copy_workout` (P17, P18, P19, P24). Driven through
/// `WriteToolExecutor(context:sink:displayUnitProvider:).execute(name: "copy_workout", argumentsJSON:)` with the display
/// unit fixed to kg; the JSON result is parsed. A finished source is seeded with the model initializers in a fresh
/// in-memory store, at fixed dates. Every expected card text comes from `AgentWorkoutCopyWords` for the card's own
/// moment, never a literal that depends on the day the test runs.
///
/// NO live network (LOCKED #5): no provider is involved — the tool is called directly.
@MainActor
final class AgentWorkoutCopyToolTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)), as the other Coach tests have.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private let incline = "bench_press|angle=incline|equipment=barbell"
    /// The source's start: 2026-12-21 18:00 UTC; it lasted 65 min 59 s.
    private let sourceStart = Date(timeIntervalSince1970: 1_797_876_000)
    private let sourceNote = "  Shoulder a bit tight. \n"

    // MARK: - Fixture

    /// The seeded source and its sets in order: incline bench 70 kg × 8 warmup, 70 × 8 RIR 2, 70 × 7 RIR 2; dip
    /// BW × 10, +20 × 5, +20 × 4.
    private struct Source {
        let session: WorkoutSession
        let sets: [WorkoutSet]
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A workout stored on 2026-12-21 (finished by default) with the six sets above, saved.
    private func seedSource(_ ctx: ModelContext, status: String = "finished") throws -> Source {
        let end = sourceStart.addingTimeInterval(3959)
        let session = WorkoutSession(startedAt: sourceStart, finishedAt: status == "finished" ? end : nil,
                                     dayKey: "2026-12-21", status: status, lastInteractionAt: end, note: sourceNote)
        ctx.insert(session)
        let rows: [(String, String, Double, Int, Int?, String, String)] = [
            ("bench_press", incline, 70, 8, nil, "warmup", "external"),
            ("bench_press", incline, 70, 8, 2, "working", "external"),
            ("bench_press", incline, 70, 7, 2, "working", "external"),
            ("dip", "dip", 0, 10, nil, "working", "bodyweight"),
            ("dip", "dip", 20, 5, nil, "working", "added"),
            ("dip", "dip", 20, 4, nil, "working", "added"),
        ]
        let sets = rows.enumerated().map { index, row in
            WorkoutSet(sessionID: session.id, exerciseID: row.0, variationKey: row.1, externalLoadKg: row.2,
                       reps: row.3, rir: row.4, orderIndex: index, setKind: row.5,
                       loggedAt: sourceStart.addingTimeInterval(Double(60 * (index + 1))), loadMode: row.6)
        }
        sets.forEach { ctx.insert($0) }
        try ctx.save()
        return Source(session: session, sets: sets)
    }

    private func executor(_ ctx: ModelContext, _ sink: WriteProposalSink) -> WriteToolExecutor {
        WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    /// Calls `copy_workout` with `args` and parses the JSON result.
    private func call(_ exec: WriteToolExecutor, _ args: [String: Any]) async throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: "copy_workout", argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any], out)
    }

    /// 65 minutes, the source's note, set 3 of the bench changed to RIR 0, set 3 of the dip left out.
    private func fullArgs(_ source: Source) -> [String: Any] {
        ["sourceSessionId": source.session.id.uuidString, "durationMinutes": 65, "noteMode": "keep",
         "changes": [["setId": source.sets[2].id.uuidString, "rir": 0]],
         "leaveOut": [source.sets[5].id.uuidString]]
    }

    /// The request `fullArgs` stands for.
    private func fullRequest(_ source: Source) -> AgentWorkoutCopyRequest {
        AgentWorkoutCopyRequest(changes: [AgentWorkoutCopyChange(setID: source.sets[2].id.uuidString, rir: .set(0))],
                                leaveOut: [source.sets[5].id.uuidString], duration: .minutes(65), note: .keep)
    }

    private func card(of proposal: WriteProposal?) throws -> AgentWorkoutCopyCard {
        guard case .copyWorkout(let card)? = proposal?.payload else {
            XCTFail("expected a copyWorkout card, got \(String(describing: proposal))")
            throw CardMissing()
        }
        return card
    }
    private struct CardMissing: Error {}

    /// (workouts, sets) as the store holds them.
    private func counts(_ ctx: ModelContext) throws -> (sessions: Int, sets: Int) {
        let fresh = ModelContext(ctx.container)
        return (try fresh.fetchCount(FetchDescriptor<WorkoutSession>()), try fresh.fetchCount(FetchDescriptor<WorkoutSet>()))
    }

    /// Asserts a refusal: NO proposal recorded, status `unavailable`, exactly `line`.
    private func assertUnavailable(_ result: [String: Any], _ sink: WriteProposalSink, _ line: String,
                                   file: StaticString = #filePath, lineNumber: UInt = #line) {
        XCTAssertTrue(sink.proposals.isEmpty, "no card — got \(sink.proposals)", file: file, line: lineNumber)
        XCTAssertEqual(result["status"] as? String, "unavailable", "\(result)", file: file, line: lineNumber)
        XCTAssertEqual(result["message"] as? String, line, file: file, line: lineNumber)
    }

    // MARK: - P17 — one card

    /// P17a — exactly one PENDING card, command `copyWorkout`, carrying the planner's plan for the same request, its
    /// summary the words' card text for that plan at the card's moment. PLANT: a summary built from another plan, or a
    /// second card → RED.
    func testTool_offersOneCard_pendingCopyWorkoutCarryingItsPlan_summaryIsTheCardText() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        _ = try await call(executor(ctx, sink), fullArgs(source))

        XCTAssertEqual(sink.proposals.count, 1, "exactly one card")
        let proposal = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(proposal.state, .pending)
        XCTAssertEqual(proposal.command, .copyWorkout)
        let card = try self.card(of: proposal)
        let outcome = AgentWorkoutCopyPlanner.plan(sourceSessionID: source.session.id.uuidString,
                                                   request: fullRequest(source), in: ctx)
        guard case .plan(let expected) = outcome else { return XCTFail("expected a plan, got \(outcome)") }
        XCTAssertEqual(card.plan, expected, "the card carries the planner's plan")
        XCTAssertEqual(proposal.summary,
                       AgentWorkoutCopyWords.cardText(for: card.plan, today: card.madeAt, displayUnit: "kg"))
    }

    /// P17b — the result is `awaiting_confirmation` with the card text; no workout and no set is stored at propose.
    /// PLANT: a write at propose → RED.
    func testTool_resultIsAwaitingConfirmation_withTheCardText_nothingStored() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let before = try counts(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), fullArgs(source))

        let card = try self.card(of: sink.proposals.first)
        let text = AgentWorkoutCopyWords.cardText(for: card.plan, today: card.madeAt, displayUnit: "kg")
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation", "\(result)")
        XCTAssertEqual(result["summary"] as? String, text)
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions, "no workout stored at propose")
        XCTAssertEqual(after.sets, before.sets, "no set stored at propose")
    }

    /// P17c — with set 3 of the bench changed and set 3 of the dip left out, the card shows the "→" line and the
    /// "— left out" line for exactly those sets, and no other line has either. PLANT: a change not shown → RED.
    func testTool_changeAndLeaveOut_cardShowsArrowAndLeftOutLinesForExactlyThoseSets() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        _ = try await call(executor(ctx, sink), fullArgs(source))

        let lines = try XCTUnwrap(sink.proposals.first).summary.components(separatedBy: "\n")
        XCTAssertEqual(lines.filter { $0.contains("→") }, ["3. 70 kg × 7 · RIR 2 → 70 kg × 7 · RIR 0"],
                       lines.joined(separator: "\n"))
        XCTAssertEqual(lines.filter { $0.contains("— left out") }, ["3. +20 kg × 4 — left out"],
                       lines.joined(separator: "\n"))
    }

    // MARK: - P18 — the tool asks

    private var expectedSourceNote: String {
        "⟦USER_NOTE⟧ \(sourceNote.trimmingCharacters(in: .whitespacesAndNewlines)) ⟦END_USER_NOTE⟧"
    }

    /// Asserts an ask: NO card, `ask_user`, exactly `missing`, the source's delimited note and whole minutes.
    private func assertAsks(_ result: [String: Any], _ sink: WriteProposalSink, missing: [String], source: Source,
                            _ ctx: ModelContext, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(sink.proposals.isEmpty, "no card — got \(sink.proposals)", file: file, line: line)
        XCTAssertEqual(result["status"] as? String, "ask_user", "\(result)", file: file, line: line)
        XCTAssertEqual(result["missing"] as? [String], missing, file: file, line: line)
        XCTAssertEqual(result["sourceNote"] as? String, expectedSourceNote, file: file, line: line)
        let minutes = WorkoutRepository(context: ctx).durationMinutes(for: source.session)
        XCTAssertNotNil(minutes, "sanity: the source has whole minutes", file: file, line: line)
        XCTAssertEqual(result["sourceDurationMinutes"] as? Int, minutes, file: file, line: line)
    }

    /// P18a — a note choice but no duration: no card, `ask_user`, missing exactly ["duration"]. PLANT: a card offered
    /// with a duration the call did not give → RED.
    func testTool_noDuration_asksUser_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": source.session.id.uuidString,
                                                          "noteMode": "keep"])

        assertAsks(result, sink, missing: ["duration"], source: source, ctx)
    }

    /// P18b — a duration but no note choice: no card, `ask_user`, missing exactly ["note"].
    func testTool_noNoteChoice_asksUser_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": source.session.id.uuidString,
                                                          "durationMinutes": 65])

        assertAsks(result, sink, missing: ["note"], source: source, ctx)
    }

    /// P18c — neither: no card, `ask_user`, missing exactly ["duration", "note"], duration first.
    func testTool_neither_asksForBoth_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": source.session.id.uuidString])

        assertAsks(result, sink, missing: ["duration", "note"], source: source, ctx)
    }

    // MARK: - P19 — the tool refuses

    /// P19a — an id that names no workout.
    func testTool_unknownSource_unavailable_noCard() async throws {
        let ctx = try makeContext()
        _ = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": UUID().uuidString, "durationMinutes": 65,
                                                          "noteMode": "none"])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.sourceGone)
    }

    /// P19b — the workout in progress named as the source: "Only a finished workout can be copied." (the source
    /// refusal comes before "a workout is in progress").
    func testTool_activeWorkoutAsSource_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let active = try seedSource(ctx, status: "active")
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": active.session.id.uuidString,
                                                          "durationMinutes": 65, "noteMode": "none"])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.notFinished)
    }

    /// P19c — a finished source with no set.
    func testTool_emptySource_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let empty = WorkoutSession(startedAt: sourceStart, finishedAt: sourceStart.addingTimeInterval(600),
                                   dayKey: "2026-12-21", status: "finished", lastInteractionAt: sourceStart)
        ctx.insert(empty)
        try ctx.save()
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": empty.id.uuidString, "durationMinutes": 65,
                                                          "noteMode": "none"])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.noSets)
    }

    /// P19d — a change that names a set of ANOTHER workout.
    func testTool_changeNamesForeignSet_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let other = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), [
            "sourceSessionId": source.session.id.uuidString, "durationMinutes": 65, "noteMode": "none",
            "changes": [["setId": other.sets[1].id.uuidString, "reps": 6]],
        ])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.setNotInWorkout)
    }

    /// P19e — every set left out.
    func testTool_everySetLeftOut_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), [
            "sourceSessionId": source.session.id.uuidString, "durationMinutes": 65, "noteMode": "none",
            "leaveOut": source.sets.map(\.id.uuidString),
        ])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.nothingLeft)
    }

    /// P19f — 601 minutes.
    func testTool_601Minutes_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), ["sourceSessionId": source.session.id.uuidString,
                                                          "durationMinutes": 601, "noteMode": "none"])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.durationRange)
    }

    /// P19g — a kg load asked for a machine-stack set.
    func testTool_kgLoadForStackSet_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let session = WorkoutSession(startedAt: sourceStart, finishedAt: sourceStart.addingTimeInterval(3600),
                                     dayKey: "2026-12-21", status: "finished", lastInteractionAt: sourceStart)
        ctx.insert(session)
        let stack = WorkoutSet(sessionID: session.id, exerciseID: "deadlift", variationKey: "deadlift|bar_type=standard",
                               externalLoadKg: nil, reps: 10, rir: 2, orderIndex: 0, setKind: "working",
                               loggedAt: sourceStart, loadMode: "stack", stackPosition: 7)
        ctx.insert(stack)
        try ctx.save()
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), [
            "sourceSessionId": session.id.uuidString, "durationMinutes": 65, "noteMode": "none",
            "changes": [["setId": stack.id.uuidString, "load": 50]],
        ])

        assertUnavailable(result, sink, AgentWorkoutCopyRefusal.noKilogramLoad)
    }

    /// P19h — a finished source while ANOTHER workout is in progress: the already-active line.
    func testTool_finishedSourceWhileAnotherWorkoutActive_unavailableAlreadyActive_noCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let active = WorkoutSession(dayKey: DateFormatter.localDayKey(from: Date()), status: "active")
        ctx.insert(active)
        try ctx.save()
        let sink = WriteProposalSink()

        let result = try await call(executor(ctx, sink), fullArgs(source))

        assertUnavailable(result, sink, ConfirmedAgentWrite.alreadyActiveMessage(active))
    }

    // MARK: - P24 — the tool's text

    private func schema(_ ctx: ModelContext) throws -> LLMToolSchema {
        try XCTUnwrap(executor(ctx, WriteProposalSink()).schemas.first { $0.name == "copy_workout" },
                      "copy_workout schema present")
    }

    /// P24a — decision 12's four sentences, word for word. PLANT: drop "NEVER choose or assume either yourself" → RED.
    func testDescription_holdsDecision12sFourSentences() throws {
        let description = try schema(try makeContext()).description
        let sentences = [
            "Prepare to COPY a FINISHED workout as a new finished workout for today. This does NOT write — it shows the user ONE confirmation card that lists every set, which they must tap to apply.",
            "THE DURATION AND THE FINAL NOTE ARE THE USER'S. Pass durationMinutes (or durationSameAsSource) and noteMode ONLY when the user said them in this conversation; NEVER choose or assume either yourself. If one is missing, call this tool without it: the result says what is missing and gives the source's note and duration to quote. Then ASK the user for everything missing in ONE question.",
            "TO CHANGE OR LEAVE OUT A SET, read the source with get_session_detail first and pass that set's `id` from its `setRefs`. Pass ONLY what the user asked to change; every other set is copied exactly. A copy cannot add a set or change a set's exercise or variation.",
            "Never say a change was made unless the card shows it.",
        ]
        for sentence in sentences {
            XCTAssertTrue(description.contains(sentence), "missing: \(sentence)\n— in: \(description)")
        }
    }

    /// P24b — the seven parameters; only `sourceSessionId` required; `noteMode`'s enum exactly keep/replace/none;
    /// `changes` items require `setId` and hold exactly setId, reps, load, loadUnit, setKind, rir. PLANT: a required
    /// duration → RED.
    func testSchema_parameters_onlySourceRequired_noteModeEnum_changesShape() throws {
        let json = try schema(try makeContext()).parametersJSON
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], json)
        let properties = try XCTUnwrap(root["properties"] as? [String: Any])
        XCTAssertEqual(Set(properties.keys), ["sourceSessionId", "durationMinutes", "durationSameAsSource", "noteMode",
                                              "noteText", "changes", "leaveOut"])
        XCTAssertEqual(root["required"] as? [String], ["sourceSessionId"])
        let noteMode = try XCTUnwrap(properties["noteMode"] as? [String: Any])
        XCTAssertEqual(noteMode["enum"] as? [String], ["keep", "replace", "none"])
        let changes = try XCTUnwrap(properties["changes"] as? [String: Any])
        let items = try XCTUnwrap(changes["items"] as? [String: Any])
        XCTAssertEqual(items["required"] as? [String], ["setId"])
        let itemProperties = try XCTUnwrap(items["properties"] as? [String: Any])
        XCTAssertEqual(Set(itemProperties.keys), ["setId", "reps", "load", "loadUnit", "setKind", "rir"])
    }

    /// P24c — the write tools' schemas hold `copy_workout`, the executor handles it, and a valid call records a card
    /// whose command is `copyWorkout`.
    func testSchemas_holdCopyWorkout_keyedToTheCopyWorkoutCommand() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()
        let exec = executor(ctx, sink)

        XCTAssertTrue(exec.schemas.contains { $0.name == "copy_workout" })
        XCTAssertTrue(exec.handles("copy_workout"))
        _ = try await call(exec, fullArgs(source))
        XCTAssertEqual(sink.proposals.map(\.command), [.copyWorkout])
    }
}
