import XCTest
import SwiftData
@testable import FitLog

/// P11 — THE CARD'S INSTRUCTION RIDES EVERY PROPOSAL (feature "Coach finds things, calculates, and talks better",
/// decision 16; docs/features/agent-layer.md "Write tools and the command layer"). The constant is decision 16's text;
/// `AgentCardInstruction.attach(to:)` adds it as `instruction` to an `awaiting_confirmation` result only; and through
/// the REAL `WriteToolExecutor.execute` (in-memory store, a recording sink, the kg display unit) every tool that puts up
/// a card carries it, its `summary` the card's own, while a refusal and the empty-workout finish carry none.
///
/// NO live network (LOCKED #5): nothing here reaches a provider.
@MainActor
final class AgentCardInstructionTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    /// Decision 16's text, typed here as a literal.
    private let decision16 = "The card is on screen and says what will happen. Write nothing more, or at most ONE short sentence that says something the card does not show: what you assumed or matched. Never restate the card. Never say anything is logged, saved or done: nothing is saved until the user taps Confirm. No lead-in."

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let bench: [String: Any] = ["exerciseId": "bench_press", "attributes": ["angle": "Flat", "equipment": "Barbell"]]
    private let dip: [String: Any] = ["exerciseId": "dip"]

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func object(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], "a JSON object — got \(raw)")
    }

    /// Runs the REAL write tool `tool` with `args`; returns its parsed result and the sink it recorded on.
    private func run(_ ctx: ModelContext, _ tool: String, _ args: [String: Any]) async throws
        -> (result: [String: Any], sink: WriteProposalSink) {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let json = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let raw = try await exec.execute(name: tool, argumentsJSON: json)
        return (try object(raw), sink)
    }

    /// A saved ACTIVE workout.
    private func activeSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: DateFormatter.localDayKey(from: Date()))   // status defaults "active"
        ctx.insert(session); try ctx.save()
        return session
    }

    /// A saved FINISHED workout three days ago, with two bench sets and a dip set.
    private func finishedSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let start = Date().addingTimeInterval(-3 * 86_400)
        let end = start.addingTimeInterval(3600)
        let session = WorkoutSession(startedAt: start, finishedAt: end, dayKey: DateFormatter.localDayKey(from: start),
                                     status: "finished", lastInteractionAt: end)
        ctx.insert(session)
        let rows: [(String, String, Double, String)] = [
            ("bench_press", benchKey, 60, "external"), ("bench_press", benchKey, 60, "external"), ("dip", "dip", 0, "bodyweight"),
        ]
        for (index, row) in rows.enumerated() {
            ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: row.0, variationKey: row.1, externalLoadKg: row.2,
                                  reps: 5, orderIndex: index, loggedAt: start.addingTimeInterval(Double(60 * (index + 1))),
                                  loadMode: row.3))
        }
        try ctx.save()
        return session
    }

    private func logSetArgs(_ session: WorkoutSession) -> [String: Any] {
        ["sessionId": session.id.uuidString, "exerciseId": "bench_press", "variationKey": benchKey, "reps": 5,
         "load": 60, "loadUnit": "kg"]
    }

    // MARK: - (a) the constant

    /// PLANT: one character off in the text → RED.
    func testText_isDecision16Text() {
        XCTAssertEqual(AgentCardInstruction.text, decision16)
    }

    // MARK: - (b) the function

    /// An `awaiting_confirmation` result gains `instruction`, exactly decision 16's text; every other key keeps its value
    /// and the original text is kept byte for byte. PLANT: a changed summary, or the key left off → RED.
    func testAttach_awaitingConfirmation_gainsInstruction_everyOtherKeyUnchanged() throws {
        let input = WriteToolExecutor.jsonObject([
            "status": "awaiting_confirmation",
            "summary": "Bench Press · Flat · Barbell\n1. 60 kg × 5 \"top\" set / back-off",
            "note": "This is that workout's only exercise, so the card deletes the whole workout.",
        ])
        let out = AgentCardInstruction.attach(to: input)

        var result = try object(out)
        XCTAssertEqual(result["instruction"] as? String, decision16)
        result.removeValue(forKey: "instruction")
        XCTAssertEqual(result as NSDictionary, try object(input) as NSDictionary, "every other key and value unchanged")
        XCTAssertTrue(out.hasPrefix(String(input.dropLast())), "the original text is kept byte for byte — got \(out)")
    }

    /// Any other status comes back unchanged, with no `instruction`. PLANT: the key added to a refusal → RED.
    func testAttach_otherStatuses_comeBackUnchanged() throws {
        for status in ["unavailable", "rejected", "empty_choice", "error", "already_active", "ask_user"] {
            let input = WriteToolExecutor.json(["status": status, "message": "That workout no longer exists."])
            let out = AgentCardInstruction.attach(to: input)
            XCTAssertEqual(out, input, status)
            XCTAssertNil(try object(out)["instruction"], status)
        }
    }

    /// A string that is not a JSON object comes back unchanged.
    func testAttach_notAJSONObject_comesBackUnchanged() {
        for input in ["", "not json", #"[{"status":"awaiting_confirmation"}]"#, #""awaiting_confirmation""#] {
            XCTAssertEqual(AgentCardInstruction.attach(to: input), input, input)
        }
    }

    // MARK: - (c) every proposal carries it, through WriteToolExecutor.execute

    private struct Proposing {
        let tool: String
        let args: @MainActor (ModelContext) throws -> [String: Any]
    }

    /// The seven tools of P11, each with a call that puts up ONE card, in a store of its own.
    private var proposing: [Proposing] {
        [
            Proposing(tool: "log_set") { [self] ctx in logSetArgs(try activeSession(ctx)) },
            Proposing(tool: "log_sets") { [self] ctx in
                let set: [String: Any] = ["exerciseId": "bench_press", "variationKey": benchKey, "reps": 5,
                                          "load": 60, "loadUnit": "kg"]
                return ["sessionId": try activeSession(ctx).id.uuidString, "sets": [set, set]]
            },
            Proposing(tool: "create_routine") { [self] _ in ["name": "Push Day", "entries": [bench, dip]] },
            Proposing(tool: "add_entries") { [self] ctx in
                let routine = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
                return ["routineId": routine.id.uuidString, "entries": [bench, dip]]
            },
            Proposing(tool: "copy_workout") { [self] ctx in
                ["sourceSessionId": try finishedSession(ctx).id.uuidString, "durationMinutes": 60, "noteMode": "none"]
            },
            Proposing(tool: "delete_workout") { [self] ctx in ["sessionId": try finishedSession(ctx).id.uuidString] },
            Proposing(tool: "delete_weigh_in") { ctx in
                let entry = BodyweightEntry(weightKg: 80.5, loggedAt: Date().addingTimeInterval(-86_400))
                ctx.insert(entry); try ctx.save()
                return ["entryId": entry.id.uuidString]
            },
        ]
    }

    /// For each of the seven tools, a call that puts up a card returns `awaiting_confirmation`, `instruction` exactly
    /// decision 16's text, and `summary` equal to the summary of the proposal recorded on the sink. PLANT: a tool whose
    /// result lacks the instruction (e.g. one dispatched around the wrap) → RED, naming the tool.
    func testEveryProposingTool_resultCarriesTheInstruction_andItsCardsSummary() async throws {
        for c in proposing {
            let ctx = try makeContext()
            let out = try await run(ctx, c.tool, try c.args(ctx))
            XCTAssertEqual(out.sink.proposals.count, 1, "\(c.tool): one card — got \(out.result)")
            let card = try XCTUnwrap(out.sink.proposals.last, "\(c.tool): a card was recorded — got \(out.result)")
            XCTAssertEqual(card.state, .pending, c.tool)
            XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation", "\(c.tool): \(out.result)")
            XCTAssertEqual(out.result["instruction"] as? String, decision16, "\(c.tool): the instruction rides the card")
            XCTAssertEqual(out.result["summary"] as? String, card.summary, "\(c.tool): the summary is the card's own")
        }
    }

    // MARK: - (d) a refusal and the empty-workout finish carry none

    /// A refused call returns no `instruction`. PLANT: the instruction added whatever the status → RED.
    func testRefusedCalls_carryNoInstruction() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        var unknownSession = logSetArgs(session)
        unknownSession["sessionId"] = UUID().uuidString
        let refused: [(String, [String: Any])] = [
            ("log_set", unknownSession),
            ("add_entries", ["routineId": UUID().uuidString, "entries": [bench, dip]]),
            ("delete_weigh_in", ["entryId": UUID().uuidString]),
        ]
        for (tool, args) in refused {
            let out = try await run(ctx, tool, args)
            XCTAssertNotEqual(out.result["status"] as? String, "awaiting_confirmation", "\(tool): refused — got \(out.result)")
            XCTAssertNil(out.result["instruction"], "\(tool): a refusal carries no instruction — got \(out.result)")
        }
    }

    /// finish_session on an ACTIVE workout with zero sets returns `empty_choice` and no `instruction`. PLANT: the
    /// instruction on the empty-workout finish → RED.
    func testFinishSession_emptyActiveWorkout_emptyChoice_noInstruction() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let out = try await run(ctx, "finish_session", ["sessionId": session.id.uuidString])
        XCTAssertEqual(out.result["status"] as? String, "empty_choice", "\(out.result)")
        XCTAssertNil(out.result["instruction"], "the empty-workout finish carries no instruction — got \(out.result)")
    }
}
