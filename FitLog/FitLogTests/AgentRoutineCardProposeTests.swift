import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 3 — the routine cards at PROPOSE (P11, P12, P13, P16 a–c). Every card is
/// made by the REAL tools (`create_routine`, `add_entries`, `add_entry`) through `WriteToolExecutor.execute`, with an
/// in-memory store and the kg display unit. "The store" is read through a fresh `ModelContext` on the same container,
/// which sees saved data only.
///
/// NO live network (LOCKED #5): nothing here reaches a provider.
@MainActor
final class AgentRoutineCardProposeTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }
    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    // MARK: - Harness

    private let bench: [String: Any] = ["exerciseId": "bench_press", "attributes": ["angle": "Flat", "equipment": "Barbell"]]
    private let ohp: [String: Any] = ["exerciseId": "overhead_press",
                                      "attributes": ["position": "Standing", "equipment": "Barbell"]]
    private let dip: [String: Any] = ["exerciseId": "dip"]

    private let pushDayCard = "Create routine “Push Day” with 3 exercises\n\n1. Bench Press · Flat · Barbell\n2. Overhead Press · Standing · Barbell\n3. Dip"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Runs the REAL write tool `tool` with `args` and returns its result as a JSON object.
    private func run(_ ctx: ModelContext, _ sink: WriteProposalSink, _ tool: String,
                     _ args: [String: Any]) async throws -> [String: Any] {
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: tool, argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
                             "the tool answers a JSON object — got \(out)")
    }

    /// (routines, routine entries) as the store holds them.
    private func counts(_ ctx: ModelContext) throws -> (routines: Int, entries: Int) {
        let fresh = ModelContext(ctx.container)
        return (try fresh.fetchCount(FetchDescriptor<Routine>()), try fresh.fetchCount(FetchDescriptor<RoutineExercise>()))
    }

    private func isCreateRoutinePayload(_ proposal: WriteProposal) -> Bool {
        if case .createRoutine = proposal.payload { return true }
        return false
    }

    private func isAddEntryPayload(_ proposal: WriteProposal) -> Bool {
        if case .addEntry = proposal.payload { return true }
        return false
    }

    // MARK: - P11 — create_routine without exercises is today's

    /// P11a — no `entries`: today's card. PLANT: the routine card made for a call with no entries → RED.
    func testCreateRoutine_noEntries_isTodaysCard() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day"])
        XCTAssertEqual(sink.proposals.count, 1, "one card — got \(result)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .createRoutine)
        XCTAssertTrue(isCreateRoutinePayload(card), "payload .createRoutine — got \(card.payload)")
        XCTAssertEqual(card.summary, "Create routine “Push Day”")
        XCTAssertEqual(card.state, .pending)
    }

    /// P11b — an EMPTY `entries`: today's card. PLANT: an empty list that makes the routine card → RED.
    func testCreateRoutine_emptyEntries_isTodaysCard() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [[String: Any]]()])
        XCTAssertEqual(sink.proposals.count, 1, "one card — got \(result)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .createRoutine)
        XCTAssertTrue(isCreateRoutinePayload(card), "payload .createRoutine — got \(card.payload)")
        XCTAssertEqual(card.summary, "Create routine “Push Day”")
    }

    // MARK: - P12 — the routine card

    /// P12a — three entries (two with options, one with none): ONE pending card, command `createRoutineWithEntries`, and
    /// nothing stored. PLANT: a write at propose → RED.
    func testCreateRoutine_threeEntries_onePendingCard_createRoutineWithEntries_nothingStored() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [bench, ohp, dip]])
        XCTAssertEqual(sink.proposals.count, 1, "exactly one card — got \(result)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .createRoutineWithEntries)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(CoachCardTitle.title(for: card), "Create this routine?")
        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 0, "no routine stored at propose")
        XCTAssertEqual(stored.entries, 0, "no entry stored at propose")
    }

    /// P12b — the card's text: the head line, an empty line and the numbered labels in the given order. PLANT: labels in
    /// another order → RED.
    func testCreateRoutine_threeEntries_summaryIsHeadLineEmptyLineAndNumberedLabelsInOrder() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        _ = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [bench, ohp, dip]])
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.summary, pushDayCard)
    }

    /// P12c — one entry: the head line ends "with 1 exercise". PLANT: "1 exercises" → RED.
    func testCreateRoutine_oneEntry_headLineEndsWith1Exercise() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        _ = try await run(ctx, sink, "create_routine", ["name": "Leg Day", "entries": [dip]])
        let card = try XCTUnwrap(sink.proposals.first)
        let firstLine = try XCTUnwrap(card.summary.components(separatedBy: "\n").first)
        XCTAssertTrue(firstLine.hasSuffix("with 1 exercise"), "got \(firstLine)")
        XCTAssertEqual(card.summary, "Create routine “Leg Day” with 1 exercise\n\n1. Dip")
    }

    /// P12d — the result is `awaiting_confirmation` with the card's own text.
    func testCreateRoutine_threeEntries_resultAwaitingConfirmation_withTheSameText() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [bench, ohp, dip]])
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(result["summary"] as? String, card.summary)
    }

    // MARK: - P13 — the routine card is refused before it exists

    /// P13a — a taken name: `rejected` with today's line and the existing routine's id; NO card. PLANT: a card recorded
    /// beside the refusal → RED.
    func testCreateRoutineWithEntries_takenName_rejected_existingId_noCard() async throws {
        let ctx = try makeContext()
        let existing = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [bench, ohp, dip]])
        XCTAssertEqual(result["status"] as? String, "rejected")
        XCTAssertEqual(result["message"] as? String,
                       "A routine called “Push Day” already exists. Coach can add exercises to it instead of creating another.")
        XCTAssertEqual(result["existingRoutineId"] as? String, existing.id.uuidString)
        XCTAssertTrue(sink.proposals.isEmpty, "no card — got \(sink.proposals)")
    }

    /// P13b — the second entry leaves a dimension out: `rejected` with the builder's message, `entryIndex` 2 and its
    /// exercise; NO card, nothing stored.
    func testCreateRoutineWithEntries_secondEntryMissingDimension_rejected_builderMessage_entryIndex2_noCard() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let inclineOnly: [String: Any] = ["exerciseId": "bench_press", "attributes": ["angle": "Incline"]]
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [dip, inclineOnly]])
        guard case .rejected(let builderMessage) = RoutineEntryKeyBuilder.build(exerciseID: "bench_press",
                                                                               attributes: ["angle": "Incline"]) else {
            return XCTFail("sanity: the builder refuses a bench press with no equipment")
        }
        XCTAssertEqual(result["status"] as? String, "rejected")
        XCTAssertEqual(result["message"] as? String, builderMessage)
        XCTAssertEqual(result["entryIndex"] as? Int, 2)
        XCTAssertEqual(result["exerciseId"] as? String, "bench_press")
        XCTAssertTrue(sink.proposals.isEmpty, "no card — got \(sink.proposals)")
        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 0)
        XCTAssertEqual(stored.entries, 0)
    }

    /// P13c — an unknown exercise id: `rejected` at its entry; NO card, nothing stored. PLANT: a card that shows an
    /// exercise the app does not know → RED.
    func testCreateRoutineWithEntries_unknownExercise_rejected_noCard() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let unknown: [String: Any] = ["exerciseId": "not_an_exercise"]
        let result = try await run(ctx, sink, "create_routine", ["name": "Push Day", "entries": [bench, unknown]])
        XCTAssertEqual(result["status"] as? String, "rejected")
        XCTAssertEqual(result["entryIndex"] as? Int, 2)
        XCTAssertEqual(result["exerciseId"] as? String, "not_an_exercise")
        XCTAssertTrue(sink.proposals.isEmpty, "no card — got \(sink.proposals)")
        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 0)
        XCTAssertEqual(stored.entries, 0)
    }

    // MARK: - P16 a–c — add_entries at propose

    /// P16a — ONE entry: exactly add_entry's card for the same entry.
    func testAddEntries_oneEntry_isAddEntrysCard() async throws {
        let ctx = try makeContext()
        let routine = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "add_entries", ["routineId": routine.id.uuidString, "entries": [bench]])
        XCTAssertEqual(sink.proposals.count, 1, "one card — got \(result)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .addRoutineEntry)
        XCTAssertTrue(isAddEntryPayload(card), "payload .addEntry — got \(card.payload)")
        XCTAssertEqual(card.summary, "Add to “Push Day”: Bench Press · Flat · Barbell")

        let addEntrySink = WriteProposalSink()
        var single = bench
        single["routineId"] = routine.id.uuidString
        _ = try await run(ctx, addEntrySink, "add_entry", single)
        let addEntryCard = try XCTUnwrap(addEntrySink.proposals.first)
        XCTAssertEqual(card.command, addEntryCard.command, "the same command as add_entry's card")
        XCTAssertEqual(card.summary, addEntryCard.summary, "the same text as add_entry's card")
    }

    /// P16b — two entries: ONE pending card, command `addRoutineEntries`, the numbered text; the result carries it; no
    /// entry stored. PLANT: one card per exercise → RED.
    func testAddEntries_twoEntries_onePendingCard_addRoutineEntries_numberedSummary() async throws {
        let ctx = try makeContext()
        let routine = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "add_entries", ["routineId": routine.id.uuidString, "entries": [bench, dip]])
        XCTAssertEqual(sink.proposals.count, 1, "ONE card — got \(sink.proposals)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .addRoutineEntries)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(CoachCardTitle.title(for: card), "Add these exercises?")
        let expected = "Add to “Push Day”: 2 exercises\n\n1. Bench Press · Flat · Barbell\n2. Dip"
        XCTAssertEqual(card.summary, expected)
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(result["summary"] as? String, expected)
        XCTAssertEqual(try counts(ctx).entries, 0, "no entry stored at propose")
    }

    /// P16c — a routine that is gone: NO card, `unavailable` with the routine-gone line.
    func testAddEntries_routineGone_noCard_unavailable() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let result = try await run(ctx, sink, "add_entries", ["routineId": UUID().uuidString, "entries": [bench, dip]])
        XCTAssertEqual(result["status"] as? String, "unavailable")
        XCTAssertEqual(result["message"] as? String, "That routine is no longer available.")
        XCTAssertTrue(sink.proposals.isEmpty, "no card — got \(sink.proposals)")
    }
}
