import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 1 — THE STUCK CARD (P5). A "Log this set?" card made by the REAL tool
/// (`log_set` through `WriteToolExecutor`) for a custom exercise in an ACTIVE workout; the custom exercise is then
/// deleted, so at the tap it is no longer in the library. The card is placed in a `CoachModel` through
/// `pendingWrites:` and confirmed with `confirmWrite`. "The store" is read through a fresh `ModelContext` on the same
/// container, which sees saved data only.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider.
@MainActor
final class CoachCardStuckCardTests: XCTestCase {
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

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }
    /// Room for a request or a continuation that must not come, so "none" is a real wait, not an early check.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    // MARK: - P5

    /// P5 — a "Log this set?" card whose exercise is no longer in the library at the tap ends `.rejected` with exactly
    /// "That exercise no longer exists, so nothing was changed."; no set is stored, no toast is shown, and no card is
    /// left pending. PLANT: a `confirmRejectionMessage` that answers nothing for an unknown exercise (the card stays
    /// pending behind the toast) → RED.
    func testConfirm_logSetCard_exerciseGoneFromLibrary_rejectedWithLine_noSet_noToast() async throws {
        let ctx = try makeContext()
        let custom = CustomExercise(id: "custom_stuck_card_row", name: "Stuck Card Row", dimensionsJSON: "[]",
                                    loadType: "barbell", loadKind: "external")
        ctx.insert(custom)
        let session = WorkoutSession(dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        try ctx.save()
        ExerciseCatalog.registerCustomProvider { [ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }

        // The REAL tool makes the card while the exercise exists.
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let args: [String: Any] = ["sessionId": session.id.uuidString, "exerciseId": custom.id,
                                   "variationKey": custom.id, "reps": 8, "load": 40, "loadUnit": "kg"]
        let out = try await exec.execute(name: "log_set", argumentsJSON: String(
            decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self))
        let card = try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
        XCTAssertEqual(card.command, .logSet)
        XCTAssertEqual(CoachCardTitle.title(for: card), "Log this set?", "sanity: a \"Log this set?\" card")

        // The exercise leaves the library while the card waits.
        ctx.delete(custom)
        try ctx.save()
        XCTAssertNil(ExerciseCatalog.exercise(id: "custom_stuck_card_row"), "sanity: the exercise is gone")

        let provider = QueueProvider()
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                           answer: "Ready to log this set — confirm below.", question: "log a stuck card row set",
                           pendingWrites: [card], audioDirectoryOverride: sandbox.audio)
        let exchangeID = try XCTUnwrap(m.thread.last).id
        let toastToken = ErrorReporter.shared.token

        m.confirmWrite(exchangeID, card.id)
        await settleQuiet()

        let after = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(after.proposals.first?.state, .rejected("That exercise no longer exists, so nothing was changed."),
                       "the card ends rejected with the approved line")
        XCTAssertFalse(after.proposals.contains { $0.state == .pending }, "no card is left pending")
        XCTAssertEqual(try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSet>()), 0, "no set stored")
        XCTAssertEqual(ErrorReporter.shared.token, toastToken, "no toast")
        XCTAssertEqual(provider.requests.count, 0, "a refused card starts no continuation")
    }
}
