import Foundation
import Observation

/// App-wide passive error surface for CRUD-save failures (Phase 3, CRUD-UX gate). A shared
/// `@Observable` singleton — same pattern as `AppRouter`/`AppLock` — that a root-level toast host
/// (in `ContentView`'s ZStack) renders. Call sites catch a thrown save/delete/reorder error and
/// `report(...)` the user-facing text that NAMES THE ACTION — a constant of `FailureText`; the raw
/// `error.localizedDescription` stays in the `[FitLog] ⚠️` log, never in the toast.
///
/// This is the PASSIVE surface for non-actionable background-save failures. The BLOCKING `.alert`
/// surface for import/restore (SettingsView) is separate and unchanged — those are user-actionable.
@MainActor
@Observable
final class ErrorReporter {
    static let shared = ErrorReporter()
    private init() {}

    /// The current toast message (nil = nothing showing).
    private(set) var message: String?
    /// Monotonic trigger — bumped on every `report`, so a REPEATED identical message still re-shows
    /// the toast (the host observes this, not just `message`, which wouldn't change on a repeat).
    private(set) var token = 0

    /// Surface a user-facing failure message (`FailureText`). No error content — keep the technical detail
    /// in the caller's `[FitLog] ⚠️` log.
    func report(_ message: String) {
        self.message = message
        token += 1
    }

    /// Clear the current message (the toast host calls this when it auto-dismisses).
    func clear() {
        message = nil
    }
}
