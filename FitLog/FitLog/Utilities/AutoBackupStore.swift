import Foundation
import SwiftData

/// The automatic iCloud backup's two READ-ONLY store reads (docs/features/settings-export.md, "iCloud backup and
/// restore" → "The automatic schedule"). Each is a fresh fetch on the given context, made immediately before the
/// decision — never cached. A fetch that throws answers on the side that starts NO backup, and is logged. Nothing here
/// writes, saves or deletes.
enum AutoBackupStore {

    /// A workout is in progress: a `WorkoutSession` with status "active" exists. A failed read answers true.
    static func workoutInProgress(in context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "active" })
        descriptor.fetchLimit = 1
        do {
            return try context.fetchCount(descriptor) > 0
        } catch {
            print("[FitLog] ⚠️ Automatic backup: couldn't read the store: \(error)")
            return true
        }
    }

    /// FitLog holds at least one workout: any `WorkoutSession` exists, finished or not (the empty-FitLog guard). A
    /// failed read answers false.
    static func holdsAWorkout(in context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<WorkoutSession>()
        descriptor.fetchLimit = 1
        do {
            return try context.fetchCount(descriptor) > 0
        } catch {
            print("[FitLog] ⚠️ Automatic backup: couldn't read the store: \(error)")
            return false
        }
    }
}
