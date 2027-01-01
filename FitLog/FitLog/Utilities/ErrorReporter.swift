import Foundation
import Observation

/// App-wide surface for failed CRUD saves: the failure messages still held, oldest first
/// (docs/features/settings-export.md "Error surfacing", SE1–SE3). A shared `@Observable` singleton — same pattern as
/// `AppRouter`/`AppLock`. Call sites catch a thrown save/delete/reorder error and `report(...)` the user-facing text that
/// NAMES THE ACTION — a constant of `FailureText`; the raw `error.localizedDescription` stays in the `[FitLog] ⚠️` log,
/// never in the message. When the same kind of action is then saved, its call site passes the same text to
/// `succeeded(...)`.
///
/// A message STAYS: nothing here is timed. A text leaves only when the user taps it (`close`), when its kind of action
/// succeeds (`succeeded`), or by `clear()`. In memory only — quitting the app drops them. Which of the held texts are on
/// screen is `FailureMessageBoard`'s; `ErrorToastHost` draws them.
///
/// The BLOCKING `.alert`s for import/restore (SettingsView) are separate — those failures the user can act on.
@MainActor
@Observable
final class ErrorReporter {
    static let shared = ErrorReporter()
    init() {}

    /// The held texts, oldest first, none twice. A text reported again while held keeps its place.
    private(set) var messages: [String] = []
    /// The held texts by when each was LAST reported, the latest at the end. Always the same texts as `messages`.
    private var byLastReport: [String] = []
    /// Goes up by one on EVERY report, also for a text already held, and never otherwise.
    private(set) var token = 0

    /// The text reported most recently among those still held; nil when none is. Not always the last of `messages`: a
    /// text reported again is the most recent one but keeps its first place in the list.
    var message: String? { byLastReport.last }

    /// Hold a user-facing failure message (`FailureText`). No error content — keep the technical detail in the caller's
    /// `[FitLog] ⚠️` log.
    func report(_ message: String) {
        if !messages.contains(message) { messages.append(message) }
        byLastReport.removeAll { $0 == message }
        byLastReport.append(message)
        token += 1
    }

    /// The user tapped this message: it goes, the others stay.
    func close(_ text: String) {
        remove(text)
    }

    /// An action of this kind was SAVED: its failure message, if held, no longer holds true and goes; the others stay.
    /// Called right after the save, never when nothing was saved.
    func succeeded(_ text: String) {
        remove(text)
    }

    /// Remove every message.
    func clear() {
        messages = []
        byLastReport = []
    }

    private func remove(_ text: String) {
        guard messages.contains(text) else { return }
        messages.removeAll { $0 == text }
        byLastReport.removeAll { $0 == text }
    }
}
