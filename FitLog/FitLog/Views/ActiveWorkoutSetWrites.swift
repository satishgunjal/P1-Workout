// The executor the logger builds for each set write — a log, an Update, a delete (docs/features/logger.md,
// "Editing and deleting a set" and "Failures"). In a release or device build it is exactly
// `WriteCommandExecutor(context:)`.
//
// SIMULATOR-ONLY UI-TEST SEAM (data safety): like every `-uitest…` argument, the three below require BOTH `DEBUG`
// and the simulator — the arguments and the code that reads them sit inside `#if DEBUG && targetEnvironment(simulator)`
// and nowhere else. With one of them (one per kind of write: log, Update, delete), the FIRST save of that kind of
// logger set write in the launch throws (the context's save is not called for it); every later one is the context's
// own save. It lets the UI tests (`LoggerFailedSaveUITests`) prove what the screen does after a failed save. Kept out
// of `UITestSeed.swift` (at its file-size ceiling).
import Foundation
import SwiftData

/// Which set write the logger is making.
enum LoggerSetWrite {
    case log, update, delete
}

/// Builds the executor for one logger set write.
@MainActor
enum LoggerSetWriteExecutor {
    static func make(_ context: ModelContext, for write: LoggerSetWrite) -> WriteCommandExecutor {
        #if DEBUG && targetEnvironment(simulator)
        if let save = LoggerSetWriteFailOnce.save(context, for: write) {
            return WriteCommandExecutor(context: context, saveSetWrite: save)
        }
        #endif
        return WriteCommandExecutor(context: context)
    }
}

#if DEBUG && targetEnvironment(simulator)
/// The UI-test seam: each kind of write named by its launch argument fails its first save in the launch, once.
@MainActor
enum LoggerSetWriteFailOnce {
    struct InjectedSaveFailure: Error {}

    /// The kinds whose one failure has already happened in this launch (in memory only).
    private static var failed: Set<LoggerSetWrite> = []

    private static func argument(for write: LoggerSetWrite) -> String {
        switch write {
        case .log:    return "-uitestFailFirstSetLog"
        case .update: return "-uitestFailFirstSetUpdate"
        case .delete: return "-uitestFailFirstSetDelete"
        }
    }

    /// The save for `write`, or nil when its launch argument was not passed (the executor then uses the context's own).
    static func save(_ context: ModelContext, for write: LoggerSetWrite) -> (() throws -> Void)? {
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
