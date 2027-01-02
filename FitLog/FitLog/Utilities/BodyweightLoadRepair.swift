import Foundation
import SwiftData

/// The repair of sets stored without a load (docs/features/load-model.md, "The repair of sets stored without a load",
/// LM6): a set of a bodyweight exercise (load kind `externalAdded` — Pull-up, Dip, a custom exercise of that kind) whose
/// `externalLoadKg` is nil becomes what it always was, a bodyweight set: 0 kilograms, `loadMode` "bodyweight".
///
/// `run` is the pure worker. `runOnce` is the app's start, behind the `didRepairBodyweightLoadsV1` key
/// (`FitLogApp.runBodyweightLoadRepairIfNeeded()`); `runAfterRestore` follows each of the four restore actions, without
/// the key (`SettingsBackupActions`), since a backup can hold such sets at any time.
enum BodyweightLoadRepair {

    /// Repairs every such set of `context`, of finished workouts and of the one in progress alike, and returns how many
    /// it changed; run again, it changes none. Only `externalLoadKg` and `loadMode` are written.
    ///
    /// Straight on the context with ONE save, not through `WriteCommandExecutor`: nothing was logged or edited, so no
    /// time stamp moves and no alert is rescheduled.
    @discardableResult
    static func run(context: ModelContext) throws -> Int {
        let loadKinds = try loadKindsByExerciseID(in: context)
        var repaired = 0
        for set in try context.fetch(FetchDescriptor<WorkoutSet>())
        where loadKinds[set.exerciseID] == LoadKind.externalAdded.rawValue && lacksItsLoad(set) {
            set.externalLoadKg = 0
            set.loadMode = LoadMode.bodyweight.rawValue
            repaired += 1
        }
        // No rollback on a failed save: in the app's main context it would discard the user's other unsaved edits, while
        // the repaired values themselves are right.
        if repaired > 0 { try context.save() }
        return repaired
    }

    /// The app's start: runs the repair unless its key is set, and sets the key only once the repair succeeded. A failure
    /// is only logged, and tried again at the next start. `repair` is a test seam; the app passes nothing.
    static func runOnce(
        context: ModelContext, defaults: UserDefaults,
        repair: @MainActor (ModelContext) throws -> Int = { try BodyweightLoadRepair.run(context: $0) }
    ) {
        let key = UserDefaultsKeys.didRepairBodyweightLoadsV1
        guard !defaults.bool(forKey: key) else { return }
        do {
            _ = try repair(context)
            defaults.set(true, forKey: key)
        } catch {
            print("[FitLog] ⚠️ Bodyweight load repair failed; will retry next launch. Error: \(error)")
        }
    }

    /// After a restore that succeeded: runs the repair and never throws — a failure is only logged, the restore stands.
    /// It reads and writes no `UserDefaults`. `repair` is a test seam.
    static func runAfterRestore(
        context: ModelContext,
        repair: @MainActor (ModelContext) throws -> Int = { try BodyweightLoadRepair.run(context: $0) }
    ) {
        do {
            _ = try repair(context)
        } catch {
            print("[FitLog] ⚠️ Bodyweight load repair after a restore failed: \(error)")
        }
    }

    /// No kilograms, a mode that should have them (or none yet), and no stack position or band label. A "stack" or
    /// "band" set, or one with an unknown mode word, is left alone.
    private static func lacksItsLoad(_ set: WorkoutSet) -> Bool {
        guard set.externalLoadKg == nil, set.stackPosition == nil, set.bandLabel == nil else { return false }
        guard let raw = set.loadMode else { return true }
        return LoadMode(rawValue: raw)?.isKgBearing == true
    }

    /// Exercise id → load kind: the bundled catalog, then the custom exercises of THIS context, archived ones included.
    /// Not `ExerciseCatalog.exercise(id:)`: its provider reads another context. The first definition of an id wins, so a
    /// bundled one always does, as in the catalog.
    private static func loadKindsByExerciseID(in context: ModelContext) throws -> [String: String] {
        var kinds: [String: String] = [:]
        for exercise in ExerciseCatalog.bundled where kinds[exercise.id] == nil {
            kinds[exercise.id] = exercise.loadKind
        }
        for exercise in try context.fetch(FetchDescriptor<CustomExercise>()) where kinds[exercise.id] == nil {
            kinds[exercise.id] = exercise.loadKind
        }
        return kinds
    }
}
