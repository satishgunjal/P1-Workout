import Foundation
import SwiftData

/// Current schema (V2 — post-redesign). V1 (the original 5-column WorkoutSet,
/// no rir, no ExerciseNote) is intentionally NOT modeled here: there is no real
/// device data, so the V1→V2 change is a clean reset (no data-preserving stage).
/// This versioned structure exists so future migrations have a stamped baseline.
enum FitLogSchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [WorkoutSession.self, WorkoutSet.self, ExerciseNote.self]
    }
}

/// Migration plan. V2 is the baseline; no stages yet. Add a stage here for the
/// next schema change (V2 → V3) when one arrives.
enum FitLogMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [FitLogSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
