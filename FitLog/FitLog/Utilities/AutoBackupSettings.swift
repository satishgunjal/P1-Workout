import Foundation

/// The automatic iCloud backup's three DEVICE PREFERENCES (docs/features/settings-export.md, "iCloud backup and
/// restore"): the switch, the frequency and the day of the last attempt — `UserDefaultsKeys.autoBackupEnabled`,
/// `autoBackupFrequencyDays`, `autoBackupLastAttemptDay`. None is in a backup, and a restore or an import does not
/// change them. The automatic schedule (`AutoBackupTrigger`, `AutoBackupSchedule`) reads all three and writes only the
/// day of the last attempt.
enum AutoBackupSettings {

    /// One choice in the Frequency menu: the interval in days and the words the menu and the row show.
    struct Option: Equatable {
        let days: Int
        let label: String
    }

    /// The Frequency menu's four choices, in order — each a literal string, so a change to a word turns a test red.
    static let options: [Option] = [
        Option(days: 1, label: "Daily"),
        Option(days: 7, label: "Every 7 days"),
        Option(days: 14, label: "Every 14 days"),
        Option(days: 30, label: "Every 30 days"),
    ]

    /// The frequency while none is saved: every 30 days (one of `options`).
    static let defaultFrequencyDays = 30

    /// The three preferences' keys.
    static let keys = [
        UserDefaultsKeys.autoBackupEnabled,
        UserDefaultsKeys.autoBackupFrequencyDays,
        UserDefaultsKeys.autoBackupLastAttemptDay,
    ]

    /// Where the three preferences live: `UserDefaults.standard`. A static is built once per launch, so in a DEBUG
    /// simulator build the UI-test reset runs here, once, before the first read.
    static let store: UserDefaults = {
        #if DEBUG && targetEnvironment(simulator)
        resetForUITestLaunch(arguments: ProcessInfo.processInfo.arguments, in: .standard)
        #endif
        return .standard
    }()

    #if DEBUG && targetEnvironment(simulator)
    /// On a UI-test launch without `-uitestKeepStore`, removes the three preferences from `defaults`; any other launch
    /// does nothing. It touches no other key. WHY: the UI-test reset empties the store only (`UITestSeed`), so without
    /// this a switch one UI test turned on would still be on in the next test; a relaunch inside one test keeps the
    /// preferences by passing `-uitestKeepStore`.
    static func resetForUITestLaunch(arguments: [String], in defaults: UserDefaults) {
        guard UITestSeed.isUITestLaunch(arguments), !arguments.contains(UITestSeed.keepStoreArgument) else { return }
        for key in keys { defaults.removeObject(forKey: key) }
    }
    #endif
}
