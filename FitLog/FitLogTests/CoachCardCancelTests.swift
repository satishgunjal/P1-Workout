import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 1 — CANCEL KEEPS THE CARD (P1) and A CANCELLED CARD IS NOT PENDING (P2).
/// Two `log_set` cards for an ACTIVE workout are placed in one settled exchange through `pendingWrites:`, then cancelled
/// and confirmed with `cancelWrite` / `confirmWrite`. "The store" is read through a fresh `ModelContext` on the same
/// container, which sees saved data only.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout.
@MainActor
final class CoachCardCancelTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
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
    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }
    /// Room for a request or a continuation that must not come, so "none" is a real wait, not an early check.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    /// An active workout in the store.
    private func activeSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// A pending "Log this set?" card for `session`: flat barbell bench, 60 kg × `reps`.
    private func logSetCard(_ session: WorkoutSession, reps: Int) -> WriteProposal {
        let args = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", reps: reps, rir: nil,
                              setKind: "working", loadKg: 60)
        return WriteProposal(command: .logSet, payload: .logSet(args),
                             summary: "Log Bench Press · Flat · Barbell: 60 kg × \(reps)")
    }

    /// A model with `proposals` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ provider: QueueProvider, _ proposals: [WriteProposal]) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                   answer: "Ready to log these — confirm below.", question: "log two bench sets",
                   pendingWrites: proposals, audioDirectoryOverride: sandbox.audio)
    }

    /// The stored sets.
    private func setCount(_ ctx: ModelContext) throws -> Int {
        try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSet>())
    }

    // MARK: - P1

    /// P1(a) — Cancel on the FIRST of two pending cards: it stays in its place as `.cancelled`, the sibling is unchanged,
    /// nothing is written and no request is sent. PLANT: a cancel that removes the proposal again → RED.
    func testCancel_pendingCard_staysInPlaceAsCancelled_siblingUnchanged_nothingWritten_noRequest() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let first = logSetCard(session, reps: 5), second = logSetCard(session, reps: 6)
        let provider = QueueProvider()
        let m = model(ctx, provider, [first, second])
        let exchange = try XCTUnwrap(m.thread.last)

        m.cancelWrite(exchange.id, first.id)
        await settleQuiet()

        let after = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(after.proposals.map(\.id), [first.id, second.id], "both cards stay, in their order")
        XCTAssertEqual(after.proposals.first?.state, .cancelled, "the cancelled card is .cancelled")
        XCTAssertEqual(after.proposals.last, second, "the sibling is unchanged, still pending")
        XCTAssertEqual(try setCount(ctx), 0, "nothing was written")
        XCTAssertEqual(provider.requests.count, 0, "no request was sent")
        XCTAssertNotEqual(m.phase, .running, "no turn started")
    }

    /// P1(b) — Cancel on a card that is already confirmed leaves it confirmed, in its place. PLANT: a cancel that turns a
    /// confirmed card into a cancelled one → RED.
    func testCancel_confirmedCard_staysConfirmed() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let card = logSetCard(session, reps: 5)
        let provider = QueueProvider()
        let m = model(ctx, provider, [card])
        let exchangeID = try XCTUnwrap(m.thread.last).id

        m.confirmWrite(exchangeID, card.id)
        await wait { provider.requests.count == 1 && m.phase != .running }   // the continuation the confirm starts
        XCTAssertEqual(try setCount(ctx), 1, "sanity: the confirm wrote its set")

        m.cancelWrite(exchangeID, card.id)

        let exchange = try XCTUnwrap(m.thread.first { $0.id == exchangeID })
        XCTAssertEqual(exchange.proposals.map(\.id), [card.id], "still in its place")
        XCTAssertEqual(exchange.proposals.first?.state, .confirmed(verb: "Logged"), "still confirmed")
        XCTAssertEqual(try setCount(ctx), 1, "cancel changed nothing in the store")
    }

    // MARK: - P2

    /// P2(a) — Confirm on a cancelled card writes nothing and leaves it cancelled. PLANT: a Confirm that writes a
    /// cancelled card → RED.
    func testConfirm_cancelledCard_writesNothing_staysCancelled() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let card = logSetCard(session, reps: 5)
        let provider = QueueProvider()
        let m = model(ctx, provider, [card])
        let exchangeID = try XCTUnwrap(m.thread.last).id
        m.cancelWrite(exchangeID, card.id)

        m.confirmWrite(exchangeID, card.id)
        await settleQuiet()

        XCTAssertEqual(try XCTUnwrap(m.thread.last).proposals.first?.state, .cancelled, "still cancelled")
        XCTAssertEqual(try setCount(ctx), 0, "nothing was written")
        XCTAssertEqual(provider.requests.count, 0, "no request was sent")
    }

    /// P2(b) — two cards in the latest exchange; one cancelled, then the other confirmed → exactly ONE continuation.
    /// PLANT: a `hasPendingCardInLatestExchange` that counts a cancelled card (no continuation) → RED.
    func testTwoCards_cancelOne_thenConfirmOther_startsExactlyOneContinuation() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let first = logSetCard(session, reps: 5), second = logSetCard(session, reps: 6)
        let provider = QueueProvider()
        let m = model(ctx, provider, [first, second])
        let exchangeID = try XCTUnwrap(m.thread.last).id
        XCTAssertEqual(provider.requests.count, 0)

        m.cancelWrite(exchangeID, first.id)
        m.confirmWrite(exchangeID, second.id)
        await wait { provider.requests.count >= 1 && m.phase != .running }
        await settleQuiet()   // room for a second continuation, which must not come

        XCTAssertEqual(provider.requests.count, 1, "exactly one continuation request")
        XCTAssertNotEqual(m.phase, .running, "the continuation settled")
        XCTAssertEqual(provider.requests.count, 1, "and it stays one after the continuation settles")
        let exchange = try XCTUnwrap(m.thread.first { $0.id == exchangeID })
        XCTAssertEqual(exchange.proposals.first?.state, .cancelled)
        XCTAssertEqual(exchange.proposals.last?.state, .confirmed(verb: "Logged"))
        XCTAssertEqual(try setCount(ctx), 1, "only the confirmed card wrote")
    }
}
