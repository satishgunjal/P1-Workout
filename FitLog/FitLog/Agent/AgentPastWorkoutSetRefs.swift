import Foundation

/// One set of a FINISHED workout as `get_session_detail` hands it out under a variation's `setRefs`: its
/// 1-based position within its own variation, its set line, and the stored `WorkoutSet.id`.
///
/// WHY: Coach can address a set of a finished workout only by its id, so the read tool that shows the
/// set also names it. The id is model-facing: the tool description tells the model never to show it.
///
/// A carrier, not a calculator: the registry builds `set` from the SAME line list it puts in `sets`
/// (display unit already applied there), so the two can never disagree. Nothing here converts.
struct AgentPastWorkoutSetRef {
    /// 1, 2, 3 … counted over this variation's sets only, in ascending `orderIndex` — never over the
    /// whole workout.
    let position: Int
    /// The set line, identical to the entry of the variation's `sets` at the same index.
    let set: String
    /// The stored `WorkoutSet.id`.
    let id: UUID

    var jsonObject: [String: Any] {
        ["position": position, "set": set, "id": id.uuidString]
    }

    /// Pairs a variation's sets (ascending `orderIndex`) with their already-rendered lines, one entry per
    /// set in the same order. `ids` and `lines` come from the same list, so their counts match.
    static func refs(ids: [UUID], lines: [String]) -> [AgentPastWorkoutSetRef] {
        zip(ids, lines).enumerated().map { index, pair in
            AgentPastWorkoutSetRef(position: index + 1, set: pair.1, id: pair.0)
        }
    }
}
