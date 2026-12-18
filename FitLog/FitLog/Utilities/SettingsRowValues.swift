import Foundation

/// The values the Settings main screen shows on the right of its rows, its Health and Privacy footnote line and its
/// version line, the main screen's Backup and Restore row value (`backup`), the Coach screen's memory count and the
/// Backup and Restore screen's "Undo Last Restore" value and Back Up footnote (`backUpFootnote`)
/// (docs/features/settings-export.md, "The Settings screen") — pure
/// functions, without a view, a store or UserDefaults, so a unit test can call each one (`SettingsRowValuesTests`).
enum SettingsRowValues {

    /// A count on a row (Routines, Custom Exercises): "None" for 0, otherwise the number — "1", "3".
    static func count(_ n: Int) -> String {
        n == 0 ? "None" : "\(n)"
    }

    /// The Body Weight row: the last weigh-in in the display unit with the app's display rounding — 80 kg in lbs is
    /// "176.5 lbs" — or "None" when nothing is logged.
    static func bodyWeight(latestKg: Double?, unit: String) -> String {
        guard let latestKg else { return "None" }
        return UnitConversion.formatWeight(latestKg, unit: unit)
    }

    /// The Coach row: "Paused" when the monthly limit is $0 (checked first — a $0 limit is also at the limit), "Limit
    /// reached" once the estimate has reached the limit, otherwise the estimate and the limit in the allowance's money
    /// format — "$0.19 of $10".
    static func coachSpend(_ summary: AgentSpendSummary) -> String {
        if summary.capUSD <= 0 { return "Paused" }
        if summary.isAtCap { return "Limit reached" }
        return "\(AgentSpendSummary.money(summary.estimatedUSD)) of \(AgentSpendSummary.money(summary.capUSD))"
    }

    /// The Coach screen's "What Coach Remembers" row: the number of stored memory facts — "None" for 0, "1 fact" for 1,
    /// otherwise "3 facts".
    static func memoryFacts(_ n: Int) -> String {
        switch n {
        case 0: return "None"
        case 1: return "1 fact"
        default: return "\(n) facts"
        }
    }

    /// The Apple Health row's value and whether a tap does anything.
    struct HealthRow: Equatable {
        let value: String
        let isTappable: Bool
    }

    /// The Apple Health row for an access state: Connected (opens the Readiness detail), Not Connected (opens the
    /// primer) and Off (opens FitLog's page in the iPhone's Settings app) are tappable; Unavailable and Reading… are not.
    static func health(_ state: ReadinessAccessState) -> HealthRow {
        switch state {
        case .connected:    return HealthRow(value: "Connected", isTappable: true)
        case .notConnected: return HealthRow(value: "Not Connected", isTappable: true)
        case .accessOff:    return HealthRow(value: "Off", isTappable: true)
        case .unavailable:  return HealthRow(value: "Unavailable", isTappable: false)
        case .loading:      return HealthRow(value: "Reading…", isTappable: false)
        }
    }

    /// The Backup and Restore screen's "Undo Last Restore" row's value and whether a tap does anything.
    struct UndoRow: Equatable {
        let value: String
        let isTappable: Bool
    }

    /// The "Undo Last Restore" row for the newest safety copy's date: none → "None yet", not tappable; a date → its
    /// date and time in the app's medium-date, short-time style, tappable.
    static func undoLastRestore(latest: Date?) -> UndoRow {
        guard let latest else { return UndoRow(value: "None yet", isTappable: false) }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return UndoRow(value: formatter.string(from: latest), isTappable: true)
    }

    /// The Backup and Restore row's value: text in the secondary colour, words in orange (`warning` — "iCloud Full"),
    /// or the orange "!" of a failed backup.
    enum BackupRow: Equatable {
        case text(String)
        case warning(String)
        case failed
    }

    /// The orange mark on the Backup and Restore row after a failed backup — an upload error or a backup that could not
    /// be made (never iCloud full, which reads "iCloud Full") — and its VoiceOver label.
    static let backupFailedMark = "!"
    static let backupFailedLabel = "Last backup failed"

    /// The Backup and Restore row's value for the Back Up to iCloud row's state — a value for every state, so the row
    /// always has one. Signed out (`.iCloudOff`) is "iCloud Off"; before the first reading (`.checking`), "Checking…";
    /// no usable answer (`.unavailable`), "Unavailable" — all three text in the secondary colour, never the "!", even
    /// with a remembered failure (the model never shows one in these states). A backup being built is "Preparing…";
    /// uploading is "Uploading…" — never a percentage; waiting, "Waiting to upload"; no copy, "Not backed up yet"; the
    /// iCloud-full failure, "iCloud Full" in orange (`.warning`); the other failures — an upload error, a backup that
    /// could not be made — the "!" (`.failed`); a fully uploaded copy — also during the tick, which carries the copy's
    /// date — its own date through one rule: "Today" on `now`'s day, "Yesterday" on the day before (by calendar days in `calendar`,
    /// never by hours), otherwise the short date, the abbreviated month and the day ("Mar 10").
    static func backup(_ state: ICloudBackupRow.State, now: Date, calendar: Calendar, locale: Locale) -> BackupRow {
        switch state {
        case .iCloudOff:
            return .text("iCloud Off")
        case .checking:
            return .text("Checking…")
        case .unavailable:
            return .text("Unavailable")
        case .preparing:
            return .text("Preparing…")
        case .uploading:
            return .text("Uploading…")
        case .waiting:
            return .text("Waiting to upload")
        case .notBackedUp:
            return .text("Not backed up yet")
        case .failed(.iCloudFull):
            return .warning("iCloud Full")
        case .failed(.upload), .failed(.couldNotBackUp):
            return .failed
        case .backedUp(let date), .lastBackedUp(let date):
            if calendar.isDate(date, inSameDayAs: now) { return .text("Today") }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
               calendar.isDate(date, inSameDayAs: yesterday) {
                return .text("Yesterday")
            }
            return .text(shortDate(date, calendar: calendar, locale: locale))
        }
    }

    /// The abbreviated month and the day in `locale`, `calendar` and the calendar's time zone — "Mar 10" in en_US.
    private static func shortDate(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }

    /// The Back Up footnote's base text — iCloud, Export, and the size of a backup with voice recordings.
    private static let backUpBaseFootnote = "iCloud keeps your latest backup. Export saves a copy wherever you choose — "
        + "use it if iCloud is full or off. Voice recordings make a backup larger."

    /// The Back Up footnote's sentence while Automatic Backup is on.
    private static let backUpAutomaticSentence =
        "\(AppName.full) backs up when you open it, once your last backup is older than this — never during a workout."

    /// The Backup and Restore screen's Back Up footnote, one text: with iCloud not available, "Sign into iCloud to back
    /// up or restore. " first; then the base footnote; and, with Automatic Backup on, a space and the automatic
    /// sentence last.
    static func backUpFootnote(iCloudAvailable: Bool, automaticBackup: Bool) -> String {
        let signIn = iCloudAvailable ? "" : "Sign into iCloud to back up or restore. "
        let automatic = automaticBackup ? " " + backUpAutomaticSentence : ""
        return signIn + backUpBaseFootnote + automatic
    }

    /// The Health line of the Health and Privacy footnote for an access state; nil while Health is being read.
    static func healthFootnote(_ state: ReadinessAccessState) -> String? {
        switch state {
        case .notConnected: return "Read sleep, HRV, and heart rate for readiness."
        case .connected:    return "Used for readiness."
        case .accessOff:    return HealthCopy.accessOffGuidance
        case .unavailable:  return "Apple Health isn't available on this device."
        case .loading:      return nil
        }
    }

    /// The version line under the last group: "Priority One Workout {version} ({build})", from the bundle's short
    /// version and build number. A missing field reads as an empty string.
    static func versionLine(info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        return "\(AppName.full) \(version) (\(build))"
    }
}
