import Foundation

/// The "ask" outcome: the request is valid but lacks what only the user can give — the duration, a usable note
/// choice, or both. Reached only after every source, set-id, value and duration check has passed.
struct AgentWorkoutCopyAsk: Equatable {
    /// Exactly what is missing.
    let missing: Set<Missing>
    /// The source's text note, trimmed; nil when it has none or only blank text (a recording alone is none).
    let sourceNote: String?
    /// The source's whole minutes (`WorkoutRepository.durationMinutes(for:)`); nil when unknown or outside 1...600.
    let sourceDurationMinutes: Int?

    enum Missing: Hashable {
        case duration
        case note
    }
}

/// What `AgentWorkoutCopyPlanner` decides for one request.
/// - `plan`: the copy plan.
/// - `ask`: what the user still has to give.
/// - `refused`: a USER-FACING line (one of `AgentWorkoutCopyRefusal`'s) — nothing would be copied.
/// - `error`: a MODEL-FACING message — the request itself is malformed (a set named twice, a NOT COPIED set named).
enum AgentWorkoutCopyOutcome: Equatable {
    case plan(AgentWorkoutCopyPlan)
    case ask(AgentWorkoutCopyAsk)
    case refused(String)
    case error(String)
}
