// The executor the screens build for a workout's start (Today), a workout's finish (Today's Finish and the finish
// screen's Save Workout) and an RIR change on a logged set's row (docs/features/logger.md, "Finishing and discarding" and
// "Failures"). In a release or device build it is exactly `WriteCommandExecutor(context:)`.
//
// SIMULATOR-ONLY UI-TEST SEAM (data safety): like every `-uitest…` argument, the three below require BOTH `DEBUG`
// and the simulator — the arguments and the code that reads them sit inside `#if DEBUG && targetEnvironment(simulator)`
// and nowhere else. With one of them (one per kind of write: start, finish, RIR change), the FIRST save of that kind in
// the launch throws (the context's save is not called for it); every later one is the context's own save. Today's Finish
// and the finish screen's Save Workout are ONE kind. It lets the UI tests (`TrustFixesSessionUITests`) prove what the
// screen does after a failed save. The set writes have their own seam, `ActiveWorkoutSetWrites.swift`.
import Foundation
import SwiftData

/// Which of these writes the screen is making.
enum WorkoutSessionWrite {
    case start, finish, rirChange
}

/// Builds the executor for one of these writes.
@MainActor
enum WorkoutSessionWriteExecutor {
    static func make(_ context: ModelContext, for write: WorkoutSessionWrite) -> WriteCommandExecutor {
        #if DEBUG && targetEnvironment(simulator)
        if let save = WorkoutSessionWriteFailOnce.save(context, for: write) {
            return WriteCommandExecutor(context: context, saveSessionWrite: save)
        }
        #endif
        return WriteCommandExecutor(context: context)
    }
}

#if DEBUG && targetEnvironment(simulator)
/// The UI-test seam: each kind of write named by its launch argument fails its first save in the launch, once.
@MainActor
enum WorkoutSessionWriteFailOnce {
    struct InjectedSaveFailure: Error {}

    /// The kinds whose one failure has already happened in this launch (in memory only).
    private static var failed: Set<WorkoutSessionWrite> = []

    private static func argument(for write: WorkoutSessionWrite) -> String {
        switch write {
        case .start:     return "-uitestFailFirstStart"
        case .finish:    return "-uitestFailFirstFinish"
        case .rirChange: return "-uitestFailFirstRIRChange"
        }
    }

    /// The save for `write`, or nil when its launch argument was not passed (the executor then uses the context's own).
    static func save(_ context: ModelContext, for write: WorkoutSessionWrite) -> (() throws -> Void)? {
        guard ProcessInfo.processInfo.arguments.contains(argument(for: write)) else { return nil }
        return {
            if !failed.contains(write) {
                failed.insert(write)
                throw InjectedSaveFailure()
            }
            try context.save()
        }
    }
}
#endif
