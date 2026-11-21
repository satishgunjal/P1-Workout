import Foundation

/// The automatic iCloud backup's decision (docs/features/settings-export.md, "iCloud backup and restore" → "The
/// automatic schedule"): when a backup is due, and whether one starts now. PURE — no store, no UserDefaults, no clock of
/// its own: every fact arrives in `Inputs`, so every rule is unit-tested with a fixed clock and calendar, without iCloud.
/// The trigger (`AutoBackupTrigger`) gathers the inputs and asks `shouldBackUp`; the decision is this function's alone.
nonisolated enum AutoBackupSchedule {

    /// Everything the decision depends on.
    nonisolated struct Inputs {
        var now: Date
        var calendar: Calendar
        /// The iCloud copy, as one reading of the row model's seam gives it.
        var copy: ICloudCopy
        /// The row model's remembered failure, if any.
        var rememberedFailure: ICloudBackupFailure?
        /// The day of the last automatic attempt (`dayKey`), or nil when none was made.
        var lastAttemptDay: String?
        /// The chosen interval in days: 1, 7, 14 or 30.
        var frequencyDays: Int
        /// The Automatic Backup switch.
        var switchOn: Bool
        /// iCloud is signed in.
        var signedIn: Bool
        /// A workout session with status "active" exists.
        var workoutInProgress: Bool
        /// A backup is being built or written.
        var backupRunning: Bool
        /// A Restore from iCloud is being confirmed, downloading or running.
        var restoreInProgress: Bool
        /// The store holds at least one workout session, finished or not (the empty-FitLog guard).
        var holdsAWorkout: Bool
    }

    /// True only when ALL hold: the switch is on, iCloud is signed in, no workout is in progress, no backup is running,
    /// no Restore from iCloud is in progress, FitLog holds a workout, and a backup is due (`isDue`).
    static func shouldBackUp(_ inputs: Inputs) -> Bool {
        guard inputs.switchOn, inputs.signedIn, !inputs.workoutInProgress, !inputs.backupRunning,
              !inputs.restoreInProgress, inputs.holdsAWorkout else { return false }
        return isDue(now: inputs.now, calendar: inputs.calendar, copy: inputs.copy,
                     rememberedFailure: inputs.rememberedFailure, lastAttemptDay: inputs.lastAttemptDay,
                     frequencyDays: inputs.frequencyDays)
    }

    /// Whether a backup is due, in this order:
    /// 1. iCloud gave no usable answer (`.unavailable`) → not due, also with a remembered failure;
    /// 2. a remembered failure (any of the three) → due exactly when no automatic attempt was made today
    ///    (`lastAttemptDay` is not today's `dayKey`; nil is not today), whatever the copy;
    /// 3. no copy → due;
    /// 4. a copy → due exactly when its own date (`madeAt`) is `frequencyDays` or more CALENDAR days before today, in
    ///    `calendar`. Its upload flags and its own failure play no part: a copy still waiting for internet counts as done,
    ///    by the date it was made.
    static func isDue(now: Date, calendar: Calendar, copy: ICloudCopy, rememberedFailure: ICloudBackupFailure?,
                      lastAttemptDay: String?, frequencyDays: Int) -> Bool {
        if copy == .unavailable { return false }
        if rememberedFailure != nil {
            return lastAttemptDay != dayKey(for: now, calendar: calendar)
        }
        switch copy {
        case .unavailable:
            return false
        case .absent:
            return true
        case .present(let status):
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: status.madeAt),
                                               to: calendar.startOfDay(for: now)).day ?? 0
            return days >= frequencyDays
        }
    }

    /// "yyyy-MM-dd" from the date's year, month and day in `calendar`, zero-padded (e.g. "2026-03-09").
    static func dayKey(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
