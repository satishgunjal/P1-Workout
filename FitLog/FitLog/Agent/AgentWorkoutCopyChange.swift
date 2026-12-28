import Foundation

/// A new RIR for one set of a one-card copy (feature "Coach — copy a workout in one card", slice 1). `clear` means
/// "store no RIR" — the plan stores nil, NEVER 0 (0 is a real RIR: the set went to failure).
enum AgentWorkoutCopyRIRChange: Equatable {
    case set(Int)
    case clear
}

/// One change the user asked for on one set of the SOURCE workout, named by the source set's id. A nil field is
/// NOT changed. `loadKg` is kilograms, as in `edit_set`; a new kg load derives the load mode from the set's own
/// load family exactly as `ConfirmedAgentWrite.confirmSetEdit` does (+20 kg on a dip → "added", −10 kg →
/// "assisted", 0 → "bodyweight"). No check is added to `reps`, `setKind` or the RIR: `edit_set` and
/// `change_set_rir` apply none to those values at propose. Pure value; `copy_workout` builds it from `changes`.
struct AgentWorkoutCopyChange: Equatable {
    let setID: String
    var reps: Int? = nil
    var loadKg: Double? = nil
    var setKind: String? = nil
    var rir: AgentWorkoutCopyRIRChange? = nil
}
