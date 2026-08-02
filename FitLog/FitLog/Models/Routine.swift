import Foundation
import SwiftData

/// A reusable workout TEMPLATE (schema v8, Phase 2b) — an ordered list of exercise/variation
/// entries the user can manage and (Build 2) start a workout from. Templates only: a routine
/// holds NO logged sets and is never part of workout history.
///
/// Its entries live in `RoutineExercise`, associated by `routineID` (an ID-based link, matching
/// the `WorkoutSet.sessionID` convention — NOT a SwiftData relationship, NO cascade). Deleting a
/// routine explicitly loops its `RoutineExercise` rows first (see `WorkoutRepository.deleteRoutine`).
@Model
final class Routine {
    var id: UUID
    var name: String
    var createdAt: Date
    var sortOrder: Int

    init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.sortOrder = sortOrder
    }
}
