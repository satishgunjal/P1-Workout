#if DEBUG
import SwiftData

/// TEMPORARY throwaway debug scaffold — REMOVE after the CRUD-toast over-modal eyeball (see the
/// cleanup build in docs/decisions.md). Arms the repo's forced-failure flag, then runs a REAL
/// `createRoutine` through the SAME `catch → ErrorReporter.shared.report` path a genuine save
/// failure uses, so the toast fires. Reachable from the bare Today tab, the active-workout
/// `fullScreenCover`, and the Settings `.sheet` — to prove the UIWindow toast host (Build 3) renders
/// OVER presented modals. The flag throws BEFORE any insert, so no routine is ever created.
@MainActor
enum DebugCRUDTrigger {
    static func fire(context: ModelContext) {
        WorkoutRepository.debugForceNextRoutineSaveFailure = true
        do {
            try WorkoutRepository(context: context).createRoutine(name: "Debug")
        } catch {
            print("[FitLog] ⚠️ (debug) forced CRUD failure: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
    }
}
#endif
