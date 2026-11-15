import XCTest
import SwiftData
@testable import FitLog

/// Which of today's routines is DUE (docs/features/routines.md RT15, 2026-11-09) — `RoutineDue`, pure. A finished
/// workout's routine is inferred from its working sets' (exercise, variation) pairs (score ≥ 0.5 and strictly best);
/// the due routine is the one never done, else the one done least recently, on any weekday; a tie keeps the order.
@MainActor
final class RoutineDueTests: XCTestCase {

    // MARK: - Fixtures

    private func calendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, in cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private typealias Pair = RoutineDue.Pair
    private let benchBarbell = Pair(exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell")
    private let benchDumbbell = Pair(exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=dumbbell")
    private let squat = Pair(exerciseID: "squat", variationKey: "squat|bar_position=low bar")
    private let deadlift = Pair(exerciseID: "deadlift", variationKey: "deadlift|bar_type=standard")
    private let curl = Pair(exerciseID: "curl", variationKey: "curl")
    private let row = Pair(exerciseID: "row", variationKey: "row")

    /// Barbell and Dumbbell routines that differ by ONE variation (the bench's equipment).
    private var barbellID = UUID(), dumbbellID = UUID()
    private var twoRoutines: [UUID: Set<Pair>] {
        [barbellID: [benchBarbell, squat, deadlift], dumbbellID: [benchDumbbell, squat, deadlift]]
    }

    private func set(_ pair: Pair, _ kind: String = "working", session: UUID = UUID()) -> WorkoutSet {
        WorkoutSet(sessionID: session, exerciseID: pair.exerciseID, variationKey: pair.variationKey, reps: 5,
                   orderIndex: 0, setKind: kind)
    }

    private func entries(_ routine: Routine, _ pairs: [Pair]) -> [RoutineExercise] {
        pairs.enumerated().map { RoutineExercise(routineID: routine.id, orderIndex: $0.offset,
                                                 exerciseID: $0.element.exerciseID,
                                                 variationKey: $0.element.variationKey) }
    }

    // MARK: - Which routine a finished workout was

    /// The full Barbell session picks Barbell (1 vs 0.5), the full Dumbbell session picks Dumbbell.
    func testMatch_barbellVersusDumbbell_differingByOneVariation_picksTheRightOne() {
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: [benchBarbell, squat, deadlift], routinePairs: twoRoutines),
                       barbellID)
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: [benchDumbbell, squat, deadlift], routinePairs: twoRoutines),
                       dumbbellID)
    }

    /// A partial session (bench and squat only) still picks its routine: 2/3 against 1/4.
    func testMatch_partialSession_stillPicksTheRightOne() {
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: [benchDumbbell, squat], routinePairs: twoRoutines),
                       dumbbellID)
    }

    /// Squat and deadlift only score 2/3 against both → a tie → none. PLANT P2: a tie picks the first → RED.
    func testMatch_tie_countsAsNone() {
        XCTAssertNil(RoutineDue.matchedRoutine(sessionPairs: [squat, deadlift], routinePairs: twoRoutines))
    }

    /// Under 0.5 → none; exactly 0.5 counts. Against Barbell alone: {squat, deadlift, curl, row} scores 2/5 = 0.4;
    /// {squat, deadlift, curl} scores 2/4 = 0.5. PLANT P1: the match uses ≥ 0.4 → RED.
    func testMatch_scoreUnderHalf_countsAsNone_exactlyHalfCounts() {
        let barbellOnly = [barbellID: Set([benchBarbell, squat, deadlift])]
        XCTAssertEqual(RoutineDue.score([squat, deadlift, curl, row], [benchBarbell, squat, deadlift]), 0.4)
        XCTAssertNil(RoutineDue.matchedRoutine(sessionPairs: [squat, deadlift, curl, row], routinePairs: barbellOnly),
                     "0.4 is under the minimum")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: [squat, deadlift, curl], routinePairs: barbellOnly),
                       barbellID, "exactly 0.5 counts")
    }

    /// A dumbbell-bench WARM-UP in a Barbell session is ignored: counted, it would make the session a 3/4 tie.
    /// PLANT P3: warm-up sets count in S → RED.
    func testMatch_warmUpOnlyExercisesIgnored() {
        let session = UUID()
        let sets = [set(benchDumbbell, "warmup", session: session), set(benchBarbell, session: session),
                    set(squat, session: session), set(deadlift, session: session)]
        let pairs = RoutineDue.workingPairs(sets)
        XCTAssertEqual(pairs, [benchBarbell, squat, deadlift], "the warm-up's pair is left out")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: pairs, routinePairs: twoRoutines), barbellID)
    }

    /// A session with no working sets (warm-ups only, or nothing) counts as none.
    func testMatch_sessionWithNoWorkingSets_countsAsNone() {
        let warmUpsOnly = RoutineDue.workingPairs([set(benchBarbell, "warmup"), set(squat, "warmup"),
                                                  set(deadlift, "warmup")])
        XCTAssertTrue(warmUpsOnly.isEmpty)
        XCTAssertNil(RoutineDue.matchedRoutine(sessionPairs: warmUpsOnly, routinePairs: twoRoutines))
        XCTAssertNil(RoutineDue.matchedRoutine(sessionPairs: [], routinePairs: twoRoutines))
    }

    // MARK: - Which routine is due (through `todaysOffer`, on a Monday)

    private struct Scenario {
        var routines: [Routine] = []
        var entries: [RoutineExercise] = []
        var finished: [RoutineDue.FinishedWorkout] = []
        var pairs: [UUID: Set<Pair>] = [:]
    }

    /// Barbell (sortOrder 0) and Dumbbell (sortOrder 1), both on Monday unless `days` says otherwise.
    private func scenario(barbellDays: Set<Int> = [2], dumbbellDays: Set<Int> = [2]) -> (Scenario, Routine, Routine) {
        let barbell = Routine(id: barbellID, name: "Barbell", sortOrder: 0,
                              weekdayMask: RoutineWeekdays.storedMask(barbellDays))
        let dumbbell = Routine(id: dumbbellID, name: "Dumbbell", sortOrder: 1,
                               weekdayMask: RoutineWeekdays.storedMask(dumbbellDays))
        var s = Scenario()
        s.routines = [barbell, dumbbell]
        s.entries = entries(barbell, [benchBarbell, squat, deadlift]) + entries(dumbbell, [benchDumbbell, squat, deadlift])
        return (s, barbell, dumbbell)
    }

    private func done(_ s: inout Scenario, _ pairs: Set<Pair>, at finishedAt: Date) {
        let id = UUID()
        s.finished.append(RoutineDue.FinishedWorkout(sessionID: id, finishedAt: finishedAt))
        s.pairs[id] = pairs
    }

    private func offer(_ s: Scenario, active: Bool = false, now: Date) -> RoutineWeekdays.TodayOffer? {
        RoutineDue.todaysOffer(routines: s.routines, entries: s.entries, hasActiveWorkout: active, finished: s.finished,
                               sessionPairs: { s.pairs[$0] ?? [] }, now: now, calendar: calendar())
    }

    /// The least recently done wins. PLANT P4: due picks the most recently done → RED.
    func testDue_leastRecentlyDoneWins() {
        let cal = calendar()
        let monday = date(2026, 11, 9, in: cal)
        var (s, _, _) = scenario()
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))     // Barbell, a week ago
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 10, 26, 18, in: cal))   // Dumbbell, two weeks ago
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell")
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 11, 5, 18, in: cal))    // Dumbbell again, later
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Barbell", "now Barbell is the least recently done")
    }

    /// A routine never done beats one done. Dumbbell (second in order) was never done. PLANT P5: never-done counts as
    /// least due → RED.
    func testDue_neverDoneBeatsDone() {
        let cal = calendar()
        var (s, _, _) = scenario()
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 10, 1, 18, in: cal))
        XCTAssertEqual(offer(s, now: date(2026, 11, 9, in: cal))?.routine.name, "Dumbbell")
    }

    /// Workouts on other weekdays count: Barbell was done on a Wednesday, Dumbbell on the Monday before → Dumbbell is
    /// due. Counting only Mondays would make Barbell look never done. PLANT P6: only same-weekday workouts count → RED.
    func testDue_workoutsOnOtherWeekdaysCount() {
        let cal = calendar()
        var (s, _, _) = scenario()
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 4, 18, in: cal))     // Wednesday
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))    // last Monday
        XCTAssertEqual(offer(s, now: date(2026, 11, 9, in: cal))?.routine.name, "Dumbbell")
    }

    /// A tie keeps the routines' order: both never done → the first; equal finish times → the first.
    func testDue_tieKeepsTheRoutinesOrder() {
        let cal = calendar()
        let monday = date(2026, 11, 9, in: cal)
        var (s, _, _) = scenario()
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Barbell", "both never done → the first in order")
        let same = date(2026, 11, 2, 18, in: cal)
        done(&s, [benchDumbbell, squat, deadlift], at: same)
        done(&s, [benchBarbell, squat, deadlift], at: same)
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Barbell", "equal finish times → the first in order")
    }

    /// One candidate → it is due, even when it was done most recently of all routines.
    func testDue_oneCandidate_isDue() {
        let cal = calendar()
        var (s, _, _) = scenario(dumbbellDays: [4])   // Dumbbell on Wednesday only
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 8, 18, in: cal))
        XCTAssertEqual(offer(s, now: date(2026, 11, 9, in: cal))?.routine.name, "Barbell")
    }

    /// The scan stops once every candidate has a last-done: older sessions are never read.
    func testDue_scanStopsOnceEveryCandidateHasALastDone() {
        let cal = calendar()
        var (s, _, _) = scenario()
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 6, 18, in: cal))
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 11, 4, 18, in: cal))
        let older = UUID()
        s.finished.append(RoutineDue.FinishedWorkout(sessionID: older, finishedAt: date(2026, 10, 1, 18, in: cal)))
        var read: [UUID] = []
        let candidates = s.routines
        let routinePairs: [UUID: Set<Pair>] = twoRoutines
        let due = RoutineDue.dueRoutine(candidates: candidates, routinePairs: routinePairs, finished: s.finished,
                                        sessionPairs: { read.append($0); return s.pairs[$0] ?? [] })
        XCTAssertEqual(due?.name, "Dumbbell")
        XCTAssertFalse(read.contains(older), "the oldest session is never read")
    }

    /// The match is scored against EVERY routine, not only today's. Dumbbell Plus (Wednesday only) holds Dumbbell's
    /// three pairs plus the curl. The newest workout is a full Dumbbell Plus session: it scores 1 against Dumbbell
    /// Plus and 3/4 against Dumbbell, so it counts as Dumbbell Plus — nobody's last-done on a Monday. Dumbbell's own
    /// last-done stays the oldest, so Dumbbell is due. A match built from today's routines only would count that
    /// workout as Dumbbell, and Barbell would be the least recently done → RED.
    func testDue_matchScoredAgainstEveryRoutine_notOnlyTodays() {
        let cal = calendar()
        var (s, _, _) = scenario()
        let plus = Routine(name: "Dumbbell Plus", sortOrder: 2, weekdayMask: RoutineWeekdays.storedMask([4]))
        let plusPairs: Set<Pair> = [benchDumbbell, squat, deadlift, curl]
        s.routines.append(plus)
        s.entries += entries(plus, [benchDumbbell, squat, deadlift, curl])
        var everyRoutine = twoRoutines
        everyRoutine[plus.id] = plusPairs
        XCTAssertEqual(RoutineDue.score(plusPairs, [benchDumbbell, squat, deadlift]), 0.75,
                       "precondition: the workout also scores at least 0.5 against Dumbbell, a routine on today")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: plusPairs, routinePairs: twoRoutines), dumbbellID,
                       "precondition: scored against today's two routines only, the workout would count as Dumbbell")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: plusPairs, routinePairs: everyRoutine), plus.id,
                       "precondition: scored against every routine, the workout counts as Dumbbell Plus")
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))     // Barbell, a week ago
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 10, 26, 18, in: cal))   // Dumbbell, two weeks ago
        done(&s, plusPairs, at: date(2026, 11, 5, 18, in: cal))                           // Dumbbell Plus, the newest
        XCTAssertEqual(offer(s, now: date(2026, 11, 9, in: cal))?.routine.name, "Dumbbell",
                       "a workout that best matches a routine not on today is no last-done for today's routines")
    }

    /// A routine with NO weekdays takes part in the match (P1). Dumbbell Plus has no weekdays (`weekdayMask` nil, as
    /// every routine from before v14 and every new one) and holds Dumbbell's three pairs plus the curl. The newest
    /// workout is a full Dumbbell Plus session: it scores 1 against Dumbbell Plus, 3/4 against Dumbbell and 2/5 against
    /// Barbell, so it counts as Dumbbell Plus, which is not one of Monday's candidates. Dumbbell's own last-done stays
    /// the oldest, so Dumbbell is due.
    /// PLANT (pilot 2, P1): the match is built only from routines that have a weekday — that workout then counts as
    /// Dumbbell, and Barbell is the least recently done → RED.
    func testDue_routineWithNoWeekdays_takesPartInTheMatch() {
        let cal = calendar()
        let monday = date(2026, 11, 9, in: cal)
        var (s, _, _) = scenario()
        let plus = Routine(name: "Dumbbell Plus", sortOrder: 2)
        let plusPairs: Set<Pair> = [benchDumbbell, squat, deadlift, curl]
        s.routines.append(plus)
        s.entries += entries(plus, [benchDumbbell, squat, deadlift, curl])
        XCTAssertNil(plus.weekdayMask, "precondition: a routine made without weekdays has a nil mask")
        XCTAssertTrue(plus.weekdays.isEmpty, "precondition: Dumbbell Plus has no weekdays")
        let byRoutine = Dictionary(grouping: s.entries, by: \.routineID)
        let everyRoutine: [UUID: Set<Pair>] = Dictionary(uniqueKeysWithValues: s.routines.map {
            ($0.id, RoutineDue.entryPairs(byRoutine[$0.id] ?? []))
        })
        let withAWeekday: [UUID: Set<Pair>] = Dictionary(uniqueKeysWithValues: s.routines.filter {
            $0.weekdayMask != nil
        }.map { ($0.id, RoutineDue.entryPairs(byRoutine[$0.id] ?? [])) })
        XCTAssertEqual(Set(withAWeekday.keys), [barbellID, dumbbellID],
                       "precondition: only Barbell and Dumbbell have a weekday")
        XCTAssertEqual(everyRoutine[plus.id], plusPairs, "precondition: Dumbbell Plus holds its four pairs")
        let todays = RoutineWeekdays.todaysRoutines(s.routines, exerciseCounts: byRoutine.mapValues(\.count),
                                                    hasActiveWorkout: false, finishedAt: [], date: monday,
                                                    calendar: cal)
        XCTAssertEqual(todays.map(\.routine.name), ["Barbell", "Dumbbell"],
                       "precondition: Dumbbell Plus is not among today's candidates")
        XCTAssertEqual(RoutineDue.score(plusPairs, everyRoutine[dumbbellID] ?? []), 0.75,
                       "precondition: the workout also scores at least 0.5 against Dumbbell, a routine on today")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: plusPairs, routinePairs: withAWeekday), dumbbellID,
                       "precondition: scored against routines with a weekday only, the workout would count as Dumbbell")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: plusPairs, routinePairs: everyRoutine), plus.id,
                       "precondition: scored against every routine, the workout counts as Dumbbell Plus")
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))     // Barbell, a week ago
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 10, 26, 18, in: cal))   // Dumbbell, two weeks ago
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "precondition: before the Dumbbell Plus workout, Dumbbell is the least recently done")
        done(&s, plusPairs, at: date(2026, 11, 5, 18, in: cal))                           // Dumbbell Plus, the newest
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "a workout that best matches a routine with no weekdays is no last-done for today's routines")
    }

    /// The scan skips a newer workout that matches NO routine. The older workouts are a full Barbell session (Wednesday)
    /// and a full Dumbbell session (the Monday before), so Dumbbell is due. The newest workout is curl and row only: it
    /// scores 0 against both routines, so it counts as none and is no routine's last-done. Dumbbell stays the due one.
    /// A scan that stopped at that newest workout would find no last-done at all, and offer Barbell, the first in
    /// order → RED.
    func testDue_scanSkipsAWorkoutThatMatchesNoRoutine_andStillUsesAnOlderMatch() {
        let cal = calendar()
        let monday = date(2026, 11, 9, in: cal)
        var (s, _, _) = scenario()
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 4, 18, in: cal))     // Barbell, Wednesday
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))    // Dumbbell, the older Monday
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "precondition: before the extra workout, Dumbbell is the least recently done")
        XCTAssertNil(RoutineDue.matchedRoutine(sessionPairs: [curl, row], routinePairs: twoRoutines),
                     "precondition: the extra workout matches no routine")
        done(&s, [curl, row], at: date(2026, 11, 6, 18, in: cal))                         // matches none, the newest
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "a newer workout that matches no routine is skipped, and the older workouts' matches are still used")
    }

    /// The scan passes MORE THAN ONE newer workout that matches no routine (pilot 2, follow-up (of)). The three newest
    /// workouts — curl and row (Nov 7), curl only (Nov 6), row only (Nov 5) — each score 0 against both routines, so
    /// each counts as none. With only those three, neither routine has a last-done, and Barbell, the first in order,
    /// is offered. Behind them are a full Barbell session (Nov 4) and a full Dumbbell session (Nov 2): the scan reaches
    /// both, so Dumbbell is the least recently done and is due. THREE unmatched workouts are ahead of TWO candidates.
    /// PLANT (pilot 2, follow-up (of)): the scan reads only as many workouts as there are candidates — it reads the
    /// two newest, finds no last-done, and offers Barbell → RED. A scan that gives up after as many unmatched
    /// workouts as there are candidates does the same → RED.
    func testDue_scanPassesMoreThanOneWorkoutThatMatchesNoRoutine_andStillUsesTheOlderMatches() {
        let cal = calendar()
        let monday = date(2026, 11, 9, in: cal)
        var (s, _, _) = scenario()
        let byRoutine = Dictionary(grouping: s.entries, by: \.routineID)
        let everyRoutine: [UUID: Set<Pair>] = Dictionary(uniqueKeysWithValues: s.routines.map {
            ($0.id, RoutineDue.entryPairs(byRoutine[$0.id] ?? []))
        })
        let unmatched: [(pairs: Set<Pair>, finishedAt: Date)] = [
            ([curl, row], date(2026, 11, 7, 18, in: cal)),                                // matches none, the newest
            ([curl], date(2026, 11, 6, 18, in: cal)),                                     // matches none
            ([row], date(2026, 11, 5, 18, in: cal)),                                      // matches none
        ]
        for workout in unmatched {
            XCTAssertNil(RoutineDue.matchedRoutine(sessionPairs: workout.pairs, routinePairs: everyRoutine),
                         "precondition: this workout matches no routine")
            done(&s, workout.pairs, at: workout.finishedAt)
        }
        let todays = RoutineWeekdays.todaysRoutines(s.routines, exerciseCounts: byRoutine.mapValues(\.count),
                                                    hasActiveWorkout: false, finishedAt: s.finished.map(\.finishedAt),
                                                    date: monday, calendar: cal)
        XCTAssertEqual(todays.map(\.routine.name), ["Barbell", "Dumbbell"], "precondition: two candidates")
        XCTAssertGreaterThan(unmatched.count, todays.count,
                             "precondition: more unmatched workouts ahead than there are candidates")
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Barbell",
                       "precondition: with only the unmatched workouts, neither is done → the first in order")
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 4, 18, in: cal))     // Barbell, Wednesday
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))    // Dumbbell, the older Monday
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "the scan passes every unmatched workout and still uses the older workouts' matches")
    }

    /// The scan skips a newer workout that matches a routine NOT on today. Two routines are Wednesday only: Accessories
    /// holds the curl, Rows holds the row. The two newest workouts are a full Accessories session (Nov 6) and a full
    /// Rows session (Nov 5): each counts as its own routine, and neither is a routine on a Monday. Behind them are the
    /// full Barbell session (Nov 4) and the full Dumbbell session (Nov 2), so Dumbbell is the least recently done and
    /// is due. TWO workouts of routines not on today are needed: a scan that forgot to skip them would fill its
    /// last-done slots with those two, stop as if every candidate were done, find neither candidate done, and offer
    /// Barbell, the first in order → RED. (With one such workout, the scan would not stop early and the answer would
    /// not change.)
    func testDue_scanSkipsAWorkoutOfARoutineNotOnToday_andStillUsesAnOlderMatch() {
        let cal = calendar()
        let monday = date(2026, 11, 9, in: cal)
        var (s, _, _) = scenario()
        let accessories = Routine(name: "Accessories", sortOrder: 2, weekdayMask: RoutineWeekdays.storedMask([4]))
        let rows = Routine(name: "Rows", sortOrder: 3, weekdayMask: RoutineWeekdays.storedMask([4]))
        let accessoriesPairs: Set<Pair> = [curl]
        let rowsPairs: Set<Pair> = [row]
        s.routines += [accessories, rows]
        s.entries += entries(accessories, [curl]) + entries(rows, [row])
        var everyRoutine = twoRoutines
        everyRoutine[accessories.id] = accessoriesPairs
        everyRoutine[rows.id] = rowsPairs
        let todays = RoutineWeekdays.todaysRoutines(
            s.routines, exerciseCounts: [barbellID: 3, dumbbellID: 3, accessories.id: 1, rows.id: 1],
            hasActiveWorkout: false, finishedAt: [], date: monday, calendar: cal)
        XCTAssertEqual(todays.map(\.routine.name), ["Barbell", "Dumbbell"],
                       "precondition: Accessories and Rows are not among today's candidates")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: accessoriesPairs, routinePairs: everyRoutine),
                       accessories.id, "precondition: scored against every routine, the curl workout counts as Accessories")
        XCTAssertEqual(RoutineDue.matchedRoutine(sessionPairs: rowsPairs, routinePairs: everyRoutine), rows.id,
                       "precondition: scored against every routine, the row workout counts as Rows")
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 4, 18, in: cal))     // Barbell, Wednesday
        done(&s, [benchDumbbell, squat, deadlift], at: date(2026, 11, 2, 18, in: cal))    // Dumbbell, the older Monday
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "precondition: before the two newer workouts, Dumbbell is the least recently done")
        done(&s, rowsPairs, at: date(2026, 11, 5, 18, in: cal))                           // Rows, newer than Barbell
        done(&s, accessoriesPairs, at: date(2026, 11, 6, 18, in: cal))                    // Accessories, the newest
        XCTAssertEqual(offer(s, now: monday)?.routine.name, "Dumbbell",
                       "newer workouts that count as routines not on today are skipped, and the older workouts' matches are still used")
    }

    // MARK: - Today

    /// Today shows ONE card — the due one — with its exercise count.
    func testToday_showsOneCard_theDueOne() {
        let cal = calendar()
        var (s, _, _) = scenario()
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 6, 18, in: cal))
        let today = offer(s, now: date(2026, 11, 9, in: cal))
        XCTAssertEqual(today?.routine.name, "Dumbbell")
        XCTAssertEqual(today?.exerciseCount, 3)
        XCTAssertEqual(RoutineWeekdays.todaysRoutines(s.routines, exerciseCounts: [barbellID: 3, dumbbellID: 3],
                                                      hasActiveWorkout: false, finishedAt: [],
                                                      date: date(2026, 11, 9, in: cal), calendar: cal).count, 2,
                       "precondition: two candidates")
    }

    /// Still hidden during a workout, and once a workout was finished today.
    func testToday_hiddenDuringAWorkout_andAfterAWorkoutFinishedToday() {
        let cal = calendar()
        let monday = date(2026, 11, 9, 18, in: cal)
        var (s, _, _) = scenario()
        XCTAssertNotNil(offer(s, now: monday), "precondition: offered")
        XCTAssertNil(offer(s, active: true, now: monday), "hidden during a workout")
        done(&s, [curl], at: date(2026, 11, 9, 7, in: cal))
        XCTAssertNil(offer(s, now: monday), "hidden once a workout was finished today")
    }

    /// An empty routine is never the offer, even when never done.
    func testToday_neverAnEmptyRoutine() {
        let cal = calendar()
        let (base, _, dumbbell) = scenario()
        var s = base
        s.entries.removeAll { $0.routineID == dumbbell.id }
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 6, 18, in: cal))
        XCTAssertEqual(offer(s, now: date(2026, 11, 9, in: cal))?.routine.name, "Barbell")
    }

    // MARK: - The + menu

    /// The due routine first, subtitled "Due today"; the rest in their order, with no subtitle. PLANT P8: the menu
    /// doesn't move the due routine to the top → RED.
    func testMenu_dueRoutineFirst_withDueToday_theRestInTheirOrder() {
        let a = Routine(name: "A", sortOrder: 0), b = Routine(name: "B", sortOrder: 1), c = Routine(name: "C", sortOrder: 2)
        let menu = RoutineDue.menuOrder([a, b, c], dueID: c.id)
        XCTAssertEqual(menu.map(\.name), ["C", "A", "B"])
        XCTAssertEqual(menu.map { RoutineDue.menuSubtitle($0, dueID: c.id) }, ["Due today", nil, nil])
        XCTAssertEqual(RoutineDue.menuOrder([a, b, c], dueID: a.id).map(\.name), ["A", "B", "C"])
    }

    /// Nothing assigned today → no due routine → the menu's order is unchanged and no item has a subtitle.
    func testMenu_noSubtitle_whenNothingIsAssignedToday() {
        let cal = calendar()
        var (s, _, _) = scenario(barbellDays: [], dumbbellDays: [])
        done(&s, [benchBarbell, squat, deadlift], at: date(2026, 11, 6, 18, in: cal))
        let due = offer(s, now: date(2026, 11, 9, in: cal))?.routine.id
        XCTAssertNil(due)
        XCTAssertEqual(RoutineDue.menuOrder(s.routines, dueID: due).map(\.name), ["Barbell", "Dumbbell"])
        XCTAssertEqual(s.routines.map { RoutineDue.menuSubtitle($0, dueID: due) }, [nil, nil])
    }

    // MARK: - The UI-test seed

    #if DEBUG && targetEnvironment(simulator)
    /// `-uitestSeedRoutineDue`: both routines on the launch weekday, and Dumbbell Day — done 9 days ago, against Barbell
    /// Day's 2 days ago (its dumbbell-bench warm-up ignored) — is the one Today offers.
    func testSeed_routineDue_dumbbellDayIsDue() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let cal = calendar()
        let now = date(2026, 11, 9, in: cal)
        UITestSeed.seedRoutineDue(into: container, now: now, calendar: cal)
        let context = ModelContext(container)
        let routines = try context.fetch(FetchDescriptor<Routine>())
        let entries = try context.fetch(FetchDescriptor<RoutineExercise>())
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        let finished = try context.fetch(FetchDescriptor<WorkoutSession>()).compactMap { session in
            session.finishedAt.map { RoutineDue.FinishedWorkout(sessionID: session.id, finishedAt: $0) }
        }
        XCTAssertEqual(finished.count, 2)
        let bySession = Dictionary(grouping: sets, by: \.sessionID)
        let offer = RoutineDue.todaysOffer(routines: routines, entries: entries, hasActiveWorkout: false,
                                           finished: finished,
                                           sessionPairs: { RoutineDue.workingPairs(bySession[$0] ?? []) },
                                           now: now, calendar: cal)
        XCTAssertEqual(offer?.routine.name, UITestSeed.routineDueOlderName)
        XCTAssertEqual(offer?.exerciseCount, 3)
    }
    #endif

    /// The approved wording (operator, 2026-11-09). PLANT S1: "Due today" altered → RED.
    func testApprovedStrings_dueToday() {
        XCTAssertEqual(RoutineDue.dueTodaySubtitle, "Due today")
    }
}
