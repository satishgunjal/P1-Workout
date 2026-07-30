import Foundation
import SwiftData

/// Standalone weigh-in log entry (schema v5). Independent of workouts:
/// a bodyweight measurement stored in kg, like every other weight in the app.
///
/// v5 schema addition, LIVE since Phase 1 (2026-07-25): this type IS in
/// `fitLogModels`, so the app schema is v5. The v4→v5 migration is a lightweight
/// SwiftData migration (adding the model) plus a guarded one-time backfill
/// (`BodyweightBackfill` + `BodyweightMigrationTests`).
///
/// v2 (do not build now): source (manual / HealthKit), unit-of-entry.
@Model
final class BodyweightEntry {
    var id: UUID
    var weightKg: Double
    var loggedAt: Date
    var note: String?

    init(
        id: UUID = UUID(),
        weightKg: Double,
        loggedAt: Date,
        note: String? = nil
    ) {
        self.id = id
        self.weightKg = weightKg
        self.loggedAt = loggedAt
        self.note = note
    }
}
