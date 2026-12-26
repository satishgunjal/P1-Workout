import XCTest
import SwiftData
@testable import FitLog

/// P3 and P4 — Coach spend priced by each turn's own model (feature "coach-claude-provider", slice 2, decisions 25
/// and 26). The price table gives each of the four models its own list-price row and every other id the placeholder
/// row; a meter with no explicit prices sums each turn at its own model's price and prices the last turn by its own
/// model; a meter with an explicit set prices every turn with that set; the seeded spend reads at gpt-5.6-terra's list
/// price; and the loop built by `AgentLoop.live` with no spend gate stops at the cap an Opus turn reaches. P2 of
/// feature "coach-claude-default" (slice 1): `claude-sonnet-5-6` and `claude-opus-5-6` have their own rows too, the
/// four older rows are unchanged, and the golden estimate at `claude-sonnet-5-6`'s row is not the placeholder's.
///
/// Every id and price here is a LITERAL, never read back from the app, so a swapped row or one set for every turn
/// turns a test RED. No live API: a stub provider counts its sends. `UserDefaults.standard` is never written — the
/// real cap is read once, read-only, in the `live` tests.
@MainActor
final class AIProviderPricesTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    /// Counts its sends; answers once with fixed usage.
    @MainActor private final class CountingProvider: LLMProvider {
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

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// The 15th of the current month at 12:00 (Calendar.current): every turn below sits in this month.
    private func fixedNow() throws -> Date {
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month], from: Date())
        parts.day = 15
        parts.hour = 12
        parts.minute = 0
        return try XCTUnwrap(calendar.date(from: parts))
    }

    private func insertTurn(_ ctx: ModelContext, model: String, at when: Date,
                            input: Int, output: Int, reasoning: Int) throws {
        ctx.insert(AgentTurn(createdAt: when, userText: "q", responseText: "a",
                             status: AgentTurnStatus.completed.rawValue,
                             modelId: model, reasoningEffort: "low", promptVersion: "v2",
                             inputTokens: input, outputTokens: output, reasoningTokens: reasoning))
        try ctx.save()
    }

    private func minutes(_ m: Int, before now: Date) -> Date { now.addingTimeInterval(-Double(m) * 60) }

    /// The five-turn month: one turn of each priced model and one of an unknown id, the haiku turn last.
    /// Own costs: A 0.380, B 0.700, E 1.525, D 3.000, C 0.055 — 5.66 in all.
    private func insertFiveTurnMonth(_ ctx: ModelContext, now: Date) throws {
        try insertTurn(ctx, model: "gpt-5.6-terra", at: minutes(50, before: now),
                       input: 100_000, output: 10_000, reasoning: 5_000)
        try insertTurn(ctx, model: "claude-sonnet-5-5", at: minutes(40, before: now),
                       input: 200_000, output: 20_000, reasoning: 10_000)
        try insertTurn(ctx, model: "some-other-model", at: minutes(30, before: now),
                       input: 500_000, output: 50_000, reasoning: 40_000)
        try insertTurn(ctx, model: "claude-opus-5-5", at: minutes(20, before: now),
                       input: 400_000, output: 40_000, reasoning: 30_000)
        try insertTurn(ctx, model: "claude-haiku-5-5", at: minutes(10, before: now),
                       input: 300_000, output: 30_000, reasoning: 20_000)
    }

    private func meter(_ ctx: ModelContext, now: Date, prices: AgentTokenPrices? = nil) -> AgentSpendMeter {
        AgentSpendMeter(context: ctx, prices: prices,
                        capStore: InMemoryAgentSpendCapStore(monthlyCapUSD: 10), now: { now })
    }

    private func assertRow(_ prices: AgentTokenPrices, _ input: Double, _ output: Double, _ reasoning: Double,
                           _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(prices.inputPerMillionUSD, input, "\(id): input", file: file, line: line)
        XCTAssertEqual(prices.outputPerMillionUSD, output, "\(id): output", file: file, line: line)
        XCTAssertEqual(prices.reasoningPerMillionUSD, reasoning, "\(id): reasoning", file: file, line: line)
    }

    // MARK: - P3. The price table

    func testPriceTable_givesEachModelItsOwnRow() {
        assertRow(AgentConfiguration.listPrices(forModelId: "gpt-5.6-terra"), 2.00, 12.00, 12.00, "gpt-5.6-terra")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-sonnet-5-5"), 2.00, 10.00, 10.00,
                  "claude-sonnet-5-5")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-haiku-5-5"), 0.10, 0.50, 0.50, "claude-haiku-5-5")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-opus-5-5"), 4.00, 20.00, 20.00, "claude-opus-5-5")
    }

    func testPriceTable_anyOtherIdGetsThePlaceholderRow() {
        for id in ["some-other-model", "", "claude-sonnet-5", "CLAUDE-OPUS-5-5"] {
            assertRow(AgentConfiguration.listPrices(forModelId: id), 1.25, 10.00, 10.00, "'\(id)'")
        }
    }

    /// P2 (feature "coach-claude-default"): the two new Claude models each have their own row, the four old rows
    /// keep their figures, near-miss ids get the placeholder, and the golden estimate at claude-sonnet-5-6's row is
    /// the estimate at 2.00 / 10.00 / 10.00, not the placeholder's. Every figure is a literal.
    func testPriceTable_newClaudeModels_haveTheirOwnRows_oldRowsUnchanged() {
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-sonnet-5-6"), 2.00, 10.00, 10.00,
                  "claude-sonnet-5-6")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-opus-5-6"), 4.00, 20.00, 20.00, "claude-opus-5-6")

        assertRow(AgentConfiguration.listPrices(forModelId: "gpt-5.6-terra"), 2.00, 12.00, 12.00, "gpt-5.6-terra")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-sonnet-5-5"), 2.00, 10.00, 10.00,
                  "claude-sonnet-5-5")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-haiku-5-5"), 0.10, 0.50, 0.50, "claude-haiku-5-5")
        assertRow(AgentConfiguration.listPrices(forModelId: "claude-opus-5-5"), 4.00, 20.00, 20.00, "claude-opus-5-5")

        for id in ["claude-sonnet-5-7", "claude-opus-5-6 ", "CLAUDE-SONNET-5-6"] {
            assertRow(AgentConfiguration.listPrices(forModelId: id), 1.25, 10.00, 10.00, "'\(id)'")
        }

        let cases = GoldenSetCatalog.cases.count
        let atRow = GoldenTokenEstimate.estimatedUSD(
            cases: cases, prices: AgentConfiguration.listPrices(forModelId: "claude-sonnet-5-6"))
        let atLiteral = GoldenTokenEstimate.estimatedUSD(
            cases: cases,
            prices: AgentTokenPrices(inputPerMillionUSD: 2.00, outputPerMillionUSD: 10.00, reasoningPerMillionUSD: 10.00))
        let atPlaceholder = GoldenTokenEstimate.estimatedUSD(cases: cases, prices: AgentTokenPrices())
        XCTAssertEqual(atRow, atLiteral, accuracy: 1e-9, "the golden estimate at claude-sonnet-5-6's own row")
        XCTAssertNotEqual(atRow, atPlaceholder, "claude-sonnet-5-6's estimate is not the placeholder's")
    }

    // MARK: - P3. The meter

    func testMeterWithNoPrices_sumsEachTurnAtItsOwnModelsPrice() throws {
        let ctx = try makeContext()
        let now = try fixedNow()
        try insertFiveTurnMonth(ctx, now: now)

        let s = meter(ctx, now: now).summary()

        XCTAssertEqual(s.turnCount, 5)
        XCTAssertEqual(s.inputTokens, 1_500_000)
        XCTAssertEqual(s.outputTokens, 150_000)
        XCTAssertEqual(s.reasoningTokens, 105_000)
        XCTAssertEqual(s.estimatedUSD, 5.66, accuracy: 0.000001,
                       "0.380 + 0.700 + 1.525 + 3.000 + 0.055 — each turn at its own model's price")
        XCTAssertEqual(s.headline, "About $5.66 of $10 used this month")
    }

    func testMeterWithNoPrices_lastTurnIsPricedByItsOwnModel() throws {
        let ctx = try makeContext()
        let now = try fixedNow()
        try insertFiveTurnMonth(ctx, now: now)

        let last = try XCTUnwrap(meter(ctx, now: now).lastTurnEstimate())

        XCTAssertEqual(last.turn.modelId, "claude-haiku-5-5", "the most recent turn")
        XCTAssertEqual(last.usd, 0.055, accuracy: 0.000001, "priced at claude-haiku-5-5's own row")
    }

    func testMeterWithExplicitPrices_pricesEveryTurnWithThatSet() throws {
        let ctx = try makeContext()
        let now = try fixedNow()
        try insertFiveTurnMonth(ctx, now: now)

        let ones = AgentTokenPrices(inputPerMillionUSD: 1, outputPerMillionUSD: 1, reasoningPerMillionUSD: 1)
        let flat = meter(ctx, now: now, prices: ones)
        XCTAssertEqual(flat.summary().estimatedUSD, 1.755, accuracy: 0.000001, "1,755,000 tokens at $1 per million")
        XCTAssertEqual(try XCTUnwrap(flat.lastTurnEstimate()).usd, 0.35, accuracy: 0.000001)

        let placeholder = meter(ctx, now: now, prices: AgentTokenPrices())
        XCTAssertEqual(placeholder.summary().estimatedUSD, 4.425, accuracy: 0.000001,
                       "1.5M input at 1.25 plus 255,000 output and reasoning at 10")
        XCTAssertEqual(try XCTUnwrap(placeholder.lastTurnEstimate()).usd, 0.875, accuracy: 0.000001)
    }

    // MARK: - P4. The production meters use the table

    func testSeededSpendTurns_readAtListPrices() throws {
        let ctx = try makeContext()
        let now = try fixedNow()
        // The counts `-uitestSeedAgentSpend` seeds, on gpt-5.6-terra.
        try insertTurn(ctx, model: "gpt-5.6-terra", at: minutes(300, before: now),
                       input: 18_400, output: 900, reasoning: 2_100)
        try insertTurn(ctx, model: "gpt-5.6-terra", at: minutes(200, before: now),
                       input: 26_800, output: 1_400, reasoning: 5_600)
        try insertTurn(ctx, model: "gpt-5.6-terra", at: minutes(100, before: now),
                       input: 12_200, output: 700, reasoning: 1_300)

        let s = meter(ctx, now: now).summary()

        XCTAssertEqual(s.estimatedUSD, 0.2588, accuracy: 0.000001)
        XCTAssertEqual(s.headline, "About $0.26 of $10 used this month", "the placeholder would read $0.19")
        XCTAssertEqual(SettingsRowValues.coachSpend(s), "$0.26 of $10")
        XCTAssertEqual(s.detail, "3 questions · $9.74 left")
    }

    /// The loop `AgentLoop.live` builds with no spend gate prices the stored turn by its own model: one Opus turn
    /// worth 1.5 × the real cap at Opus's price (0.47 × at the placeholder) stops the next turn.
    func testLive_withNoSpendGate_stopsAtTheCapAnOpusTurnReaches() async throws {
        let cap = UserDefaultsAgentSpendCapStore().monthlyCapUSD
        XCTAssertGreaterThan(cap, 0, "precondition: the real cap is not $0 (paused)")
        let ctx = try makeContext()
        let now = Date()
        let when = max(now.addingTimeInterval(-5 * 60), AgentSpendPeriod.start(containing: now).addingTimeInterval(60))
        try insertTurn(ctx, model: "claude-opus-5-5", at: when,
                       input: Int(cap * 375_000), output: 0, reasoning: 0)
        let provider = CountingProvider()
        let loop = AgentLoop.live(context: ctx, provider: provider, consent: granted())

        let outcome = await loop.perform(userText: "Anything")

        guard case .capReached = outcome else {
            return XCTFail("the live gate did not price the turn at claude-opus-5-5's row — got \(outcome)")
        }
        let calls = provider.sendCount
        XCTAssertEqual(calls, 0, "the provider was never reached")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "no new turn was written")
    }

    /// The control: the same tokens on a gpt-5.6-terra turn are 0.75 × the cap, so the turn runs.
    func testLive_withNoSpendGate_runsWhenTheSameTokensAreNotOpus() async throws {
        let cap = UserDefaultsAgentSpendCapStore().monthlyCapUSD
        XCTAssertGreaterThan(cap, 0, "precondition: the real cap is not $0 (paused)")
        let ctx = try makeContext()
        let now = Date()
        let when = max(now.addingTimeInterval(-5 * 60), AgentSpendPeriod.start(containing: now).addingTimeInterval(60))
        try insertTurn(ctx, model: "gpt-5.6-terra", at: when,
                       input: Int(cap * 375_000), output: 0, reasoning: 0)
        let provider = CountingProvider()
        let loop = AgentLoop.live(context: ctx, provider: provider, consent: granted())

        let outcome = await loop.perform(userText: "Anything")

        guard case .ran = outcome else {
            return XCTFail("expected .ran under the cap, got \(outcome)")
        }
        let calls = provider.sendCount
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 2, "the new turn was written")
    }
}
