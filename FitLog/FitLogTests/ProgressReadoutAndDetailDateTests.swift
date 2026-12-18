import XCTest
@testable import FitLog

/// Two display fixes the gate found (2026-10-18), where the text is built:
/// - (ch): the Progress deep view's Added-load readout (pull-up / dip) reads in the LOCKED bodyweight notation —
///   "BW" at 0, "+N", "−N" with the real minus U+2212 — through `SetFormatting`, like every other screen; its
///   delta chip is signed with the real minus too. Other metrics read as a weight, as before.
/// - (bw): the session detail's title and header use HI7's date line, `SessionFormatting.dateLabel(for:)` of the
///   workout's stored day — with the year only outside the phone's current year (HI7, amended 2026-10-18).
@MainActor
final class ProgressReadoutAndDetailDateTests: XCTestCase {

    private let minus = "\u{2212}"

    // MARK: - The Added-load readout

    func testReadout_addedLoad_isTheLockedBodyweightNotation() {
        XCTAssertEqual(ProgressUI.readoutText(0, metric: .addedLoad, unit: "kg"), "BW", "0 added → BW, no unit")
        XCTAssertEqual(ProgressUI.readoutText(30, metric: .addedLoad, unit: "kg"), "+30 kg")
        XCTAssertEqual(ProgressUI.readoutText(-20, metric: .addedLoad, unit: "kg"), "\(minus)20 kg",
                       "assisted reads with the real minus sign")
        XCTAssertFalse(ProgressUI.readoutText(-20, metric: .addedLoad, unit: "kg").contains("-"),
                       "never a hyphen-minus")
        XCTAssertEqual(ProgressUI.readoutText(30, metric: .addedLoad, unit: "lbs"),
                       SetFormatting.unitized(SetFormatting.loadLabel(kg: 30, isBodyweight: true, displayUnit: "lbs"),
                                              displayUnit: "lbs"),
                       "converted to the display unit exactly as SetFormatting does everywhere else")
        XCTAssertEqual(ProgressUI.readoutText(nil, metric: .addedLoad, unit: "kg"), "—")
    }

    func testReadout_otherMetrics_unchanged() {
        for metric in [ProgressMetric.e1RM, .volume, .topSet] {
            XCTAssertEqual(ProgressUI.readoutText(120, metric: metric, unit: "lbs"),
                           UnitConversion.formatWeight(120, unit: "lbs"), "\(metric) reads as a weight, as before")
        }
        XCTAssertEqual(ProgressUI.readoutText(nil, metric: .e1RM, unit: "kg"), "—")
    }

    // MARK: - The delta chip

    func testDeltaChip_signedWithTheRealMinus_noZeroChip() {
        XCTAssertEqual(ProgressUI.deltaText(5, unit: "kg")?.text, "+5 kg")
        XCTAssertEqual(ProgressUI.deltaText(5, unit: "kg")?.up, true)
        XCTAssertEqual(ProgressUI.deltaText(-5, unit: "kg")?.text, "\(minus)5 kg", "a fall reads with the real minus")
        XCTAssertEqual(ProgressUI.deltaText(-5, unit: "kg")?.up, false)
        XCTAssertNil(ProgressUI.deltaText(0, unit: "kg"), "no change → no chip (never '+0')")
        XCTAssertNil(ProgressUI.deltaText(nil, unit: "kg"))
    }

    // MARK: - The session detail's date, and the date line's year rule

    private let utc = TimeZone(identifier: "UTC")!
    private let us = Locale(identifier: "en_US_POSIX")

    /// Noon UTC on a calendar day, so no time zone edge moves it.
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = DateComponents(); c.year = y; c.month = m; c.day = d; c.hour = 12
        var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
        return cal.date(from: c)!
    }

    /// The detail's title and header: HI7's date line, as a FIXED string — never a system date style — made from the
    /// workout's STORED day: each workout's stored day differs from its moment's day on the phone (Asia/Kolkata).
    func testSessionDetailDate_isTheDateLine() throws {
        let iso = ISO8601DateFormatter()
        let kolkata = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        let enUS = Locale(identifier: "en_US")
        let now = try XCTUnwrap(iso.date(from: "2026-12-18T12:00:00Z"))
        func workout(_ dayKey: String, _ moment: String) throws -> WorkoutSession {
            let start = try XCTUnwrap(iso.date(from: moment))
            return WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600), dayKey: dayKey,
                                  status: "finished", lastInteractionAt: start)
        }
        let thisYear = try workout("2026-11-27", "2026-11-28T00:00:00Z")
        let lastYear = try workout("2025-10-17", "2025-10-18T00:00:00Z")
        XCTAssertEqual(SessionDetailView.dateLine(for: thisYear, now: now, timeZone: kolkata, locale: enUS),
                       "Fri · Nov 27", "this year: weekday · month day of the stored day, no year")
        XCTAssertEqual(SessionDetailView.dateLine(for: lastYear, now: now, timeZone: kolkata, locale: enUS),
                       "Fri · Oct 17, 2025", "another year: the stored day with the year added")
    }

    /// HI7 (amended 2026-10-18): the year appears ONLY when the date is not in the current year.
    func testDateLabel_yearOnlyOutsideTheCurrentYear() {
        let now = day(2026, 10, 18)
        func label(_ date: Date) -> String {
            SessionFormatting.dateLabel(date, timeZone: utc, locale: us, now: now)
        }
        XCTAssertEqual(label(day(2026, 1, 1)), "Thu · Jan 1", "the first day of this year — no year")
        XCTAssertEqual(label(day(2026, 12, 31)), "Thu · Dec 31", "the last day of this year — no year")
        XCTAssertEqual(label(day(2025, 12, 31)), "Wed · Dec 31, 2025", "last year — with the year")
        XCTAssertEqual(label(day(2027, 1, 1)), "Fri · Jan 1, 2027", "next year — with the year")
    }

    /// "This year" is the year of `now` IN THE GIVEN TIME ZONE: on New Year's Eve in New York (already Jan 1 in UTC),
    /// a workout that evening is this year's.
    func testDateLabel_currentYearIsDecidedInTheTimeZone() {
        let ny = TimeZone(identifier: "America/New_York")!
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 31; c.hour = 22
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ny
        let evening = cal.date(from: c)!
        XCTAssertEqual(SessionFormatting.dateLabel(evening, timeZone: ny, locale: us, now: evening.addingTimeInterval(1800)),
                       "Thu · Dec 31", "same local year — no year, though UTC has moved to 2027")
    }
}
