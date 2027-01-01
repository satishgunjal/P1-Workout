import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 4 — the sets card at CONFIRM (P22, P23). Every card is made by the REAL
/// tool (`log_sets`, lbs) through `WriteToolExecutor.execute`, placed in a `CoachModel` through `pendingWrites:` and
/// confirmed with `CoachModel.confirmWrite`; a failing save comes from the model's `batchConfirmSaveFault` seam (or, for
/// the mint itself, the executor's `saveBatchWrite`). The fixture is an ACTIVE workout that already holds two bench sets
/// at `orderIndex` 1 and 2, saved; the card is a bench warm-up 60×5, bench 100×5, bench 100×5 RIR 2 and a dip +25 lbs ×8
/// RIR 0. "The store" is read through a fresh `ModelContext` on the same container, which sees saved data only.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider answers the continuation a Confirm starts.
@MainActor
final class AgentSetsCardConfirmTests: XCTestCase {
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

    final class RecordingNotifier: WorkoutNotifying {
        enum Call: Equatable { case requestPermission, scheduleStale, cancelStale, cancelRestDone }
        private(set) var calls: [Call] = []
        func requestPermission() { calls.append(.requestPermission) }
        func scheduleStaleWorkoutAlert() { calls.append(.scheduleStale) }
        func cancelStaleWorkoutAlert() { calls.append(.cancelStale) }
        func cancelRestDoneAlert() { calls.append(.cancelRestDone) }
    }

    private struct SaveFault: Error {}

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let finishedLine = "That workout has finished, so nothing was changed."
    private let goneLine = "That workout no longer exists, so nothing was changed."
    private let exerciseGoneLine = "That exercise no longer exists, so nothing was changed."

    private struct Fixture {
        let ctx: ModelContext
        let session: WorkoutSession
    }

    private func lbs(_ n: Double) -> Double { UnitConversion.fromDisplay(n, unit: "lbs") }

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
    /// Room for a request or a continuation that must not come, so "none" is a real wait, not an early check.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    /// An ACTIVE workout (id `id`) that already holds two bench sets at `orderIndex` 1 and 2, saved.
    private func fixture(id: UUID = UUID()) throws -> Fixture {
        let ctx = try makeContext()
        let session = WorkoutSession(id: id, dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        for order in [1, 2] {
            ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: benchKey,
                                  attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 80, reps: 5,
                                  orderIndex: order, loadMode: LoadMode.external.rawValue))
        }
        try ctx.save()
        return Fixture(ctx: ctx, session: session)
    }

    /// One set as `log_sets` takes it.
    private func set(_ exerciseID: String, _ key: String, reps: Int, loadKg: Double, rir: Int? = nil,
                     kind: String? = nil) -> [String: Any] {
        var s: [String: Any] = ["exerciseId": exerciseID, "variationKey": key, "reps": reps, "load": loadKg,
                                "loadUnit": "kg"]
        if let rir { s["rir"] = rir }
        if let kind { s["setKind"] = kind }
        return s
    }

    /// The fixture's card's four sets, in order.
    private var cardSets: [[String: Any]] {
        [set("bench_press", benchKey, reps: 5, loadKg: lbs(60), kind: "warmup"),
         set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
         set("bench_press", benchKey, reps: 5, loadKg: lbs(100), rir: 2),
         set("dip", "dip", reps: 8, loadKg: lbs(25), rir: 0)]
    }

    /// The card the REAL `log_sets` records for `sets` in `fx`'s workout (lbs).
    private func makeCard(_ fx: Fixture, _ sets: [[String: Any]]? = nil) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: fx.ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("lbs"))
        let args: [String: Any] = ["sessionId": fx.session.id.uuidString, "sets": sets ?? cardSets]
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: "log_sets", argumentsJSON: String(decoding: data, as: UTF8.self))
        let card = try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
        XCTAssertEqual(card.command, .logSets, "sanity: the sets card")
        return card
    }

    private func payload(_ card: WriteProposal) throws -> LogSetsArgs {
        guard case .logSets(let args) = card.payload else {
            XCTFail("a sets card's payload — got \(card.payload)")
            throw SaveFault()
        }
        return args
    }

    /// A model with `proposals` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ provider: QueueProvider, _ proposals: [WriteProposal]) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                   answer: "Here are your sets — confirm below.", question: "log my bench and dip sets",
                   pendingWrites: proposals, audioDirectoryOverride: sandbox.audio)
    }

    /// Confirm `proposal` in the exchange that holds it; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ proposal: WriteProposal) async throws {
        let exchange = try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == proposal.id } })
        m.confirmWrite(exchange.id, proposal.id)
        await wait { m.phase != .running }
    }

    private func current(_ m: CoachModel, _ id: UUID) -> WriteProposal? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? { current(m, id)?.state }

    /// The workout's sets as the store holds them, by `orderIndex`.
    private func storedSets(_ ctx: ModelContext) throws -> [WorkoutSet] {
        try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSet>(sortBy: [SortDescriptor(\.orderIndex)]))
    }

    // MARK: - P22 — Confirm stores every set

    /// P22a — through `CoachModel.confirmWrite`: the four new sets, by `orderIndex`, are 3, 4, 5, 6 in the card's order,
    /// and each has the stored fields of a CONTROL — the payload's four `LogSetArgs` confirmed one by one with
    /// `ConfirmedAgentWrite.confirmLogSet` into a second identical fixture; the card is `.confirmed(verb: "Logged")`.
    /// PLANT: sets stored in another order, or a set with empty `attributes` → RED.
    func testConfirm_setsCard_storesEverySetInCardOrder_fieldsAsLogSet_confirmedLogged() async throws {
        let id = UUID()
        let fx = try fixture(id: id)
        let card = try await makeCard(fx)
        let m = model(fx.ctx, QueueProvider(), [card])

        try await confirm(m, card)

        let control = try fixture(id: id)
        let controlExecutor = WriteCommandExecutor(context: control.ctx, notifier: RecordingNotifier())
        for args in try payload(card).sets {
            try ConfirmedAgentWrite.confirmLogSet(args, context: control.ctx, executor: controlExecutor)
        }

        let stored = try storedSets(fx.ctx).filter { $0.orderIndex > 2 }
        let expected = try storedSets(control.ctx).filter { $0.orderIndex > 2 }
        XCTAssertEqual(stored.map(\.orderIndex), [3, 4, 5, 6], "after the two old sets, in the card's order")
        XCTAssertEqual(stored.map(\.exerciseID), ["bench_press", "bench_press", "bench_press", "dip"])
        XCTAssertEqual(stored.map(\.setKind), ["warmup", "working", "working", "working"])
        XCTAssertEqual(stored.count, expected.count, "as many sets as log_set's Confirm stores")
        for (got, want) in zip(stored, expected) {
            let at = "orderIndex \(got.orderIndex)"
            XCTAssertEqual(got.exerciseID, want.exerciseID, at)
            XCTAssertEqual(got.variationKey, want.variationKey, at)
            XCTAssertEqual(got.attributes, want.attributes, at)
            XCTAssertEqual(got.reps, want.reps, at)
            XCTAssertEqual(got.rir, want.rir, at)
            XCTAssertEqual(got.setKind, want.setKind, at)
            XCTAssertEqual(got.loadMode, want.loadMode, at)
            XCTAssertEqual(got.externalLoadKg, want.externalLoadKg, at)
            XCTAssertEqual(got.stackPosition, want.stackPosition, at)
            XCTAssertEqual(got.bandLabel, want.bandLabel, at)
            XCTAssertEqual(got.orderIndex, want.orderIndex, at)
        }
        XCTAssertFalse(try XCTUnwrap(stored.first).attributes.isEmpty, "a bench set carries its attributes")
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Logged"))
    }

    /// P22b — after Confirm, the line the screen shows for the card (`AgentSetsCardWords.confirmedLine`, which
    /// `CoachView` uses) is exactly "Logged — 4 sets", an empty line and the card's summary.
    func testConfirm_setsCard_lineAfterConfirm_isLogged4Sets_emptyLine_cardText() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        let m = model(fx.ctx, QueueProvider(), [card])

        try await confirm(m, card)

        let confirmed = try XCTUnwrap(current(m, card.id))
        XCTAssertEqual(confirmed.state, .confirmed(verb: "Logged"), "sanity: confirmed")
        XCTAssertEqual(AgentSetsCardWords.confirmedLine(for: confirmed), "Logged — 4 sets\n\n" + card.summary)
        XCTAssertEqual(confirmed.summary, card.summary, "the card's summary is unchanged")
    }

    /// P22c — a second Confirm stores nothing more: still exactly 6 sets.
    func testConfirm_setsCard_secondConfirm_storesNothingMore() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        let m = model(fx.ctx, QueueProvider(), [card])

        try await confirm(m, card)
        try await confirm(m, card)

        XCTAssertEqual(try storedSets(fx.ctx).count, 6)
    }

    /// P22d — the mint with a recording notifier: the stale-workout alert is rescheduled exactly once, and nothing else
    /// is called. PLANT: one notifier call per set → RED.
    func testMint_setsCard_staleAlertRescheduledExactlyOnce() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        let notifier = RecordingNotifier()

        try ConfirmedAgentWrite.confirmLogSets(try payload(card), context: fx.ctx,
                                               executor: WriteCommandExecutor(context: fx.ctx, notifier: notifier))

        XCTAssertEqual(notifier.calls, [.scheduleStale])
        XCTAssertEqual(try storedSets(fx.ctx).count, 6, "sanity: the sets are stored")
    }

    // MARK: - P23 — a sets card fails and is refused cleanly

    /// P23a — the save throws: one toast "Couldn't save the set — please try again", the card still pending, the workout's
    /// `lastInteractionAt` what it was, and after a later save the store holds only the 2 old sets. PLANT: some of the
    /// card's sets left behind → RED.
    func testConfirm_setsCard_saveThrows_toast_pending_noSetStored_interactionRestored() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        let interaction = fx.session.lastInteractionAt
        let m = model(fx.ctx, QueueProvider(), [card])
        m.batchConfirmSaveFault = { throw SaveFault() }
        let token = ErrorReporter.shared.token

        try await confirm(m, card)

        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one toast")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save the set — please try again")
        XCTAssertEqual(state(m, card.id), .pending, "the card stays pending")
        XCTAssertEqual(fx.session.lastInteractionAt, interaction, "the interaction time is put back")
        try fx.ctx.save()   // a later save stores nothing of the failed card
        XCTAssertEqual(try storedSets(fx.ctx).map(\.orderIndex), [1, 2], "only the two old sets")
    }

    /// P23a — the mint with a recording notifier and a throwing `saveBatchWrite`: it throws, no notifier call is made,
    /// and no set of the card is stored.
    func testMint_setsCard_saveThrows_noNotifierCall() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        let notifier = RecordingNotifier()
        let executor = WriteCommandExecutor(context: fx.ctx, notifier: notifier, saveBatchWrite: { throw SaveFault() })

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmLogSets(try payload(card), context: fx.ctx, executor: executor))

        XCTAssertEqual(notifier.calls, [], "no notifier call after a failed save")
        try fx.ctx.save()
        XCTAssertEqual(try storedSets(fx.ctx).count, 2, "no set of the card stored")
    }

    /// P23b — fault, Confirm, fault removed, Confirm: 6 sets, each of the card's once, the card confirmed.
    func testConfirm_setsCard_afterFailedSave_secondConfirmStoresEachSetOnce() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        let m = model(fx.ctx, QueueProvider(), [card])
        m.batchConfirmSaveFault = { throw SaveFault() }
        try await confirm(m, card)
        XCTAssertEqual(state(m, card.id), .pending, "sanity: the first Confirm failed")

        m.batchConfirmSaveFault = nil
        try await confirm(m, card)

        let stored = try storedSets(fx.ctx)
        XCTAssertEqual(stored.count, 6, "the two old sets and the card's four, once each")
        let new = stored.filter { $0.orderIndex > 2 }
        XCTAssertEqual(new.map(\.orderIndex), [3, 4, 5, 6])
        XCTAssertEqual(new.map(\.exerciseID), ["bench_press", "bench_press", "bench_press", "dip"])
        XCTAssertEqual(new.map(\.setKind), ["warmup", "working", "working", "working"])
        XCTAssertEqual(new.map(\.rir), [nil, nil, 2, 0])
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Logged"))
    }

    /// P23c — the workout finished after the card was made: `.rejected` with the finished line, still 2 sets, no toast.
    func testConfirm_setsCard_workoutFinishedMeanwhile_rejectedFinishedLine_nothingStored() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        fx.session.status = "finished"
        fx.session.finishedAt = Date()
        try fx.ctx.save()
        let m = model(fx.ctx, QueueProvider(), [card])
        let token = ErrorReporter.shared.token

        try await confirm(m, card)
        await settleQuiet()

        XCTAssertEqual(state(m, card.id), .rejected(finishedLine))
        XCTAssertEqual(try storedSets(fx.ctx).count, 2, "nothing stored")
        XCTAssertEqual(ErrorReporter.shared.token, token, "no toast")
    }

    /// P23d — the workout and its sets deleted after the card was made: `.rejected` with the gone line, 0 sets.
    func testConfirm_setsCard_workoutDiscardedMeanwhile_rejectedGoneLine_nothingStored() async throws {
        let fx = try fixture()
        let card = try await makeCard(fx)
        for s in try fx.ctx.fetch(FetchDescriptor<WorkoutSet>()) { fx.ctx.delete(s) }
        fx.ctx.delete(fx.session)
        try fx.ctx.save()
        let m = model(fx.ctx, QueueProvider(), [card])

        try await confirm(m, card)
        await settleQuiet()

        XCTAssertEqual(state(m, card.id), .rejected(goneLine))
        XCTAssertEqual(try storedSets(fx.ctx).count, 0, "nothing stored")
    }

    /// P23e — a card of two valid bench sets and, LAST, a set of a custom exercise; the custom exercise deleted before the
    /// tap: `.rejected` with the exercise-gone line, and NONE of the card's sets stored, the valid ones included. PLANT:
    /// the valid sets stored after the refusal → RED.
    func testConfirm_setsCard_customExerciseOfOneSetDeleted_rejectedExerciseGoneLine_noneStored() async throws {
        let fx = try fixture()
        let custom = CustomExercise(id: "custom_sets_card_row", name: "Sets Card Row", dimensionsJSON: "[]",
                                    loadType: "barbell", loadKind: "external")
        fx.ctx.insert(custom)
        try fx.ctx.save()
        ExerciseCatalog.registerCustomProvider { [ctx = fx.ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }
        let card = try await makeCard(fx, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set(custom.id, custom.id, reps: 8, loadKg: 40),
        ])

        fx.ctx.delete(custom)
        try fx.ctx.save()
        XCTAssertNil(ExerciseCatalog.exercise(id: "custom_sets_card_row"), "sanity: the exercise is gone")
        let m = model(fx.ctx, QueueProvider(), [card])

        try await confirm(m, card)
        await settleQuiet()

        XCTAssertEqual(state(m, card.id), .rejected(exerciseGoneLine))
        XCTAssertEqual(try storedSets(fx.ctx).count, 2, "none of the card's sets stored, the valid ones included")
    }

    /// P23f — the executor's `logSets` with origin `.agent` and no token throws `confirmationRequired(.logSets)` and
    /// stores nothing. PLANT: a `logSets` that writes on the `.agent` path without a token → RED.
    func testExecutor_logSets_agentWithoutToken_throwsConfirmationRequired_storesNothing() throws {
        let fx = try fixture()
        let sets = [WorkoutSet(sessionID: fx.session.id, exerciseID: "dip", variationKey: "dip", externalLoadKg: 0, reps: 8,
                               orderIndex: 3, loadMode: LoadMode.bodyweight.rawValue),
                    WorkoutSet(sessionID: fx.session.id, exerciseID: "dip", variationKey: "dip", externalLoadKg: 0, reps: 6,
                               orderIndex: 4, loadMode: LoadMode.bodyweight.rawValue)]
        let executor = WriteCommandExecutor(context: fx.ctx, notifier: RecordingNotifier())

        XCTAssertThrowsError(try executor.logSets(sets, in: fx.session, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected confirmationRequired — got \(error)")
            }
            XCTAssertEqual(command, .logSets)
        }
        try fx.ctx.save()
        XCTAssertEqual(try storedSets(fx.ctx).count, 2, "nothing stored")
    }
}
