import Foundation
import SwiftData

/// The bodies of the routine cards' two one-save writes (feature "coach-cards-whole-request", decision 16), run ONLY
/// inside `WriteCommandExecutor.createRoutineWithEntries` / `addRoutineEntries` — that is, behind the executor's gate
/// (`run`), which refuses an `.agent` caller without a `ConfirmedAgentWrite` before any of this runs. Each inserts all
/// of its objects, then saves ONCE through `save`; when that save throws, every object it inserted is taken back out
/// (a new, unsaved model is discarded by `delete`, as `copyWorkout` does) and the error is rethrown, so nothing of the
/// card is stored — then, or by a later save. No other pending change of the context is touched.
enum WriteCommandExecutorRoutineCards {

    /// A new routine after the current last — `sortOrder` the highest existing plus 1 (−1 + 1 = 0 when there is none),
    /// mirroring `WorkoutRepository.createRoutine` — with one entry per item, `orderIndex` 0, 1, 2 … in order.
    static func createRoutine(name: String, entries: [AgentRoutineCardKeyedEntry], in context: ModelContext,
                              save: () throws -> Void) throws -> Routine {
        let maxSort = try context.fetch(FetchDescriptor<Routine>()).map(\.sortOrder).max() ?? -1
        let routine = Routine(name: name, sortOrder: maxSort + 1)
        let rows = entries.enumerated().map { index, entry in
            RoutineExercise(routineID: routine.id, orderIndex: index,
                            exerciseID: entry.exerciseID, variationKey: entry.variationKey)
        }
        context.insert(routine)
        for row in rows { context.insert(row) }
        do {
            try save()
        } catch {
            for row in rows { context.delete(row) }
            context.delete(routine)
            throw error
        }
        return routine
    }

    /// One entry per item for `routine`, `orderIndex` continuing after its highest (0 when it has none), in order.
    static func addEntries(to routine: Routine, entries: [AgentRoutineCardKeyedEntry], in context: ModelContext,
                           save: () throws -> Void) throws -> [RoutineExercise] {
        let routineID = routine.id
        let existing = try context.fetch(FetchDescriptor<RoutineExercise>(
            predicate: #Predicate { $0.routineID == routineID }))
        let start = (existing.map(\.orderIndex).max() ?? -1) + 1
        let rows = entries.enumerated().map { index, entry in
            RoutineExercise(routineID: routineID, orderIndex: start + index,
                            exerciseID: entry.exerciseID, variationKey: entry.variationKey)
        }
        for row in rows { context.insert(row) }
        do {
            try save()
        } catch {
            for row in rows { context.delete(row) }
            throw error
        }
        return rows
    }
}
