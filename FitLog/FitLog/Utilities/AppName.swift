import Foundation

/// The app's two names. "FitLog" stays the inside name — the repo, the project, type names, the bundle ID, log lines.
/// `nonisolated`: two `String` constants, read from the nonisolated Coach texts (`CoachSystemPrompt`,
/// `AgentHealthSchemas`) as well as from the views.
nonisolated enum AppName {
    /// The app's full name.
    static let full = "Priority One Workout"
    /// The app's short name: under the icon (`INFOPLIST_KEY_CFBundleDisplayName`) and in the texts that send the user
    /// to iOS Settings.
    static let short = "P1 Workout"
}

/// The texts that send the user to a place in iOS Settings; they name the app as iOS lists it there, `AppName.short`.
enum SettingsDirectionsCopy {
    /// The Backup and Restore screen's iCloud-unavailable text, used by both the Back Up Now alert and the Restore
    /// from iCloud alert (`SettingsBackupView`).
    static let iCloudUnavailable =
        "iCloud isn't available right now. Check that iCloud Drive is on for \(AppName.short) in the iOS Settings app."
    /// The "Microphone access needed" alert's message, on the logger (`ActiveWorkoutView`) and on the finish sheet
    /// (`FinishWorkoutSheet`).
    static let microphoneOff = "Turn on Microphone for \(AppName.short) in Settings to record a voice note."
}

/// The App Lock texts that name the app; they use the full name, `AppName.full`.
enum AppLockCopy {
    /// The lock screen's first line (`LockScreenView`).
    static let lockedTitle = "\(AppName.full) is locked"
    /// The reason `AppLock.unlock()` hands the authenticator; iOS shows it in the Face ID / passcode prompt.
    static let unlockReason = "Unlock \(AppName.full)"
    /// The "Passcode Required" alert's message (`SettingsView`), shown when App Lock is switched on with no device
    /// passcode set.
    static let passcodeRequiredMessage =
        "Set a device passcode in iOS Settings to use App Lock. \(AppName.full) uses Face ID with your passcode as the fallback, so a passcode is required."
}
