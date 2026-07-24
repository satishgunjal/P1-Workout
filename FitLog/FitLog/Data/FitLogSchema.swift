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
///   v5.0 — BodyweightEntry (standalone weigh-in log). Adding a new model is a
///          lightweight migration; the per-session bodyweightKg → entry copy is a
///          guarded one-time launch pass (BodyweightBackfill), not a custom stage.
let fitLogModels: [any PersistentModel.Type] = [
    WorkoutSession.self,
    WorkoutSet.self,
    ExerciseNote.self,
    BodyweightEntry.self,
]
