import XCTest
import SwiftData
@testable import FitLog

/// COACH'S START AND FINISH CARDS RETRY (feature "trust-fixes", slice 3, P19; docs/features/coach.md "Confirmation
/// cards"): a Confirm whose save fails leaves the card pending with its own message and nothing changed, and a second
/// Confirm starts or finishes the workout once — it never ends rejected over what the failed one left behind. Every card
/// is made by the REAL tool (`start_session`, `finish_session`) through `WriteToolExecutor.execute`, placed in a
/// `CoachModel` through `pendingWrites:` and confirmed with `CoachModel.confirmWrite`; the failing save comes from the
/// model's `sessionConfirmSaveFault` seam. "The store" is read through a fresh `ModelContext` on the same container,
/// which sees saved data only. The expected texts are typed out here, never read from `FailureText`. These tests use
/// `ErrorReporter.shared`, as the code under test does, and leave it empty.
///
/// NO live network (LOCKED #5) — a scripted provider answers the continuation a Confirm starts.
@MainActor
final class CoachCardFailureRetryTests: XCTestCase {
    /// This test's own settings suite and recordings folder ((ga)): unit tests run inside the app, so the real ones are
    /// the user's on a phone.
    private var sandbox: TestSandbox!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
        ErrorReporter.shared.clear()
    }

    override func tearDown() {
        ErrorReporter.shared.clear()
        super.tearDown()
    }

    // MARK: - Harness

    private struct SaveFault: Error {}

    private struct OKProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            AsyncThrowingStream<LLMEvent, Error> { c in
                c.yield(.textDelta("ok"))
                c.yield(.completed)
                c.finish()
            }
        }
    }

    private let startText = "Couldn't start the workout — please try again"
    private let finishText = "Couldn't save the workout — please try again"
    private let oldNote = "an older note"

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

    /// A saved ACTIVE workout with a note of its own and one bench set.
    private func activeWorkout(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-12-28", note: oldNote)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 80, reps: 5,
                              orderIndex: 1, loadMode: LoadMode.external.rawValue))
        try ctx.save()
        return session
    }

    /// The one pending card the REAL tool `name` records for `args`.
    private func makeCard(_ ctx: ModelContext, _ name: String, _ args: [String: Any] = [:]) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("lbs"))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: name, argumentsJSON: String(decoding: data, as: UTF8.self))
        XCTAssertEqual(sink.proposals.count, 1, "sanity: one card — got \(out)")
        let card = try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
        XCTAssertEqual(card.state, .pending, "sanity: the card is pending")
        return card
    }

    /// A model with `card` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ card: WriteProposal) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { OKProvider() }, phase: .completed,
                   answer: "Confirm below.", question: "my workout, please",
                   pendingWrites: [card], audioDirectoryOverride: sandbox.audio)
    }

    /// Confirm `card` in the exchange that holds it; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ card: WriteProposal) async throws {
        let exchange = try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == card.id } })
        m.confirmWrite(exchange.id, card.id)
        await wait { m.phase != .running }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }

    /// The workouts as the store holds them.
    private func storedWorkouts(_ ctx: ModelContext) throws -> [WorkoutSession] {
        try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSession>())
    }

    /// A later, successful save of the same context with another real change in it (an invented weigh-in).
    private func laterSave(_ ctx: ModelContext) throws {
        ctx.insert(BodyweightEntry(weightKg: 70, loggedAt: Date()))
        try ctx.save()
    }

    /// Confirms `card` with a failing save: one report of `text`, and the card still pending.
    private func confirmFailing(_ m: CoachModel, _ card: WriteProposal, text: String,
                                file: StaticString = #filePath, line: UInt = #line) async throws {
        m.sessionConfirmSaveFault = { throw SaveFault() }
        let token = ErrorReporter.shared.token
        try await confirm(m, card)
        XCTAssertEqual(state(m, card.id), .pending, "the card stays pending", file: file, line: line)
        XCTAssertEqual(ErrorReporter.shared.message, text, "the card's own message", file: file, line: line)
        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "reported once", file: file, line: line)
        m.sessionConfirmSaveFault = nil
    }

    // MARK: - P19 — the Start card

    /// PLANT: a start that leaves its workout behind after the failed save, so that the second Confirm ends `.rejected`
    /// ("A workout is already active …") → RED.
    func testStartCard_saveFails_staysPending_nothingStored_secondConfirmStartsOneWorkout() async throws {
        let ctx = try makeContext()
        let card = try await makeCard(ctx, "start_session")
        let m = model(ctx, card)

        try await confirmFailing(m, card, text: startText)

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), 0, "the acting context holds no workout")
        XCTAssertEqual(try storedWorkouts(ctx).count, 0, "no workout is stored")
        try laterSave(ctx)
        XCTAssertEqual(try storedWorkouts(ctx).count, 0, "nor by a later save")

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Started"), "the second Confirm starts it, never rejected")
        let stored = try storedWorkouts(ctx)
        XCTAssertEqual(stored.count, 1, "exactly one workout")
        XCTAssertEqual(stored.first?.status, "active", "and it is active")
        XCTAssertNil(ErrorReporter.shared.message, "the saved start takes the message away")
    }

    // MARK: - P19 — the Finish card

    /// PLANT: a finish that leaves the workout finished in memory after the failed save, so that the second Confirm ends
    /// `.rejected` ("That workout is already finished.") → RED.
    func testFinishCard_saveFails_staysPending_workoutStillActive_secondConfirmFinishesIt() async throws {
        let ctx = try makeContext()
        let session = try activeWorkout(ctx)
        let card = try await makeCard(ctx, "finish_session", ["sessionId": session.id.uuidString])
        let m = model(ctx, card)

        try await confirmFailing(m, card, text: finishText)

        try assertStillActive(ctx, session)

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Finished"), "the second Confirm finishes it, never rejected")
        let stored = try storedWorkouts(ctx)
        XCTAssertEqual(stored.count, 1, "the one workout")
        XCTAssertEqual(stored.first?.status, "finished", "stored as finished")
        XCTAssertNotNil(stored.first?.finishedAt, "with its finish time")
        XCTAssertEqual(stored.first?.note, oldNote, "a finish without a note leaves the workout's note")
        XCTAssertNil(ErrorReporter.shared.message, "the saved finish takes the message away")
    }

    /// PLANT: the card's note left on the workout after the failed save → RED.
    func testFinishCardWithANote_saveFails_keepsTheWorkoutsNote_secondConfirmStoresTheCardsNote() async throws {
        let ctx = try makeContext()
        let session = try activeWorkout(ctx)
        let card = try await makeCard(ctx, "finish_session",
                                      ["sessionId": session.id.uuidString, "note": "a newer note"])
        let m = model(ctx, card)

        try await confirmFailing(m, card, text: finishText)

        try assertStillActive(ctx, session)

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Finished"), "the second Confirm finishes it, never rejected")
        let stored = try storedWorkouts(ctx)
        XCTAssertEqual(stored.count, 1, "the one workout")
        XCTAssertEqual(stored.first?.status, "finished", "stored as finished")
        XCTAssertNotNil(stored.first?.finishedAt, "with its finish time")
        XCTAssertEqual(stored.first?.note, "a newer note", "the card's note is stored")
    }

    /// The workout is active with its own note and no finish time, in memory and — after a later save — in the store.
    private func assertStillActive(_ ctx: ModelContext, _ session: WorkoutSession,
                                   file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(session.status, "active", "still active in memory", file: file, line: line)
        XCTAssertNil(session.finishedAt, "no finish time in memory", file: file, line: line)
        XCTAssertEqual(session.note, oldNote, "its own note in memory", file: file, line: line)
        try laterSave(ctx)
        let stored = try XCTUnwrap(try storedWorkouts(ctx).first, file: file, line: line)
        XCTAssertEqual(stored.status, "active", "still active in the store", file: file, line: line)
        XCTAssertNil(stored.finishedAt, "no finish time in the store", file: file, line: line)
        XCTAssertEqual(stored.note, oldNote, "its own note in the store", file: file, line: line)
    }
}
