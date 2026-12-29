import XCTest
import SwiftData
@testable import FitLog

/// Coach's summary over a period (decision 10): `get_training_summary` takes the workouts of its range by the one
/// period rule — a finished workout by its DAY, whole — and reads EVERY figure from those same workouts (count, span,
/// list, per-exercise counts, volume); an exercise counts a workout only through a WORKING set; `volumeIsPartial` means
/// only an unweighable kg-bearing set; the stack/band working sets are `excludedSetCount`, with `excludedVolumeNote`
/// when above 0. `get_noted_sessions` takes its workouts by the same rule. `now` is 2026-07-01 12:00 local, so
/// "last_month" is the P6 fixture's range (`PeriodFixture`). Every test is CODE-level; the PLANT line names the change
/// that turns it red.
@MainActor
final class AgentPeriodSummaryTests: XCTestCase {

    private var now: Date { PeriodFixture.moment(2026, 7, 1, 12) }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        let fixedNow = now
        return AgentToolRegistry(context: ctx, now: { fixedNow }, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func call(_ ctx: ModelContext, _ name: String, _ args: String) async throws -> [String: Any] {
        let json = try await registry(ctx).execute(name: name, argumentsJSON: args)
        return (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    private func sessionIds(_ obj: [String: Any]) -> [String] {
        (obj["sessions"] as? [[String: Any]])?.compactMap { $0["sessionId"] as? String } ?? []
    }

    private func exerciseIds(_ obj: [String: Any]) -> Set<String> {
        Set((obj["perExerciseSessionCounts"] as? [[String: Any]])?.compactMap { $0["exerciseId"] as? String } ?? [])
    }

    // MARK: - P10 — one set of workouts

    /// P10 — COACH'S SUMMARY USES ONE SET OF WORKOUTS. Over "last_month" (from workout A's day), the summary holds
    /// exactly A: `sessionCount` 1, `sessions` = [A], a span of A's day, and a total volume of both of A's sets (830)
    /// and nothing of B. PLANT: count the workouts one way and sum the sets another (e.g. the volume by each set's
    /// `loggedAt`, 1780; or the workouts by `startedAt`, empty) → RED.
    func testSummary_oneSetOfWorkouts_byDay() async throws {
        let ctx = try PeriodFixture.makeContext()
        let ids = try PeriodFixture.seed(ctx)

        let summary = try await call(ctx, "get_training_summary", #"{"range":"last_month"}"#)
        XCTAssertEqual(summary["status"] as? String, "data")
        XCTAssertEqual(summary["sessionCount"] as? Int, 1, "A, by its day; B's day is the day before")
        XCTAssertEqual(sessionIds(summary), [ids.a.uuidString], "the list holds exactly A")
        XCTAssertEqual(summary["totalVolumeKg"] as? Double, 830, "both of A's sets, nothing of B")
        let span = summary["dateSpan"] as? [String: Any]
        XCTAssertEqual(span?["from"] as? String, "2026-06-01")
        XCTAssertEqual(span?["to"] as? String, "2026-06-01")
    }

    /// `get_noted_sessions` takes its workouts by the same rule: with A and B both noted, "last_month" returns only A.
    /// PLANT: filter by `startedAt` (A started before the range's start moment) → RED (empty).
    func testNotedSessions_byDay() async throws {
        let ctx = try PeriodFixture.makeContext()
        let ids = try PeriodFixture.seed(ctx, notes: true)

        let noted = try await call(ctx, "get_noted_sessions", #"{"range":"last_month"}"#)
        XCTAssertEqual(noted["status"] as? String, "data")
        XCTAssertEqual(sessionIds(noted), [ids.a.uuidString], "only A — B's day is the day before the range")
    }

    // MARK: - P11 — excluded sets and warm-ups

    /// P11 — THE SUMMARY'S EXCLUDED SETS AND WARM-UPS. One workout in the period with a bench working set (100 × 5),
    /// one leg-press STACK working set and a squat WARM-UP only: `excludedSetCount` 1, `excludedVolumeNote` the text of
    /// `SetFormatting.excludedVolumeNote(1)`, `volumeIsPartial` false, volume 500; bench and leg press each count the
    /// workout, squat (a warm-up alone) is in no per-exercise entry. PLANT: drop the count, let a stack set set the
    /// partial flag, or count an exercise by any set kind → RED.
    func testSummary_excludedStackSet_andWarmupOnlyExercise() async throws {
        let ctx = try PeriodFixture.makeContext()
        let session = WorkoutSession(startedAt: PeriodFixture.moment(2026, 6, 15, 10),
                                     finishedAt: PeriodFixture.moment(2026, 6, 15, 11), dayKey: "2026-06-15",
                                     status: "finished", lastInteractionAt: PeriodFixture.moment(2026, 6, 15, 11),
                                     bodyweightKg: 80)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "squat", variationKey: PeriodFixture.squatKey,
                              externalLoadKg: 60, reps: 5, orderIndex: 0, setKind: "warmup",
                              loggedAt: PeriodFixture.moment(2026, 6, 15, 10, 5), loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: PeriodFixture.benchKey,
                              externalLoadKg: 100, reps: 5, orderIndex: 1, setKind: "working",
                              loggedAt: PeriodFixture.moment(2026, 6, 15, 10, 15), loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "leg_press", variationKey: "leg_press", reps: 10,
                              orderIndex: 2, setKind: "working", loggedAt: PeriodFixture.moment(2026, 6, 15, 10, 30),
                              loadMode: LoadMode.stack.rawValue, stackPosition: 9))
        try ctx.save()

        let summary = try await call(ctx, "get_training_summary", #"{"range":"last_month"}"#)
        XCTAssertEqual(summary["excludedSetCount"] as? Int, 1, "the stack working set")
        XCTAssertEqual(summary["excludedVolumeNote"] as? String, SetFormatting.excludedVolumeNote(1))
        XCTAssertEqual(summary["volumeIsPartial"] as? Bool, false, "a stack set is excluded, not a fallback")
        XCTAssertEqual(summary["totalVolumeKg"] as? Double, 500, "the bench set alone; never the warm-up")
        let exercises = exerciseIds(summary)
        XCTAssertFalse(exercises.contains("squat"), "a warm-up alone does not count the exercise")
        XCTAssertTrue(exercises.contains("bench_press"))
        XCTAssertTrue(exercises.contains("leg_press"), "a stack WORKING set counts its exercise")
    }

    /// P11 / decision 8 — a bodyweight working set whose workout stored no body weight cannot be weighed:
    /// `volumeIsPartial` true, `excludedSetCount` 0 and no `excludedVolumeNote` key. PLANT: never set the partial flag,
    /// or count the unweighable set as excluded → RED.
    func testSummary_bodyweightWithoutBodyWeight_isPartial() async throws {
        let ctx = try PeriodFixture.makeContext()
        let session = WorkoutSession(startedAt: PeriodFixture.moment(2026, 6, 15, 10),
                                     finishedAt: PeriodFixture.moment(2026, 6, 15, 11), dayKey: "2026-06-15",
                                     status: "finished", lastInteractionAt: PeriodFixture.moment(2026, 6, 15, 11),
                                     bodyweightKg: nil)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "pull_up",
                              variationKey: "pull_up|grip_direction=overhand|grip_width=wide", externalLoadKg: 0,
                              reps: 8, orderIndex: 0, setKind: "working",
                              loggedAt: PeriodFixture.moment(2026, 6, 15, 10, 5),
                              loadMode: LoadMode.bodyweight.rawValue))
        try ctx.save()

        let summary = try await call(ctx, "get_training_summary", #"{"range":"last_month"}"#)
        XCTAssertEqual(summary["volumeIsPartial"] as? Bool, true, "the pull-up set could not be weighed")
        XCTAssertEqual(summary["excludedSetCount"] as? Int, 0)
        XCTAssertNil(summary["excludedVolumeNote"], "nothing excluded → the key is absent")
    }
}
