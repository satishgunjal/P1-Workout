import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 3 — the routine cards at CONFIRM (P14, P15, P16 d–f, P17). Every card is
/// made by the REAL tool (`create_routine` with `entries`, `add_entries`) through `WriteToolExecutor.execute`, placed in
/// a `CoachModel` through `pendingWrites:` and confirmed with `CoachModel.confirmWrite`; a failing save comes from the
/// model's `batchConfirmSaveFault` seam. "The store" is read through a fresh `ModelContext` on the same container,
/// which sees saved data only.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider answers the continuation a Confirm starts.
@MainActor
final class AgentRoutineCardConfirmTests: XCTestCase {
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

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    private struct SaveFault: Error {}

    private let outOfDate = "This card is out of date — nothing was changed."
    private let takenLine = "A routine called “Push Day” already exists. Coach can add exercises to it instead of creating another."
    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let ohpKey = "overhead_press|equipment=barbell|position=standing"

    private let bench: [String: Any] = ["exerciseId": "bench_press", "attributes": ["angle": "Flat", "equipment": "Barbell"]]
    private let ohp: [String: Any] = ["exerciseId": "overhead_press",
                                      "attributes": ["position": "Standing", "equipment": "Barbell"]]
    private let dip: [String: Any] = ["exerciseId": "dip"]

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

    /// The card the REAL tool `tool` records for `args`.
    private func makeCard(_ ctx: ModelContext, _ tool: String, _ args: [String: Any]) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: tool, argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
    }

    /// The routine card for "Push Day" with bench (Flat, Barbell), overhead press (Standing, Barbell) and dip.
    private func pushDayCard(_ ctx: ModelContext) async throws -> WriteProposal {
        let card = try await makeCard(ctx, "create_routine", ["name": "Push Day", "entries": [bench, ohp, dip]])
        XCTAssertEqual(card.command, .createRoutineWithEntries, "sanity: the routine card")
        return card
    }

    /// A stored routine "Push Day" with two entries (squat at orderIndex 0, deadlift at 1), saved.
    private func routineWithTwoEntries(_ ctx: ModelContext) throws -> Routine {
        let repo = WorkoutRepository(context: ctx)
        let routine = try repo.createRoutine(name: "Push Day")
        try repo.addEntry(to: routine, exerciseID: "squat", variationKey: "squat|bar=high|stance=medium")
        try repo.addEntry(to: routine, exerciseID: "deadlift", variationKey: "deadlift|bar_type=standard")
        return routine
    }

    /// A model with `proposals` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ provider: QueueProvider, _ proposals: [WriteProposal]) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                   answer: "Here is the routine — confirm below.", question: "make a Push Day routine",
                   pendingWrites: proposals, audioDirectoryOverride: sandbox.audio)
    }

    /// Confirm `proposal` in the exchange that holds it; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ proposal: WriteProposal) async throws {
        let exchange = try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == proposal.id } })
        m.confirmWrite(exchange.id, proposal.id)
        await wait { m.phase != .running }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }

    /// (routines, routine entries) as the store holds them.
    private func counts(_ ctx: ModelContext) throws -> (routines: Int, entries: Int) {
        let fresh = ModelContext(ctx.container)
        return (try fresh.fetchCount(FetchDescriptor<Routine>()), try fresh.fetchCount(FetchDescriptor<RoutineExercise>()))
    }

    /// The stored routines, as the store holds them.
    private func storedRoutines(_ ctx: ModelContext) throws -> [Routine] {
        try ModelContext(ctx.container).fetch(FetchDescriptor<Routine>())
    }

    /// The stored entries of routine `id`, by `orderIndex`.
    private func storedEntries(_ ctx: ModelContext, of id: UUID) throws -> [RoutineExercise] {
        try ModelContext(ctx.container).fetch(FetchDescriptor<RoutineExercise>(
            predicate: #Predicate { $0.routineID == id }, sortBy: [SortDescriptor(\.orderIndex)]))
    }

    // MARK: - P14 — Confirm stores the routine and its exercises

    /// P14a — one routine with that name, one entry per line of the card in the card's order (`orderIndex` 0, 1, 2), each
    /// with its exercise and canonical key; `.confirmed(verb: "Created")`. PLANT: entries stored in another order, or a
    /// routine stored with no entries → RED.
    func testConfirm_routineCard_storesRoutineAndEntriesInCardOrder_confirmedCreated() async throws {
        let ctx = try makeContext()
        let card = try await pushDayCard(ctx)
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)

        let routines = try storedRoutines(ctx)
        XCTAssertEqual(routines.map(\.name), ["Push Day"], "one routine with that name")
        let routine = try XCTUnwrap(routines.first)
        let entries = try storedEntries(ctx, of: routine.id)
        XCTAssertEqual(entries.map(\.exerciseID), ["bench_press", "overhead_press", "dip"])
        XCTAssertEqual(entries.map(\.variationKey), [benchKey, ohpKey, "dip"])
        XCTAssertEqual(entries.map(\.orderIndex), [0, 1, 2])
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Created"))
    }

    /// P14b — the line after Confirm: "Created — routine “Push Day” with 3 exercises", the empty line and the numbered
    /// lines.
    func testConfirm_routineCard_lineAfterConfirm() async throws {
        let ctx = try makeContext()
        let card = try await pushDayCard(ctx)
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)

        guard case .confirmed(let verb) = try XCTUnwrap(state(m, card.id)) else {
            return XCTFail("the card is confirmed — got \(String(describing: state(m, card.id)))")
        }
        XCTAssertEqual(CoachModel.confirmedLine(verb: verb, summary: card.summary),
                       "Created — routine “Push Day” with 3 exercises\n\n1. Bench Press · Flat · Barbell\n2. Overhead Press · Standing · Barbell\n3. Dip")
    }

    /// P14c — a second Confirm stores nothing more. PLANT: a second routine → RED.
    func testConfirm_routineCard_secondConfirm_storesNothingMore() async throws {
        let ctx = try makeContext()
        let card = try await pushDayCard(ctx)
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)
        try await confirm(m, card)

        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 1, "one routine")
        XCTAssertEqual(stored.entries, 3, "three entries")
    }

    // MARK: - P15 — a routine card fails and is refused cleanly

    /// P15a — the save throws: one toast, the card still pending, and NO routine and NO entry stored, even after a later
    /// save. PLANT: a routine left behind without its entries → RED.
    func testConfirm_routineCard_saveThrows_toast_pending_nothingStored() async throws {
        let ctx = try makeContext()
        let card = try await pushDayCard(ctx)
        let before = try counts(ctx)
        let m = model(ctx, QueueProvider(), [card])
        m.batchConfirmSaveFault = { throw SaveFault() }
        let token = ErrorReporter.shared.token

        try await confirm(m, card)

        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one toast")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save the routine — please try again")
        XCTAssertEqual(state(m, card.id), .pending, "the card stays pending")
        try ctx.save()   // a later save stores nothing of the failed card
        let after = try counts(ctx)
        XCTAssertEqual(after.routines, before.routines, "no routine stored")
        XCTAssertEqual(after.entries, before.entries, "no entry stored")
        XCTAssertEqual(after.routines, 0)
        XCTAssertEqual(after.entries, 0)
    }

    /// P15b — after a failed save, a second Confirm stores the routine once with all its entries, in order.
    func testConfirm_routineCard_afterFailedSave_secondConfirmStoresOnce() async throws {
        let ctx = try makeContext()
        let card = try await pushDayCard(ctx)
        let m = model(ctx, QueueProvider(), [card])
        m.batchConfirmSaveFault = { throw SaveFault() }
        try await confirm(m, card)
        XCTAssertEqual(state(m, card.id), .pending, "sanity: the first Confirm failed")

        m.batchConfirmSaveFault = nil
        try await confirm(m, card)

        let routines = try storedRoutines(ctx)
        XCTAssertEqual(routines.count, 1, "exactly one routine")
        let entries = try storedEntries(ctx, of: try XCTUnwrap(routines.first).id)
        XCTAssertEqual(entries.map(\.exerciseID), ["bench_press", "overhead_press", "dip"])
        XCTAssertEqual(entries.map(\.orderIndex), [0, 1, 2])
        XCTAssertEqual(try counts(ctx).entries, 3, "no entry of the failed save left over")
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Created"))
    }

    /// P15c — a "Push Day" made after the card: `.rejected` with the taken-name line; nothing stored.
    func testConfirm_routineCard_nameTakenMeanwhile_rejected_nothingStored() async throws {
        let ctx = try makeContext()
        let card = try await pushDayCard(ctx)
        try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(takenLine))
        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 1, "only the other routine")
        XCTAssertEqual(stored.entries, 0, "no entry stored")
    }

    /// P15d — a custom exercise of the card deleted after it was made: `.rejected` with the out-of-date line; nothing
    /// stored.
    func testConfirm_routineCard_customExerciseDeletedMeanwhile_rejectedOutOfDate_nothingStored() async throws {
        let ctx = try makeContext()
        let custom = CustomExercise(id: "custom_routine_card_row", name: "Routine Card Row", dimensionsJSON: "[]",
                                    loadType: "barbell", loadKind: "external")
        ctx.insert(custom)
        try ctx.save()
        ExerciseCatalog.registerCustomProvider { [ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }
        let customEntry: [String: Any] = ["exerciseId": custom.id]
        let card = try await makeCard(ctx, "create_routine", ["name": "Push Day", "entries": [bench, customEntry]])
        XCTAssertEqual(card.command, .createRoutineWithEntries, "sanity: the routine card")

        ctx.delete(custom)
        try ctx.save()
        XCTAssertNil(ExerciseCatalog.exercise(id: "custom_routine_card_row"), "sanity: the exercise is gone")
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(outOfDate))
        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 0, "no routine stored")
        XCTAssertEqual(stored.entries, 0, "no entry stored")
    }

    // MARK: - P16 d–f — the add-exercises card at Confirm

    /// P16d — a routine with two entries; the card's two are stored after them, in the card's order (`orderIndex` 2, 3);
    /// `.confirmed(verb: "Added")`. PLANT: new entries stored before the old ones → RED.
    func testConfirm_addEntriesCard_storesNewOnesAfterTheOld_inCardOrder_confirmedAdded() async throws {
        let ctx = try makeContext()
        let routine = try routineWithTwoEntries(ctx)
        let card = try await makeCard(ctx, "add_entries", ["routineId": routine.id.uuidString, "entries": [bench, dip]])
        XCTAssertEqual(card.command, .addRoutineEntries, "sanity: the add-exercises card")
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)

        let entries = try storedEntries(ctx, of: routine.id)
        XCTAssertEqual(entries.map(\.exerciseID), ["squat", "deadlift", "bench_press", "dip"])
        XCTAssertEqual(entries.map(\.variationKey),
                       ["squat|bar=high|stance=medium", "deadlift|bar_type=standard", benchKey, "dip"])
        XCTAssertEqual(entries.map(\.orderIndex), [0, 1, 2, 3])
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Added"))
    }

    /// P16e — the routine deleted before the tap: `.rejected` with the routine-gone line; nothing stored.
    func testConfirm_addEntriesCard_routineDeletedBeforeTap_rejectedRoutineGone_nothingStored() async throws {
        let ctx = try makeContext()
        let routine = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let card = try await makeCard(ctx, "add_entries", ["routineId": routine.id.uuidString, "entries": [bench, dip]])
        try WorkoutRepository(context: ctx).deleteRoutine(routine)
        let m = model(ctx, QueueProvider(), [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected("That routine is no longer available."))
        XCTAssertEqual(try counts(ctx).entries, 0, "no entry stored")
    }

    /// P16f — the save throws: none of the card's entries is stored and the card stays pending. PLANT: only some of them
    /// stored → RED.
    func testConfirm_addEntriesCard_saveThrows_noneStored_cardPending() async throws {
        let ctx = try makeContext()
        let routine = try routineWithTwoEntries(ctx)
        let card = try await makeCard(ctx, "add_entries", ["routineId": routine.id.uuidString, "entries": [bench, dip]])
        let m = model(ctx, QueueProvider(), [card])
        m.batchConfirmSaveFault = { throw SaveFault() }
        let token = ErrorReporter.shared.token

        try await confirm(m, card)

        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one toast")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save the routine — please try again")
        XCTAssertEqual(state(m, card.id), .pending, "the card stays pending")
        try ctx.save()   // a later save stores nothing of the failed card
        XCTAssertEqual(try storedEntries(ctx, of: routine.id).map(\.exerciseID), ["squat", "deadlift"],
                       "the routine still has exactly its two entries")
    }

    // MARK: - P17 — the routine writes are gated

    /// P17a — `createRoutineWithEntries` on the `.agent` path without a token throws `confirmationRequired` and stores
    /// nothing. PLANT: a batch method that writes on the `.agent` path without a token → RED.
    func testExecutor_createRoutineWithEntries_agentWithoutToken_throws_storesNothing() throws {
        let ctx = try makeContext()
        let executor = WriteCommandExecutor(context: ctx)
        let entries = [AgentRoutineCardKeyedEntry(exerciseID: "bench_press", variationKey: benchKey),
                       AgentRoutineCardKeyedEntry(exerciseID: "dip", variationKey: "dip")]
        XCTAssertThrowsError(try executor.createRoutineWithEntries(name: "Push Day", entries: entries, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected confirmationRequired — got \(error)")
            }
            XCTAssertEqual(command, .createRoutineWithEntries)
        }
        try ctx.save()
        let stored = try counts(ctx)
        XCTAssertEqual(stored.routines, 0, "no routine stored")
        XCTAssertEqual(stored.entries, 0, "no entry stored")
    }

    /// P17b — `addRoutineEntries` on the `.agent` path without a token throws `confirmationRequired`; the routine's
    /// entries are unchanged.
    func testExecutor_addRoutineEntries_agentWithoutToken_throws_storesNothing() throws {
        let ctx = try makeContext()
        let routine = try routineWithTwoEntries(ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let entries = [AgentRoutineCardKeyedEntry(exerciseID: "bench_press", variationKey: benchKey),
                       AgentRoutineCardKeyedEntry(exerciseID: "dip", variationKey: "dip")]
        XCTAssertThrowsError(try executor.addRoutineEntries(to: routine, entries: entries, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected confirmationRequired — got \(error)")
            }
            XCTAssertEqual(command, .addRoutineEntries)
        }
        try ctx.save()
        XCTAssertEqual(try storedEntries(ctx, of: routine.id).map(\.exerciseID), ["squat", "deadlift"],
                       "the routine's entries are unchanged")
    }

    /// P17c — both new commands are confirmable, with no redirect.
    func testNewRoutineCommands_confirmable_noRedirect() {
        for command in [WriteCommand.createRoutineWithEntries, .addRoutineEntries] {
            XCTAssertEqual(command.confirmClass, .confirmable, "\(command.rawValue) is confirmable")
            XCTAssertNil(command.uiRedirect, "\(command.rawValue) carries no redirect")
        }
    }
}
