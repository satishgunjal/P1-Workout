import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 1 — AN OLDER IDENTICAL CARD GOES OUT OF DATE (P4). Through the REAL
/// settle: typed turns (`m.input = …; m.sendTapped()`) whose scripted model calls `log_set` for an ACTIVE workout with a
/// canonical key, then answers text. A retired card reads exactly
/// `.rejected("This card is out of date — nothing was changed.")` and stays in its exchange.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout.
@MainActor
final class CoachCardOlderIdenticalTests: XCTestCase {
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

    private let outOfDate = WriteProposal.State.rejected("This card is out of date — nothing was changed.")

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
    /// Room for a request that must not come, so "none" is a real wait, not an early check.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    /// An active workout in the store.
    private func activeSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// The model calls `log_set` for `session`: flat barbell bench, 60 kg × `reps` — a valid call, so one card.
    private func logSetCall(_ session: WorkoutSession, reps: Int) -> LLMEvent {
        let args: [String: Any] = ["sessionId": session.id.uuidString, "exerciseId": "bench_press",
                                   "variationKey": "bench_press|angle=flat|equipment=barbell",
                                   "reps": reps, "load": 60, "loadUnit": "kg"]
        let data = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("{}".utf8)
        return .toolCall(id: "log-\(UUID().uuidString.prefix(6))", name: "log_set",
                         argumentsJSON: String(decoding: data, as: UTF8.self))
    }

    private func model(_ ctx: ModelContext, _ provider: QueueProvider) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, audioDirectoryOverride: sandbox.audio)
    }

    /// A TYPED turn whose model makes `events` (then a text follow-up). Returns the new exchange.
    @discardableResult
    private func typed(_ m: CoachModel, _ provider: QueueProvider, _ text: String, _ events: [LLMEvent]) async throws
        -> CoachModel.Exchange {
        let before = m.thread.count
        provider.scripts = [events + [.completed], [.textDelta("Confirm below."), .completed]]
        m.input = text
        m.sendTapped()
        await wait { m.phase != .running && m.thread.count > before }
        return try XCTUnwrap(m.thread.last)
    }

    private func logCards(_ exchange: CoachModel.Exchange) -> [WriteProposal] {
        exchange.proposals.filter { $0.command == .logSet }
    }
    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }
    private func exchange(holding proposalID: UUID, in m: CoachModel) -> CoachModel.Exchange? {
        m.thread.first { $0.proposals.contains { $0.id == proposalID } }
    }
    /// The stored sets.
    private func setCount(_ ctx: ModelContext) throws -> Int {
        try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSet>())
    }

    // MARK: - P4

    /// P4(a) — a new exchange with a pending card whose title and summary equal those of a pending card in an earlier
    /// exchange retires the earlier one; the new one stays pending. PLANT: no rule (two live identical cards) → RED.
    func testSettle_identicalPendingCardInEarlierExchange_goesOutOfDate_newStaysPending() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let first = try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        let earlier = try XCTUnwrap(logCards(first).first, "the first turn offered a log_set card")
        XCTAssertEqual(state(m, earlier.id), .pending)
        let second = try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        let later = try XCTUnwrap(logCards(second).first, "the second turn offered a log_set card")
        XCTAssertEqual(later.summary, earlier.summary, "sanity: the same summary")
        XCTAssertNotEqual(first.id, second.id, "sanity: two exchanges")

        XCTAssertEqual(state(m, earlier.id), outOfDate, "the earlier identical card is out of date")
        XCTAssertEqual(exchange(holding: earlier.id, in: m)?.id, first.id, "and still in its own exchange")
        XCTAssertEqual(state(m, later.id), .pending, "the new card stays pending")
    }

    /// P4(b) — two identical pending cards recorded in ONE turn both stay pending. PLANT: a rule that compares cards of
    /// the same exchange → RED.
    func testSettle_twoIdenticalCardsInOneTurn_bothStayPending() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let exchange = try await typed(m, provider, "log two sets of 60 kg × 5 on bench",
                                       [logSetCall(session, reps: 5), logSetCall(session, reps: 5)])

        let cards = logCards(exchange)
        XCTAssertEqual(cards.count, 2, "both cards are in the exchange")
        guard cards.count == 2 else { return }
        XCTAssertEqual(cards[0].summary, cards[1].summary, "sanity: identical")
        XCTAssertEqual(state(m, cards[0].id), .pending)
        XCTAssertEqual(state(m, cards[1].id), .pending)
    }

    /// P4(c) — an earlier pending card with the same title and another summary stays pending. PLANT: a rule that
    /// ignores the summary → RED.
    func testSettle_sameTitleOtherSummary_earlierStaysPending() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let first = try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        let earlier = try XCTUnwrap(logCards(first).first)
        let second = try await typed(m, provider, "log 60 kg × 6 on bench", [logSetCall(session, reps: 6)])
        let later = try XCTUnwrap(logCards(second).first)
        XCTAssertEqual(CoachCardTitle.title(for: later), CoachCardTitle.title(for: earlier), "sanity: the same title")
        XCTAssertNotEqual(later.summary, earlier.summary, "sanity: another summary")

        XCTAssertEqual(state(m, earlier.id), .pending, "the earlier card stays pending")
        XCTAssertEqual(state(m, later.id), .pending)
    }

    /// P4(d) — an earlier identical card that is already confirmed stays confirmed. PLANT: a rule that touches a card
    /// that is not pending → RED.
    func testSettle_earlierIdenticalConfirmed_staysConfirmed() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let first = try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        let earlier = try XCTUnwrap(logCards(first).first)
        let sent = provider.requests.count
        m.confirmWrite(first.id, earlier.id)
        await wait { provider.requests.count > sent && m.phase != .running }   // the continuation settles
        XCTAssertEqual(state(m, earlier.id), .confirmed(verb: "Logged"), "sanity: confirmed")

        let second = try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        let later = try XCTUnwrap(logCards(second).first)
        XCTAssertEqual(later.summary, earlier.summary, "sanity: the same summary")

        XCTAssertEqual(state(m, earlier.id), .confirmed(verb: "Logged"), "the confirmed card stays confirmed")
        XCTAssertEqual(state(m, later.id), .pending)
    }

    /// P4(e) — Confirm on the card of (a) that went out of date writes nothing and leaves it out of date. PLANT: a
    /// retired card that still writes → RED.
    func testConfirm_outOfDateCard_writesNothing() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)
        let first = try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        let earlier = try XCTUnwrap(logCards(first).first)
        try await typed(m, provider, "log 60 kg × 5 on bench", [logSetCall(session, reps: 5)])
        XCTAssertEqual(state(m, earlier.id), outOfDate, "sanity: the earlier card is out of date")
        let sent = provider.requests.count

        m.confirmWrite(first.id, earlier.id)
        await settleQuiet()

        XCTAssertEqual(try setCount(ctx), 0, "no set stored")
        XCTAssertEqual(state(m, earlier.id), outOfDate, "still out of date, with its line")
        XCTAssertEqual(provider.requests.count, sent, "no continuation")
    }
}
