import Foundation

/// The Health starter in Coach's empty state (feature "coach-health-readiness", decision 38; coach.md "The empty state
/// and starters").
///
/// "Am I ready to train today?" is its own value, outside `CoachStarters.all` (which keeps the six), and is listed at
/// the END of ASK only while the model's readiness source reads `connected` — Apple Health connected in FitLog. In any
/// other state (`notConnected`, `accessOff`, `loading`, `unavailable`) ASK shows the first two only. ANALYSE and PLAN
/// are the catalogue's. Tapping it goes through `tapStarter`, like every starter.
extension CoachStarters {
    /// The Health starter — shown only while Apple Health is connected (`CoachModel.starters(in:)`).
    static let healthReady = CoachStarter(id: "ask-ready-today", group: .ask, prompt: "Am I ready to train today?")
}

extension CoachModel {

    /// The starters the empty state lists for `group`: the catalogue's, plus the Health starter at the end of ASK while
    /// the readiness source reads `connected`. The state is read on every call, never cached, so the list follows the
    /// source (`HealthKitManager` is `@Observable`, so a view body reading this stays live).
    func starters(in group: CoachStarter.Group) -> [CoachStarter] {
        let catalogue = CoachStarters.starters(in: group)
        guard group == .ask else { return catalogue }
        let source: AgentHealthReadinessSource = healthReadiness ?? HealthKitManager.shared
        guard source.accessState == .connected else { return catalogue }
        return catalogue + [CoachStarters.healthReady]
    }
}
