import XCTest
import SwiftData
@testable import FitLog

/// The period figures, the week-by-week split and the comparison of two periods (decisions 15–17) of
/// `get_training_summary`. The clock is Tuesday 2026-12-29 12:00 local and the calendar Gregorian in the machine's zone,
/// first weekday Sunday. The three-workout fixture, written as literals (body weight 80 each):
///   W1 2026-12-02 10:00–11:00 (60 min): bench working 100 × 5, bench working 100 × 5, bench WARM-UP 60 × 5, squat
///      working 140 × 3 — 3 working sets, 1000 + 420 = 1420 kg.
///   W2 2026-12-09 10:00–10:45 (45 min): bench working 80 × 10, leg_press STACK working × 10 (position 9) — 2 working
///      sets, 800 kg (the stack set carries no kilograms).
///   W3 2026-12-16 10:00–10:50 (50 min): pull_up BODYWEIGHT working, added 0, × 10 — 1 working set, 80 × 10 = 800 kg.
/// Totals: 3 workouts, 6 working sets, 155 minutes, 3020 kg. Every test is CODE-level; the PLANT line names the change
/// that turns it red.
@MainActor
final class AgentPeriodFiguresTests: XCTestCase {

    private let pullKey = "pull_up|grip_direction=overhand|grip_width=wide"
    private var now: Date { PeriodFixture.moment(2026, 12, 29, 12) }

    private func call(_ ctx: ModelContext, _ args: String, unit: String = "kg") async throws -> [String: Any] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 1
        let fixedNow = now
        let registry = AgentToolRegistry(context: ctx, now: { fixedNow }, calendar: calendar,
                                         displayUnitProvider: FixedDisplayUnitProvider(unit))
        let json = try await registry.execute(name: "get_training_summary", argumentsJSON: args)
        return (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    /// A finished workout on the stored day `y-m-d` from 10:00, lasting `minutes` (nil: no end recorded).
    @discardableResult
    private func session(_ ctx: ModelContext, _ dayKey: String, _ y: Int, _ m: Int, _ d: Int, minutes: Int?,
                         bodyweightKg: Double? = 80) -> WorkoutSession {
        let start = PeriodFixture.moment(y, m, d, 10)
        let end = minutes.map { start.addingTimeInterval(Double($0) * 60) }
        let session = WorkoutSession(startedAt: start, finishedAt: end, dayKey: dayKey, status: "finished",
                                     lastInteractionAt: end ?? start, bodyweightKg: bodyweightKg)
        ctx.insert(session)
        return session
    }

    private func set(_ ctx: ModelContext, _ session: WorkoutSession, _ exerciseID: String, _ variationKey: String,
                     kg: Double?, reps: Int, order: Int, kind: String = "working", mode: LoadMode = .external,
                     stack: Int? = nil) {
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
                              externalLoadKg: kg, reps: reps, orderIndex: order, setKind: kind,
                              loggedAt: session.startedAt.addingTimeInterval(Double(order + 1) * 60),
                              loadMode: mode.rawValue, stackPosition: stack))
    }

    /// W1, W2 and W3 of the type doc; `w3BodyweightKg` nil makes W3's pull-up set unweighable.
    private func seedThree(_ ctx: ModelContext, w3BodyweightKg: Double? = 80) throws {
        let w1 = session(ctx, "2026-12-02", 2026, 12, 2, minutes: 60)
        set(ctx, w1, "bench_press", PeriodFixture.benchKey, kg: 100, reps: 5, order: 0)
        set(ctx, w1, "bench_press", PeriodFixture.benchKey, kg: 100, reps: 5, order: 1)
        set(ctx, w1, "bench_press", PeriodFixture.benchKey, kg: 60, reps: 5, order: 2, kind: "warmup")
        set(ctx, w1, "squat", PeriodFixture.squatKey, kg: 140, reps: 3, order: 3)
        let w2 = session(ctx, "2026-12-09", 2026, 12, 9, minutes: 45)
        set(ctx, w2, "bench_press", PeriodFixture.benchKey, kg: 80, reps: 10, order: 0)
        set(ctx, w2, "leg_press", "leg_press", kg: nil, reps: 10, order: 1, mode: .stack, stack: 9)
        let w3 = session(ctx, "2026-12-16", 2026, 12, 16, minutes: 50, bodyweightKg: w3BodyweightKg)
        set(ctx, w3, "pull_up", pullKey, kg: 0, reps: 10, order: 0, mode: .bodyweight)
        try ctx.save()
    }

    private let december = #"{"from":"2026-12-01","to":"2026-12-29"}"#

    private func exercise(_ result: [String: Any], _ id: String) -> [String: Any]? {
        (result["perExerciseSessionCounts"] as? [[String: Any]])?.first { $0["exerciseId"] as? String == id }
    }

    private func averages(_ object: [String: Any]?) -> [String: Any] {
        object?["averagesPerWorkout"] as? [String: Any] ?? [:]
    }

    // MARK: - P14 — the period figures

    /// P14 — THE PERIOD FIGURES, HAND-COMPUTED. Over 2026-12-01 to 2026-12-29: 3 workouts, 6 working sets (the warm-up
    /// never), 155 minutes, 3020 kg; per workout 6 / 3 = 2.0 sets, 155 / 3 = 51.7 minutes, 3020 / 3 = 1006.7 kg. Per
    /// exercise: bench 3 sets, 1000 + 800 = 1800 kg; squat 1, 420; pull-up 1, 800; leg press 1 set, no volume key, 1
    /// excluded. PLANT: count the warm-up as a working set, divide an average by the working-set count, or give the
    /// stack exercise a 0 volume → RED.
    func testPeriodFigures_handComputed() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedThree(ctx)

        let result = try await call(ctx, december)
        XCTAssertEqual(result["sessionCount"] as? Int, 3)
        XCTAssertEqual(result["workingSetCount"] as? Int, 6, "every working set, the stack one included; no warm-up")
        XCTAssertEqual(result["trainedMinutes"] as? Int, 155, "60 + 45 + 50")
        XCTAssertEqual(result["totalVolumeKg"] as? Double, 3020)
        let perWorkout = averages(result)
        XCTAssertEqual(perWorkout["workingSets"] as? Double, 2.0)
        XCTAssertEqual(perWorkout["minutes"] as? Double, 51.7)
        XCTAssertEqual(perWorkout["volumeKg"] as? Double, 1006.7)

        let bench = exercise(result, "bench_press")
        XCTAssertEqual(bench?["workingSets"] as? Int, 3, "two in W1 (the warm-up not), one in W2")
        XCTAssertEqual(bench?["volumeKg"] as? Double, 1800)
        XCTAssertNil(bench?["excludedSetCount"], "no stack/band set → no key")
        XCTAssertEqual(exercise(result, "squat")?["workingSets"] as? Int, 1)
        XCTAssertEqual(exercise(result, "squat")?["volumeKg"] as? Double, 420)
        XCTAssertEqual(exercise(result, "pull_up")?["workingSets"] as? Int, 1)
        XCTAssertEqual(exercise(result, "pull_up")?["volumeKg"] as? Double, 800, "body weight 80 × 10")
        let legPress = exercise(result, "leg_press")
        XCTAssertEqual(legPress?["workingSets"] as? Int, 1)
        XCTAssertNil(legPress?["volumeKg"], "a stack set brings no kilograms: no volume, never a 0")
        XCTAssertEqual(legPress?["excludedSetCount"] as? Int, 1)
    }

    /// P14 — AN UNWEIGHABLE SET DROPS THE AVERAGE VOLUME. W3 with no stored body weight: `volumeIsPartial` true, the
    /// total 2220, the averages hold sets and minutes but no volume, and the pull-up entry has no volume. PLANT: average
    /// a partial volume, or give the pull-up a 0 volume → RED.
    func testPeriodFigures_unweighableSet_dropsAverageVolume() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedThree(ctx, w3BodyweightKg: nil)

        let result = try await call(ctx, december)
        XCTAssertEqual(result["volumeIsPartial"] as? Bool, true)
        XCTAssertEqual(result["totalVolumeKg"] as? Double, 2220, "1420 + 800; the pull-up set could not be weighed")
        let perWorkout = averages(result)
        XCTAssertNotNil(perWorkout["workingSets"])
        XCTAssertNotNil(perWorkout["minutes"])
        XCTAssertNil(perWorkout["volumeKg"], "a partial volume has no average")
        XCTAssertNil(exercise(result, "pull_up")?["volumeKg"])
    }

    /// P14 — THE KEYS FOLLOW THE UNIT. In lbs the average volume is `volumeLbs` = round1(totalVolumeLbs / 3), with no
    /// `volumeKg`, and every per-exercise volume key ends "Lbs". PLANT: average the kilograms and convert after, or
    /// hard-code a kg key → RED.
    func testPeriodFigures_lbs_keyNames() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedThree(ctx)

        let result = try await call(ctx, december, unit: "lbs")
        let total = try XCTUnwrap(result["totalVolumeLbs"] as? Double)
        let perWorkout = averages(result)
        XCTAssertEqual(perWorkout["volumeLbs"] as? Double, ((total / 3) * 10).rounded() / 10,
                       "the shown total divided by the workouts, to one decimal")
        XCTAssertNil(perWorkout["volumeKg"])
        let entries = try XCTUnwrap(result["perExerciseSessionCounts"] as? [[String: Any]])
        let volumeKeys = entries.flatMap { $0.keys.filter { $0.hasPrefix("volume") } }
        XCTAssertFalse(volumeKeys.isEmpty)
        XCTAssertTrue(volumeKeys.allSatisfy { $0.hasSuffix("Lbs") }, "\(volumeKeys)")
    }

    /// P14 — A WORKOUT WITH NO END COUNTS 0 MINUTES. A fourth finished workout with no `finishedAt` adds a session and
    /// 0 to `trainedMinutes` (still 155). PLANT: skip the workout, or count it from its start to now → RED.
    func testPeriodFigures_workoutWithNoEnd_countsZeroMinutes() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedThree(ctx)
        let open = session(ctx, "2026-12-20", 2026, 12, 20, minutes: nil)
        set(ctx, open, "bench_press", PeriodFixture.benchKey, kg: 50, reps: 5, order: 0)
        try ctx.save()

        let result = try await call(ctx, december)
        XCTAssertEqual(result["sessionCount"] as? Int, 4)
        XCTAssertEqual(result["trainedMinutes"] as? Int, 155, "no end → 0 minutes")
    }

    // MARK: - P15 — week by week

    /// P15 — FIVE WEEKS, CUT TO THE PERIOD. `weekly` true over 2026-12-01 (a Tuesday) to 2026-12-29, weeks from Sunday:
    /// exactly five entries, the first 12-01 to 12-05 and the last 12-27 to 12-29; W1, W2, W3 each in their week; the
    /// last two weeks listed with zeros; the weeks' sessions and working sets sum to the totals. Without `weekly`, no
    /// `weeks`. PLANT: leave the first week uncut (from 11-29), drop an empty week, or start weeks on Monday → RED.
    func testWeekly_fiveWeeksCutToPeriod() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedThree(ctx)

        let result = try await call(ctx, #"{"from":"2026-12-01","to":"2026-12-29","weekly":true}"#)
        let weeks = try XCTUnwrap(result["weeks"] as? [[String: Any]])
        XCTAssertEqual(weeks.count, 5)
        XCTAssertEqual(weeks.map { $0["from"] as? String },
                       ["2026-12-01", "2026-12-06", "2026-12-13", "2026-12-20", "2026-12-27"])
        XCTAssertEqual(weeks.map { $0["to"] as? String },
                       ["2026-12-05", "2026-12-12", "2026-12-19", "2026-12-26", "2026-12-29"])
        let expected: [(sessions: Int, sets: Int, minutes: Int, volume: Double)] = [
            (1, 3, 60, 1420), (1, 2, 45, 800), (1, 1, 50, 800), (0, 0, 0, 0), (0, 0, 0, 0),
        ]
        for (week, figures) in zip(weeks, expected) {
            let label = week["from"] as? String ?? "?"
            XCTAssertEqual(week["sessionCount"] as? Int, figures.sessions, label)
            XCTAssertEqual(week["workingSetCount"] as? Int, figures.sets, label)
            XCTAssertEqual(week["trainedMinutes"] as? Int, figures.minutes, label)
            XCTAssertEqual(week["volumeKg"] as? Double, figures.volume, label)
        }
        XCTAssertEqual(weeks.compactMap { $0["sessionCount"] as? Int }.reduce(0, +), 3)
        XCTAssertEqual(weeks.compactMap { $0["workingSetCount"] as? Int }.reduce(0, +), 6)

        let plain = try await call(ctx, december)
        XCTAssertNil(plain["weeks"], "no weekly → no weeks")
        XCTAssertNil(plain["weeksNote"])
    }

    /// P15 — ALL HAS NO WEEKS. `weekly` true with range all: no `weeks`, and `weeksNote` exactly decision 16's line.
    /// PLANT: split all from its first workout, or drop the note → RED.
    func testWeekly_all_givesTheNote() async throws {
        let ctx = try PeriodFixture.makeContext()
        try seedThree(ctx)

        let result = try await call(ctx, #"{"range":"all","weekly":true}"#)
        XCTAssertNil(result["weeks"])
        XCTAssertEqual(result["weeksNote"] as? String, "A week-by-week split needs a period with a first and a last day.")
    }

    // MARK: - P16 — two periods side by side

    /// `count` finished workouts on days 1…count of `month` (2026), each one bench working set 100 × 5 over 60 minutes;
    /// the workout on `partialDay` instead holds a bodyweight pull-up working set with no stored body weight.
    private func benchWorkouts(_ ctx: ModelContext, month: Int, count: Int, partialDay: Int? = nil) {
        for day in 1...count {
            let dayKey = String(format: "2026-%02d-%02d", month, day)
            if day == partialDay {
                let workout = session(ctx, dayKey, 2026, month, day, minutes: 60, bodyweightKg: nil)
                set(ctx, workout, "pull_up", pullKey, kg: 0, reps: 10, order: 0, mode: .bodyweight)
            } else {
                let workout = session(ctx, dayKey, 2026, month, day, minutes: 60)
                set(ctx, workout, "bench_press", PeriodFixture.benchKey, kg: 100, reps: 5, order: 0)
            }
        }
    }

    private func change(_ result: [String: Any], _ key: String) -> [String: Any]? {
        (result["change"] as? [String: Any])?[key] as? [String: Any]
    }

    private func averageChange(_ result: [String: Any], _ key: String) -> [String: Any]? {
        ((result["change"] as? [String: Any])?["averagesPerWorkout"] as? [String: Any])?[key] as? [String: Any]
    }

    /// P16 — FOURTEEN AGAINST TWELVE. this_month (14 workouts) against last_month (12): `comparison` names last_month
    /// 2026-11-01 to 2026-11-30 and 12 sessions; every total changes by 2/12 → 17 % (2 sessions, 2 sets, 120 minutes,
    /// 1000 kg) and every average by 0 (0 %). PLANT: take the percent of the first period's figure (14 % ), or round
    /// toward zero → RED.
    func testComparison_fourteenAgainstTwelve() async throws {
        let ctx = try PeriodFixture.makeContext()
        benchWorkouts(ctx, month: 12, count: 14)
        benchWorkouts(ctx, month: 11, count: 12)
        try ctx.save()

        let result = try await call(ctx, #"{"range":"this_month","compareRange":"last_month"}"#)
        let comparison = result["comparison"] as? [String: Any]
        XCTAssertEqual(comparison?["period"] as? [String: String],
                       ["name": "last_month", "from": "2026-11-01", "to": "2026-11-30"])
        XCTAssertEqual(comparison?["sessionCount"] as? Int, 12)

        XCTAssertEqual(change(result, "sessionCount")?["difference"] as? Int, 2)
        XCTAssertEqual(change(result, "sessionCount")?["percent"] as? Int, 17)
        XCTAssertEqual(change(result, "workingSetCount")?["difference"] as? Int, 2)
        XCTAssertEqual(change(result, "workingSetCount")?["percent"] as? Int, 17)
        XCTAssertEqual(change(result, "trainedMinutes")?["difference"] as? Int, 120)
        XCTAssertEqual(change(result, "trainedMinutes")?["percent"] as? Int, 17)
        XCTAssertEqual(change(result, "totalVolumeKg")?["difference"] as? Double, 1000)
        XCTAssertEqual(change(result, "totalVolumeKg")?["percent"] as? Int, 17)
        for key in ["workingSets", "minutes", "volumeKg"] {
            XCTAssertEqual(averageChange(result, key)?["difference"] as? Double, 0, key)
            XCTAssertEqual(averageChange(result, key)?["percent"] as? Int, 0, key)
        }
    }

    /// P16 — AN EMPTY SECOND PERIOD HAS NO PERCENT. Against 2026-10-01 to 2026-10-31 (no workout): `comparison` holds
    /// 0 sessions, 0 working sets and averages of 0; `change.sessionCount` is a difference of 14 with no percent, and no
    /// change entry has a percent. PLANT: give a percent for a base of 0, or return `empty` for an empty second → RED.
    func testComparison_emptySecond_noPercent() async throws {
        let ctx = try PeriodFixture.makeContext()
        benchWorkouts(ctx, month: 12, count: 14)
        try ctx.save()

        let result = try await call(ctx, #"{"range":"this_month","compareFrom":"2026-10-01","compareTo":"2026-10-31"}"#)
        let comparison = result["comparison"] as? [String: Any]
        XCTAssertEqual(comparison?["sessionCount"] as? Int, 0)
        XCTAssertEqual(comparison?["workingSetCount"] as? Int, 0)
        let perWorkout = averages(comparison)
        XCTAssertEqual(perWorkout["workingSets"] as? Double, 0)
        XCTAssertEqual(perWorkout["minutes"] as? Double, 0)
        XCTAssertEqual(perWorkout["volumeKg"] as? Double, 0, "present as 0, the empty volume is not partial")

        XCTAssertEqual(change(result, "sessionCount")?["difference"] as? Int, 14)
        XCTAssertNil(change(result, "sessionCount")?["percent"])
        let changeObject = try XCTUnwrap(result["change"] as? [String: Any])
        var entries = changeObject.values.compactMap { $0 as? [String: Any] }.filter { $0["difference"] != nil }
        entries += (changeObject["averagesPerWorkout"] as? [String: Any])?.values.compactMap { $0 as? [String: Any] } ?? []
        XCTAssertEqual(entries.count, 7, "four totals and three averages")
        XCTAssertTrue(entries.allSatisfy { $0["percent"] == nil }, "every base is 0 → no percent anywhere")
    }

    /// P16 — A PARTIAL VOLUME DROPS BOTH VOLUME CHANGES. One November workout holds an unweighable pull-up set →
    /// `comparison.volumeIsPartial` true → `change` has no total-volume and no average-volume entry, while the
    /// session, set and minute entries stay; the mirror (the partial workout in December) gives the same absence.
    /// PLANT: compare a partial volume, or check only the second period's flag → RED.
    func testComparison_partialVolume_dropsVolumeChanges() async throws {
        for partialMonth in [11, 12] {
            let ctx = try PeriodFixture.makeContext()
            benchWorkouts(ctx, month: 12, count: 14, partialDay: partialMonth == 12 ? 3 : nil)
            benchWorkouts(ctx, month: 11, count: 12, partialDay: partialMonth == 11 ? 3 : nil)
            try ctx.save()

            let result = try await call(ctx, #"{"range":"this_month","compareRange":"last_month"}"#)
            let label = "partial workout in month \(partialMonth)"
            if partialMonth == 11 {
                XCTAssertEqual((result["comparison"] as? [String: Any])?["volumeIsPartial"] as? Bool, true, label)
            } else {
                XCTAssertEqual(result["volumeIsPartial"] as? Bool, true, label)
            }
            XCTAssertNil(change(result, "totalVolumeKg"), label)
            XCTAssertNil(averageChange(result, "volumeKg"), label)
            XCTAssertNotNil(change(result, "sessionCount"), label)
            XCTAssertNotNil(change(result, "workingSetCount"), label)
            XCTAssertNotNil(change(result, "trainedMinutes"), label)
        }
    }

    /// P16 — THE PERCENT ROUNDS HALF AWAY FROM ZERO. 9 workouts against 8: +1 is 12.5 % → 13; 7 against 8: −1 is
    /// −12.5 % → −13. PLANT: round half to even, or truncate → RED.
    func testComparison_percentRoundsHalfAwayFromZero() async throws {
        let up = try PeriodFixture.makeContext()
        benchWorkouts(up, month: 12, count: 9)
        benchWorkouts(up, month: 11, count: 8)
        try up.save()
        let more = try await call(up, #"{"range":"this_month","compareRange":"last_month"}"#)
        XCTAssertEqual(change(more, "sessionCount")?["difference"] as? Int, 1)
        XCTAssertEqual(change(more, "sessionCount")?["percent"] as? Int, 13)

        let down = try PeriodFixture.makeContext()
        benchWorkouts(down, month: 12, count: 7)
        benchWorkouts(down, month: 11, count: 8)
        try down.save()
        let fewer = try await call(down, #"{"range":"this_month","compareRange":"last_month"}"#)
        XCTAssertEqual(change(fewer, "sessionCount")?["difference"] as? Int, -1)
        XCTAssertEqual(change(fewer, "sessionCount")?["percent"] as? Int, -13)
    }
}
