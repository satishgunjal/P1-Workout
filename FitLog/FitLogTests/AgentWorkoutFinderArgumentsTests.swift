import XCTest
import SwiftData
@testable import FitLog

/// `find_workouts`'s arguments, refusals, result shape and schema (feature "coach-finds-things-and-talks", decisions 4
/// and 5; docs/features/agent-layer.md "Read tools"), beside the properties P3 and P4.
///
/// The three refusal lines exactly, checked before any matching in the order day, bodyArea, position; an exercise name
/// `resolve_exercise` does not resolve confidently answered with that tool's own result; the no-match line; a workout's
/// keys and no weight anywhere; the schema, last in the registry, word for word. The clock is Tuesday 2026-12-29.
@MainActor
final class AgentWorkoutFinderArgumentsTests: XCTestCase {

    private let now = AgentWorkoutFinderArgumentsTests.instant("2026-12-29T12:00:00Z")
    private let utc = TimeZone(identifier: "UTC") ?? .gmt

    private let dayLine = "Unknown day 'someday'. Use today, yesterday, a weekday's name or a date written yyyy-MM-dd."
    private let bodyAreaLine = "Unknown body area 'legs'. Use lower, upper_push or upper_pull."
    private let positionLine = "position must be a whole number, 1 or more."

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

    /// A finished workout stored on `day`, started at 10:00 UTC that day, with one working set of each exercise id in
    /// `exercises`, in that order.
    @discardableResult
    private func workout(_ ctx: ModelContext, day: String, exercises: [String]) -> UUID {
        let start = Self.instant(day + "T10:00:00Z")
        let id = UUID()
        ctx.insert(WorkoutSession(id: id, startedAt: start, finishedAt: start.addingTimeInterval(3000),
                                  dayKey: day, status: "finished", lastInteractionAt: start, bodyweightKg: 80))
        for (index, exercise) in exercises.enumerated() {
            ctx.insert(WorkoutSet(sessionID: id, exerciseID: exercise, variationKey: exercise,
                                  externalLoadKg: 60, reps: 5, orderIndex: index, setKind: "working",
                                  loggedAt: start.addingTimeInterval(Double(index) * 60)))
        }
        return id
    }

    /// One tool call's raw result and its parsed object.
    private func call(_ ctx: ModelContext, _ name: String, _ args: String) async throws -> (raw: String, obj: [String: Any]) {
        let raw = try await registry(ctx).execute(name: name, argumentsJSON: args)
        let obj = (try JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
        return (raw, obj)
    }

    private func find(_ ctx: ModelContext, _ args: String) async throws -> (raw: String, obj: [String: Any]) {
        try await call(ctx, "find_workouts", args)
    }

    private func assertRefused(_ ctx: ModelContext, _ args: String, status: String, message: String,
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let out = try await find(ctx, args)
        XCTAssertEqual(out.obj["status"] as? String, status, "\(args) is not refused as \(status): \(out.raw)",
                       file: file, line: line)
        XCTAssertEqual(out.obj["message"] as? String, message, "\(args) does not carry exactly its refusal line",
                       file: file, line: line)
        XCTAssertNil(out.obj["workouts"], "\(args) was refused but listed workouts", file: file, line: line)
    }

    /// A store with workouts that would match anything, so a refusal can only come from the arguments.
    private func store(_ ctx: ModelContext) throws {
        workout(ctx, day: "2026-12-28", exercises: ["squat", "bench_press"])
        workout(ctx, day: "2026-12-26", exercises: ["bench_press"])
        try ctx.save()
    }

    // MARK: - Refusals

    func testRefusals_exactLinesAndStatuses() async throws {
        let ctx = try makeContext()
        try store(ctx)

        try await assertRefused(ctx, #"{"day":"someday"}"#, status: "unavailable", message: dayLine)
        try await assertRefused(ctx, #"{"bodyArea":"legs"}"#, status: "unavailable", message: bodyAreaLine)
        for position in ["0", "1.5", "true", #""2""#, "-1"] {
            try await assertRefused(ctx, "{\"position\":\(position)}", status: "error", message: positionLine)
        }
    }

    func testRefusals_checkedInOrder_dayBodyAreaPosition_beforeTheName() async throws {
        let ctx = try makeContext()
        try store(ctx)

        try await assertRefused(ctx, #"{"day":"someday","bodyArea":"legs","position":0,"exerciseName":"press"}"#,
                                status: "unavailable", message: dayLine)
        try await assertRefused(ctx, #"{"bodyArea":"legs","position":0,"exerciseName":"press"}"#,
                                status: "unavailable", message: bodyAreaLine)
        try await assertRefused(ctx, #"{"position":0,"exerciseName":"press"}"#, status: "error", message: positionLine)
    }

    func testNull_isNotPassed() async throws {
        let ctx = try makeContext()
        try store(ctx)

        let out = try await find(ctx, #"{"day":null,"bodyArea":null,"exerciseName":null,"position":1}"#)
        XCTAssertEqual(out.obj["status"] as? String, "data", "a JSON null was read as a passed argument: \(out.raw)")
        XCTAssertEqual(out.obj["matchCount"] as? Int, 2, "a JSON null filtered the workouts")
    }

    // MARK: - The exercise name, as resolve_exercise answers it

    func testExerciseName_ambiguousOrMissing_isResolveExercisesOwnResult() async throws {
        let ctx = try makeContext()
        try store(ctx)

        for name in ["press", "rep range"] {
            let resolved = try await call(ctx, "resolve_exercise", "{\"name\":\"\(name)\"}")
            let found = try await find(ctx, "{\"exerciseName\":\"\(name)\"}")
            XCTAssertEqual(found.raw, resolved.raw,
                           "'\(name)' did not return resolve_exercise's own result unchanged")
            XCTAssertNil(found.obj["workouts"], "'\(name)' was not resolved confidently but listed workouts")
        }
        let press = try await call(ctx, "resolve_exercise", #"{"name":"press"}"#)
        XCTAssertEqual(press.obj["resolution"] as? String, "ambiguous", "the premise: 'press' is ambiguous")
        let repRange = try await call(ctx, "resolve_exercise", #"{"name":"rep range"}"#)
        XCTAssertEqual(repRange.obj["status"] as? String, "empty", "the premise: 'rep range' is no exercise")
    }

    // MARK: - No match

    func testFilterWithNoMatch_notALoneDay_isNoWorkoutMatchesThat() async throws {
        let ctx = try makeContext()
        try store(ctx)

        for args in [#"{"bodyArea":"upper_pull"}"#, #"{"day":"2026-12-28","position":2}"#, #"{"position":3}"#] {
            let out = try await find(ctx, args)
            XCTAssertEqual(out.obj["status"] as? String, "empty", "\(args) found a workout: \(out.raw)")
            XCTAssertEqual(out.obj["message"] as? String, "No workout matches that.",
                           "\(args) does not carry exactly the no-match line")
            XCTAssertNil(out.obj["workouts"], "\(args) listed workouts")
        }
    }

    // MARK: - The result's shape

    func testWorkoutKeys_exactly_andNoWeight() async throws {
        let ctx = try makeContext()
        try store(ctx)

        let out = try await find(ctx, "{}")
        XCTAssertEqual(Set(out.obj.keys), ["status", "matchCount", "workouts"],
                       "the result's keys are not exactly status, matchCount and workouts: \(out.raw)")
        let listed = out.obj["workouts"] as? [[String: Any]] ?? []
        XCTAssertEqual(listed.count, 2, "both workouts are not listed")
        for workout in listed {
            XCTAssertEqual(Set(workout.keys), ["sessionId", "date", "weekday", "startTime", "exercises"],
                           "a workout's keys are not exactly sessionId, date, weekday, startTime, exercises")
        }
        XCTAssertEqual(listed.first?["exercises"] as? [String], ["Squat", "Bench Press"],
                       "the newest workout's exercises are not its working sets' names in order")
        for weightWord in ["Kg", "Lbs", "\"unit\""] {
            XCTAssertFalse(out.raw.contains(weightWord), "the result carries a weight (\(weightWord)): \(out.raw)")
        }
    }

    // MARK: - The schema

    func testSchema_findWorkouts_isLast_rightAfterCalculate_descriptionWordForWord() throws {
        let schemas = AgentToolRegistry.schemas
        XCTAssertEqual(schemas.count, 14, "fourteen read tools")
        guard schemas.count == 14 else { return }
        XCTAssertEqual(schemas[11].name, "calculate", "calculate is not right before find_workouts")
        let schema = schemas[12]
        XCTAssertEqual(schema.name, "find_workouts",
                       "find_workouts is not at index 12, right after calculate and before resolve_routine")
        XCTAssertEqual(schema.description, "Find finished workouts the way the user names them: by day, as \"my last one\", by an exercise, or by body area. The app does the matching and the date arithmetic — pass the user's words, and NEVER work out a date or pick a workout from a list yourself. `day`: today, yesterday, a weekday's name (the most recent such day, today included) or a date written yyyy-MM-dd. `position`: 1 for the most recent workout, 2 for the one before it, and so on, counted among the workouts the other arguments leave. `exerciseName`: an exercise as the user said it — the app matches the name; only workouts with a working set of it count. `bodyArea`: lower, upper_push or upper_pull — only workouts with a working set of a built-in exercise of that area count (\"leg day\" is lower). Arguments combine: \"my last leg day\" is bodyArea lower with position 1; \"Monday's workout\" is day monday. Each workout comes with its sessionId, date, weekday, start time and exercise names; pass the sessionId to get_session_detail for its sets and figures. Without position you get every match, newest first, at most 20; `matchCount` is always the true number. When `note` says more than one workout matches, ASK which one. A workout in progress is never found here: it is in the ACTIVE WORKOUT SESSION context. Never show an id to the user.",
                       "find_workouts' description is not word for word")

        let parameters = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(schema.parametersJSON.utf8)) as? [String: Any], "parameters")
        XCTAssertEqual(parameters["type"] as? String, "object")
        XCTAssertEqual(parameters["required"] as? [String], [], "no argument is required")
        XCTAssertEqual(parameters["additionalProperties"] as? Bool, false)
        let properties = try XCTUnwrap(parameters["properties"] as? [String: Any], "properties")
        XCTAssertEqual(Set(properties.keys), ["day", "position", "exerciseName", "bodyArea"])
        let types = properties.compactMapValues { ($0 as? [String: Any])?["type"] as? String }
        XCTAssertEqual(types, ["day": "string", "position": "integer", "exerciseName": "string", "bodyArea": "string"])
        let bodyArea = try XCTUnwrap(properties["bodyArea"] as? [String: Any], "bodyArea")
        XCTAssertEqual(bodyArea["enum"] as? [String], ["lower", "upper_push", "upper_pull"])
        for (key, value) in properties {
            let description = ((value as? [String: Any])?["description"] as? String) ?? ""
            XCTAssertFalse(description.isEmpty, "\(key) has no description")
        }
    }
}
