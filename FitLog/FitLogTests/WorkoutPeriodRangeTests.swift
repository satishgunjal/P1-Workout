import XCTest
import SwiftData
@testable import FitLog

/// THE P6 FIXTURE — shared by P6 and P7 (this file) and P10 (`AgentPeriodSummaryTests`). Every moment is built with a
/// Gregorian calendar whose zone is `TimeZone.current`, so the moments' days match the app's reading (`WorkoutDay`,
/// `WorkoutPeriod`, the phone's zone).
///
/// The range runs from 2026-06-01 12:00 to 2026-07-01 12:00. Workout A — stored day 2026-06-01, 09:00 to 14:00, body
/// weight 80 — holds two flat-barbell bench working sets: 100 kg × 5 logged at 10:00 (BEFORE the range's start moment)
/// and 110 kg × 3 at 13:00 (after). Workout B — stored day 2026-05-31, from 23:00 to 2026-06-01 14:00, body weight 80 —
/// holds two squat working sets, 140 × 5 and 150 × 5, logged at 13:30 and 13:40 on 2026-06-01 (both after the start
/// moment). By the day rule A is in the range, whole (500 + 330 = 830 kg), and B is not.
@MainActor
enum PeriodFixture {
    static let benchKey = "bench_press|angle=flat|equipment=barbell"
    static let squatKey = "squat|bar_position=low_bar"

    /// The moment `y-mo-d h:mi` in `timeZone` (the test machine's zone by default), Gregorian.
    static func moment(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0,
                       in timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi)) ?? .distantPast
    }

    /// 2026-06-01 12:00 → 2026-07-01 12:00, local.
    static var range: DateInterval { DateInterval(start: moment(2026, 6, 1, 12), end: moment(2026, 7, 1, 12)) }

    static func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Inserts and saves workouts A and B (see the type doc); `notes` gives each a session note. Returns their ids.
    @discardableResult
    static func seed(_ ctx: ModelContext, notes: Bool = false) throws -> (a: UUID, b: UUID) {
        let a = WorkoutSession(startedAt: moment(2026, 6, 1, 9), finishedAt: moment(2026, 6, 1, 14),
                               dayKey: "2026-06-01", status: "finished", lastInteractionAt: moment(2026, 6, 1, 14),
                               note: notes ? "A felt strong." : nil, bodyweightKg: 80)
        let b = WorkoutSession(startedAt: moment(2026, 5, 31, 23), finishedAt: moment(2026, 6, 1, 14),
                               dayKey: "2026-05-31", status: "finished", lastInteractionAt: moment(2026, 6, 1, 14),
                               note: notes ? "B felt heavy." : nil, bodyweightKg: 80)
        ctx.insert(a)
        ctx.insert(b)
        ctx.insert(WorkoutSet(sessionID: a.id, exerciseID: "bench_press", variationKey: benchKey, externalLoadKg: 100,
                              reps: 5, orderIndex: 0, setKind: "working", loggedAt: moment(2026, 6, 1, 10),
                              loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: a.id, exerciseID: "bench_press", variationKey: benchKey, externalLoadKg: 110,
                              reps: 3, orderIndex: 1, setKind: "working", loggedAt: moment(2026, 6, 1, 13),
                              loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: b.id, exerciseID: "squat", variationKey: squatKey, externalLoadKg: 140,
                              reps: 5, orderIndex: 0, setKind: "working", loggedAt: moment(2026, 6, 1, 13, 30),
                              loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: b.id, exerciseID: "squat", variationKey: squatKey, externalLoadKg: 150,
                              reps: 5, orderIndex: 1, setKind: "working", loggedAt: moment(2026, 6, 1, 13, 40),
                              loadMode: LoadMode.external.rawValue))
        try ctx.save()
        return (a.id, b.id)
    }
}

/// The ONE period rule (decision 6, `WorkoutPeriod`) and where it applies (decision 7): a finished workout belongs to
/// a range by its DAY, whole — every set goes with its workout, whatever its own `loggedAt` — in the repository's range
/// functions (`totalVolume`, `finishedSessionCount`, `newPRCount`, `progressSeries`). A workout in progress is in no
/// range. Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class WorkoutPeriodRangeTests: XCTestCase {

    // MARK: - P6 / P7 — the repository's range functions

    /// P6 — A WORKOUT BELONGS TO A RANGE BY ITS DAY, WHOLE. Workout A (its day is the range's first day; one set logged
    /// before the start moment, one after) counts whole in `totalVolume(range:)` (830), `finishedSessionCount(range:)`
    /// (1) and `newPRCount(range:)` (6 — A's first set 4 kinds, its second e1RM + heaviest); workout B (its day is the day
    /// before; sets logged after the start moment) counts in none. PLANT: filter by each set's `loggedAt` → RED at the
    /// volume (1780); by the session's `startedAt` → count 0; PRs by `loggedAt` → 9.
    func testRange_workoutBelongsByItsDay_whole() throws {
        let ctx = try PeriodFixture.makeContext()
        try PeriodFixture.seed(ctx)
        let repo = WorkoutRepository(context: ctx)
        let range = PeriodFixture.range

        XCTAssertEqual(try repo.totalVolume(range: range).volumeKg, 830, accuracy: 0.001,
                       "both of A's sets (100 × 5 + 110 × 3), nothing of B")
        XCTAssertEqual(try repo.finishedSessionCount(range: range), 1, "A, by its day; B's day is the day before")
        XCTAssertEqual(try repo.newPRCount(range: range), 6,
                       "A's first set: all four kinds; its second: e1RM + heaviest; B's records are not in the range")
    }

    /// P6 — the range's LAST day is included, whole: a finished workout whose day is the last day, with its set logged
    /// after `range.end`, counts; an ACTIVE workout on a day inside the range counts never. PLANT: compare
    /// `range.end`'s moment instead of its day, or let a non-finished workout in → RED.
    func testRange_lastDayIncluded_whole_andAnActiveWorkoutNever() throws {
        let ctx = try PeriodFixture.makeContext()
        let lastDay = WorkoutSession(startedAt: PeriodFixture.moment(2026, 7, 1, 11),
                                     finishedAt: PeriodFixture.moment(2026, 7, 1, 13, 30),
                                     dayKey: "2026-07-01", status: "finished", bodyweightKg: 80)
        let active = WorkoutSession(startedAt: PeriodFixture.moment(2026, 6, 15, 10), dayKey: "2026-06-15",
                                    status: "active", bodyweightKg: 80)
        ctx.insert(lastDay)
        ctx.insert(active)
        // Logged at 13:00 on the last day — after range.end (12:00).
        ctx.insert(WorkoutSet(sessionID: lastDay.id, exerciseID: "bench_press", variationKey: PeriodFixture.benchKey,
                              externalLoadKg: 50, reps: 5, orderIndex: 0, setKind: "working",
                              loggedAt: PeriodFixture.moment(2026, 7, 1, 13), loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: active.id, exerciseID: "bench_press", variationKey: PeriodFixture.benchKey,
                              externalLoadKg: 60, reps: 5, orderIndex: 0, setKind: "working",
                              loggedAt: PeriodFixture.moment(2026, 6, 15, 10, 5), loadMode: LoadMode.external.rawValue))
        try ctx.save()
        let repo = WorkoutRepository(context: ctx)
        let range = PeriodFixture.range

        XCTAssertEqual(try repo.totalVolume(range: range).volumeKg, 250, accuracy: 0.001,
                       "the last day's workout (50 × 5), its set logged after range.end; never the active one")
        XCTAssertEqual(try repo.finishedSessionCount(range: range), 1)
        XCTAssertEqual(try repo.newPRCount(range: range), 4, "the last day's first-ever bench set: all four kinds")
    }

    /// P7 — THE TREND FOLLOWS THE SAME RULE. For workout A, `progressSeries` of its variation over the range returns one
    /// point, for A's day, whose volume holds both of its sets (830). PLANT: filter by `loggedAt` → RED (330).
    func testProgressSeries_followsTheDayRule() throws {
        let ctx = try PeriodFixture.makeContext()
        try PeriodFixture.seed(ctx)
        let repo = WorkoutRepository(context: ctx)

        let series = try repo.progressSeries(variationKey: PeriodFixture.benchKey, metric: .volume,
                                             range: PeriodFixture.range)
        XCTAssertEqual(series.count, 1, "one point, for A's day")
        XCTAssertEqual(series.first?.dayKey, "2026-06-01")
        XCTAssertEqual(series.first?.value ?? 0, 830, accuracy: 0.001, "both of A's sets")
    }

    // MARK: - The rule itself, pure (`WorkoutPeriod`)

    private func newYork() throws -> TimeZone { try XCTUnwrap(TimeZone(identifier: "America/New_York")) }

    /// The period's first and last day are included; the day before the first and the day after the last are not —
    /// whatever the range's moments' time of day. PLANT: compare moments instead of days, or make an end exclusive → RED.
    func testPeriod_firstAndLastDayIncluded_neighboursNot() throws {
        let zone = try newYork()
        let range = DateInterval(start: PeriodFixture.moment(2026, 6, 1, 12, 0, in: zone),
                                 end: PeriodFixture.moment(2026, 6, 30, 8, 0, in: zone))
        let period = WorkoutPeriod(range, timeZone: zone)
        XCTAssertTrue(period.contains(WorkoutDay(year: 2026, month: 6, day: 1)), "the first day")
        XCTAssertTrue(period.contains(WorkoutDay(year: 2026, month: 6, day: 15)))
        XCTAssertTrue(period.contains(WorkoutDay(year: 2026, month: 6, day: 30)), "the last day")
        XCTAssertFalse(period.contains(WorkoutDay(year: 2026, month: 5, day: 31)), "the day before")
        XCTAssertFalse(period.contains(WorkoutDay(year: 2026, month: 7, day: 1)), "the day after")
    }

    /// A workout's day is its stored `dayKey`; an UNREADABLE stored day falls back to the day of `startedAt` in the
    /// period's zone. PLANT: read an unreadable day as "no day" (never in) or as always in → RED.
    func testPeriod_unreadableDayKey_fallsBackToTheStartedAtDay() throws {
        let zone = try newYork()
        let range = DateInterval(start: PeriodFixture.moment(2026, 6, 1, 12, 0, in: zone),
                                 end: PeriodFixture.moment(2026, 6, 30, 8, 0, in: zone))
        let period = WorkoutPeriod(range, timeZone: zone)
        let inside = WorkoutSession(startedAt: PeriodFixture.moment(2026, 6, 10, 9, 0, in: zone),
                                    dayKey: "not-a-day", status: "finished")
        let outside = WorkoutSession(startedAt: PeriodFixture.moment(2026, 5, 20, 9, 0, in: zone),
                                     dayKey: "2026/06/10", status: "finished")
        let stored = WorkoutSession(startedAt: PeriodFixture.moment(2026, 5, 20, 9, 0, in: zone),
                                    dayKey: "2026-06-10", status: "finished")
        XCTAssertTrue(period.contains(inside), "unreadable stored day → the start's day, June 10, is in")
        XCTAssertFalse(period.contains(outside), "unreadable stored day → the start's day, May 20, is out")
        XCTAssertTrue(period.contains(stored), "a readable stored day wins over the start's moment")
    }

    /// No range (nil) contains every day; a workout in progress is in no range, nil included. PLANT: treat nil as empty,
    /// or drop the status check → RED.
    func testPeriod_nilRange_containsEveryDay_butNoWorkoutInProgress() {
        let all = WorkoutPeriod(nil)
        XCTAssertTrue(all.contains(WorkoutDay(year: 1970, month: 1, day: 1)))
        XCTAssertTrue(all.contains(WorkoutDay(year: 2100, month: 12, day: 31)))
        XCTAssertTrue(all.contains(WorkoutSession(dayKey: "2026-06-10", status: "finished")))
        XCTAssertFalse(all.contains(WorkoutSession(dayKey: "2026-06-10", status: "active")),
                       "a workout in progress is in no range")
    }
}
