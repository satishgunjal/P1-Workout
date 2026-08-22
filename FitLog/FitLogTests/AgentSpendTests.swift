import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 4 — cost and quota, the client half (agent-layer #14). NO live API (LOCKED #5):
/// a stub provider that records whether it was reached at all.
///
/// The properties that carry the build:
///   1. **Spend counts all three token fields**, reasoning included — it is billed and invisible.
///   2. **Cost is COMPUTED, never stored** — changing the prices reprices the SAME rows.
///   3. **The cap halts the loop before it starts**: zero provider calls, no `AgentTurn` — the exact
///      shape the consent gate established, which is the precedent this follows.
///   4. **Every written turn counts**, including failed and cancelled ones: their tokens were spent.
@MainActor
final class AgentSpendTests: XCTestCase {

    // MARK: - Harness

    /// Records whether it was reached, so "the cap blocked the turn" is a hard ZERO-CALL assertion
    /// rather than an inference from a missing turn. An actor → Sendable, matching the stub the consent
    /// gate's tests use; this build follows that precedent deliberately.
    private actor CountingProvider: LLMProvider {
        private(set) var sendCount = 0
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            sendCount += 1
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("An answer."))
                continuation.yield(.usage(inputTokens: 100, outputTokens: 20, reasoningTokens: 5))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    private struct NoTools: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "{}" }
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// A turn inside the CURRENT period, so the meter counts it.
    @discardableResult
    private func insertTurn(_ ctx: ModelContext, input: Int, output: Int, reasoning: Int,
                            status: AgentTurnStatus = .completed,
                            minutesAgo: Int = 5) throws -> AgentTurn {
        let now = Date()
        let when = max(now.addingTimeInterval(-Double(minutesAgo) * 60),
                       AgentSpendPeriod.start(containing: now).addingTimeInterval(60))
        let turn = AgentTurn(createdAt: when,
                             userText: "q", responseText: status == .failed ? "" : "a",
                             status: status.rawValue,
                             modelId: "m", reasoningEffort: "low", promptVersion: "v2",
                             inputTokens: input, outputTokens: output, reasoningTokens: reasoning)
        ctx.insert(turn)
        try ctx.save()
        return turn
    }

    /// `prices` is nil-defaulted and resolved in the BODY, not as a default argument: a default
    /// argument is evaluated in a nonisolated context, and constructing a main-actor-isolated value
    /// there warns. `AgentSpendMeter.init` and `AgentLoop.init` document the same trap — this follows
    /// the precedent rather than re-learning it. The warning lived here undetected for two builds
    /// because the gate counted warnings from the APP target only (fixed 2026-08-22).
    private func meter(_ ctx: ModelContext,
                       prices: AgentTokenPrices? = nil,
                       capUSD: Double = 10) -> AgentSpendMeter {
        AgentSpendMeter(context: ctx, prices: prices ?? AgentTokenPrices(),
                        capStore: InMemoryAgentSpendCapStore(monthlyCapUSD: capUSD))
    }

    // MARK: - 1. All three token fields, reasoning included

    func testSpendCountsInputOutputAndReasoning() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 1_000_000, output: 0, reasoning: 0)
        let prices = AgentTokenPrices(inputPerMillionUSD: 2, outputPerMillionUSD: 3, reasoningPerMillionUSD: 4)

        let s = meter(ctx, prices: prices).summary()

        XCTAssertEqual(s.inputTokens, 1_000_000)
        XCTAssertEqual(s.estimatedUSD, 2.0, accuracy: 0.0001, "1M input tokens at $2/M")

        try insertTurn(ctx, input: 0, output: 1_000_000, reasoning: 1_000_000, minutesAgo: 4)
        let s2 = meter(ctx, prices: prices).summary()
        XCTAssertEqual(s2.estimatedUSD, 2.0 + 3.0 + 4.0, accuracy: 0.0001,
                       "output AND reasoning are both priced in")
        XCTAssertEqual(s2.totalTokens, 3_000_000)
    }

    /// The Q4 finding in one assertion: reasoning tokens are billed and invisible, so a turn that
    /// reasons costs MORE than one that does not at identical input and output.
    func testReasoningTokensCostMore_atEqualInputAndOutput() throws {
        let quiet = try makeContext()
        try insertTurn(quiet, input: 10_000, output: 1_000, reasoning: 0)

        let thinky = try makeContext()
        try insertTurn(thinky, input: 10_000, output: 1_000, reasoning: 20_000)

        let quietSpend = meter(quiet).summary().estimatedUSD
        let thinkySpend = meter(thinky).summary().estimatedUSD

        XCTAssertGreaterThan(thinkySpend, quietSpend,
                             "a figure that ignored reasoning would report these two as equal")
    }

    // MARK: - 2. Computed, never stored

    func testChangingThePrices_repricesTheSameStoredTurns() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 100_000, output: 10_000, reasoning: 10_000)

        let cheap = meter(ctx, prices: AgentTokenPrices(inputPerMillionUSD: 1,
                                                        outputPerMillionUSD: 1,
                                                        reasoningPerMillionUSD: 1)).summary()
        let dear = meter(ctx, prices: AgentTokenPrices(inputPerMillionUSD: 10,
                                                       outputPerMillionUSD: 10,
                                                       reasoningPerMillionUSD: 10)).summary()

        XCTAssertEqual(dear.estimatedUSD, cheap.estimatedUSD * 10, accuracy: 0.0001,
                       "the SAME rows priced ten times higher — proof no cost is stored")
        XCTAssertEqual(dear.totalTokens, cheap.totalTokens, "the tokens themselves did not move")
    }

    // MARK: - 3. Every written turn counts

    func testFailedAndCancelledTurnsStillCountTheirTokens() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 5_000, output: 100, reasoning: 900, status: .failed, minutesAgo: 6)
        try insertTurn(ctx, input: 5_000, output: 100, reasoning: 900, status: .cancelled, minutesAgo: 5)

        let s = meter(ctx).summary()

        XCTAssertEqual(s.turnCount, 2, "a failed or cancelled turn spent its tokens all the same")
        XCTAssertEqual(s.inputTokens, 10_000)
        XCTAssertEqual(s.reasoningTokens, 1_800)
        XCTAssertGreaterThan(s.estimatedUSD, 0)
    }

    func testTurnsBeforeThePeriodStart_areExcluded() throws {
        let ctx = try makeContext()
        // Deliberately dated before this month began.
        let old = AgentSpendPeriod.start(containing: Date()).addingTimeInterval(-3600)
        let turn = AgentTurn(createdAt: old, userText: "q", responseText: "a",
                             status: AgentTurnStatus.completed.rawValue,
                             modelId: "m", reasoningEffort: "low", promptVersion: "v2",
                             inputTokens: 999_999, outputTokens: 999_999, reasoningTokens: 999_999)
        ctx.insert(turn)
        try ctx.save()

        let s = meter(ctx).summary()

        XCTAssertEqual(s.turnCount, 0, "last month's spend is not this month's allowance")
        XCTAssertEqual(s.estimatedUSD, 0, accuracy: 0.0001)
    }

    // MARK: - 4. The cap gates the loop

    func testAtTheCap_theLoopMakesZEROProviderCalls_andWritesNoTurn() async throws {
        let ctx = try makeContext()
        // One turn priced past a deliberately tiny cap.
        try insertTurn(ctx, input: 1_000_000, output: 0, reasoning: 0)
        let gate = meter(ctx, capUSD: 0.10)
        XCTAssertTrue(gate.isAtCap(), "precondition: the seeded spend is over the cap")
        let provider = CountingProvider()
        let loop = AgentLoop(provider: provider, toolExecutor: NoTools(), context: ctx,
                             tools: [], consent: granted(), spendGate: gate)

        let outcome = await loop.perform(userText: "Anything at all")

        guard case .capReached(let message) = outcome else {
            return XCTFail("expected .capReached, got \(outcome)")
        }
        XCTAssertFalse(message.isEmpty, "the block carries a plain reason for the user")
        let calls = await provider.sendCount
        XCTAssertEqual(calls, 0, "the provider was NEVER reached")
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1, "no NEW AgentTurn was written — only the seeded one remains")
    }

    func testBelowTheCap_theTurnRunsNormally() async throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 1_000, output: 100, reasoning: 100)
        let gate = meter(ctx, capUSD: 100)
        XCTAssertFalse(gate.isAtCap(), "precondition: well under the cap")
        let provider = CountingProvider()
        let loop = AgentLoop(provider: provider, toolExecutor: NoTools(), context: ctx,
                             tools: [], consent: granted(), spendGate: gate)

        let outcome = await loop.perform(userText: "How did my last session go?")

        guard case .ran(let turn) = outcome else {
            return XCTFail("expected .ran, got \(outcome)")
        }
        let calls = await provider.sendCount
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(turn.responseText, "An answer.")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 2, "the new turn was written")
    }

    /// Consent is checked BEFORE the cap: a user who has not consented must be asked about consent,
    /// not told about their spend.
    func testConsentIsCheckedBeforeTheCap() async throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 1_000_000, output: 0, reasoning: 0)
        let provider = CountingProvider()
        let loop = AgentLoop(provider: provider, toolExecutor: NoTools(), context: ctx,
                             tools: [], consent: InMemoryAgentConsentStore(),   // NOT granted
                             spendGate: meter(ctx, capUSD: 0.01))

        let outcome = await loop.perform(userText: "Anything")

        guard case .consentRequired = outcome else {
            return XCTFail("expected .consentRequired to win over the cap, got \(outcome)")
        }
        let calls = await provider.sendCount
        XCTAssertEqual(calls, 0)
    }

    /// A zero cap is a legitimate operator choice meaning "pause Coach", not a missing value.
    func testAZeroCap_pausesCoach() throws {
        let ctx = try makeContext()
        let gate = meter(ctx, capUSD: 0)      // no turns at all, so spend is 0

        XCTAssertTrue(gate.isAtCap(), "$0 means paused, even with nothing spent")
        XCTAssertTrue(gate.capMessage().contains("paused"), "and the reason says so plainly")
    }

    /// `AgentLoop.live` must THREAD the gate. The nil-default is an unlimited gate, which is exactly
    /// the shape that made the conversation window dead code before Build 2b — so this asserts the
    /// production factory passes one through rather than trusting it.
    func testLiveThreadsTheSpendGate() async throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 1_000_000, output: 0, reasoning: 0)
        let provider = CountingProvider()
        let loop = AgentLoop.live(context: ctx, provider: provider, consent: granted(),
                                  spendGate: meter(ctx, capUSD: 0.10))

        let outcome = await loop.perform(userText: "Anything")

        guard case .capReached = outcome else {
            return XCTFail("live() dropped the spend gate — got \(outcome)")
        }
        let calls = await provider.sendCount
        XCTAssertEqual(calls, 0)
    }

    // MARK: - 5. Display copy and derived figures

    func testSummaryCopy_isPlainLanguageWithTheLockedSeparator() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 1_000_000, output: 0, reasoning: 0)   // $1.25 at default prices
        let s = meter(ctx, capUSD: 10).summary()

        XCTAssertEqual(s.headline, "About $1.25 of $10 used this month")
        XCTAssertEqual(s.detail, "1 question · $8.75 left")
        XCTAssertTrue(s.detail.contains(" · "), "the middle dot with spaces, per the LOCKED convention")
        XCTAssertFalse(s.headline.contains("token"), "the release surface is plain money, not tokens")
    }

    func testRemainingAndFraction_neverGoNegativeOrPastOne() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 10_000_000, output: 0, reasoning: 0)   // far past the cap
        let s = meter(ctx, capUSD: 1).summary()

        XCTAssertEqual(s.remainingUSD, 0, "spend can exceed the cap; remaining floors at zero")
        XCTAssertEqual(s.fractionUsed, 1, "and the bar fills rather than overflowing")
        XCTAssertTrue(s.isAtCap)
    }

    func testPeriod_isTheCalendarMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let mid = calendar.date(from: DateComponents(year: 2026, month: 8, day: 21, hour: 13))!

        let start = AgentSpendPeriod.start(containing: mid, calendar: calendar)
        let reset = AgentSpendPeriod.nextReset(after: mid, calendar: calendar)

        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: start),
                       DateComponents(year: 2026, month: 8, day: 1))
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: reset),
                       DateComponents(year: 2026, month: 9, day: 1))
    }

    // MARK: - 6. The debug per-turn estimate

    func testLastTurnEstimate_pricesTheMostRecentTurn() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, input: 1_000, output: 1_000, reasoning: 1_000, minutesAgo: 30)
        try insertTurn(ctx, input: 1_000_000, output: 0, reasoning: 0, minutesAgo: 1)

        let last = try XCTUnwrap(meter(ctx).lastTurnEstimate())

        XCTAssertEqual(last.turn.inputTokens, 1_000_000, "the MOST RECENT turn")
        XCTAssertEqual(last.usd, 1.25, accuracy: 0.0001)
    }

    func testLastTurnEstimate_isNilWithNoTurns() throws {
        let ctx = try makeContext()
        XCTAssertNil(meter(ctx).lastTurnEstimate())
    }
}
