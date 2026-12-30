import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 5 — GOLDEN OUTPUT for the five read-only tools.
///
/// **WHAT THIS FILE IS FOR.** Build 5 refactors the registry onto a domain layer. That refactor is
/// only legitimate if the JSON the tools emit does not move: same field names, same units, same
/// notation strings, same ordering, same number formatting. These assertions were captured from the
/// PRE-REFACTOR registry and are compared byte-for-byte against the post-refactor one. If one of them
/// fails, the output changed — that is a behaviour change and belongs in a different build, so fix the
/// code rather than the expectation.
///
/// **Determinism.** Fixed session UUIDs, a fixed `now`, and an injected display unit, so every field
/// except the calendar day keys is pinned. The DAY KEYS are interpolated from the same
/// `DateFormatter.localDayKey` the app uses rather than hardcoded: they depend on the machine's time
/// zone, which this refactor cannot affect, and hardcoding them would make the suite fail on a laptop
/// in another zone for a reason unrelated to what is being guarded.
@MainActor
final class AgentToolGoldenTests: XCTestCase {

    /// A fixed instant so ranges and day keys are stable across runs.
    private let now = Date(timeIntervalSince1970: 1_787_000_000)   // 2026-08-17T…Z

    private let benchID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let pullID  = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    // Fixed set ids, so `get_session_detail`'s `setRefs` is byte-stable.
    private let benchSet1ID = UUID(uuidString: "B1000000-0000-0000-0000-000000000001")!
    private let benchSet2ID = UUID(uuidString: "B1000000-0000-0000-0000-000000000002")!
    private let pullSet1ID  = UUID(uuidString: "C2000000-0000-0000-0000-000000000001")!
    private let pullSet2ID  = UUID(uuidString: "C2000000-0000-0000-0000-000000000002")!

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let pullKey = "pull_up|grip_direction=overhand|grip_width=wide"

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext, unit: String = "kg") -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    /// One bench session (external → e1RM applies, a session note, an exercise note, RIR) and one
    /// pull-up session (externalAdded → NO e1RM, a voice note, bodyweight sets). Between them they
    /// exercise every branch the five tools have: unit suffixing, notation with and without a unit
    /// token, the note triad (text / voice / none), density, average RIR, and the e1RM-undefined path.
    @discardableResult
    private func seed(_ ctx: ModelContext) throws -> (bench: WorkoutSession, pull: WorkoutSession) {
        let benchStart = now.addingTimeInterval(-3 * 86_400)
        let bench = WorkoutSession(
            id: benchID, startedAt: benchStart, finishedAt: benchStart.addingTimeInterval(50 * 60),
            dayKey: DateFormatter.localDayKey(from: benchStart), status: "finished",
            lastInteractionAt: benchStart, note: "Felt strong.", bodyweightKg: 80)
        ctx.insert(bench)
        ctx.insert(WorkoutSet(id: benchSet1ID, sessionID: benchID, exerciseID: "bench_press", variationKey: benchKey,
                              externalLoadKg: 60, reps: 8, rir: 2, orderIndex: 0, setKind: "working",
                              loggedAt: benchStart))
        ctx.insert(WorkoutSet(id: benchSet2ID, sessionID: benchID, exerciseID: "bench_press", variationKey: benchKey,
                              externalLoadKg: 62.5, reps: 6, rir: 1, orderIndex: 1, setKind: "working",
                              loggedAt: benchStart.addingTimeInterval(120)))
        ctx.insert(ExerciseNote(sessionID: benchID, exerciseID: "bench_press",
                                variationKey: benchKey, text: "Elbows tucked."))

        let pullStart = now.addingTimeInterval(-5 * 86_400)
        let pull = WorkoutSession(
            id: pullID, startedAt: pullStart, finishedAt: pullStart.addingTimeInterval(40 * 60),
            dayKey: DateFormatter.localDayKey(from: pullStart), status: "finished",
            lastInteractionAt: pullStart, note: nil, bodyweightKg: 80,
            audioPath: "voice/abc.m4a", durationSec: 12)
        ctx.insert(pull)
        ctx.insert(WorkoutSet(id: pullSet1ID, sessionID: pullID, exerciseID: "pull_up", variationKey: pullKey,
                              externalLoadKg: 0, reps: 8, rir: nil, orderIndex: 0, setKind: "working",
                              loggedAt: pullStart))
        ctx.insert(WorkoutSet(id: pullSet2ID, sessionID: pullID, exerciseID: "pull_up", variationKey: pullKey,
                              externalLoadKg: 10, reps: 6, rir: nil, orderIndex: 1, setKind: "working",
                              loggedAt: pullStart.addingTimeInterval(120)))
        try ctx.save()
        return (bench, pull)
    }

    private func day(_ daysAgo: Int) -> String {
        DateFormatter.localDayKey(from: now.addingTimeInterval(Double(-daysAgo) * 86_400))
    }

    /// The day `daysBack` calendar days before the day of `now`, counted with Calendar.current — the day keys of
    /// last_90_days's `period` (89 days back, and the day of now).
    private func calendarDay(_ daysBack: Int) -> String {
        DateFormatter.localDayKey(from: Calendar.current.date(byAdding: .day, value: -daysBack, to: now) ?? now)
    }

    /// The `period` a last_90_days result carries.
    private var last90Period: String {
        #""period":{"from":"\#(calendarDay(89))","name":"last_90_days","to":"\#(calendarDay(0))"}"#
    }

    // MARK: - The goldens
    //
    // Captured from the PRE-REFACTOR registry on 2026-08-21 and pasted verbatim. Only the day keys are
    // interpolated (see the type doc). Note two things that look like typos and are not:
    //   * `densityKgPerMin` is `17` (and `densityLbsPerMin` `37.5`), not 17.1: density is the Analytics
    //     chart's figure (decision 19) — 855 kg ÷ exactly 50 minutes = 17.1 kg/min from
    //     `sessionDensityKgPerMinute`, then `UnitConversion.toDisplay` and nothing else, which rounds kg to
    //     the nearest 0.25 (17) and lbs to the nearest 0.5 (37.699… → 37.5). The pull-up's 1180 ÷ 40 = 29.5
    //     stays 29.5 kg and becomes 65 lbs. (The old `17.100000000000001` was `round1(convert(855) / 50)`.)
    //   * `metric` echoes the LOWERCASED argument (`e1rm`), not the schema's `e1RM`.
    // Each `bestSetsPerVariation` entry carries its variation's `label` and `variationKey` (decision 21).
    // Each session summary carries the body weight its workout stored (`bodyweightKg` 80, `bodyweightLbs` 176.5 —
    // feature "coach-figures-from-the-app", decision 30), sorted between "bestSetsPerVariation" and "date".

    /// Execute one tool and compare its output byte-for-byte.
    ///
    /// The `await` is hoisted into a `let` rather than written inline: `XCTAssertEqual` takes
    /// AUTOCLOSURES, and an autoclosure cannot contain an `await` ("'async' call in an autoclosure that
    /// does not support concurrency"). Passing `file`/`line` through keeps a failure pointing at the
    /// caller's line instead of at this helper.
    private func expect(_ ctx: ModelContext, _ unit: String, _ name: String, _ args: String,
                        _ expected: String,
                        file: StaticString = #filePath, line: UInt = #line) async throws {
        let actual = try await registry(ctx, unit: unit).execute(name: name, argumentsJSON: args)
        XCTAssertEqual(actual, expected, file: file, line: line)
    }

    func testGolden_listExercises() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let expected = #"{"exercises":[{"exerciseId":"bench_press","loadKind":"external","name":"Bench Press","variationsUsed":["bench_press|angle=flat|equipment=barbell"]},{"exerciseId":"pull_up","loadKind":"externalAdded","name":"Pull-up","variationsUsed":["pull_up|grip_direction=overhand|grip_width=wide"]}],"status":"data"}"#
        // list_exercises carries no weights, so it is unit-invariant.
        for unit in ["kg", "lbs"] {
            try await expect(ctx, unit, "list_exercises", "{}", expected)
        }
    }

    func testGolden_trainingSummary() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let span = #""dateSpan":{"from":"\#(day(5))","to":"\#(day(3))"}"#
        // Build 7d: every finished session's date+id, NEWEST first (bench day-3 before pull day-5),
        // unit-invariant. `.sortedKeys` places "sessions" between "sessionCount" and "status".
        let sessions = #""sessions":[{"date":"\#(day(3))","sessionId":"11111111-1111-1111-1111-111111111111"},{"date":"\#(day(5))","sessionId":"22222222-2222-2222-2222-222222222222"}]"#
        // `excludedSetCount` (the range's stack/band working sets — none here) sorts between "dateSpan" and
        // "perExerciseSessionCounts"; with nothing excluded there is no `excludedVolumeNote`.
        // The period figures: 4 working sets, 50 + 40 = 90 minutes; per workout 2 sets, 45 minutes and
        // 2035 / 2 = 1017.5 kg — or, in lbs, 4486.5 / 2 = 2243.25 → 2243.3, which JSONSerialization prints as the
        // exact Double, 2243.3000000000002. Per exercise: bench 2 sets, 855 kg (1885 lbs); pull-up 2 sets, 1180 kg
        // (2601.5 lbs). `period` names the days of last_90_days.
        let kg = "{\"averagesPerWorkout\":{\"minutes\":45,\"volumeKg\":1017.5,\"workingSets\":2},\(span),\"excludedSetCount\":0,\"perExerciseSessionCounts\":[{\"exerciseId\":\"bench_press\",\"name\":\"Bench Press\",\"sessions\":1,\"volumeKg\":855,\"workingSets\":2},{\"exerciseId\":\"pull_up\",\"name\":\"Pull-up\",\"sessions\":1,\"volumeKg\":1180,\"workingSets\":2}],\(last90Period),\"sessionCount\":2,\(sessions),\"status\":\"data\",\"totalVolumeKg\":2035,\"trainedMinutes\":90,\"unit\":\"kg\",\"volumeIsPartial\":false,\"workingSetCount\":4}"
        let lbs = "{\"averagesPerWorkout\":{\"minutes\":45,\"volumeLbs\":2243.3000000000002,\"workingSets\":2},\(span),\"excludedSetCount\":0,\"perExerciseSessionCounts\":[{\"exerciseId\":\"bench_press\",\"name\":\"Bench Press\",\"sessions\":1,\"volumeLbs\":1885,\"workingSets\":2},{\"exerciseId\":\"pull_up\",\"name\":\"Pull-up\",\"sessions\":1,\"volumeLbs\":2601.5,\"workingSets\":2}],\(last90Period),\"sessionCount\":2,\(sessions),\"status\":\"data\",\"totalVolumeLbs\":4486.5,\"trainedMinutes\":90,\"unit\":\"lbs\",\"volumeIsPartial\":false,\"workingSetCount\":4}"
        try await expect(ctx, "kg", "get_training_summary", #"{"range":"last_90_days"}"#, kg)
        try await expect(ctx, "lbs", "get_training_summary", #"{"range":"last_90_days"}"#, lbs)
    }

    func testGolden_notedSessions() async throws {
        let ctx = try makeContext(); try seed(ctx)
        // `period` (the days of last_90_days) sorts first.
        let kg = "{\(last90Period),\"returnedCount\":2,\"sessions\":[{\"averageRIR\":1.5,\"bestSetsPerVariation\":[{\"bestSet\":\"60 kg × 8\",\"e1RMKg\":76,\"exerciseId\":\"bench_press\",\"label\":\"Bench Press · Flat · Barbell\",\"name\":\"Bench Press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}],\"bodyweightKg\":80,\"date\":\"\(day(3))\",\"densityKgPerMin\":17,\"durationMinutes\":50,\"excludedSetCount\":0,\"exerciseNotes\":[{\"exerciseId\":\"bench_press\",\"hasAudio\":false,\"kind\":\"text\",\"name\":\"Bench Press\",\"text\":\"⟦USER_NOTE⟧ Elbows tucked. ⟦END_USER_NOTE⟧\"}],\"sessionId\":\"11111111-1111-1111-1111-111111111111\",\"sessionNote\":{\"hasAudio\":false,\"kind\":\"text\",\"text\":\"⟦USER_NOTE⟧ Felt strong. ⟦END_USER_NOTE⟧\"},\"unit\":\"kg\",\"volumeIsPartial\":false,\"volumeKg\":855},{\"bestSetsPerVariation\":[{\"bestSet\":\"BW × 8\",\"exerciseId\":\"pull_up\",\"label\":\"Pull-up · Wide · Overhand\",\"name\":\"Pull-up\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}],\"bodyweightKg\":80,\"date\":\"\(day(5))\",\"densityKgPerMin\":29.5,\"durationMinutes\":40,\"excludedSetCount\":0,\"exerciseNotes\":[],\"sessionId\":\"22222222-2222-2222-2222-222222222222\",\"sessionNote\":{\"audioSeconds\":12,\"hasAudio\":true,\"kind\":\"voice\",\"text\":\"voice note, 12s, no transcript\"},\"unit\":\"kg\",\"volumeIsPartial\":false,\"volumeKg\":1180}],\"status\":\"data\",\"totalMatched\":2}"
        let lbs = "{\(last90Period),\"returnedCount\":2,\"sessions\":[{\"averageRIR\":1.5,\"bestSetsPerVariation\":[{\"bestSet\":\"132.5 lbs × 8\",\"e1RMLbs\":167.5,\"exerciseId\":\"bench_press\",\"label\":\"Bench Press · Flat · Barbell\",\"name\":\"Bench Press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}],\"bodyweightLbs\":176.5,\"date\":\"\(day(3))\",\"densityLbsPerMin\":37.5,\"durationMinutes\":50,\"excludedSetCount\":0,\"exerciseNotes\":[{\"exerciseId\":\"bench_press\",\"hasAudio\":false,\"kind\":\"text\",\"name\":\"Bench Press\",\"text\":\"⟦USER_NOTE⟧ Elbows tucked. ⟦END_USER_NOTE⟧\"}],\"sessionId\":\"11111111-1111-1111-1111-111111111111\",\"sessionNote\":{\"hasAudio\":false,\"kind\":\"text\",\"text\":\"⟦USER_NOTE⟧ Felt strong. ⟦END_USER_NOTE⟧\"},\"unit\":\"lbs\",\"volumeIsPartial\":false,\"volumeLbs\":1885},{\"bestSetsPerVariation\":[{\"bestSet\":\"BW × 8\",\"exerciseId\":\"pull_up\",\"label\":\"Pull-up · Wide · Overhand\",\"name\":\"Pull-up\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}],\"bodyweightLbs\":176.5,\"date\":\"\(day(5))\",\"densityLbsPerMin\":65,\"durationMinutes\":40,\"excludedSetCount\":0,\"exerciseNotes\":[],\"sessionId\":\"22222222-2222-2222-2222-222222222222\",\"sessionNote\":{\"audioSeconds\":12,\"hasAudio\":true,\"kind\":\"voice\",\"text\":\"voice note, 12s, no transcript\"},\"unit\":\"lbs\",\"volumeIsPartial\":false,\"volumeLbs\":2601.5}],\"status\":\"data\",\"totalMatched\":2}"
        try await expect(ctx, "kg", "get_noted_sessions", #"{"range":"last_90_days"}"#, kg)
        try await expect(ctx, "lbs", "get_noted_sessions", #"{"range":"last_90_days"}"#, lbs)
    }

    func testGolden_sessionDetail_loadedLift() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let args = "{\"sessionId\":\"\(benchID.uuidString)\"}"
        let kg = "{\"averageRIR\":1.5,\"bestSetsPerVariation\":[{\"bestSet\":\"60 kg × 8\",\"e1RMKg\":76,\"exerciseId\":\"bench_press\",\"label\":\"Bench Press · Flat · Barbell\",\"name\":\"Bench Press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}],\"bodyweightKg\":80,\"date\":\"\(day(3))\",\"densityKgPerMin\":17,\"durationMinutes\":50,\"excludedSetCount\":0,\"exerciseNotes\":[{\"exerciseId\":\"bench_press\",\"hasAudio\":false,\"kind\":\"text\",\"name\":\"Bench Press\",\"text\":\"⟦USER_NOTE⟧ Elbows tucked. ⟦END_USER_NOTE⟧\"}],\"sessionId\":\"11111111-1111-1111-1111-111111111111\",\"sessionNote\":{\"hasAudio\":false,\"kind\":\"text\",\"text\":\"⟦USER_NOTE⟧ Felt strong. ⟦END_USER_NOTE⟧\"},\"status\":\"data\",\"unit\":\"kg\",\"variations\":[{\"exerciseId\":\"bench_press\",\"loadKind\":\"external\",\"metrics\":{\"e1RMKg\":76,\"volumeKg\":855},\"name\":\"Bench Press\",\"setRefs\":[{\"id\":\"B1000000-0000-0000-0000-000000000001\",\"position\":1,\"set\":\"60 kg × 8 · RIR 2\"},{\"id\":\"B1000000-0000-0000-0000-000000000002\",\"position\":2,\"set\":\"62.5 kg × 6 · RIR 1\"}],\"sets\":[\"60 kg × 8 · RIR 2\",\"62.5 kg × 6 · RIR 1\"],\"unit\":\"kg\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}],\"volumeIsPartial\":false,\"volumeKg\":855}"
        let lbs = "{\"averageRIR\":1.5,\"bestSetsPerVariation\":[{\"bestSet\":\"132.5 lbs × 8\",\"e1RMLbs\":167.5,\"exerciseId\":\"bench_press\",\"label\":\"Bench Press · Flat · Barbell\",\"name\":\"Bench Press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}],\"bodyweightLbs\":176.5,\"date\":\"\(day(3))\",\"densityLbsPerMin\":37.5,\"durationMinutes\":50,\"excludedSetCount\":0,\"exerciseNotes\":[{\"exerciseId\":\"bench_press\",\"hasAudio\":false,\"kind\":\"text\",\"name\":\"Bench Press\",\"text\":\"⟦USER_NOTE⟧ Elbows tucked. ⟦END_USER_NOTE⟧\"}],\"sessionId\":\"11111111-1111-1111-1111-111111111111\",\"sessionNote\":{\"hasAudio\":false,\"kind\":\"text\",\"text\":\"⟦USER_NOTE⟧ Felt strong. ⟦END_USER_NOTE⟧\"},\"status\":\"data\",\"unit\":\"lbs\",\"variations\":[{\"exerciseId\":\"bench_press\",\"loadKind\":\"external\",\"metrics\":{\"e1RMLbs\":167.5,\"volumeLbs\":1885},\"name\":\"Bench Press\",\"setRefs\":[{\"id\":\"B1000000-0000-0000-0000-000000000001\",\"position\":1,\"set\":\"132.5 lbs × 8 · RIR 2\"},{\"id\":\"B1000000-0000-0000-0000-000000000002\",\"position\":2,\"set\":\"138 lbs × 6 · RIR 1\"}],\"sets\":[\"132.5 lbs × 8 · RIR 2\",\"138 lbs × 6 · RIR 1\"],\"unit\":\"lbs\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}],\"volumeIsPartial\":false,\"volumeLbs\":1885}"
        try await expect(ctx, "kg", "get_session_detail", args, kg)
        try await expect(ctx, "lbs", "get_session_detail", args, lbs)
    }

    /// The bodyweight-added path: NO e1RM anywhere, `BW × 8` carries no unit token, `+10 kg` does.
    func testGolden_sessionDetail_bodyweightAdded() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let args = "{\"sessionId\":\"\(pullID.uuidString)\"}"
        let kg = "{\"bestSetsPerVariation\":[{\"bestSet\":\"BW × 8\",\"exerciseId\":\"pull_up\",\"label\":\"Pull-up · Wide · Overhand\",\"name\":\"Pull-up\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}],\"bodyweightKg\":80,\"date\":\"\(day(5))\",\"densityKgPerMin\":29.5,\"durationMinutes\":40,\"excludedSetCount\":0,\"exerciseNotes\":[],\"sessionId\":\"22222222-2222-2222-2222-222222222222\",\"sessionNote\":{\"audioSeconds\":12,\"hasAudio\":true,\"kind\":\"voice\",\"text\":\"voice note, 12s, no transcript\"},\"status\":\"data\",\"unit\":\"kg\",\"variations\":[{\"exerciseId\":\"pull_up\",\"loadKind\":\"externalAdded\",\"metrics\":{\"volumeKg\":1180},\"name\":\"Pull-up\",\"setRefs\":[{\"id\":\"C2000000-0000-0000-0000-000000000001\",\"position\":1,\"set\":\"BW × 8\"},{\"id\":\"C2000000-0000-0000-0000-000000000002\",\"position\":2,\"set\":\"+10 kg × 6\"}],\"sets\":[\"BW × 8\",\"+10 kg × 6\"],\"unit\":\"kg\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}],\"volumeIsPartial\":false,\"volumeKg\":1180}"
        let lbs = "{\"bestSetsPerVariation\":[{\"bestSet\":\"BW × 8\",\"exerciseId\":\"pull_up\",\"label\":\"Pull-up · Wide · Overhand\",\"name\":\"Pull-up\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}],\"bodyweightLbs\":176.5,\"date\":\"\(day(5))\",\"densityLbsPerMin\":65,\"durationMinutes\":40,\"excludedSetCount\":0,\"exerciseNotes\":[],\"sessionId\":\"22222222-2222-2222-2222-222222222222\",\"sessionNote\":{\"audioSeconds\":12,\"hasAudio\":true,\"kind\":\"voice\",\"text\":\"voice note, 12s, no transcript\"},\"status\":\"data\",\"unit\":\"lbs\",\"variations\":[{\"exerciseId\":\"pull_up\",\"loadKind\":\"externalAdded\",\"metrics\":{\"volumeLbs\":2601.5},\"name\":\"Pull-up\",\"setRefs\":[{\"id\":\"C2000000-0000-0000-0000-000000000001\",\"position\":1,\"set\":\"BW × 8\"},{\"id\":\"C2000000-0000-0000-0000-000000000002\",\"position\":2,\"set\":\"+22 lbs × 6\"}],\"sets\":[\"BW × 8\",\"+22 lbs × 6\"],\"unit\":\"lbs\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}],\"volumeIsPartial\":false,\"volumeLbs\":2601.5}"
        try await expect(ctx, "kg", "get_session_detail", args, kg)
        try await expect(ctx, "lbs", "get_session_detail", args, lbs)
    }

    func testGolden_resolveExercise() async throws {
        // Build 7e. Unit-invariant (no weights). Bundled-only seed store, so Dip resolves from the catalog
        // regardless of logged sets. `.sortedKeys` orders match < resolution < status, and inside match
        // dimensions < exerciseId < isArchived < matchedVia < name.
        // DELIBERATE SHAPE CHANGE (Issue 1 steps 2–3, 2026-10-04): a confident match now carries the exercise's
        // `dimensions` — each {key, label, options}, catalog order, and NO default — so Coach knows what to ask.
        // Dip has none (an empty list); the pull-up line pins the full shape.
        let ctx = try makeContext(); try seed(ctx)
        let confident = #"{"match":{"dimensions":[],"exerciseId":"dip","isArchived":false,"matchedVia":"soundex","name":"Dip"},"resolution":"confident","status":"data"}"#
        try await expect(ctx, "kg", "resolve_exercise", #"{"name":"deep"}"#, confident)
        let pullUp = #"{"match":{"dimensions":[{"key":"grip_width","label":"Grip Width","options":["Wide","Standard","Narrow"]},{"key":"grip_direction","label":"Grip Direction","options":["Overhand","Neutral","Underhand"]}],"exerciseId":"pull_up","isArchived":false,"matchedVia":"exact","name":"Pull-up"},"resolution":"confident","status":"data"}"#
        try await expect(ctx, "kg", "resolve_exercise", #"{"name":"pull-up"}"#, pullUp)
        let miss = #"{"message":"No exercise matches 'rap range'. Call list_exercises for the exercises the user has logged, or list_exercise_library for every exercise.","status":"empty"}"#
        try await expect(ctx, "kg", "resolve_exercise", #"{"name":"rap range"}"#, miss)
    }

    func testGolden_variationTrend() async throws {
        let ctx = try makeContext(); try seed(ctx)
        // Each result carries `period` (the days of last_90_days), sorted between "metric" and "series".
        let period = last90Period
        let benchArgs = { (m: String) in "{\"exerciseId\":\"bench_press\",\"variationKey\":\"\(self.benchKey)\",\"metric\":\"\(m)\",\"range\":\"last_90_days\"}" }
        try await expect(ctx, "kg", "get_variation_trend", benchArgs("e1RM"), "{\"exerciseId\":\"bench_press\",\"metric\":\"e1rm\",\(period),\"series\":[{\"date\":\"\(day(3))\",\"valueKg\":76}],\"status\":\"data\",\"unit\":\"kg\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}")
        try await expect(ctx, "lbs", "get_variation_trend", benchArgs("e1RM"), "{\"exerciseId\":\"bench_press\",\"metric\":\"e1rm\",\(period),\"series\":[{\"date\":\"\(day(3))\",\"valueLbs\":167.5}],\"status\":\"data\",\"unit\":\"lbs\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}")
        try await expect(ctx, "kg", "get_variation_trend", benchArgs("volume"), "{\"exerciseId\":\"bench_press\",\"metric\":\"volume\",\(period),\"series\":[{\"date\":\"\(day(3))\",\"valueKg\":855}],\"status\":\"data\",\"unit\":\"kg\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\"}")

        let pullArgs = { (m: String) in "{\"exerciseId\":\"pull_up\",\"variationKey\":\"\(self.pullKey)\",\"metric\":\"\(m)\",\"range\":\"last_90_days\"}" }
        try await expect(ctx, "kg", "get_variation_trend", pullArgs("heaviest_load"), "{\"exerciseId\":\"pull_up\",\"metric\":\"heaviest_load\",\(period),\"series\":[{\"date\":\"\(day(5))\",\"valueKg\":10}],\"status\":\"data\",\"unit\":\"kg\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}")
        try await expect(ctx, "lbs", "get_variation_trend", pullArgs("heaviest_load"), "{\"exerciseId\":\"pull_up\",\"metric\":\"heaviest_load\",\(period),\"series\":[{\"date\":\"\(day(5))\",\"valueLbs\":22}],\"status\":\"data\",\"unit\":\"lbs\",\"variationKey\":\"pull_up|grip_direction=overhand|grip_width=wide\"}")
    }

    // MARK: - Build 7b tools

    /// `list_routines` — one routine with two entries (bench flat barbell, then dip) plus an empty
    /// routine. Fixed routine ids so the output is byte-stable. Labels are the canonical
    /// `VariationFormatting.entryLabel` strings; the tool carries NO weight, so it is unit-invariant.
    func testGolden_listRoutines() async throws {
        let ctx = try makeContext()
        let pushID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let blankID = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let benchEntryID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let dipEntryID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        ctx.insert(Routine(id: pushID, name: "Push Day", sortOrder: 0))
        ctx.insert(RoutineExercise(id: benchEntryID, routineID: pushID, orderIndex: 0, exerciseID: "bench_press",
                                   variationKey: "bench_press|angle=flat|equipment=barbell"))
        ctx.insert(RoutineExercise(id: dipEntryID, routineID: pushID, orderIndex: 1, exerciseID: "dip", variationKey: "dip"))
        ctx.insert(Routine(id: blankID, name: "Blank", sortOrder: 1))
        try ctx.save()

        let expected = #"{"routineCount":2,"routines":[{"entries":[{"exerciseId":"bench_press","id":"11111111-1111-1111-1111-111111111111","label":"Bench Press · Flat · Barbell","variationKey":"bench_press|angle=flat|equipment=barbell"},{"exerciseId":"dip","id":"22222222-2222-2222-2222-222222222222","label":"Dip","variationKey":"dip"}],"entryCount":2,"id":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA","name":"Push Day"},{"entries":[],"entryCount":0,"id":"BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB","name":"Blank"}],"status":"data"}"#
        for unit in ["kg", "lbs"] {
            try await expect(ctx, unit, "list_routines", "{}", expected)
        }
    }

    /// `list_exercise_library` — the six built-in exercises (never logged here, so setsLogged 0) followed
    /// by one custom exercise (never logged, active). Pins the four-state fields (isCustom / isArchived /
    /// setsLogged), the built-in-then-custom ordering, and unit-invariance (the library carries no weight).
    func testGolden_listExerciseLibrary() async throws {
        let ctx = try makeContext()
        ctx.insert(CustomExercise(id: "custom_row1", name: "Barbell Row", dimensionsJSON: "[]",
                                  loadType: "barbell", loadKind: "external"))
        try ctx.save()

        let expected = #"{"exerciseCount":7,"exercises":[{"exerciseId":"bench_press","isArchived":false,"isCustom":false,"loadKind":"external","name":"Bench Press","setsLogged":0},{"exerciseId":"squat","isArchived":false,"isCustom":false,"loadKind":"external","name":"Squat","setsLogged":0},{"exerciseId":"deadlift","isArchived":false,"isCustom":false,"loadKind":"external","name":"Deadlift","setsLogged":0},{"exerciseId":"overhead_press","isArchived":false,"isCustom":false,"loadKind":"external","name":"Overhead Press","setsLogged":0},{"exerciseId":"pull_up","isArchived":false,"isCustom":false,"loadKind":"externalAdded","name":"Pull-up","setsLogged":0},{"exerciseId":"dip","isArchived":false,"isCustom":false,"loadKind":"externalAdded","name":"Dip","setsLogged":0},{"exerciseId":"custom_row1","isArchived":false,"isCustom":true,"loadKind":"external","name":"Barbell Row","setsLogged":0}],"status":"data"}"#
        for unit in ["kg", "lbs"] {
            try await expect(ctx, unit, "list_exercise_library", "{}", expected)
        }
    }

    /// `get_personal_records` — bench (external: all four kinds) and pull-up (externalAdded: NO e1RM).
    /// Each record carries the day it was first set beside its value (`…Date`, yyyy-MM-dd): bench's four are the
    /// bench workout's day, the pull-up's three its day; the sets are compared in one total order, so a tie could not
    /// move a day. The variation order is the unique-variationKey comparator (bench sortOrder 1 before pull-up 5).
    /// Both units, no mixed-unit result.
    func testGolden_personalRecords() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let kg = #"{"personalRecords":[{"exerciseId":"bench_press","loadKind":"external","name":"Bench Press","records":{"bestE1RMDate":"\#(day(3))","bestE1RMKg":76,"bestVolumeDate":"\#(day(3))","bestVolumeKg":480,"heaviestLoadDate":"\#(day(3))","heaviestLoadKg":62.5,"mostReps":8,"mostRepsDate":"\#(day(3))"},"unit":"kg","variationKey":"bench_press|angle=flat|equipment=barbell"},{"exerciseId":"pull_up","loadKind":"externalAdded","name":"Pull-up","records":{"bestVolumeDate":"\#(day(5))","bestVolumeKg":640,"heaviestLoadDate":"\#(day(5))","heaviestLoadKg":10,"mostReps":8,"mostRepsDate":"\#(day(5))"},"unit":"kg","variationKey":"pull_up|grip_direction=overhand|grip_width=wide"}],"status":"data","variationCount":2}"#
        let lbs = #"{"personalRecords":[{"exerciseId":"bench_press","loadKind":"external","name":"Bench Press","records":{"bestE1RMDate":"\#(day(3))","bestE1RMLbs":167.5,"bestVolumeDate":"\#(day(3))","bestVolumeLbs":1058,"heaviestLoadDate":"\#(day(3))","heaviestLoadLbs":138,"mostReps":8,"mostRepsDate":"\#(day(3))"},"unit":"lbs","variationKey":"bench_press|angle=flat|equipment=barbell"},{"exerciseId":"pull_up","loadKind":"externalAdded","name":"Pull-up","records":{"bestVolumeDate":"\#(day(5))","bestVolumeLbs":1411,"heaviestLoadDate":"\#(day(5))","heaviestLoadLbs":22,"mostReps":8,"mostRepsDate":"\#(day(5))"},"unit":"lbs","variationKey":"pull_up|grip_direction=overhand|grip_width=wide"}],"status":"data","variationCount":2}"#
        try await expect(ctx, "kg", "get_personal_records", "{}", kg)
        try await expect(ctx, "lbs", "get_personal_records", "{}", lbs)
    }

    /// `get_settings` — the narrow display-unit + bar-weight pair, bar weight converted (20.41 kg = 45 lb).
    /// Built with an injected bar-weight provider so the golden never reads the machine's real defaults.
    func testGolden_settings() async throws {
        let ctx = try makeContext()
        func reg(_ unit: String) -> AgentToolRegistry {
            AgentToolRegistry(context: ctx, now: { self.now },
                              displayUnitProvider: FixedDisplayUnitProvider(unit),
                              barWeightProvider: FixedBarWeightProvider(20.41))
        }
        let kg = try await reg("kg").execute(name: "get_settings", argumentsJSON: "{}")
        XCTAssertEqual(kg, #"{"barWeightKg":20.5,"displayUnit":"kg","status":"data","unit":"kg"}"#)
        let lbs = try await reg("lbs").execute(name: "get_settings", argumentsJSON: "{}")
        XCTAssertEqual(lbs, #"{"barWeightLbs":45,"displayUnit":"lbs","status":"data","unit":"lbs"}"#)
    }

    /// The two non-`data` states, which the 5.4 permission-gated tools reuse.
    func testGolden_unavailableAndErrorStates() async throws {
        let ctx = try makeContext(); try seed(ctx)
        try await expect(ctx, "kg", "get_variation_trend",
                                     "{\"exerciseId\":\"pull_up\",\"variationKey\":\"\(pullKey)\",\"metric\":\"e1RM\",\"range\":\"last_90_days\"}", #"{"message":"e1RM is not defined for Pull-up (a bodyweight-added exercise). Use heaviest_load or volume.","status":"unavailable"}"#)
        try await expect(ctx, "kg", "get_variation_trend",
                                     #"{"exerciseId":"nope","variationKey":"x","metric":"volume","range":"all"}"#, #"{"message":"Unknown exercise id 'nope'. Resolve the exercise's name with resolve_exercise.","status":"unavailable"}"#)
        // A valid exercise and metric with a range value that no longer exists: refused, never a default period.
        try await expect(ctx, "kg", "get_variation_trend",
                                     "{\"exerciseId\":\"bench_press\",\"variationKey\":\"\(benchKey)\",\"metric\":\"volume\",\"range\":\"last_3_months\"}", #"{"message":"Unknown period 'last_3_months'. Use this_week, last_week, this_month, last_month, this_year, last_year, last_7_days, last_30_days, last_90_days, last_365_days or all — or pass from and to.","status":"unavailable"}"#)
        try await expect(ctx, "kg", "no_such_tool", "{}", #"{"message":"unknown tool 'no_such_tool'","status":"error"}"#)
    }

    func testGolden_emptyStates() async throws {
        let ctx = try makeContext()
        try await expect(ctx, "kg", "list_exercises", "{}", #"{"message":"No finished workouts logged yet.","status":"empty"}"#)
        try await expect(ctx, "kg", "get_training_summary", #"{"range":"last_month"}"#, #"{"message":"No finished sessions in this range.","status":"empty"}"#)
        try await expect(ctx, "kg", "get_noted_sessions", #"{"range":"last_month"}"#, #"{"message":"No sessions with notes in this range.","status":"empty"}"#)
        // Two dates: the same empty line, word for word.
        try await expect(ctx, "kg", "get_training_summary", #"{"from":"2026-08-01","to":"2026-08-17"}"#, #"{"message":"No finished sessions in this range.","status":"empty"}"#)
        try await expect(ctx, "kg", "get_session_detail", #"{"sessionId":"not-a-uuid"}"#, #"{"message":"No finished session with id 'not-a-uuid'.","status":"empty"}"#)
    }
}
