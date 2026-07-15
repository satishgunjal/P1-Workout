import Foundation
import SwiftData

/// V2 baseline (post-redesign). Not modified — preserved as the "from" version
/// for the V2→V3 lightweight migration.
enum FitLogSchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [WorkoutSession.self, WorkoutSet.self, ExerciseNote.self]
    }
}

/// V3 — adds WorkoutSession.restEndsAt: Date? (persists rest timer across
/// Close/Resume). Lightweight migration: new optional column defaults to nil.
enum FitLogSchemaV3: VersionedSchema {
    static var versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [WorkoutSession.self, WorkoutSet.self, ExerciseNote.self]
    }
}

/// Migration plan. Stages grow forward only; never remove an entry.
enum FitLogMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [FitLogSchemaV2.self, FitLogSchemaV3.self]
    }

    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: FitLogSchemaV2.self, toVersion: FitLogSchemaV3.self)]
    }
}
