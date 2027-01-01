#if DEBUG
import Foundation
import Observation

/// The switch "Fail the next save" on Settings → Developer Tools (docs/features/settings-export.md, "The Developer Tools
/// screen"): once armed, the next save that asks it fails, on purpose, and it is off again. The saves that ask it are a
/// set's log, update and delete and the sets card, an RIR change, a workout's start and finish
/// (`Agent/WriteCommandExecutor.swift`), and the save that attaches a recording to its note
/// (`Views/VoiceNoteCapture.swift`); no other save does.
///
/// The WHOLE file is `#if DEBUG`, and so is every use of it: nothing of it exists in a Release build. Unlike the
/// `-uitest…` launch arguments it works on a real phone too — the one exception named in docs/security.md. Held in
/// memory only, so a relaunch turns it off.
@MainActor
@Observable
final class DebugSaveFault {
    static let shared = DebugSaveFault()

    /// What the failed save throws.
    struct FailedOnPurpose: Error {}

    /// The next save that asks fails.
    var isArmed = false

    init() {}

    /// Nothing when not armed. Armed: disarms FIRST, then throws — so one save fails, and the next one is a real one.
    func throwIfArmed() throws {
        guard isArmed else { return }
        isArmed = false
        throw FailedOnPurpose()
    }
}
#endif
