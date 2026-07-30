import Foundation
import SwiftData

/// One-time v4→v5 data backfill: seeds a `BodyweightEntry` for every existing
/// `WorkoutSession` that carries a `bodyweightKg`, so historical per-session
/// weights appear in the standalone weigh-in log.
///
/// COPY, never move: `bodyweightKg` STAYS on `WorkoutSession` (lift math still
/// reads it — see docs/metrics.md). This backfill only mirrors it forward.
///
/// This is the pure worker. It is wired into launch by
/// `FitLogApp.runBodyweightBackfillIfNeeded()` (FitLogApp.swift), guarded by the
/// `didBackfillBodyweightV5` UserDefaults flag so it runs exactly once — mirroring
/// `runGhostCleanupIfNeeded()`. It is also exercised by `BodyweightMigrationTests`
/// against a throwaway copy of the store.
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
