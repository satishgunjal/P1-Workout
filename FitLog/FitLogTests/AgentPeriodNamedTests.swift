import XCTest
import SwiftData
@testable import FitLog

/// Coach's periods (decisions 11–13): `get_training_summary`, `get_noted_sessions` and `get_variation_trend` read a
/// named `range` — a calendar or a rolling period counted from the phone's day of now — or `from` and `to`, both days
/// included; with neither, last_90_days. Every `data` result says which days it used (`period`). An unknown value, a
/// date not written yyyy-MM-dd, or a mix of the two forms is REFUSED with an exact line, never read as a default.
/// The clock is Tuesday 2026-12-29 12:00 local and the calendar Gregorian in the machine's zone, first weekday Sunday
/// unless a test says otherwise. Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class AgentPeriodNamedTests: XCTestCase {

    private var now: Date { PeriodFixture.moment(2026, 12, 29, 12) }

    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func call(_ ctx: ModelContext, _ name: String, _ args: String,
                      firstWeekday: Int = 1) async throws -> [String: Any] {
        let fixedNow = now
        let registry = AgentToolRegistry(context: ctx, now: { fixedNow }, calendar: calendar(firstWeekday: firstWeekday),
                                         displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let json = try await registry.execute(name: name, argumentsJSON: args)
        return (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    /// A finished workout on the stored day `y-m-d`, 10:00 to 11:00, holding one bench working set (100 × 5).
    @discardableResult
    private func workout(_ ctx: ModelContext, _ dayKey: String, _ y: Int, _ m: Int, _ d: Int,
                         note: String? = nil) -> UUID {
        let session = WorkoutSession(startedAt: PeriodFixture.moment(y, m, d, 10),
                                     finishedAt: PeriodFixture.moment(y, m, d, 11), dayKey: dayKey,
                                     status: "finished", lastInteractionAt: PeriodFixture.moment(y, m, d, 11),
                                     note: note, bodyweightKg: 80)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: PeriodFixture.benchKey,
                              externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working",
                              loggedAt: PeriodFixture.moment(y, m, d, 10, 5), loadMode: LoadMode.external.rawValue))
        return session.id
    }

    /// The four-workout store of P12: 2025-06-15, 2026-11-15, 2026-12-22 (noted) and 2026-12-29.
    private func seedFour(_ ctx: ModelContext) throws {
        workout(ctx, "2025-06-15", 2025, 6, 15)
        workout(ctx, "2026-11-15", 2026, 11, 15)
        workout(ctx, "2026-12-22", 2026, 12, 22, note: "Felt good.")
        workout(ctx, "2026-12-29", 2026, 12, 29)
        try ctx.save()
    }

    private func period(_ result: [String: Any]) -> [String: String] {
        result["period"] as? [String: String] ?? [:]
    }

    private func sessionIds(_ result: [String: Any]) -> [String] {
        (result["sessions"] as? [[String: Any]])?.compactMap { $0["sessionId"] as? String } ?? []
    }

    // MARK: - P12 — the named periods

    /// P12 — THE NAMED PERIODS READ THEIR DAYS. On Tuesday 2026-12-29 with weeks from Sunday, each `range` value's
    /// `period` names exactly its first and last day (calendar periods: last_month and last_year whole; rolling ones
    /// count back from today, today included), all has no dates, and no range is last_90_days; the counts follow the
    /// days. The noted-sessions and trend tools carry the same `period`. PLANT: a last_month that means the month up
    /// to today, a week that starts on Monday, or a rolling count off by one → RED.
    func testNamedPeriods_readTheirDays() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedFour(ctx)

        let expected: [(name: String, from: String, to: String)] = [
            ("this_week", "2026-12-27", "2026-12-29"),
            ("last_week", "2026-12-20", "2026-12-26"),
            ("this_month", "2026-12-01", "2026-12-29"),
            ("last_month", "2026-11-01", "2026-11-30"),
            ("this_year", "2026-01-01", "2026-12-29"),
            ("last_year", "2025-01-01", "2025-12-31"),
            ("last_7_days", "2026-12-23", "2026-12-29"),
            ("last_30_days", "2026-11-30", "2026-12-29"),
            ("last_90_days", "2026-10-01", "2026-12-29"),
            ("last_365_days", "2025-12-30", "2026-12-29"),
        ]
        for value in expected {
            let summary = try await call(ctx, "get_training_summary", "{\"range\":\"\(value.name)\"}")
            XCTAssertEqual(summary["status"] as? String, "data", value.name)
            XCTAssertEqual(period(summary), ["name": value.name, "from": value.from, "to": value.to], value.name)
        }

        let all = try await call(ctx, "get_training_summary", #"{"range":"all"}"#)
        XCTAssertEqual(period(all), ["name": "all"], "all: no first or last day, so no from/to keys")
        let none = try await call(ctx, "get_training_summary", "{}")
        XCTAssertEqual(period(none), ["name": "last_90_days", "from": "2026-10-01", "to": "2026-12-29"],
                       "no range at all → last_90_days")

        let counts: [(String, Int)] = [("this_week", 1), ("last_week", 1), ("last_month", 1), ("last_year", 1),
                                       ("this_year", 3), ("all", 4)]
        for (name, count) in counts {
            let summary = try await call(ctx, "get_training_summary", "{\"range\":\"\(name)\"}")
            XCTAssertEqual(summary["sessionCount"] as? Int, count, name)
        }

        let noted = try await call(ctx, "get_noted_sessions", #"{"range":"last_week"}"#)
        XCTAssertEqual(noted["status"] as? String, "data")
        XCTAssertEqual(period(noted), ["name": "last_week", "from": "2026-12-20", "to": "2026-12-26"])

        let trend = try await call(ctx, "get_variation_trend",
                                   "{\"exerciseId\":\"bench_press\",\"variationKey\":\"\(PeriodFixture.benchKey)\",\"metric\":\"volume\",\"range\":\"this_month\"}")
        XCTAssertEqual(trend["status"] as? String, "data")
        XCTAssertEqual(period(trend), ["name": "this_month", "from": "2026-12-01", "to": "2026-12-29"])
    }

    /// P12 — THE WEEK STARTS ON THE CALENDAR'S FIRST WEEKDAY. With first weekday Monday the same clock gives this_week
    /// 2026-12-28 to 2026-12-29 and last_week 2026-12-21 to 2026-12-27. PLANT: count the week from a fixed Sunday, or
    /// read `Calendar.current` instead of the injected calendar → RED.
    func testFirstWeekdayMonday_movesTheWeek() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedFour(ctx)

        let thisWeek = try await call(ctx, "get_training_summary", #"{"range":"this_week"}"#, firstWeekday: 2)
        XCTAssertEqual(period(thisWeek), ["name": "this_week", "from": "2026-12-28", "to": "2026-12-29"])
        let lastWeek = try await call(ctx, "get_training_summary", #"{"range":"last_week"}"#, firstWeekday: 2)
        XCTAssertEqual(period(lastWeek), ["name": "last_week", "from": "2026-12-21", "to": "2026-12-27"])
    }

    // MARK: - P13 — dates and refusals

    /// P13 — FROM AND TO, BOTH DAYS INCLUDED. With workouts on 2026-11-30, 12-01, 12-15 and 12-16, from 2026-12-01 to
    /// 2026-12-15 holds exactly the 12-01 and 12-15 workouts (newest first) and names its period "custom"; from = to =
    /// 2026-12-16 holds that one day. PLANT: make either end exclusive, or read the dates as moments → RED.
    func testFromTo_bothDaysIncluded() async throws {
        let ctx = try PeriodFixture.makeContext()
        workout(ctx, "2026-11-30", 2026, 11, 30)
        let first = workout(ctx, "2026-12-01", 2026, 12, 1)
        let last = workout(ctx, "2026-12-15", 2026, 12, 15)
        workout(ctx, "2026-12-16", 2026, 12, 16)
        try ctx.save()

        let span = try await call(ctx, "get_training_summary", #"{"from":"2026-12-01","to":"2026-12-15"}"#)
        XCTAssertEqual(span["sessionCount"] as? Int, 2, "the first and the last day, none outside")
        XCTAssertEqual(sessionIds(span), [last.uuidString, first.uuidString])
        XCTAssertEqual(period(span), ["name": "custom", "from": "2026-12-01", "to": "2026-12-15"])

        let oneDay = try await call(ctx, "get_training_summary", #"{"from":"2026-12-16","to":"2026-12-16"}"#)
        XCTAssertEqual(oneDay["sessionCount"] as? Int, 1, "from = to is that one day")
    }

    /// P13 — REFUSED, NEVER GUESSED. With workouts in the store (so a fallback would return data), an unknown range
    /// value returns `unavailable` with exactly decision 13's first line, and a mix of range with a date, a date
    /// alone, a date not written yyyy-MM-dd or not a real date, or from after to, exactly its second line — the same
    /// for the second period's arguments; in the trend tool the exercise and metric checks come first. PLANT: fall back
    /// to a default period on an unknown value (today's behaviour), or read "2026-12-1" leniently → RED.
    func testRefusals_exactLines() async throws {
        let ctx = try PeriodFixture.makeContext()
        workout(ctx, "2026-12-01", 2026, 12, 1)
        workout(ctx, "2026-12-15", 2026, 12, 15, note: "Noted.")
        try ctx.save()

        func unknown(_ value: String) -> String {
            "Unknown period '\(value)'. Use this_week, last_week, this_month, last_month, this_year, last_year, last_7_days, last_30_days, last_90_days, last_365_days or all — or pass from and to."
        }
        let dates = "Pass either range, or from and to together: two dates written yyyy-MM-dd, from on or before to."
        let bench = "\"exerciseId\":\"bench_press\",\"variationKey\":\"\(PeriodFixture.benchKey)\""

        let cases: [(tool: String, args: String, line: String)] = [
            ("get_training_summary", #"{"range":"last_3_months"}"#, unknown("last_3_months")),
            ("get_training_summary", #"{"range":"fortnight"}"#, unknown("fortnight")),
            ("get_training_summary", #"{"from":"2026-12-15","to":"2026-12-01"}"#, dates),
            ("get_training_summary", #"{"from":"2026-12-01"}"#, dates),
            ("get_training_summary", #"{"to":"2026-12-15"}"#, dates),
            ("get_training_summary", #"{"range":"this_month","from":"2026-12-01"}"#, dates),
            ("get_training_summary", #"{"range":"this_month","to":"2026-12-15"}"#, dates),
            ("get_training_summary", #"{"from":"2026-12-1","to":"2026-12-15"}"#, dates),
            ("get_training_summary", #"{"from":"2026-02-30","to":"2026-12-15"}"#, dates),
            ("get_training_summary", #"{"compareRange":"last_3_months"}"#, unknown("last_3_months")),
            ("get_training_summary", #"{"range":"this_month","compareFrom":"2026-11-01"}"#, dates),
            ("get_training_summary", #"{"compareRange":"last_month","compareFrom":"2026-11-01"}"#, dates),
            ("get_noted_sessions", #"{"range":"last_3_months"}"#, unknown("last_3_months")),
            ("get_variation_trend", "{\(bench),\"metric\":\"volume\",\"range\":\"last_3_months\"}", unknown("last_3_months")),
            ("get_variation_trend", #"{"exerciseId":"nope","variationKey":"x","metric":"volume","range":"last_3_months"}"#,
             "Unknown exercise id 'nope'. Resolve the exercise's name with resolve_exercise."),
            ("get_variation_trend", "{\(bench),\"metric\":\"speed\",\"range\":\"fortnight\"}",
             "Unknown metric 'speed'. Use e1RM, heaviest_load, or volume."),
        ]
        for item in cases {
            let result = try await call(ctx, item.tool, item.args)
            XCTAssertEqual(result["status"] as? String, "unavailable", "\(item.tool) \(item.args)")
            XCTAssertEqual(result["message"] as? String, item.line, "\(item.tool) \(item.args)")
        }
    }
}
