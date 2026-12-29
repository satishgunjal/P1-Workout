import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 4 — ONE LIVE COPY CARD (P22, decision 14). Scripted turns
/// through `CoachModel` whose provider calls `copy_workout` (and, for (e), `log_set` on the FINISHED source — a dated
/// card that needs no active workout and stays pending). A retired card reads exactly
/// `.rejected("This card is out of date — nothing was changed.")` and stays in the thread.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout.
@MainActor
final class AgentWorkoutCopyLiveCardTests: XCTestCase {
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

    private struct CardMissing: Error {}

    private let outOfDate = WriteProposal.State.rejected("This card is out of date — nothing was changed.")
    private let incline = "bench_press|angle=incline|equipment=barbell"
    /// The source's start: 2026-12-21 18:00 UTC; it lasted 65 min 59 s.
    private let sourceStart = Date(timeIntervalSince1970: 1_797_876_000)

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

    /// A finished workout stored on 2026-12-21: incline bench 70 kg × 8 RIR 2, 70 × 7 RIR 2; dip BW × 10. Saved.
    private func seedSource(_ ctx: ModelContext) throws -> WorkoutSession {
        let end = sourceStart.addingTimeInterval(3959)
        let session = WorkoutSession(startedAt: sourceStart, finishedAt: end, dayKey: "2026-12-21", status: "finished",
                                     lastInteractionAt: end, note: "Shoulder a bit tight.")
        ctx.insert(session)
        let rows: [(String, String, Double, Int, Int?, String)] = [
            ("bench_press", incline, 70, 8, 2, "external"),
            ("bench_press", incline, 70, 7, 2, "external"),
            ("dip", "dip", 0, 10, nil, "bodyweight"),
        ]
        for (index, row) in rows.enumerated() {
            ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: row.0, variationKey: row.1, externalLoadKg: row.2,
                                  reps: row.3, rir: row.4, orderIndex: index, setKind: "working",
                                  loggedAt: sourceStart.addingTimeInterval(Double(60 * (index + 1))), loadMode: row.5))
        }
        try ctx.save()
        return session
    }

    private func json(_ object: [String: Any]) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8), as: UTF8.self)
    }

    /// The model calls `copy_workout` for `source` with `minutes` and no note — a valid call, so one card.
    private func copyCall(_ source: WorkoutSession, minutes: Int) -> LLMEvent {
        .toolCall(id: "copy-\(UUID().uuidString.prefix(6))", name: "copy_workout",
                  argumentsJSON: json(["sourceSessionId": source.id.uuidString, "durationMinutes": minutes,
                                       "noteMode": "none"]))
    }

    /// The model calls `log_set` to add a dip set to the FINISHED source — a dated `log_set` card.
    private func logSetCall(_ source: WorkoutSession) -> LLMEvent {
        .toolCall(id: "log-\(UUID().uuidString.prefix(6))", name: "log_set",
                  argumentsJSON: json(["sessionId": source.id.uuidString, "exerciseId": "dip", "variationKey": "dip",
                                       "reps": 8, "load": 0, "loadUnit": "kg"]))
    }

    private func model(_ ctx: ModelContext, _ provider: QueueProvider, pending: [WriteProposal] = []) -> CoachModel {
        if pending.isEmpty {
            return CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                              audioDirectoryOverride: sandbox.audio)
        }
        return CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                          answer: "Here are the copies — confirm below.", question: "copy Monday's workout",
                          pendingWrites: pending, audioDirectoryOverride: sandbox.audio)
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

    private func copyCards(_ exchange: CoachModel.Exchange) -> [WriteProposal] {
        exchange.proposals.filter { $0.command == .copyWorkout }
    }
    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }
    private func madeAt(_ proposal: WriteProposal) throws -> Date {
        guard case .copyWorkout(let card) = proposal.payload else {
            XCTFail("expected a copyWorkout card, got \(proposal)")
            throw CardMissing()
        }
        return card.madeAt
    }
    private func exchangeID(of proposalID: UUID, in m: CoachModel) throws -> UUID {
        try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == proposalID } }).id
    }

    /// The stored workouts.
    private func sessionCount(_ ctx: ModelContext) throws -> Int {
        try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSession>())
    }

    // MARK: - P22

    /// P22a — a copy card that attaches in a LATER exchange retires the earlier pending copy card. PLANT: two pending
    /// copy cards at once → RED.
    func testLiveCard_copyCardInALaterExchange_retiresTheEarlierPendingCopyCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let first = try await typed(m, provider, "copy Monday's workout, 65 minutes, no note", [copyCall(source, minutes: 65)])
        let earlier = try XCTUnwrap(copyCards(first).first, "the first turn offered a copy card")
        XCTAssertEqual(state(m, earlier.id), .pending)
        let second = try await typed(m, provider, "make it 70 minutes", [copyCall(source, minutes: 70)])
        let later = try XCTUnwrap(copyCards(second).first, "the second turn offered a copy card")

        XCTAssertEqual(state(m, earlier.id), outOfDate, "the earlier card is retired and stays in the thread")
        XCTAssertEqual(state(m, later.id), .pending, "the later card is the live one")
    }

    /// P22b — two copy cards in ONE turn: only the later one stays pending.
    func testLiveCard_twoCopyCardsInOneTurn_onlyTheLaterStaysPending() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let exchange = try await typed(m, provider, "copy Monday's workout, no note",
                                       [copyCall(source, minutes: 65), copyCall(source, minutes: 70)])

        let cards = copyCards(exchange)
        XCTAssertEqual(cards.count, 2, "both cards stay in the thread")
        guard cards.count == 2 else { return }
        XCTAssertEqual(state(m, cards[0].id), outOfDate)
        XCTAssertEqual(state(m, cards[1].id), .pending)
    }

    /// P22c — a confirmed copy retires every other pending copy card. Two copy cards can be pending together only when
    /// they never passed a settle, so both — made by the real tool in turns of their own — are placed in one exchange
    /// through `pendingWrites:`; confirming the EARLIER one retires the later.
    func testLiveCard_confirmedCopy_retiresEveryOtherPendingCopyCard() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        for minutes in [65, 70] {
            _ = try await exec.execute(name: "copy_workout", argumentsJSON: json([
                "sourceSessionId": source.id.uuidString, "durationMinutes": minutes, "noteMode": "none"]))
        }
        XCTAssertEqual(sink.proposals.count, 2, "sanity: two copy cards")
        guard sink.proposals.count == 2 else { return }
        let first = sink.proposals[0], second = sink.proposals[1]
        let provider = QueueProvider()
        let m = model(ctx, provider, pending: [first, second])
        let tap = try madeAt(first)
        m.copyConfirmClock = { tap }
        let sessionsBefore = try sessionCount(ctx)

        m.confirmWrite(try exchangeID(of: first.id, in: m), first.id)
        await wait { m.phase != .running }

        XCTAssertEqual(state(m, first.id), .confirmed(verb: "Copied"))
        XCTAssertEqual(state(m, second.id), outOfDate, "the other pending copy card is retired")
        XCTAssertEqual(try sessionCount(ctx), sessionsBefore + 1, "one copy stored")
    }

    /// P22d — Confirm on a retired card stores nothing and leaves it retired. PLANT: a retired card that still writes → RED.
    func testLiveCard_confirmOnARetiredCard_storesNothing() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)
        let first = try await typed(m, provider, "copy Monday's workout, 65 minutes, no note", [copyCall(source, minutes: 65)])
        let retired = try XCTUnwrap(copyCards(first).first)
        try await typed(m, provider, "make it 70 minutes", [copyCall(source, minutes: 70)])
        XCTAssertEqual(state(m, retired.id), outOfDate, "sanity: the earlier card is retired")
        let tap = try madeAt(retired)
        m.copyConfirmClock = { tap }
        let sessionsBefore = try sessionCount(ctx)
        let sent = provider.sendCount

        m.confirmWrite(first.id, retired.id)
        await wait { m.phase != .running }

        XCTAssertEqual(state(m, retired.id), outOfDate, "still retired")
        XCTAssertEqual(try sessionCount(ctx), sessionsBefore, "nothing stored")
        XCTAssertEqual(provider.sendCount, sent, "no continuation")
    }

    /// P22e — a pending `log_set` card (dated, for the finished source) in the same thread stays pending when a copy
    /// card attaches in a later exchange, when two copy cards come in one turn, and when a copy is confirmed.
    func testLiveCard_logSetCardStaysPending_throughAttachTwoInATurnAndConfirm() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider)

        let first = try await typed(m, provider, "add a dip set to Monday's workout and copy it, 65 minutes, no note",
                                    [logSetCall(source), copyCall(source, minutes: 65)])
        let logCard = try XCTUnwrap(first.proposals.first { $0.command == .logSet }, "a log_set card")
        XCTAssertNotNil(logCard.finishedWorkoutDate, "sanity: the dated card for the finished workout")
        let copyA = try XCTUnwrap(copyCards(first).first)
        XCTAssertEqual(state(m, logCard.id), .pending)
        XCTAssertEqual(state(m, copyA.id), .pending)

        // A later exchange with two copy cards: copy A (earlier exchange) and B (earlier this turn) are retired.
        let second = try await typed(m, provider, "no — 70 minutes, or 75",
                                     [copyCall(source, minutes: 70), copyCall(source, minutes: 75)])
        let cards = copyCards(second)
        XCTAssertEqual(cards.count, 2)
        guard cards.count == 2 else { return }
        XCTAssertEqual(state(m, copyA.id), outOfDate)
        XCTAssertEqual(state(m, cards[0].id), outOfDate)
        XCTAssertEqual(state(m, cards[1].id), .pending)
        XCTAssertEqual(state(m, logCard.id), .pending, "the log_set card stays pending through the attach")

        // Confirm the live copy: the log_set card still stays pending.
        let tap = try madeAt(cards[1])
        m.copyConfirmClock = { tap }
        m.confirmWrite(second.id, cards[1].id)
        await wait { m.phase != .running }

        XCTAssertEqual(state(m, cards[1].id), .confirmed(verb: "Copied"))
        XCTAssertEqual(state(m, logCard.id), .pending, "the log_set card stays pending through the confirm")
    }
}
