import XCTest
import SwiftData
@testable import FitLog

/// P4 — POSITION, FILTERS AND THE LIMIT (feature "coach-finds-things-and-talks", decisions 4 and 5;
/// docs/features/agent-layer.md "Read tools", `find_workouts`).
///
/// `position` 1 is the newest of the workouts the other arguments leave; `exerciseName` and `bodyArea` keep the workouts
/// with a WORKING set of that exercise, or of a BUILT-IN exercise of that area — a warm-up never counts, a custom
/// exercise has no body area; without `position` at most the 20 newest are listed while `matchCount` stays the true
/// number; a workout in progress is never found. The clock is Tuesday 2026-12-29 12:00 UTC.
@MainActor
final class AgentWorkoutFinderFilterTests: XCTestCase {

    private let now = AgentWorkoutFinderFilterTests.instant("2026-12-29T12:00:00Z")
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

    /// A workout stored on `day`, started at 10:00 UTC that day unless `started` is given, with `status` and one set
    /// per entry of `sets` in that order (each its exercise id and set kind).
    @discardableResult
    private func workout(_ ctx: ModelContext, day: String, started: String? = nil, status: String = "finished",
                         sets: [(exercise: String, kind: String)]) -> UUID {
        let start = Self.instant(started ?? day + "T10:00:00Z")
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

    private func ids(_ obj: [String: Any]) -> [String] {
        (obj["workouts"] as? [[String: Any]] ?? []).compactMap { $0["sessionId"] as? String }
    }

    // MARK: - P4

    func testPosition_1isNewest_2isTheOneBefore() async throws {
        let ctx = try makeContext()
        let older = workout(ctx, day: "2026-12-20", sets: [("bench_press", "working")])
        let newest = workout(ctx, day: "2026-12-27", sets: [("bench_press", "working")])
        let before = workout(ctx, day: "2026-12-25", sets: [("bench_press", "working")])
        try ctx.save()

        let first = try await find(ctx, #"{"position":1}"#)
        XCTAssertEqual(ids(first.obj), [newest.uuidString], "position 1 is not exactly the newest workout: \(first.raw)")
        XCTAssertEqual(first.obj["matchCount"] as? Int, 3, "position 1's matchCount is not the 3 workouts that match")

        let second = try await find(ctx, #"{"position":2}"#)
        XCTAssertEqual(ids(second.obj), [before.uuidString],
                       "position 2 is not exactly the workout before the newest: \(second.raw)")
        XCTAssertEqual(second.obj["matchCount"] as? Int, 3, "position 2's matchCount is not the 3 workouts that match")
        XCTAssertFalse(second.raw.contains(older.uuidString), "position 2 returned the oldest workout")
    }

    func testExerciseName_squats_position1_isNewestWithAWorkingSquatSet() async throws {
        let ctx = try makeContext()
        let warmUpOnly = workout(ctx, day: "2026-12-28", sets: [("squat", "warmup"), ("bench_press", "working")])
        let second = workout(ctx, day: "2026-12-26", sets: [("squat", "working")])
        workout(ctx, day: "2026-12-22", sets: [("squat", "working")])
        try ctx.save()

        let out = try await find(ctx, #"{"exerciseName":"squats","position":1}"#)
        XCTAssertEqual(ids(out.obj), [second.uuidString],
                       "'squats' position 1 is not the newest workout with a WORKING Squat set: \(out.raw)")
        XCTAssertEqual(out.obj["matchCount"] as? Int, 2, "a Squat warm-up was counted as a Squat workout")
        XCTAssertFalse(out.raw.contains(warmUpOnly.uuidString), "a workout with only a Squat warm-up was returned")
    }

    func testBodyAreaLower_squatOrDeadlift_noCustomNoWarmUpOnly() async throws {
        let ctx = try makeContext()
        let legPress = CustomExercise(name: "Leg Press", dimensionsJSON: "[]", loadType: "barbell", loadKind: "external")
        ctx.insert(legPress)
        let b = workout(ctx, day: "2026-12-28", sets: [("deadlift", "working")])
        let a = workout(ctx, day: "2026-12-27", sets: [("squat", "working")])
        let c = workout(ctx, day: "2026-12-26", sets: [(legPress.id, "working"), ("bench_press", "working")])
        let d = workout(ctx, day: "2026-12-25", sets: [("squat", "warmup"), ("bench_press", "working")])
        let e = workout(ctx, day: "2026-12-24", sets: [("pull_up", "working")])
        try ctx.save()

        let out = try await find(ctx, #"{"bodyArea":"lower"}"#)
        XCTAssertEqual(ids(out.obj), [b.uuidString, a.uuidString],
                       "bodyArea lower is not exactly the Deadlift and the Squat workouts, newest first: \(out.raw)")
        XCTAssertEqual(out.obj["matchCount"] as? Int, 2, "bodyArea lower did not count exactly 2 workouts")
        XCTAssertFalse(out.raw.contains(c.uuidString), "a custom exercise was given a body area")
        XCTAssertFalse(out.raw.contains(d.uuidString), "a Squat warm-up counted for bodyArea lower")
        XCTAssertFalse(out.raw.contains(e.uuidString), "a Pull-up workout counted for bodyArea lower")
    }

    func testLimit_25matches_20newest_matchCount25_limitNote() async throws {
        let ctx = try makeContext()
        var squatIDs: [UUID] = []   // oldest first: 12-01 … 12-25
        for dayNumber in 1...25 {
            squatIDs.append(workout(ctx, day: String(format: "2026-12-%02d", dayNumber), sets: [("squat", "working")]))
        }
        workout(ctx, day: "2026-12-26", sets: [("bench_press", "working")])
        workout(ctx, day: "2026-12-27", sets: [("bench_press", "working")])
        try ctx.save()

        let out = try await find(ctx, #"{"bodyArea":"lower"}"#)
        let twentyNewest = squatIDs.reversed().prefix(20).map(\.uuidString)
        XCTAssertEqual(ids(out.obj), Array(twentyNewest),
                       "the list is not exactly the 20 newest of the 25 matching workouts, newest first")
        XCTAssertEqual(out.obj["matchCount"] as? Int, 25,
                       "matchCount is not the true 25 — e.g. the count after the limit of 20")
        XCTAssertEqual(out.obj["note"] as? String,
                       "Showing the 20 most recent of 25 workouts. Name a day to see an older one.",
                       "the capped list does not carry exactly the limit note")
    }

    func testWorkoutInProgress_isNeverReturned() async throws {
        let ctx = try makeContext()
        let newestFinished = workout(ctx, day: "2026-12-27", sets: [("squat", "working")])
        workout(ctx, day: "2026-12-26", sets: [("squat", "working")])
        let active = workout(ctx, day: "2026-12-29", started: "2026-12-29T11:00:00Z", status: "active",
                             sets: [("squat", "working")])
        try ctx.save()

        let first = try await find(ctx, #"{"position":1}"#)
        XCTAssertEqual(ids(first.obj), [newestFinished.uuidString],
                       "position 1 is not the newest FINISHED workout — a workout in progress was counted: \(first.raw)")

        for args in ["{}", #"{"exerciseName":"squat"}"#] {
            let out = try await find(ctx, args)
            XCTAssertFalse(out.raw.contains(active.uuidString), "\(args) returned the workout in progress")
            XCTAssertEqual(out.obj["matchCount"] as? Int, 2, "\(args) counted the workout in progress")
        }

        let today = try await find(ctx, #"{"day":"today"}"#)
        XCTAssertEqual(today.obj["status"] as? String, "empty",
                       "'today' found the workout in progress: \(today.raw)")
        XCTAssertFalse(today.raw.contains(active.uuidString), "'today' named the workout in progress")
    }
}
