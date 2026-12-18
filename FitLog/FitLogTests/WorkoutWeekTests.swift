import XCTest
import SwiftData
@testable import FitLog

/// The weeks read the WORKOUT'S DAY — its stored day — never `startedAt` (docs/features/history.md "The weeks"):
/// History's group title (`HistoryView.weekBucketTitle(for:now:calendar:locale:)`), Today's "N workouts this week"
/// (`TodayView.workoutsThisWeekCount`) and its working-set count (`WorkoutRepository.workingSetsThisWeek`). A week is
/// seven days beginning on the calendar's first weekday; "This Week" holds the phone's day of now, "Last Week" the
/// seven days before; a day after this week is in neither. Each workout's moment lands on a different day in the
/// phone's zone than its stored day, so a rule read from `startedAt` gives another answer.
@MainActor
final class WorkoutWeekTests: XCTestCase {

    private let us = Locale(identifier: "en_US")

    private func moment(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text), "bad ISO literal \(text)")
    }

    /// A Gregorian calendar on `zone`, its week beginning on `firstWeekday` (1 = Sunday, 2 = Monday).
    private func calendar(_ zone: String, firstWeekday: Int = 1) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone), "unknown zone \(zone)")
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    /// A workout stored on `stored` whose moment is `startedAt`; a finished one ends an hour later.
    private func workout(stored: String, startedAt: String, status: String = "finished") throws -> WorkoutSession {
        let start = try moment(startedAt)
        return WorkoutSession(startedAt: start,
                              finishedAt: status == "finished" ? start.addingTimeInterval(3600) : nil,
                              dayKey: stored, status: status, lastInteractionAt: start)
    }

    // MARK: - P8: History's group title is the stored day's week

    func testHistoryGroup_isTheStoredDaysWeek_eastWestAheadMonthAndFirstWeekday() throws {
        // East: Friday 18 December in Kolkata; the week is Sun 13 – Sat 19.
        let kolkata = try calendar("Asia/Kolkata"), kolkataNow = try moment("2026-12-18T06:30:00Z")
        let east = try workout(stored: "2026-12-12", startedAt: "2026-12-13T00:00:00Z")
        XCTAssertEqual(HistoryView.weekBucketTitle(for: east, now: kolkataNow, calendar: kolkata, locale: us),
                       "Last Week", "stored Saturday 12 Dec is last week; from the moment (Sun 13 in Kolkata): This Week")

        // West: Friday 18 December in Los Angeles; the week is Sun 13 – Sat 19.
        let la = try calendar("America/Los_Angeles"), laNow = try moment("2026-12-18T20:00:00Z")
        let west = try workout(stored: "2026-12-13", startedAt: "2026-12-13T00:30:00Z")
        XCTAssertEqual(HistoryView.weekBucketTitle(for: west, now: laNow, calendar: la, locale: us),
                       "This Week", "stored Sunday 13 Dec is this week; from the moment (Sat 12 in LA): Last Week")

        // Ahead: 8 PM on Saturday the 19th in Los Angeles; a workout stored Sunday the 20th is after this week.
        let laSaturdayNight = try moment("2026-12-20T04:00:00Z")
        let ahead = try workout(stored: "2026-12-20", startedAt: "2026-12-20T03:30:00Z")
        XCTAssertEqual(HistoryView.weekBucketTitle(for: ahead, now: laSaturdayNight, calendar: la, locale: us),
                       "December 2026", "a day after this week stands under its month; from the moment: This Week")

        // Month: stored 1 November; its moment is 31 October in Los Angeles.
        let month = try workout(stored: "2026-11-01", startedAt: "2026-11-01T00:30:00Z")
        XCTAssertEqual(HistoryView.weekBucketTitle(for: month, now: laNow, calendar: la, locale: us),
                       "November 2026", "the stored day's month; from the moment (31 Oct in LA): October 2026")

        // First weekday Monday: the week holding Friday 18 December is Mon 14 – Sun 20.
        let monday = try calendar("Asia/Kolkata", firstWeekday: 2)
        let sunday13 = try workout(stored: "2026-12-13", startedAt: "2026-12-13T06:00:00Z")
        XCTAssertEqual(HistoryView.weekBucketTitle(for: sunday13, now: kolkataNow, calendar: monday, locale: us),
                       "Last Week", "with Monday first, Sunday 13 Dec is last week; a Sunday-first week: This Week")
        let monday14 = try workout(stored: "2026-12-14", startedAt: "2026-12-14T06:00:00Z")
        XCTAssertEqual(HistoryView.weekBucketTitle(for: monday14, now: kolkataNow, calendar: monday, locale: us),
                       "This Week", "with Monday first, Monday 14 Dec begins this week")
    }

    // MARK: - P9: Today's count of workouts this week counts by the stored day

    func testTodayWeekCount_countsByTheStoredDay() throws {
        let kolkata = try calendar("Asia/Kolkata"), la = try calendar("America/Los_Angeles")

        let east = try workout(stored: "2026-12-12", startedAt: "2026-12-13T00:00:00Z")
        XCTAssertEqual(TodayView.workoutsThisWeekCount([east], now: try moment("2026-12-18T06:30:00Z"),
                                                       calendar: kolkata),
                       0, "stored 12 Dec is last week; from the moment (13 Dec in Kolkata) it would count 1")

        let west = try workout(stored: "2026-12-13", startedAt: "2026-12-13T00:30:00Z")
        let active = try workout(stored: "2026-12-18", startedAt: "2026-12-18T19:00:00Z", status: "active")
        XCTAssertEqual(TodayView.workoutsThisWeekCount([west, active], now: try moment("2026-12-18T20:00:00Z"),
                                                       calendar: la),
                       1, "stored 13 Dec is this week (from the moment, 12 Dec in LA: 0); the active workout never counts")

        let ahead = try workout(stored: "2026-12-20", startedAt: "2026-12-20T03:30:00Z")
        XCTAssertEqual(TodayView.workoutsThisWeekCount([ahead], now: try moment("2026-12-20T04:00:00Z"),
                                                       calendar: la),
                       0, "stored 20 Dec is after this week; from the moment (19 Dec in LA) it would count 1")
    }

    // MARK: - P10: the working sets of this week count by the stored day

    func testWorkingSetsThisWeek_countsByTheStoredDay() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let repo = WorkoutRepository(context: context)
        let flat = "bench_press|angle=flat|equipment=barbell"

        func addSets(_ sessionID: UUID, working: Int, warmups: Int = 0) {
            for i in 0..<working {
                context.insert(WorkoutSet(sessionID: sessionID, exerciseID: "bench_press", variationKey: flat,
                                          externalLoadKg: 100, reps: 5, orderIndex: i + 1, setKind: "working"))
            }
            for i in 0..<warmups {
                context.insert(WorkoutSet(sessionID: sessionID, exerciseID: "bench_press", variationKey: flat,
                                          externalLoadKg: 40, reps: 10, orderIndex: 100 + i, setKind: "warmup"))
            }
        }

        // A: stored Saturday 12 Dec (last week), its moment Sunday 13 Dec in Kolkata (this week) — 3 working sets.
        let a = try workout(stored: "2026-12-12", startedAt: "2026-12-13T00:00:00Z")
        // B: stored Monday 14 Dec, this week — 2 working sets and 1 warm-up.
        let b = try workout(stored: "2026-12-14", startedAt: "2026-12-14T06:00:00Z")
        // An active workout stored Tuesday 15 Dec — 1 working set, never counted.
        let active = try workout(stored: "2026-12-15", startedAt: "2026-12-15T06:00:00Z", status: "active")
        for session in [a, b, active] { context.insert(session) }
        addSets(a.id, working: 3)
        addSets(b.id, working: 2, warmups: 1)
        addSets(active.id, working: 1)
        try context.save()

        XCTAssertEqual(try repo.workingSetsThisWeek(now: try moment("2026-12-18T06:30:00Z"),
                                                    calendar: try calendar("Asia/Kolkata")),
                       2, "only B's working sets; scoped by startedAt it would be 5 (A's 3 + B's 2)")
    }
}
