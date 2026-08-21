import Foundation
import SwiftData

/// Cost and quota control — THE CLIENT HALF (agent-layer component #14, Phase 5.2 Build 4).
///
/// **READ THIS FIRST: A LOCAL CAP CANNOT BE ENFORCED.** Reinstalling the app, clearing its data, or
/// running a patched binary resets everything here. This is a **guardrail against the operator's own
/// runaway session** — a permanent thread resends up to ten exchanges plus tool results on every turn,
/// so a long sitting can cost far more than the same questions asked cold — and nothing more. It is not
/// a security control and must never be described as one. Real enforcement is the server proxy at
/// release-readiness (per-device quota, a global ceiling, a remote kill switch), which is explicitly
/// NOT built here.
///
/// **COST IS COMPUTED, NEVER STORED** (locked at Phase 5.1 Build A). `AgentTurn` stores only token
/// counts; money is derived at read time by multiplying them by the prices in `AgentConfiguration`. A
/// price change therefore reprices all history correctly instead of requiring a rewrite, and no stored
/// figure can drift away from the tokens it came from. A unit test proves it by changing the prices and
/// watching the same rows report a different spend.
///
/// **REASONING TOKENS COUNT.** They are billed and invisible. The Q4 benchmark measured a run spending
/// 10,725 output tokens on an answer no longer than a 1,452-token run; a spend figure that ignores
/// reasoning is not a spend figure. Same reasoning as the per-turn token budget (#12).
///
/// **The period is the CALENDAR MONTH.** See `AgentSpendPeriod`.

// MARK: - Prices

/// Per-million-token prices, the multipliers that turn stored tokens into money.
///
/// ⚠️ **THE DEFAULTS ARE PLACEHOLDERS, not quoted prices.** They are a plausible order of magnitude so
/// the meter reads sensibly out of the box; the operator must set them to what their provider actually
/// charges. Everything this file reports is therefore an ESTIMATE, and the UI says so — it is not a
/// bill, and it cannot see anything spent outside this app.
struct AgentTokenPrices: Equatable {
    /// USD per 1,000,000 input (prompt) tokens.
    var inputPerMillionUSD: Double
    /// USD per 1,000,000 visible output tokens.
    var outputPerMillionUSD: Double
    /// USD per 1,000,000 REASONING tokens. Separate from output because the two are not always billed
    /// at the same rate — keeping one field for both would silently mis-price a model where they differ.
    var reasoningPerMillionUSD: Double

    init(inputPerMillionUSD: Double = 1.25,
         outputPerMillionUSD: Double = 10.0,
         reasoningPerMillionUSD: Double = 10.0) {
        self.inputPerMillionUSD = inputPerMillionUSD
        self.outputPerMillionUSD = outputPerMillionUSD
        self.reasoningPerMillionUSD = reasoningPerMillionUSD
    }

    /// The estimated cost of ONE turn's token counts, in USD.
    func cost(inputTokens: Int, outputTokens: Int, reasoningTokens: Int) -> Double {
        let perToken = 1_000_000.0
        return Double(inputTokens) * inputPerMillionUSD / perToken
             + Double(outputTokens) * outputPerMillionUSD / perToken
             + Double(reasoningTokens) * reasoningPerMillionUSD / perToken
    }

    /// The estimated cost of one stored turn.
    func cost(of turn: AgentTurn) -> Double {
        cost(inputTokens: turn.inputTokens,
             outputTokens: turn.outputTokens,
             reasoningTokens: turn.reasoningTokens)
    }
}

// MARK: - Period

/// The window a cap applies to: the **calendar month**.
///
/// **WHY a calendar month and not a rolling 30 days:** the provider bills by calendar month, so a
/// monthly figure is directly comparable to the invoice that actually arrives — the one number the
/// operator can check this against. A rolling window drifts out of step with the bill, so "am I on
/// track?" stops being answerable. It also resets predictably, which a rolling window does not: with a
/// rolling window a cap hit at month end keeps blocking for weeks on a schedule nobody can picture.
///
/// The accepted cost, stated rather than hidden: a calendar month permits a burst at the end of one
/// month and another at the start of the next. For a guardrail against one runaway sitting that is
/// acceptable; a hard boundary is the server's job.
enum AgentSpendPeriod {
    /// The first instant of the calendar month containing `date`, in the current calendar.
    static func start(containing date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    /// The first instant of the NEXT calendar month — when the allowance resets.
    static func nextReset(after date: Date, calendar: Calendar = .current) -> Date {
        let periodStart = start(containing: date, calendar: calendar)
        return calendar.date(byAdding: .month, value: 1, to: periodStart) ?? periodStart
    }
}

// MARK: - The cap store

/// Where the operator's cap lives. A protocol so tests never touch real UserDefaults — the same seam
/// shape as `AgentConsentStore`.
///
/// **The cap is OPERATOR-ADJUSTABLE, not a build constant.** A ceiling only a rebuild can change is
/// useless the first time it is wrong, and the operator is the only person who knows what a month of
/// Coach is worth to them.
protocol AgentSpendCapStore {
    /// The monthly ceiling in USD. `0` is a legitimate value and means **Coach is paused**.
    var monthlyCapUSD: Double { get set }
}

/// The shipped store. UserDefaults, not SwiftData: this is a device preference, not training history —
/// it must not touch the schema (stays v11) and must not appear in a backup.
struct UserDefaultsAgentSpendCapStore: AgentSpendCapStore {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Defaults to `defaultMonthlyCapUSD` when the operator has never set one — never to unlimited. An
    /// absent cap reading as "no limit" would make the guardrail silently absent on a fresh install,
    /// which is exactly the situation it exists for.
    var monthlyCapUSD: Double {
        get {
            guard defaults.object(forKey: UserDefaultsKeys.agentMonthlyCapUSD) != nil else {
                return UserDefaultsKeys.defaultMonthlyCapUSD
            }
            return defaults.double(forKey: UserDefaultsKeys.agentMonthlyCapUSD)
        }
        nonmutating set { defaults.set(newValue, forKey: UserDefaultsKeys.agentMonthlyCapUSD) }
    }
}

/// In-memory cap store for tests and previews.
final class InMemoryAgentSpendCapStore: AgentSpendCapStore {
    var monthlyCapUSD: Double
    init(monthlyCapUSD: Double = UserDefaultsKeys.defaultMonthlyCapUSD) {
        self.monthlyCapUSD = monthlyCapUSD
    }
}

// MARK: - The gate the loop consults

/// The pre-flight spend check. The loop asks ONE question — may a turn start? — so the loop never has
/// to know about money, periods, or prices.
protocol AgentSpendGate {
    /// True when the period's spend has reached the cap. A blocked turn makes NO provider call, spends
    /// no tokens, and writes NO `AgentTurn` — the same shape as the consent block.
    func isAtCap() -> Bool
    /// A plain one-line explanation for the user, used when `isAtCap()` blocks a send.
    func capMessage() -> String
}

/// A gate that never blocks. **Only for call sites that deliberately have no cap** (tests, and the
/// nil-default in `AgentLoop.init` that keeps existing call sites behaving as before).
///
/// ⚠️ This default is the same shape as the empty conversation-history default, which silently made the
/// conversation window dead code until Build 2b noticed. The mitigation is the same one: `AgentLoop.live`
/// is the ONE production composition point and it wires the REAL gate — so do not build a production
/// loop any other way, and do not read this default as "the cap is off by design".
struct UnlimitedAgentSpendGate: AgentSpendGate {
    func isAtCap() -> Bool { false }
    func capMessage() -> String { "" }
}

// MARK: - The meter

/// One period's usage, computed from the turn log. Every figure here is derived; nothing is stored.
struct AgentSpendSummary: Equatable {
    /// First instant of the period these figures cover.
    let periodStart: Date
    /// When the allowance resets (the first instant of the next period).
    let resetsAt: Date
    /// Turns written in the period. **Every** turn counts — a failed or cancelled turn spent its tokens
    /// just as surely as a completed one, so excluding them would under-report the bill.
    let turnCount: Int
    let inputTokens: Int
    let outputTokens: Int
    let reasoningTokens: Int
    /// Estimated spend in USD, from the tokens above and the current prices.
    let estimatedUSD: Double
    /// The operator's ceiling for the period. `0` = Coach paused.
    let capUSD: Double

    var totalTokens: Int { inputTokens + outputTokens + reasoningTokens }
    /// Never negative — spend can exceed the cap (the last turn before the block can cross it).
    var remainingUSD: Double { max(0, capUSD - estimatedUSD) }
    /// True once the period's spend has reached the ceiling. A cap of 0 is at-cap immediately.
    var isAtCap: Bool { estimatedUSD >= capUSD }
    /// 0…1, for a progress bar. A zero cap reads as full rather than dividing by zero.
    var fractionUsed: Double {
        guard capUSD > 0 else { return 1 }
        return min(1, estimatedUSD / capUSD)
    }

    // MARK: Display copy
    //
    // PLAIN LANGUAGE, NOT RAW TOKENS (#14). The operator should be able to glance at this and know
    // whether to keep asking. Token counts are the DEBUG surface, not this one.

    static func money(_ usd: Double) -> String {
        String(format: usd < 10 ? "$%.2f" : "$%.0f", usd)
    }

    /// e.g. "About $1.20 of $10 used this month".
    var headline: String {
        "About \(Self.money(estimatedUSD)) of \(Self.money(capUSD)) used this month"
    }

    /// e.g. "14 questions · $8.80 left". The separator is the middle dot per the LOCKED convention.
    var detail: String {
        let questions = turnCount == 1 ? "1 question" : "\(turnCount) questions"
        return "\(questions) · \(Self.money(remainingUSD)) left"
    }

    /// The plain reason Coach is silent once the ceiling is reached. Says what happened, what it costs
    /// nothing to do about, and when it clears — a dead end with no way forward reads as a bug.
    var capReachedMessage: String {
        capUSD <= 0
            ? "Coach is paused — the monthly limit is set to $0. Raise it in Settings to ask again."
            : "You've reached this month's \(Self.money(capUSD)) Coach limit. Raise it in Settings, or wait for the reset."
    }
}

/// Computes a period's usage from the turn log, and answers the loop's pre-flight question.
///
/// `@MainActor` because it reads a SwiftData `ModelContext`, like every other reader in the app.
@MainActor
struct AgentSpendMeter: AgentSpendGate {
    private let context: ModelContext
    private let prices: AgentTokenPrices
    private let capStore: AgentSpendCapStore
    private let now: () -> Date

    /// `prices` and `capStore` are nil-defaulted and resolved in the BODY rather than as default
    /// arguments: a default argument is evaluated in a nonisolated context, and constructing a
    /// main-actor-isolated value there warns. `AgentLoop.init` documents the same trap for
    /// `AgentConfiguration` and `AgentConsentStore` — this follows it rather than re-learning it.
    init(context: ModelContext,
         prices: AgentTokenPrices? = nil,
         capStore: AgentSpendCapStore? = nil,
         now: @escaping () -> Date = Date.init) {
        self.context = context
        self.prices = prices ?? AgentTokenPrices()
        self.capStore = capStore ?? UserDefaultsAgentSpendCapStore()
        self.now = now
    }

    /// The current period's summary. Reads only `AgentTurn` rows at or after the period start.
    func summary() -> AgentSpendSummary {
        let today = now()
        let periodStart = AgentSpendPeriod.start(containing: today)
        var input = 0, output = 0, reasoning = 0, count = 0
        let descriptor = FetchDescriptor<AgentTurn>(
            predicate: #Predicate<AgentTurn> { $0.createdAt >= periodStart })
        do {
            for turn in try context.fetch(descriptor) {
                count += 1
                input += turn.inputTokens
                output += turn.outputTokens
                reasoning += turn.reasoningTokens
            }
        } catch {
            // TRANSIENT per the LOCKED CRUD convention: a failed READ costs a figure on a card, not
            // user data. Log and report zero usage rather than toasting.
            //
            // ⚠️ THE FAIL-OPEN IS DELIBERATE AND IS THE SAFER DIRECTION HERE. A read failure reports
            // no spend, so the gate does NOT block — the operator keeps a working Coach and an
            // understated figure. Failing closed would silence Coach because of a fetch error, which
            // for a guardrail (not a security control) is the worse outcome.
            print("[FitLog] ⚠️ Agent spend fetch failed: \(error)")
        }
        return AgentSpendSummary(
            periodStart: periodStart,
            resetsAt: AgentSpendPeriod.nextReset(after: today),
            turnCount: count,
            inputTokens: input,
            outputTokens: output,
            reasoningTokens: reasoning,
            estimatedUSD: prices.cost(inputTokens: input, outputTokens: output, reasoningTokens: reasoning),
            capUSD: capStore.monthlyCapUSD)
    }

    /// The most recent turn's estimated cost — the DEBUG per-turn figure, so an expensive question is
    /// visible immediately instead of at the end of the month.
    func lastTurnEstimate() -> (turn: AgentTurn, usd: Double)? {
        var descriptor = FetchDescriptor<AgentTurn>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let turn = try? context.fetch(descriptor).first else { return nil }
        return (turn, prices.cost(of: turn))
    }

    // MARK: AgentSpendGate

    func isAtCap() -> Bool { summary().isAtCap }
    func capMessage() -> String { summary().capReachedMessage }
}
