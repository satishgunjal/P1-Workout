import Foundation

/// What Coach's Health tools read today's readiness from (feature "coach-health-readiness", slice 1): exactly what
/// the Readiness detail screen reads, and the refresh it runs. `HealthKitManager` conforms; tests inject a fake that
/// counts every read. No Health tool reads Apple Health any other way.
@MainActor
protocol AgentHealthReadinessSource {
    var accessState: ReadinessAccessState { get }
    var signals: [SignalDisplayState] { get }
    var deviations: [SignalDeviation] { get }
    var strain: ReadinessStrain { get }
    var trends: ReadinessTrends { get }
    var lastRefreshed: Date? { get }
    var isRefreshing: Bool { get }
    func refresh() async
}

/// The app's readiness source. Only the conformance: no query, read set, refresh rule or access state changes here.
extension HealthKitManager: AgentHealthReadinessSource {
    /// The manager's own refresh, on the current calendar — what every other caller gets from its default argument.
    func refresh() async {
        await refresh(calendar: .current)
    }
}

/// The Health seam: ONE per turn, like `WriteProposalSink`. It holds the readiness source the Health tools read
/// (production: `HealthKitManager.shared`), the clock, calendar and display locale every date, "today", "Read at" and
/// figure of the two figure tools is worked out with (production: the device's), and the turn's record of asks for
/// the Health consent — each `request_health_access` call that found Apple Health connected (or still loading) and no
/// ask yet this turn — and whether a re-read of Apple Health is due after it (`recheckBaseline`, decision 16). Nothing
/// here grants the consent; an ask is only a record the surface reads after the turn.
@MainActor
final class AgentHealthSeam {
    let readiness: AgentHealthReadinessSource
    /// The clock: "today" for which reading `get_readiness` uses, the training load, and `get_readiness_history`'s range.
    let now: () -> Date
    /// The calendar days are counted in; its time zone is the one every date and time is read in.
    let calendar: Calendar
    /// The locale figures are shown in — the unit a temperature is shown in, and "Read at"'s time style.
    let locale: Locale
    /// How many asks this turn recorded: 0 or 1 — the executor records at most one per turn.
    private(set) var accessAsks = 0
    /// Decision 16 — a re-read is due: the `data` result (decision 15) of this turn's latest `get_readiness` call that
    /// used today's reading at once, from memory, with no refresh. nil when no call did: one that awaited a refresh, an
    /// `unavailable` result, `get_readiness_history`. Coach re-reads Apple Health after a TYPED turn that has one and
    /// compares with it (`CoachModelHealthRecheck.swift`); a continuation's is never used.
    private(set) var recheckBaseline: [String: Any]?

    /// `readiness` nil = `HealthKitManager.shared`, resolved in the body (a default argument reading it would warn
    /// under the main-actor default isolation).
    init(readiness: AgentHealthReadinessSource? = nil, now: @escaping () -> Date = { Date() },
         calendar: Calendar = .current, locale: Locale = .current) {
        self.readiness = readiness ?? HealthKitManager.shared
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }

    /// Record one ask for the Health consent.
    func recordAccessAsk() {
        accessAsks += 1
    }

    /// Record that a re-read is due, with the result the answer used (decision 16).
    func markRecheckDue(with data: [String: Any]) {
        recheckBaseline = data
    }
}
