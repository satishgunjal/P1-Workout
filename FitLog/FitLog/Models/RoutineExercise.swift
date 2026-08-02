import Foundation
import SwiftData

/// One entry in a `Routine` (schema v8, Phase 2b): a planned exercise + resolved variation,
/// positioned by `orderIndex`. Associated to its routine by `routineID` (ID-based link, matching
/// `WorkoutSet.sessionID` — NOT a SwiftData relationship, NO cascade).
///
/// `variationKey` is the canonical resolved key (built via `VariationKeyGenerator`, e.g.
/// `bench_press|angle=flat|equipment=barbell`; a zero-dimension exercise like dip → bare `dip`).
/// Duplicate entries (same exercise+variation) are allowed; empty routines (no entries) are valid.
@Model
final class RoutineExercise {
    var id: UUID
    var routineID: UUID
    var orderIndex: Int
    var exerciseID: String
    var variationKey: String

    init(
        id: UUID = UUID(),
        routineID: UUID,
        orderIndex: Int,
        exerciseID: String,
        variationKey: String
    ) {
        self.id = id
        self.routineID = routineID
        self.orderIndex = orderIndex
        self.exerciseID = exerciseID
        self.variationKey = variationKey
    }
}
