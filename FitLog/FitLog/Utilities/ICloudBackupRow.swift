import Foundation

/// The Back Up to iCloud row's states and texts (docs/features/settings-export.md, "The Settings screen" → the Backup and
/// Restore screen) — pure functions, without a view, a store or UserDefaults, so a unit test can call each one
/// (`ICloudBackupRowTests`). `ICloudBackupRowModel` holds the state; `SettingsICloudBackUpRow` draws it.
nonisolated enum ICloudBackupRow {

    nonisolated enum State: Equatable {
        /// No status line: iCloud is not available (signed out, no container, or no usable answer from iOS).
        case hidden
        /// The backup is being built and written.
        case preparing
        /// iOS reports the copy uploading; the whole-number percentage when iOS gives one.
        case uploading(percent: Int?)
        /// The tick, for about 3 seconds after this model's backup is fully uploaded, with the fully uploaded copy's own
        /// date — the date of the reading that started the tick. The status line reads "Backed up" whatever the date;
        /// the main screen's Backup and Restore row shows the date (`SettingsRowValues.backup`).
        case backedUp(Date)
        /// A fully uploaded copy, with the copy's own date.
        case lastBackedUp(Date)
        /// A copy that is not fully uploaded and not uploading (no internet included).
        case waiting
        /// No copy in iCloud.
        case notBackedUp
        /// A failure, shown in orange until the next backup starts — an upload failure also until iOS reports the copy
        /// fully uploaded.
        case failed(ICloudBackupFailure)
    }

    /// The row's state for a reading of the iCloud copy. A present copy, in this order: fully uploaded → its date; a
    /// failure → the failure; uploading → the percentage rounded to a whole number (nil when iOS gave none); otherwise
    /// waiting.
    static func state(for copy: ICloudCopy) -> State {
        switch copy {
        case .unavailable:
            return .hidden
        case .absent:
            return .notBackedUp
        case .present(let status):
            if status.isUploaded { return .lastBackedUp(status.madeAt) }
            if let failure = status.failure { return .failed(failure) }
            if status.isUploading { return .uploading(percent: status.percentUploaded.map { Int($0.rounded()) }) }
            return .waiting
        }
    }

    /// The status line under the row's name; nil (no line) when hidden. A date reads "Today at {time}" on `now`'s day,
    /// "Yesterday at {time}" on the day before, otherwise "{date} at {time}" — {time} in the locale's short time style,
    /// {date} in its medium date style, both in `calendar` and its time zone. The tick reads "Backed up" whatever its
    /// date.
    static func text(for state: State, now: Date, calendar: Calendar, locale: Locale) -> String? {
        switch state {
        case .hidden:
            return nil
        case .preparing:
            return "Preparing…"
        case .uploading(let percent):
            guard let percent else { return "Uploading…" }
            return "Uploading… \(percent)%"
        case .backedUp:
            return "Backed up"
        case .lastBackedUp(let date):
            let time = formatter(date: .none, time: .short, calendar: calendar, locale: locale).string(from: date)
            if calendar.isDate(date, inSameDayAs: now) { return "Last backed up: Today at \(time)" }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
               calendar.isDate(date, inSameDayAs: yesterday) {
                return "Last backed up: Yesterday at \(time)"
            }
            let day = formatter(date: .medium, time: .none, calendar: calendar, locale: locale).string(from: date)
            return "Last backed up: \(day) at \(time)"
        case .waiting:
            return "Waiting to upload"
        case .notBackedUp:
            return "Not backed up yet"
        case .failed(.iCloudFull):
            return "iCloud is full — the backup couldn't upload. Free up space, or use Export a Backup File."
        case .failed(.upload):
            return "The backup couldn't upload. Please try again later."
        case .failed(.couldNotBackUp):
            return "Couldn't back up — please try again."
        }
    }

    /// The tick's VoiceOver label.
    static let tickLabel = "Backed up"

    /// The progress bar's VoiceOver label — "Uploading, 40 percent".
    static func progressLabel(percent: Int) -> String {
        "Uploading, \(percent) percent"
    }

    private static func formatter(date: DateFormatter.Style, time: DateFormatter.Style, calendar: Calendar,
                                  locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = date
        formatter.timeStyle = time
        return formatter
    }
}
