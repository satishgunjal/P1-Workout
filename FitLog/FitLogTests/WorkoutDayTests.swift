import XCTest
@testable import FitLog

/// A workout's date line is made from its STORED DAY (`WorkoutSession.dayKey`), never from `startedAt` in the phone's
/// zone of now (docs/features/history.md HI7, "One title formatter on every surface"): `WorkoutDay` reads the stored
/// day as plain numbers, falls back to the moment's day in the phone's zone only when the stored day is unreadable,
/// and `SessionFormatting.dateLabel(for:)` adds the year only when the day's year is not the phone's year of now.
/// Pure: the locale en_US, dates from ISO-8601 UTC literals, the clock in December 2026 unless a test says otherwise.
@MainActor
final class WorkoutDayTests: XCTestCase {

    private let us = Locale(identifier: "en_US")
    private let december2026 = "2026-12-18T12:00:00Z"

    private func moment(_ iso: String, file: StaticString = #filePath, line: UInt = #line) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso), "bad ISO literal \(iso)", file: file, line: line)
    }

    private func zone(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws -> TimeZone {
        try XCTUnwrap(TimeZone(identifier: identifier), "unknown zone \(identifier)", file: file, line: line)
    }

    /// The date line of a workout stored `dayKey` that started at `startedAt`, with the phone on `zone` at `clock`.
    private func line(_ dayKey: String, startedAt: String, zone identifier: String,
                      clock: String? = nil) throws -> String {
        let tz = try zone(identifier)
        let day = WorkoutDay(dayKey: dayKey, startedAt: try moment(startedAt), timeZone: tz)
        return SessionFormatting.dateLabel(for: day, now: try moment(clock ?? december2026), timeZone: tz, locale: us)
    }

    // MARK: - P1: the stored day, east, west and near midnight

    func testDateLine_isTheStoredDay_eastWestAndNearMidnight() throws {
        XCTAssertEqual(try line("2026-11-27", startedAt: "2026-11-28T00:00:00Z", zone: "Asia/Kolkata"), "Fri · Nov 27",
                       "east: the moment's day in Kolkata is Saturday the 28th — the line is the stored Friday")
        XCTAssertEqual(try line("2026-07-17", startedAt: "2026-07-17T00:30:00Z", zone: "America/Los_Angeles"),
                       "Fri · Jul 17", "west: the moment's day in Los Angeles is the 16th — the line is the stored 17th")
        XCTAssertEqual(try line("2026-07-16", startedAt: "2026-07-17T03:50:00Z", zone: "Asia/Kolkata"), "Thu · Jul 16",
                       "near midnight: 11:50 PM in New York, the stored 16th — never the 17th of UTC or Kolkata")
        for identifier in ["Pacific/Kiritimati", "Pacific/Pago_Pago", "UTC", "Asia/Kolkata", "America/Los_Angeles"] {
            XCTAssertEqual(try line("2026-11-27", startedAt: "2026-11-28T00:00:00Z", zone: identifier), "Fri · Nov 27",
                           "the stored day is never shifted by the phone's zone — \(identifier)")
        }
    }

    // MARK: - P2: the year against the phone's today

    func testDateLine_yearIsTheStoredDaysAgainstThePhonesToday() throws {
        XCTAssertEqual(try line("2025-10-17", startedAt: "2026-03-01T12:00:00Z", zone: "Asia/Kolkata"),
                       "Fri · Oct 17, 2025", "the stored day's year, not the moment's (2026): another year → the year")
        XCTAssertEqual(try line("2026-12-31", startedAt: "2026-12-31T15:00:00Z", zone: "America/New_York",
                                clock: "2026-12-31T17:00:00Z"),
                       "Thu · Dec 31", "the phone's today is 31 December 2026 in New York — this year, no year")
        XCTAssertEqual(try line("2026-12-31", startedAt: "2026-12-31T15:00:00Z", zone: "Asia/Kolkata",
                                clock: "2026-12-31T19:00:00Z"),
                       "Thu · Dec 31, 2026", "already 1 January 2027 in Kolkata (UTC is still 2026) — the year is added")
    }

    // MARK: - P3: an unreadable stored day falls back to the moment's day

    func testDateLine_unreadableStoredDay_fallsBackToTheMomentsDay() throws {
        for raw in ["", "2026-11", "27/11/2026", "2026-02-30", "2026-13-01"] {
            let kolkata = try line(raw, startedAt: "2026-11-28T00:00:00Z", zone: "Asia/Kolkata")
            let newYork = try line(raw, startedAt: "2026-11-28T00:00:00Z", zone: "America/New_York")
            XCTAssertEqual(kolkata, "Sat · Nov 28", "\"\(raw)\" → the moment's day in Kolkata")
            XCTAssertEqual(newYork, "Fri · Nov 27", "\"\(raw)\" → the moment's day in New York")
            for text in [kolkata, newYork] {
                XCTAssertFalse(text.isEmpty, "\"\(raw)\" never gives an empty line")
                if !raw.isEmpty {
                    XCTAssertFalse(text.contains(raw), "\"\(raw)\" never stands raw on the line — got \(text)")
                }
                XCTAssertFalse(text.contains("Mar"), "\"\(raw)\" is never read as a day in March — got \(text)")
            }
        }
    }

    // MARK: - Reading the stored day

    func testStoredDay_readableOnlyWhenExactAndReal() {
        XCTAssertEqual(WorkoutDay.stored("2026-11-27"), WorkoutDay(year: 2026, month: 11, day: 27))
        for raw in ["", "2026-11", "27/11/2026", "2026-02-30", "2026-13-01", "2026-1-01", " 2026-11-27",
                    "2026-11-27T00"] {
            XCTAssertNil(WorkoutDay.stored(raw), "\"\(raw)\" is unreadable")
        }
        XCTAssertEqual(WorkoutDay.stored("2028-02-29"), WorkoutDay(year: 2028, month: 2, day: 29), "a leap day is real")
        XCTAssertNil(WorkoutDay.stored("2026-02-29"), "2026 is no leap year — never read as 1 March")
    }

    // MARK: - The phone's day of now

    func testToday_isThePhonesDayOfNow() throws {
        XCTAssertEqual(WorkoutDay.today(now: try moment("2026-12-31T19:00:00Z"), timeZone: try zone("Asia/Kolkata")),
                       WorkoutDay(year: 2027, month: 1, day: 1), "already 1 January 2027 in Kolkata")
        XCTAssertEqual(WorkoutDay.today(now: try moment("2026-12-31T17:00:00Z"), timeZone: try zone("America/New_York")),
                       WorkoutDay(year: 2026, month: 12, day: 31), "still 31 December 2026 in New York")
    }
}
