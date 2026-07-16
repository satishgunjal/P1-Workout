import Foundation
import SwiftData

/// All SwiftData models. SwiftData infers the schema from the live model
/// classes and performs lightweight migration automatically when optional
/// properties are added (no explicit migration plan required for that case).
///
/// History:
///   v2.0 — WorkoutSet.attributesData, rir, ExerciseNote
///   v3.0 — WorkoutSession.restEndsAt: Date?
///   v4.0 — ExerciseNote.variationKey: String (note identity is now per-variation triple)
let fitLogModels: [any PersistentModel.Type] = [
    WorkoutSession.self,
    WorkoutSet.self,
    ExerciseNote.self,
]
