import XCTest
import SwiftData
@testable import FitLog

/// The question a set's trash asks in the session detail's edit mode (docs/features/history.md "Editing a finished
/// workout", "Deleting"; property P12 of "history-edit-finished-workout"): `FinishedWorkoutEdit.deleteQuestion`. A set
/// whose variation has another set → `.set` ("Delete Set?"); the only set of its variation in a workout with other
/// variations → `.exercise` (today's "Delete Exercise?", HI4); the only set of the workout → `.workout` (today's
/// "Delete Workout?", HI3). Matched by `variationKey`, never `exerciseID`. Also the "Delete Set?" message,
/// `FinishedWorkoutEdit.deleteSetMessage`. Every test is CODE-level; the PLANT line names the change that turns it red.
///
/// The fixture: a fresh in-memory store per workout; each workout's sets are handed to the function deliberately NOT in
/// `orderIndex` order.
@MainActor
final class FinishedWorkoutEditDeleteQuestionTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Fixture

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let squat = "squat|bar_position=low_bar"
    private let deadlift = "deadlift|bar_type=standard"
    private let pullUp = "pull_up|grip_direction=neutral|grip_width=standard"
    private let dip = "dip"

    /// One set to build: its exercise, its variation key and its `orderIndex`.
    private struct Spec {
        let exerciseID: String
        let key: String
        let order: Int
    }

    /// A finished workout five days ago in a fresh in-memory store, holding one set per spec (saved), returned in
    /// the order of `specs`.
    private func workout(_ specs: [Spec]) throws -> [WorkoutSet] {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let day = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-5 * 86_400)
        let session = WorkoutSession(startedAt: day.addingTimeInterval(36_000), finishedAt: day.addingTimeInterval(39_600),
                                     dayKey: "2026-11-24", status: "finished",
                                     lastInteractionAt: day.addingTimeInterval(39_300))
        ctx.insert(session)
        let sets = specs.map { spec -> WorkoutSet in
            let s = WorkoutSet(sessionID: session.id, exerciseID: spec.exerciseID, variationKey: spec.key,
                               attributes: [:], externalLoadKg: 60, reps: 5, rir: 2, orderIndex: spec.order,
                               setKind: "working", loggedAt: day.addingTimeInterval(36_000 + Double(spec.order) * 60),
                               loadMode: "external")
            ctx.insert(s)
            return s
        }
        try ctx.save()
        return sets
    }

    private func question(_ set: WorkoutSet, _ sets: [WorkoutSet]) -> FinishedWorkoutEdit.DeleteQuestion {
        FinishedWorkoutEdit.deleteQuestion(for: set, in: sets)
    }

    // MARK: - P12 — the set question

    /// Flat ×2 + Incline ×2: each flat set asks "Delete Set?". PLANT: count the set itself as "another" set, or ask
    /// `.exercise` whenever the workout has another variation → RED.
    func testTwoFlatSetsBesideIncline_eachFlatSetAsksTheSetQuestion() throws {
        let sets = try workout([Spec(exerciseID: "bench_press", key: incline, order: 4),
                                Spec(exerciseID: "bench_press", key: flat, order: 2),
                                Spec(exerciseID: "bench_press", key: incline, order: 3),
                                Spec(exerciseID: "bench_press", key: flat, order: 1)])
        XCTAssertEqual(question(sets[1], sets), .set, "flat set 2")
        XCTAssertEqual(question(sets[3], sets), .set, "flat set 1")
    }

    /// Dip ×2 alone: both sets ask "Delete Set?". PLANT: ask `.workout` whenever the workout has one variation → RED.
    func testDipTwoSetsAlone_bothAskTheSetQuestion() throws {
        let sets = try workout([Spec(exerciseID: "dip", key: dip, order: 2),
                                Spec(exerciseID: "dip", key: dip, order: 1)])
        XCTAssertEqual(question(sets[0], sets), .set, "dip set 2")
        XCTAssertEqual(question(sets[1], sets), .set, "dip set 1")
    }

    /// Pull-up ×3: the middle set asks "Delete Set?". PLANT: look only at the first or last set of the array → RED.
    func testPullUpThreeSets_theMiddleAsksTheSetQuestion() throws {
        let sets = try workout([Spec(exerciseID: "pull_up", key: pullUp, order: 3),
                                Spec(exerciseID: "pull_up", key: pullUp, order: 2),
                                Spec(exerciseID: "pull_up", key: pullUp, order: 1)])
        XCTAssertEqual(question(sets[1], sets), .set)
    }

    // MARK: - P12 — the exercise question

    /// Squat ×2 + Deadlift ×1: the deadlift asks "Delete Exercise?", a squat set "Delete Set?". PLANT: ask `.set`
    /// for any set of a workout with more than one set → RED.
    func testSquatTwoDeadliftOne_deadliftAsksExercise_squatAsksSet() throws {
        let sets = try workout([Spec(exerciseID: "deadlift", key: deadlift, order: 3),
                                Spec(exerciseID: "squat", key: squat, order: 2),
                                Spec(exerciseID: "squat", key: squat, order: 1)])
        XCTAssertEqual(question(sets[0], sets), .exercise, "the deadlift's only set")
        XCTAssertEqual(question(sets[1], sets), .set, "a squat set")
    }

    /// Squat ×1 + Deadlift ×1: each asks "Delete Exercise?". PLANT: ask `.workout` when every variation has one set
    /// → RED.
    func testSquatOneDeadliftOne_eachAsksExercise() throws {
        let sets = try workout([Spec(exerciseID: "deadlift", key: deadlift, order: 2),
                                Spec(exerciseID: "squat", key: squat, order: 1)])
        XCTAssertEqual(question(sets[0], sets), .exercise, "the deadlift")
        XCTAssertEqual(question(sets[1], sets), .exercise, "the squat")
    }

    /// Bench Flat ×1 + Bench Incline ×2, one exerciseID: the flat set asks "Delete Exercise?", an incline set "Delete
    /// Set?". PLANT: match by `exerciseID` instead of `variationKey` → RED (flat would ask `.set`).
    func testFlatOneInclineTwo_sameExercise_flatAsksExercise_inclineAsksSet() throws {
        let sets = try workout([Spec(exerciseID: "bench_press", key: incline, order: 3),
                                Spec(exerciseID: "bench_press", key: flat, order: 1),
                                Spec(exerciseID: "bench_press", key: incline, order: 2)])
        XCTAssertEqual(question(sets[1], sets), .exercise, "the flat set, the only one of its variation")
        XCTAssertEqual(question(sets[0], sets), .set, "an incline set")
    }

    // MARK: - P12 — the workout question

    /// Dip ×1 alone: "Delete Workout?". PLANT: ask `.exercise` (or `.set`) for the workout's only set → RED.
    func testDipOneAlone_asksWorkout() throws {
        let sets = try workout([Spec(exerciseID: "dip", key: dip, order: 1)])
        XCTAssertEqual(question(sets[0], sets), .workout)
    }

    // MARK: - The message

    /// The "Delete Set?" message, character for character. PLANT: drop the parentheses, the period, or say "Set" →
    /// RED.
    func testDeleteSetMessage_exactWording() {
        XCTAssertEqual(FinishedWorkoutEdit.deleteSetMessage(number: 2, notation: "145 × 6"),
                       "This removes set 2 (145 × 6) from this workout.")
    }

    /// The notation is used as given — the real minus (U+2212) kept. PLANT: re-format or replace the minus → RED.
    func testDeleteSetMessage_keepsTheRealMinus() {
        let message = FinishedWorkoutEdit.deleteSetMessage(number: 3, notation: "\u{2212}20 × 6")
        XCTAssertEqual(message, "This removes set 3 (\u{2212}20 × 6) from this workout.")
        XCTAssertFalse(message.contains("-"), "no hyphen-minus")
    }
}
