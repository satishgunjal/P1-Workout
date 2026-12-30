import XCTest
import SwiftData
@testable import FitLog

/// P3 — THE APP FINDS THE WORKOUT OF A DAY (feature "coach-finds-things-and-talks", decisions 4 and 5;
/// docs/features/agent-layer.md "Read tools", `find_workouts`).
///
/// The clock is Tuesday 2026-12-29 12:00 UTC, the calendar Gregorian in UTC with the en_US_POSIX locale. A weekday is
/// the most recent such day, TODAY INCLUDED; a workout belongs to a day by its STORED day, and carries that stored
/// day's weekday, never the weekday of its start moment; a day with no workout is `empty` with its own line, never the
/// nearest workout. Every call goes through `AgentToolRegistry.execute(name: "find_workouts", …)`.
@MainActor
final class AgentWorkoutFinderDayTests: XCTestCase {

    private let now = AgentWorkoutFinderDayTests.instant("2026-12-29T12:00:00Z")
    private let utc = TimeZone(identifier: "UTC") ?? .gmt

    private static func instant(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso) ?? Date(timeIntervalSince1970: 0)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, calendar: calendar,
                          displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    /// A workout stored on `day`, started at the UTC instant `started`, with `status` and one set per entry of
    /// `sets` in that order (each its exercise id and set kind).
    @discardableResult
    private func workout(_ ctx: ModelContext, day: String, started: String, status: String = "finished",
                         sets: [(exercise: String, kind: String)] = [("bench_press", "working")]) -> UUID {
        let start = Self.instant(started)
        let id = UUID()
        ctx.insert(WorkoutSession(id: id, startedAt: start,
                                  finishedAt: status == "finished" ? start.addingTimeInterval(3000) : nil,
                                  dayKey: day, status: status, lastInteractionAt: start))
        for (index, set) in sets.enumerated() {
            ctx.insert(WorkoutSet(sessionID: id, exerciseID: set.exercise, variationKey: set.exercise,
                                  externalLoadKg: 60, reps: 5, orderIndex: index, setKind: set.kind,
                                  loggedAt: start.addingTimeInterval(Double(index) * 60)))
        }
        return id
    }

    /// One `find_workouts` call's raw result and its parsed object.
    private func find(_ ctx: ModelContext, _ args: String) async throws -> (raw: String, obj: [String: Any]) {
        let raw = try await registry(ctx).execute(name: "find_workouts", argumentsJSON: args)
        let obj = (try JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
        return (raw, obj)
    }

    private func workouts(_ obj: [String: Any]) -> [[String: Any]] { obj["workouts"] as? [[String: Any]] ?? [] }
    private func ids(_ obj: [String: Any]) -> [String] { workouts(obj).compactMap { $0["sessionId"] as? String } }

    /// The store of the Monday tests: Monday 12-28, the Monday before (12-21) and today, Tuesday 12-29.
    private func mondayStore(_ ctx: ModelContext) throws -> (m28: UUID, m21: UUID, t29: UUID) {
        let m28 = workout(ctx, day: "2026-12-28", started: "2026-12-28T10:00:00Z")
        let m21 = workout(ctx, day: "2026-12-21", started: "2026-12-21T10:00:00Z")
        let t29 = workout(ctx, day: "2026-12-29", started: "2026-12-29T08:00:00Z")
        try ctx.save()
        return (m28, m21, t29)
    }

    // MARK: - P3

    func testWeekday_monday_isThe28th_notThe21st() async throws {
        let ctx = try makeContext()
        let store = try mondayStore(ctx)

        for value in ["monday", "MONDAY"] {
            let out = try await find(ctx, "{\"day\":\"\(value)\"}")
            XCTAssertEqual(out.obj["status"] as? String, "data", "'\(value)' found no workout: \(out.raw)")
            XCTAssertEqual(ids(out.obj), [store.m28.uuidString],
                           "'\(value)' did not return exactly Monday 12-28's workout: \(out.raw)")
            XCTAssertEqual(out.obj["matchCount"] as? Int, 1, "'\(value)' did not count exactly one workout")
            XCTAssertFalse(out.raw.contains(store.m21.uuidString),
                           "'\(value)' returned the Monday of the week before (12-21)")
            XCTAssertFalse(out.raw.contains(store.t29.uuidString), "'\(value)' returned today's workout")
        }
    }

    func testYesterday_isThe28th() async throws {
        let ctx = try makeContext()
        let store = try mondayStore(ctx)

        let out = try await find(ctx, #"{"day":"yesterday"}"#)
        XCTAssertEqual(ids(out.obj), [store.m28.uuidString],
                       "'yesterday' on Tuesday 12-29 did not return exactly the workout of 12-28: \(out.raw)")
        XCTAssertEqual(out.obj["matchCount"] as? Int, 1, "'yesterday' did not count exactly one workout")
    }

    func testTuesdayAndToday_areThe29th_todayIncluded() async throws {
        let ctx = try makeContext()
        let t29 = workout(ctx, day: "2026-12-29", started: "2026-12-29T08:00:00Z")
        let t22 = workout(ctx, day: "2026-12-22", started: "2026-12-22T08:00:00Z")
        try ctx.save()

        for value in ["tuesday", "today"] {
            let out = try await find(ctx, "{\"day\":\"\(value)\"}")
            XCTAssertEqual(ids(out.obj), [t29.uuidString],
                           "'\(value)' on a Tuesday did not return exactly today's workout (12-29): \(out.raw)")
            XCTAssertFalse(out.raw.contains(t22.uuidString),
                           "'\(value)' returned the Tuesday before (12-22) — today was left out")
        }
    }

    func testEmptyDay_isEmpty_exactLine_noNearestWorkout() async throws {
        let ctx = try makeContext()
        let before = workout(ctx, day: "2026-12-13", started: "2026-12-13T10:00:00Z")
        let after = workout(ctx, day: "2026-12-15", started: "2026-12-15T10:00:00Z")
        try ctx.save()

        let out = try await find(ctx, #"{"day":"2026-12-14"}"#)
        let label = SessionFormatting.dateLabel(for: WorkoutDay(year: 2026, month: 12, day: 14), now: now, timeZone: utc)
        XCTAssertEqual(out.obj["status"] as? String, "empty", "a day with no workout is not empty: \(out.raw)")
        XCTAssertEqual(out.obj["message"] as? String, "No workout on " + label + ".",
                       "the empty day's line is not exactly 'No workout on {date}.'")
        XCTAssertNil(out.obj["workouts"], "an empty day still listed workouts")
        XCTAssertFalse(out.raw.contains(before.uuidString), "the empty day returned the nearest workout before it")
        XCTAssertFalse(out.raw.contains(after.uuidString), "the empty day returned the nearest workout after it")
    }

    func testTwoWorkoutsOneDay_bothReturned_withTheAskNote() async throws {
        let ctx = try makeContext()
        let morning = workout(ctx, day: "2026-12-24", started: "2026-12-24T09:00:00Z",
                              sets: [("squat", "working"), ("bench_press", "working")])
        let evening = workout(ctx, day: "2026-12-24", started: "2026-12-24T17:00:00Z",
                              sets: [("deadlift", "working")])
        let other = workout(ctx, day: "2026-12-23", started: "2026-12-23T09:00:00Z")
        try ctx.save()

        let out = try await find(ctx, #"{"day":"2026-12-24"}"#)
        XCTAssertEqual(ids(out.obj), [evening.uuidString, morning.uuidString],
                       "both workouts of 12-24 are not returned, the 17:00 one first: \(out.raw)")
        XCTAssertFalse(out.raw.contains(other.uuidString), "the workout of 12-23 was returned for 12-24")
        XCTAssertEqual(out.obj["matchCount"] as? Int, 2, "two workouts on one day are not counted as 2")
        XCTAssertEqual(out.obj["note"] as? String,
                       "More than one workout matches. ASK the user which one, naming each by its start time and exercises.",
                       "two workouts on one day do not carry exactly the ask note")

        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = utc
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let listed = workouts(out.obj)
        XCTAssertEqual(listed.first?["startTime"] as? String,
                       formatter.string(from: Self.instant("2026-12-24T17:00:00Z")),
                       "the evening workout's startTime is not its short time of day")
        XCTAssertEqual(listed.last?["startTime"] as? String,
                       formatter.string(from: Self.instant("2026-12-24T09:00:00Z")),
                       "the morning workout's startTime is not its short time of day")
        XCTAssertEqual(listed.first?["exercises"] as? [String], ["Deadlift"],
                       "the evening workout's exercises are not its working sets' exercise names")
        XCTAssertEqual(listed.last?["exercises"] as? [String], ["Squat", "Bench Press"],
                       "the morning workout's exercises are not its working sets' names in the order of their first set")
    }

    func testWeekday_isTheStoredDays_notTheStartMoments() async throws {
        let ctx = try makeContext()
        // Stored on Saturday 12-26, started at 01:00 UTC on Sunday 12-27.
        let saturday = workout(ctx, day: "2026-12-26", started: "2026-12-27T01:00:00Z")
        let monday = workout(ctx, day: "2026-12-28", started: "2026-12-28T10:00:00Z")
        try ctx.save()

        let sat = try await find(ctx, #"{"day":"saturday"}"#)
        XCTAssertEqual(ids(sat.obj), [saturday.uuidString],
                       "'saturday' did not find the workout stored on Saturday 12-26: \(sat.raw)")
        let found = workouts(sat.obj).first
        XCTAssertEqual(found?["date"] as? String, "2026-12-26", "the date is not the stored day")
        XCTAssertEqual(found?["weekday"] as? String, "Saturday",
                       "the weekday is not the stored day's — e.g. taken from the start moment (a Sunday)")

        let sun = try await find(ctx, #"{"day":"sunday"}"#)
        XCTAssertEqual(sun.obj["status"] as? String, "empty",
                       "'sunday' found a workout stored on Saturday — the day was read from the start moment: \(sun.raw)")

        let all = try await find(ctx, "{}")
        let ordinary = workouts(all.obj).first { $0["sessionId"] as? String == monday.uuidString }
        XCTAssertEqual(ordinary?["weekday"] as? String, "Monday", "a workout stored on 12-28 does not say Monday")
        XCTAssertEqual(ordinary?["date"] as? String, "2026-12-28", "a workout stored on 12-28 does not carry that date")
    }
}
