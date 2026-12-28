import Foundation

/// The workout delete card's payload (feature "coach-cards-whole-request", decisions 22–25; `delete_workout`, coach.md
/// C22): the FINISHED workout's session id, THE SNAPSHOT — the ids of every set the workout held when the card was made
/// — and the line shown after Confirm, built at propose. Confirm deletes only when the workout's set ids are still
/// exactly the snapshot. Its command is `deleteSession`, which a discard card shares: the payload tells them apart.
struct DeleteWorkoutArgs: Equatable {
    let sessionID: String
    let snapshot: Set<UUID>
    let confirmedLine: String
}

/// The exercise delete card's payload (decisions 23–25; `delete_workout_exercise`): the FINISHED workout's session id,
/// the variation's key EXACTLY as its sets store it, the snapshot of ALL the workout's set ids (not only that
/// variation's) and the line after Confirm, built at propose. Its command is `deleteVariation`.
struct DeleteWorkoutExerciseArgs: Equatable {
    let sessionID: String
    let variationKey: String
    let snapshot: Set<UUID>
    let confirmedLine: String
}
