import XCTest
@testable import FitLog

/// The automatic iCloud backup's decision, `AutoBackupSchedule` (docs/features/settings-export.md, "iCloud backup and
/// restore" → "The automatic schedule"): the due rule (`isDue`) and the run conditions (`shouldBackUp`). Pure — a fixed
/// clock and a gregorian calendar in "Asia/Kathmandu" (UTC+5:45, no daylight saving), so a rule that counted 24-hour
/// spans instead of calendar days, or days in another time zone, gives a different answer at the day boundaries used
/// here. No store, no UserDefaults, no iCloud.
final class AutoBackupScheduleTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Helpers

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
        return calendar
    }()

    /// `daysBefore` days before 2026-03-10 at `hour`:`minute`, in the test's calendar.
    private func date(daysBefore: Int, hour: Int, minute: Int) -> Date {
        let today = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let day = calendar.date(byAdding: .day, value: -daysBefore, to: today)!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    /// Noon today (2026-03-10).
    private var noon: Date { date(daysBefore: 0, hour: 12, minute: 0) }

    private enum Kind: CaseIterable { case uploaded, uploading, waiting }

    private func copy(_ kind: Kind, madeAt: Date) -> ICloudCopy {
        switch kind {
        case .uploaded:
            return .present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: nil, failure: nil,
                                               madeAt: madeAt))
        case .uploading:
            return .present(ICloudUploadStatus(isUploaded: false, isUploading: true, percentUploaded: 40, failure: nil,
                                               madeAt: madeAt))
        case .waiting:
            return .present(ICloudUploadStatus(isUploaded: false, isUploading: false, percentUploaded: nil, failure: nil,
                                               madeAt: madeAt))
        }
    }

    private func isDue(now: Date, copy: ICloudCopy, failure: ICloudBackupFailure? = nil, lastAttemptDay: String? = nil,
                       frequencyDays: Int = 30) -> Bool {
        AutoBackupSchedule.isDue(now: now, calendar: calendar, copy: copy, rememberedFailure: failure,
                                 lastAttemptDay: lastAttemptDay, frequencyDays: frequencyDays)
    }

    // MARK: - P4: the due rule

    func testDueRule_noCopy_aCopyByCalendarDays_aRememberedFailureOncePerDay_andUnavailable() {
        // The day key is the date's day in the given calendar: 00:01 on 2026-03-10 in Kathmandu is still 2026-03-09 in
        // UTC, and the key must read the 10th, zero-padded.
        XCTAssertEqual(AutoBackupSchedule.dayKey(for: date(daysBefore: 0, hour: 0, minute: 1), calendar: calendar),
                       "2026-03-10", "the day key is the calendar's day, zero-padded")
        XCTAssertEqual(AutoBackupSchedule.dayKey(for: date(daysBefore: 1, hour: 23, minute: 59), calendar: calendar),
                       "2026-03-09", "yesterday's key")

        // No copy, no failure → due.
        XCTAssertTrue(isDue(now: noon, copy: .absent), "no copy → due")

        // A copy, by calendar days, for each frequency and each kind of present copy.
        for days in [1, 7, 14, 30] {
            for kind in Kind.allCases {
                let earlyNow = date(daysBefore: 0, hour: 0, minute: 1)
                let lateMade = date(daysBefore: days, hour: 23, minute: 59)
                XCTAssertTrue(isDue(now: earlyNow, copy: copy(kind, madeAt: lateMade), frequencyDays: days),
                              "\(kind) copy made at 23:59 \(days) day(s) before today, now 00:01 → due (N = \(days))")

                let lateNow = date(daysBefore: 0, hour: 23, minute: 59)
                let earlyMade = date(daysBefore: days - 1, hour: 0, minute: 1)
                XCTAssertFalse(isDue(now: lateNow, copy: copy(kind, madeAt: earlyMade), frequencyDays: days),
                               "\(kind) copy made at 00:01 \(days - 1) day(s) before today, now 23:59 → not due "
                               + "(N = \(days))")
            }
        }

        // A remembered failure → due again at most once per calendar day, whatever the copy.
        let failures: [ICloudBackupFailure] = [.iCloudFull, .upload, .couldNotBackUp]
        for failure in failures {
            let old = copy(.uploaded, madeAt: date(daysBefore: 100, hour: 12, minute: 0))
            XCTAssertFalse(isDue(now: noon, copy: old, failure: failure, lastAttemptDay: "2026-03-10"),
                           "\(failure), attempted today, a copy made 100 days ago → not due")
            XCTAssertFalse(isDue(now: noon, copy: .absent, failure: failure, lastAttemptDay: "2026-03-10"),
                           "\(failure), attempted today, no copy → not due")

            let today = copy(.uploaded, madeAt: date(daysBefore: 0, hour: 9, minute: 0))
            XCTAssertTrue(isDue(now: noon, copy: today, failure: failure, lastAttemptDay: nil),
                          "\(failure), never attempted, a copy made today → due")
            XCTAssertTrue(isDue(now: noon, copy: today, failure: failure, lastAttemptDay: "2026-03-09"),
                          "\(failure), attempted yesterday, a copy made today → due")
        }

        // iCloud gave no usable answer → not due.
        XCTAssertFalse(isDue(now: noon, copy: .unavailable), "unavailable, no failure → not due")
        XCTAssertFalse(isDue(now: noon, copy: .unavailable, failure: .couldNotBackUp, lastAttemptDay: nil),
                       "unavailable, a remembered failure and no attempt today → not due")
    }

    // MARK: - P5: the run conditions

    private func baseline() -> AutoBackupSchedule.Inputs {
        AutoBackupSchedule.Inputs(now: noon, calendar: calendar, copy: .absent, rememberedFailure: nil,
                                  lastAttemptDay: nil, frequencyDays: 30, switchOn: true, signedIn: true,
                                  workoutInProgress: false, backupRunning: false, restoreInProgress: false,
                                  holdsAWorkout: true)
    }

    func testRunConditions_dueButEachConditionAloneStartsNoBackup() {
        XCTAssertTrue(AutoBackupSchedule.shouldBackUp(baseline()),
                      "the baseline — switch on, signed in, no workout in progress, no backup running, a workout held, "
                      + "no copy — backs up")

        var inputs = baseline()
        inputs.switchOn = false
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "the switch off → no backup")

        inputs = baseline()
        inputs.signedIn = false
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "signed out → no backup")

        inputs = baseline()
        inputs.workoutInProgress = true
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "a workout in progress → no backup")

        inputs = baseline()
        inputs.backupRunning = true
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "a backup already running → no backup")

        inputs = baseline()
        inputs.restoreInProgress = true
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "a Restore from iCloud in progress → no backup")

        inputs = baseline()
        inputs.holdsAWorkout = false
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "no workout in the store → no backup")

        inputs = baseline()
        inputs.copy = copy(.uploaded, madeAt: date(daysBefore: 0, hour: 9, minute: 0))
        XCTAssertFalse(AutoBackupSchedule.shouldBackUp(inputs), "a copy made today (not due) → no backup")
    }
}
