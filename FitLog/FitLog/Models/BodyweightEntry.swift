import Foundation
import SwiftData

/// Standalone weigh-in log entry (schema v5). Independent of workouts:
/// a bodyweight measurement stored in kg, like every other weight in the app.
///
/// v5 schema addition. This type is intentionally NOT yet added to
/// `fitLogModels` — the live app schema stays v4 until the weigh-in feature is
/// signed off, so the real device store is untouched. The v4→v5 migration is
/// proven in isolation (see `BodyweightBackfill` + `BodyweightMigrationTests`).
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
