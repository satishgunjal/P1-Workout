import Foundation
import SwiftData

/// One-time v4→v5 data backfill: seeds a `BodyweightEntry` for every existing
/// `WorkoutSession` that carries a `bodyweightKg`, so historical per-session
/// weights appear in the standalone weigh-in log.
///
/// COPY, never move: `bodyweightKg` STAYS on `WorkoutSession` (lift math still
/// reads it — see docs/metrics.md). This backfill only mirrors it forward.
///
/// This is the pure worker. The real launch site will wrap it in a UserDefaults
/// once-only flag, mirroring `runGhostCleanupIfNeeded()` in `FitLogApp.swift`.
/// That wiring is deliberately NOT added yet — running it here would apply the
/// migration to the real store before sign-off. It is exercised only by
/// `BodyweightMigrationTests` against a throwaway copy of the store.
enum BodyweightBackfill {

    /// Inserts one `BodyweightEntry` per session with a non-nil `bodyweightKg`
    /// (`weightKg` = that value, `loggedAt` = `session.startedAt`, `note` = nil).
    /// Sessions with a nil `bodyweightKg` produce no entry. Two sessions on the
    /// same day each produce their own entry. Returns the number created and
    /// saves the context.
    @discardableResult
    static func run(context: ModelContext) throws -> Int {
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        var created = 0
        for session in sessions {
            guard let kg = session.bodyweightKg else { continue }
            context.insert(BodyweightEntry(
                weightKg: kg,
                loggedAt: session.startedAt,
                note: nil
            ))
            created += 1
        }
        if created > 0 { try context.save() }
        return created
    }
}
