import Foundation
import SwiftData

/// One-time v8→v9 data backfill: resolves and persists `loadMode` for every existing `WorkoutSet`
/// that has none yet (`loadMode == nil`), so historical rows carry an EXPLICIT load mode instead of
/// relying on the read-time accessor forever.
///
/// Uses the SHARED `resolveLoadMode` (the same function the read accessor and the backup restore
/// path use — no duplicated logic). Idempotent: it only touches rows where `loadMode == nil`, so it
/// never overwrites a genuinely-set mode (e.g. a future `.stack`/`.band` row) and re-running is safe.
///
/// This is the pure worker. It is wired into launch by `FitLogApp.runLoadModeBackfillIfNeeded()`,
/// guarded by the `didBackfillLoadModeV9` UserDefaults flag so it runs exactly once — mirroring
/// `BodyweightBackfill` / `runGhostCleanupIfNeeded()`. It is also exercised by
/// `LoadModeMigrationTests` against a throwaway copy of the store.
enum LoadModeBackfill {

    /// Sets `loadMode` (via `resolveLoadMode` using each set's catalog `loadKind`) on every
    /// `WorkoutSet` whose `loadMode` is still nil. Returns the number updated and saves the context.
    @discardableResult
    static func run(context: ModelContext) throws -> Int {
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        var updated = 0
        for set in sets where set.loadMode == nil {
            let loadKind = ExerciseCatalog.exercise(id: set.exerciseID)?.loadKind ?? "external"
            set.loadMode = resolveLoadMode(loadKind: loadKind, externalLoadKg: set.externalLoadKg).rawValue
            updated += 1
        }
        if updated > 0 { try context.save() }
        return updated
    }
}
