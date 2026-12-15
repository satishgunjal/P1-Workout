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
/// (production: `HealthKitManager.shared`) and the turn's record of asks for the Health consent — each
/// `request_health_access` call that found Apple Health connected (or still loading) and no ask yet this turn.
/// Nothing here grants the consent; an ask is only a record the surface reads after the turn.
@MainActor
final class AgentHealthSeam {
    let readiness: AgentHealthReadinessSource
    /// How many asks this turn recorded: 0 or 1 — the executor records at most one per turn.
    private(set) var accessAsks = 0

    /// `readiness` nil = `HealthKitManager.shared`, resolved in the body (a default argument reading it would warn
    /// under the main-actor default isolation).
    init(readiness: AgentHealthReadinessSource? = nil) {
        self.readiness = readiness ?? HealthKitManager.shared
    }

    /// Record one ask for the Health consent.
    func recordAccessAsk() {
        accessAsks += 1
    }
}
