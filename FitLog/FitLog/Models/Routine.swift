import Foundation
import SwiftData

/// A reusable workout TEMPLATE (schema v8, Phase 2b) — an ordered list of exercise/variation
/// entries the user can manage and (Build 2) start a workout from. Templates only: a routine
/// holds NO logged sets and is never part of workout history.
///
/// Its entries live in `RoutineExercise`, associated by `routineID` (an ID-based link, matching
/// the `WorkoutSet.sessionID` convention — NOT a SwiftData relationship, NO cascade). Deleting a
/// routine explicitly loops its `RoutineExercise` rows first (see `WorkoutRepository.deleteRoutine`).
///
/// v14 (routines linked to weekdays): `weekdayMask` names the weekdays the routine is usually done on — only so
/// Today can offer it (docs/features/routines.md RT14), never a schedule.
@Model
final class Routine {
    var id: UUID
    var name: String
    var createdAt: Date
    var sortOrder: Int
    /// v14: the routine's weekdays as a 7-bit mask — bit n−1 is Calendar weekday n (1 = Sunday … 7 = Saturday).
    /// nil = no weekdays, the value every pre-v14 routine migrates with. Never 0: the one writer,
    /// `RoutineWeekdays.storedMask`, turns "none" into nil. Read it through `weekdays`.
    var weekdayMask: Int?

    init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        sortOrder: Int = 0,
        weekdayMask: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.sortOrder = sortOrder
        self.weekdayMask = weekdayMask
    }

    /// The routine's weekdays, Calendar weekday numbers 1…7 (1 = Sunday). Empty for none.
    var weekdays: Set<Int> { RoutineWeekdays.weekdays(fromMask: weekdayMask) }
}
