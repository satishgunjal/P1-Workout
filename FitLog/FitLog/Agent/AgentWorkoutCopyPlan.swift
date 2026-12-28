import Foundation

/// A copy plan: everything a one-card copy of one finished workout would save — built by
/// `AgentWorkoutCopyPlanner`, pure, with no clock and no write. A copy card carries it (`AgentWorkoutCopyCard`).
struct AgentWorkoutCopyPlan: Equatable {
    let sourceSessionID: UUID
    /// The source workout's stored day (`WorkoutDay(source)`).
    let sourceDay: WorkoutDay
    /// One row per source set, in ascending `orderIndex`.
    let rows: [AgentWorkoutCopyRow]
    /// The copy's duration in whole minutes, 1...600.
    let durationMinutes: Int
    /// The copy's note, trimmed; nil = no note.
    let note: String?

    /// The rows the copy would save — the COPIED and CHANGED rows, in plan order.
    var rowsToSave: [AgentWorkoutCopyRow] { rows.filter(\.isSaved) }
}
