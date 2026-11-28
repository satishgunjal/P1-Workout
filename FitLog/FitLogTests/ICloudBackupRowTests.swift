import XCTest
@testable import FitLog

/// The Back Up to iCloud row's states, texts and VoiceOver labels, `ICloudBackupRow` (docs/features/settings-export.md,
/// "iCloud backup and restore" → "Back up"). Pure functions: no UserDefaults, no store and no iCloud are touched. Fixed
/// dates, a fixed locale, calendar and time zone; every value is compared exactly.
@MainActor
final class ICloudBackupRowTests: XCTestCase {

    private let madeAt = Date(timeIntervalSince1970: 1_300_000_000)

    private func present(uploaded: Bool = false, uploading: Bool = false, percent: Double? = nil,
                         failure: ICloudBackupFailure? = nil) -> ICloudCopy {
        .present(ICloudUploadStatus(isUploaded: uploaded, isUploading: uploading, percentUploaded: percent,
                                    failure: failure, madeAt: madeAt))
    }

    func testState_followsTheICloudCopy_stateByState() {
        XCTAssertEqual(ICloudBackupRow.state(for: .unavailable), .unavailable)
        XCTAssertEqual(ICloudBackupRow.state(for: .absent), .notBackedUp)
        XCTAssertEqual(ICloudBackupRow.state(for: present()), .waiting)
        XCTAssertEqual(ICloudBackupRow.state(for: present(uploading: true)), .uploading(percent: nil))
        XCTAssertEqual(ICloudBackupRow.state(for: present(uploading: true, percent: 40.0)), .uploading(percent: 40))
        XCTAssertEqual(ICloudBackupRow.state(for: present(uploading: true, percent: 39.6)), .uploading(percent: 40))
        XCTAssertEqual(ICloudBackupRow.state(for: present(uploaded: true)), .lastBackedUp(madeAt))
        XCTAssertEqual(ICloudBackupRow.state(for: present(failure: .iCloudFull)), .failed(.iCloudFull))
        XCTAssertEqual(ICloudBackupRow.state(for: present(failure: .upload)), .failed(.upload))
        XCTAssertEqual(ICloudBackupRow.state(for: present(uploading: true, percent: 40, failure: .upload)),
                       .failed(.upload), "a failure reported while uploading → the failure")
    }

    func testText_eachState_wordForWord_todayYesterdayAndEarlier() throws {
        let locale = Locale(identifier: "en_US")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        func date(_ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2011, month: 3, day: day, hour: hour, minute: minute)))
        }
        let now = try date(15, 18, 30)
        let today = try date(15, 9, 41)
        let yesterday = try date(14, 9, 41)
        let earlier = try date(10, 9, 41)

        // The expected pieces, from the test's own formatters on the same locale, calendar and time zone (the short
        // time style's space before AM is not an ASCII space).
        func formatter(date: DateFormatter.Style, time: DateFormatter.Style) -> DateFormatter {
            let f = DateFormatter()
            f.locale = locale
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.dateStyle = date
            f.timeStyle = time
            return f
        }
        let time = formatter(date: .none, time: .short)
        let day = formatter(date: .medium, time: .none)
        XCTAssertTrue(time.string(from: today).contains("9:41"), "the time piece is 9:41 — got '\(time.string(from: today))'")
        XCTAssertTrue(time.string(from: earlier).contains("9:41"))

        func text(_ state: ICloudBackupRow.State) -> String? {
            ICloudBackupRow.text(for: state, now: now, calendar: calendar, locale: locale)
        }
        XCTAssertNil(text(.checking), "before the first reading: no status line")
        XCTAssertNil(text(.iCloudOff), "iCloud not available: no status line")
        XCTAssertNil(text(.unavailable), "no usable answer: no status line")
        XCTAssertEqual(text(.preparing), "Preparing…")
        XCTAssertEqual(text(.uploading(percent: nil)), "Uploading…")
        XCTAssertEqual(text(.uploading(percent: 40)), "Uploading… 40%")
        XCTAssertEqual(text(.backedUp(today)), "Backed up")
        XCTAssertEqual(text(.backedUp(yesterday)), "Backed up", "the tick reads Backed up whatever its date")
        XCTAssertEqual(text(.backedUp(earlier)), "Backed up", "the tick reads Backed up whatever its date")
        XCTAssertEqual(text(.lastBackedUp(today)), "Last backed up: Today at \(time.string(from: today))")
        XCTAssertEqual(text(.lastBackedUp(yesterday)), "Last backed up: Yesterday at \(time.string(from: yesterday))")
        XCTAssertEqual(text(.lastBackedUp(earlier)),
                       "Last backed up: \(day.string(from: earlier)) at \(time.string(from: earlier))")
        XCTAssertEqual(day.string(from: earlier), "Mar 10, 2011", "the medium date style in en_US")
        XCTAssertEqual(text(.waiting), "Waiting to upload")
        XCTAssertEqual(text(.notBackedUp), "Not backed up yet")
        XCTAssertEqual(text(.failed(.iCloudFull)),
                       "iCloud is full — the backup couldn't upload. Free up space, or use Export a Backup File.")
        XCTAssertEqual(text(.failed(.upload)), "The backup couldn't upload. Please try again later.")
        XCTAssertEqual(text(.failed(.couldNotBackUp)), "Couldn't back up — please try again.")
    }

    func testVoiceOverLabels_theTickAndTheProgressBar() {
        XCTAssertEqual(ICloudBackupRow.tickLabel, "Backed up")
        XCTAssertEqual(ICloudBackupRow.progressLabel(percent: 40), "Uploading, 40 percent")
    }
}
