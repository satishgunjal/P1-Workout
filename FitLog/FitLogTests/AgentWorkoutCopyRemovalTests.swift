import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 6: the step-by-step copy is gone (coach.md C18 superseded by
/// C20). These tests pin what replaced it:
/// - P26 — `start_session` no longer copies: no `sourceSessionId` in its schema; a call that still passes one records
///   the plain start card, and confirming it starts an empty workout and nothing else; its description points to
///   `copy_workout`.
/// - P27 — a typed message carries no copy status note; with cards in the thread, the one system message after it is
///   the cards note (feature "coach-cards-whole-request", agent-layer.md A50).
/// - P28 — after a confirmed start or log_set card the continuation's signal is the generic one, sent with the cards
///   note after an empty line.
///
/// In-memory SwiftData; a queue-scripted, request-recording provider; NO live network (LOCKED #5).
@MainActor
final class AgentWorkoutCopyRemovalTests: XCTestCase {

    // MARK: - Stubs

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func role(of m: LLMMessage) -> LLMMessage.Role? {
        if case .text(let r, _) = m.kind { return r }; return nil
    }
    private func content(of m: LLMMessage) -> String {
        if case .text(_, let c) = m.kind { return c }; return ""
    }

    private func executor(_ ctx: ModelContext, _ sink: WriteProposalSink) -> WriteToolExecutor {
        WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func startSchema(_ ctx: ModelContext) throws -> LLMToolSchema {
        try XCTUnwrap(executor(ctx, WriteProposalSink()).schemas.first { $0.name == "start_session" },
                      "start_session is offered")
    }

    /// A FINISHED source workout with three sets (a warmup, a working set with RIR, a dip) and a note.
    private func seedFinishedSource(_ ctx: ModelContext) throws -> WorkoutSession {
        let started = Date(timeIntervalSince1970: 1_766_300_000)
        let s = WorkoutSession(startedAt: started, finishedAt: started.addingTimeInterval(65 * 60),
                               dayKey: "2025-12-21", status: "finished", note: "Shoulder a bit tight.")
        ctx.insert(s)
        let bench = "bench_press|angle=flat|equipment=barbell"
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: bench, externalLoadKg: 60,
                              reps: 8, rir: nil, orderIndex: 0, setKind: "warmup",
                              loggedAt: started.addingTimeInterval(60), loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: bench, externalLoadKg: 70,
                              reps: 8, rir: 2, orderIndex: 1, setKind: "working",
                              loggedAt: started.addingTimeInterval(300), loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "dip", variationKey: "dip", externalLoadKg: 0,
                              reps: 10, rir: 1, orderIndex: 2, setKind: "working",
                              loggedAt: started.addingTimeInterval(900), loadMode: "bodyweight"))
        try ctx.save()
        return s
    }

    /// The start_session card for a call that still passes `sourceSessionId`, through the real handler.
    private func startCardWithSource(_ ctx: ModelContext, source: WorkoutSession) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        _ = try await executor(ctx, sink).execute(name: "start_session",
                                                  argumentsJSON: "{\"sourceSessionId\":\"\(source.id.uuidString)\"}")
        XCTAssertEqual(sink.proposals.count, 1, "exactly one card")
        return try XCTUnwrap(sink.proposals.first)
    }

    private func model(_ ctx: ModelContext, _ provider: QueueProvider, pendingWrites: [WriteProposal]) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                   phase: .completed, answer: "Ready — confirm below.", question: "start my workout",
                   pendingWrites: pendingWrites)
    }

    private func activeSessions(_ ctx: ModelContext) throws -> [WorkoutSession] {
        try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "active" }))
    }

    /// Everything a stored session and its sets hold that a copy could change.
    private struct SessionSnapshot: Equatable {
        let id: UUID, status: String, startedAt: Date, finishedAt: Date?, dayKey: String, note: String?
        let sets: [SetSnapshot]
    }
    private struct SetSnapshot: Equatable {
        let id: UUID, exerciseID: String, variationKey: String, externalLoadKg: Double?, reps: Int, rir: Int?
        let orderIndex: Int, setKind: String, loggedAt: Date, loadMode: String?
    }
    private func snapshot(_ ctx: ModelContext, _ sessionID: UUID) throws -> SessionSnapshot {
        let s = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == sessionID })).first)
        let sets = try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sessionID },
                                                             sortBy: [SortDescriptor(\.orderIndex)]))
        return SessionSnapshot(id: s.id, status: s.status, startedAt: s.startedAt, finishedAt: s.finishedAt,
                               dayKey: s.dayKey, note: s.note,
                               sets: sets.map { SetSnapshot(id: $0.id, exerciseID: $0.exerciseID, variationKey: $0.variationKey,
                                                            externalLoadKg: $0.externalLoadKg, reps: $0.reps, rir: $0.rir,
                                                            orderIndex: $0.orderIndex, setKind: $0.setKind,
                                                            loggedAt: $0.loggedAt, loadMode: $0.loadMode) })
    }

    // MARK: - P26 (a) — the schema has no sourceSessionId

    /// PLANT: put `sourceSessionId` back in start_session's schema → RED.
    func testStartSession_schemaHasNoSourceSessionId() throws {
        let ctx = try makeContext()
        let json = try startSchema(ctx).parametersJSON
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], json)
        let properties = try XCTUnwrap(root["properties"] as? [String: Any], "the schema has a properties object: \(json)")
        XCTAssertTrue(properties.isEmpty, "start_session takes no argument: \(json)")
        XCTAssertFalse(json.contains("sourceSessionId"), "no source id anywhere in the schema: \(json)")
    }

    // MARK: - P26 (b) — a call that still passes a source records the plain card, and its confirm copies nothing

    /// PLANT: build a copy summary from the source again → RED.
    func testStartSession_callWithSourceSessionId_recordsThePlainCard() async throws {
        let ctx = try makeContext()
        let source = try seedFinishedSource(ctx)
        let sessionsBefore = try ctx.fetchCount(FetchDescriptor<WorkoutSession>())
        let setsBefore = try ctx.fetchCount(FetchDescriptor<WorkoutSet>())

        let sink = WriteProposalSink()
        _ = try await executor(ctx, sink).execute(name: "start_session",
                                                  argumentsJSON: "{\"sourceSessionId\":\"\(source.id.uuidString)\"}")

        XCTAssertEqual(sink.proposals.count, 1, "exactly ONE card, not refused")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .startSession)
        guard case .startSession = card.payload else { return XCTFail("a start_session payload, got \(card.payload)") }
        XCTAssertEqual(card.state, .pending, "the plain card waits for Confirm")
        XCTAssertEqual(card.summary, "Start workout for today (\(SessionFormatting.dateLabel(Date())))")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), sessionsBefore, "nothing stored")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), setsBefore, "nothing stored")
    }

    /// PLANT: read a source on confirm again (copy its sets, or start a step-by-step copy) → RED.
    func testStartSession_confirmWithSourceSessionId_startsAnEmptyWorkoutAndNothingElse() async throws {
        let ctx = try makeContext()
        let source = try seedFinishedSource(ctx)
        let sourceBefore = try snapshot(ctx, source.id)
        let setsBefore = try ctx.fetchCount(FetchDescriptor<WorkoutSet>())
        let card = try await startCardWithSource(ctx, source: source)
        let provider = QueueProvider()
        let m = model(ctx, provider, pendingWrites: [card])

        m.confirmWrite(try XCTUnwrap(m.thread.last).id, card.id)
        await wait { m.phase == .completed && provider.sendCount > 0 }   // let the one continuation settle

        guard case .confirmed = try XCTUnwrap(m.thread.first?.proposals.first).state else {
            return XCTFail("the start card is confirmed")
        }
        let active = try activeSessions(ctx)
        XCTAssertEqual(active.count, 1, "exactly one active workout")
        let activeID = try XCTUnwrap(active.first).id
        XCTAssertNotEqual(activeID, source.id, "a new workout, not the source")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == activeID })), 0,
                       "the new workout has no set")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), setsBefore, "the set count is unchanged")
        XCTAssertEqual(try snapshot(ctx, source.id), sourceBefore, "the source workout and its sets are unchanged")
        XCTAssertFalse(m.continuationSignal(forConfirmed: card).contains("COPYING A WORKOUT"),
                       "no copy instruction follows the start")
    }

    // MARK: - P26 (c) — the description points to copy_workout

    /// PLANT: restore the old copy paragraph in start_session's description → RED.
    func testStartSession_description_pointsToCopyWorkout_noOldCopyWords() throws {
        let ctx = try makeContext()
        let d = try startSchema(ctx).description
        XCTAssertTrue(d.contains("After the user confirms, later tools (e.g. log_set) can target the now-active session."), d)
        XCTAssertTrue(d.trimmingCharacters(in: .whitespacesAndNewlines)
                        .hasSuffix("To copy a past workout use copy_workout, never this tool."), d)
        XCTAssertFalse(d.contains("TO COPY a past workout"), d)
        XCTAssertFalse(d.contains("Skip this set"), d)
    }

    // MARK: - P27 — a typed message carries no copy status note, and the cards note after it

    /// RENAMED from `testTypedMessage_carriesNoStatusNote` (itself from `AgentCopyResumeTests.
    /// testStatusNote_absentWithoutACopy`): its premise reversed — a typed message now carries the cards note (A50).
    /// The thread is the one that used to carry a copy status note — a confirmed start_session card proposed WITH a
    /// source (a workout active) and a pending log_set card — and the request ends with the user's message and then
    /// ONE system message, the cards note (start SAVED, log WAITING); still no copy status note anywhere.
    /// PLANT: send the copy status note again, or send the typed message without the cards note → RED.
    func testTypedMessage_withCardsInTheThread_carriesTheCardsNoteAfterIt() async throws {
        let ctx = try makeContext()
        let source = try seedFinishedSource(ctx)
        let start = try await startCardWithSource(ctx, source: source)
        let logArgs = LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                                 variationKey: "bench_press|angle=flat|equipment=barbell",
                                 reps: 8, rir: nil, setKind: "warmup", loadKg: 60)
        let logCard = WriteProposal(command: .logSet, payload: .logSet(logArgs),
                                    summary: ConfirmedAgentWrite.summary(for: logArgs, displayUnit: "kg"))
        let provider = QueueProvider()
        let m = model(ctx, provider, pendingWrites: [start, logCard])

        // Confirm the start: the log_set card still waits in the same exchange, so no continuation runs.
        m.confirmWrite(try XCTUnwrap(m.thread.last).id, start.id)
        XCTAssertEqual(try activeSessions(ctx).count, 1, "a workout is active")
        let cards = try XCTUnwrap(m.thread.last).proposals
        guard case .confirmed = try XCTUnwrap(cards.first { $0.id == start.id }).state else {
            return XCTFail("the start card is confirmed")
        }
        XCTAssertEqual(cards.first { $0.id == logCard.id }?.state, .pending, "the log_set card is pending")
        XCTAssertEqual(provider.sendCount, 0, "no continuation while a card waits")

        let note = try XCTUnwrap(CoachCardsNote.text(for: m.thread), "the thread holds two cards")
        XCTAssertTrue(note.contains("Card 1 — Start a workout? — SAVED"), note)
        XCTAssertTrue(note.contains("Card 2 — Log this set? — WAITING"), note)

        let typed = "How many sets have I done?"
        m.input = typed
        m.sendTapped()
        await wait { provider.sendCount > 0 && m.phase == .completed }

        let messages = try XCTUnwrap(provider.requests.first).messages
        let last = try XCTUnwrap(messages.last)
        XCTAssertEqual(role(of: last), .system, "the request ends with a system message")
        XCTAssertEqual(content(of: last), note, "…that is the cards note")
        let lastUser = try XCTUnwrap(messages.lastIndex { role(of: $0) == .user })
        XCTAssertEqual(content(of: messages[lastUser]), typed, "the user's message is exactly the typed text")
        XCTAssertEqual(lastUser, messages.count - 2, "ONE message follows the user's message")
        for request in provider.requests {
            XCTAssertFalse(request.messages.contains { content(of: $0).contains("COPY STATUS") }, "no copy status note")
        }
    }

    // MARK: - P28 — the continuation's signal is the generic one

    /// PLANT: give the signal a copy branch again, or drop its multi-step rule → RED.
    func testContinuationSignal_afterConfirmedStartAndLogSet_isTheGenericOne() async throws {
        let ctx = try makeContext()
        let source = try seedFinishedSource(ctx)
        let start = try await startCardWithSource(ctx, source: source)
        let provider = QueueProvider()
        let m = model(ctx, provider, pendingWrites: [start])

        // The start card, confirmed: its continuation runs (scripted "ok") and settles.
        m.confirmWrite(try XCTUnwrap(m.thread.last).id, start.id)
        await wait { m.phase == .completed && provider.sendCount == 1 }
        let active = try XCTUnwrap(try activeSessions(ctx).first).id

        // A typed turn proposes a log_set for the active workout; confirming it fires its continuation.
        let logJSON = "{\"sessionId\":\"\(active.uuidString)\",\"exerciseId\":\"bench_press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\",\"reps\":8,\"setKind\":\"warmup\",\"load\":60,\"loadUnit\":\"kg\"}"
        provider.scripts = [[.toolCall(id: "c1", name: "log_set", argumentsJSON: logJSON), .completed],
                            [.textDelta("confirm below"), .completed],
                            [.textDelta("logged"), .completed]]
        m.input = "log a warmup bench set of 8 at 60 kg"
        m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let logCard = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        let sends = provider.sendCount
        m.confirmWrite(ex.id, logCard.id)
        let noteAtConfirm = try XCTUnwrap(CoachCardsNote.text(for: m.thread), "the thread holds the two saved cards")
        await wait { provider.sendCount > sends && m.phase == .completed }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == active })), 1,
                       "the confirmed set is stored")

        for card in [start, logCard] {
            let signal = m.continuationSignal(forConfirmed: card)
            let verb = CoachModel.confirmedVerb(for: card.command)
            XCTAssertTrue(signal.contains("\(verb): \(card.summary)"), "names the verb and the summary — got \(signal)")
            XCTAssertTrue(signal.contains("propose ALL of it now"), signal)
            XCTAssertTrue(signal.contains("in ONE card wherever a tool takes several items, never one card for each item"),
                          signal)
            XCTAssertTrue(signal.contains("never proposing again what a card shows as SAVED or WAITING"), signal)
            XCTAssertTrue(signal.contains("never starting a new workout while one is active"), signal)
            XCTAssertTrue(signal.contains("ACTIVE WORKOUT SESSION context"), signal)
            XCTAssertFalse(signal.contains("ONE step at a time"), signal)
            XCTAssertFalse(signal.contains("propose ONLY the immediate next step"), signal)
            XCTAssertFalse(signal.contains("never more than one step at once"), signal)
            XCTAssertFalse(signal.contains("COPYING A WORKOUT"), signal)
        }
        // What was really sent after the log_set confirm: that generic signal, an empty line, the cards note.
        XCTAssertTrue(noteAtConfirm.contains("Card 1 — Start a workout? — SAVED"), noteAtConfirm)
        XCTAssertTrue(noteAtConfirm.contains("Card 2 — Log this set? — SAVED"), noteAtConfirm)
        let sent = try XCTUnwrap(provider.requests[sends].messages.last)
        XCTAssertEqual(role(of: sent), .system)
        XCTAssertEqual(content(of: sent), m.continuationSignal(forConfirmed: logCard) + "\n\n" + noteAtConfirm)
    }
}
