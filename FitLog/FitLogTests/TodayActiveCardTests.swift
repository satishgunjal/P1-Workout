import XCTest
@testable import FitLog

/// Today's in-progress card (and the stale card's exercise line), `TodayActiveCard` (docs/features/history.md, "The
/// session title on Today"): the entries are the session title's entries (HI7, `VariationFormatting
/// .sessionExerciseEntries`) over ALL the active workout's sets, warm-ups included, in first-logged order; the count is
/// `SetFormatting.setCountText` over all its sets, of every exercise.
///
/// Sets are unattached `WorkoutSet`s, as in `FinishWorkoutChipsTests`: the functions are pure, so no store.
final class TodayActiveCardTests: XCTestCase {

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let squatKey = "squat|bar_position=low_bar"
    private let benchLabel = "Bench Press \u{00B7} Flat \u{00B7} Barbell"

    /// Builds a session's sets in the order given (`orderIndex` follows that order, from 1).
    private struct Builder {
        var sets: [WorkoutSet] = []
        private let sessionID = UUID()

        mutating func add(_ exerciseID: String, _ variationKey: String, kind: String) {
            sets.append(WorkoutSet(sessionID: sessionID, exerciseID: exerciseID, variationKey: variationKey,
                                   externalLoadKg: 60, reps: 5, orderIndex: sets.count + 1, setKind: kind))
        }
    }

    // MARK: - Entries (P4)

    /// P4: an exercise logged only as warm-ups is named. PLANT: build the entries from working sets only → RED (empty).
    func testEntries_warmupOnlyExercise_isNamed() {
        var b = Builder()
        b.add("bench_press", benchKey, kind: "warmup")
        b.add("bench_press", benchKey, kind: "warmup")
        XCTAssertEqual(TodayActiveCard.entries(for: b.sets), [benchLabel])
    }

    /// P4: warm-ups of one exercise, working sets of another → both, in first-logged order, exactly the session title's
    /// entries for all the sets. PLANT: working sets only → RED (Squat missing).
    func testEntries_warmupOfOne_workingOfAnother_bothInFirstLoggedOrder() {
        let sets = squatWarmupThenBenchWorking()
        let labels = TodayActiveCard.entries(for: sets)
        XCTAssertEqual(labels, VariationFormatting.sessionExerciseEntries(sets).map(\.label))
        XCTAssertEqual(labels.count, 2, "one entry per exercise")
        XCTAssertTrue(labels.first?.hasPrefix("Squat") ?? false, "Squat's warm-up was logged first — got \(labels)")
        XCTAssertEqual(labels.last, benchLabel)
    }

    /// P4: the order comes from `orderIndex`, not from the order of the array passed in.
    func testEntries_order_followsOrderIndex_notArrayOrder() {
        let logged = squatWarmupThenBenchWorking()
        let shuffled = [logged[1], logged[2], logged[0]]
        XCTAssertEqual(shuffled.map(\.orderIndex), [2, 3, 1], "the shuffle keeps each set's orderIndex")
        XCTAssertEqual(TodayActiveCard.entries(for: shuffled), TodayActiveCard.entries(for: logged))
    }

    func testEntries_noSets_isEmpty() {
        XCTAssertEqual(TodayActiveCard.entries(for: []), [])
    }

    /// In `orderIndex` order: Squat warm-up (1), Bench Press working (2, 3).
    private func squatWarmupThenBenchWorking() -> [WorkoutSet] {
        var b = Builder()
        b.add("squat", squatKey, kind: "warmup")
        b.add("bench_press", benchKey, kind: "working")
        b.add("bench_press", benchKey, kind: "working")
        return b.sets
    }

    // MARK: - Count (P5)

    /// P5: warm-ups only name the warm-ups, never "0 sets". PLANT: count working sets only → RED.
    func testCount_warmupsOnly_reads2WarmupSets() {
        var b = Builder()
        b.add("bench_press", benchKey, kind: "warmup")
        b.add("bench_press", benchKey, kind: "warmup")
        let text = TodayActiveCard.countText(for: b.sets)
        XCTAssertEqual(text, "2 warmup sets")
        XCTAssertNotEqual(text, "0 sets")
    }

    /// P5. PLANT: count working sets only → RED ("2 sets").
    func testCount_workingAndWarmup_reads2Sets1Warmup() {
        var b = Builder()
        b.add("bench_press", benchKey, kind: "warmup")
        b.add("bench_press", benchKey, kind: "working")
        b.add("bench_press", benchKey, kind: "working")
        XCTAssertEqual(TodayActiveCard.countText(for: b.sets), "2 sets \u{00B7} 1 warmup")
    }

    func testCount_workingOnly_reads2Sets() {
        var b = Builder()
        b.add("bench_press", benchKey, kind: "working")
        b.add("bench_press", benchKey, kind: "working")
        XCTAssertEqual(TodayActiveCard.countText(for: b.sets), "2 sets")
    }

    func testCount_noSets_reads0Sets() {
        XCTAssertEqual(TodayActiveCard.countText(for: []), "0 sets")
    }

    /// P5: the count is over every exercise's sets, not one exercise's.
    func testCount_countsEveryExercisesSets() {
        var b = Builder()
        b.add("bench_press", benchKey, kind: "working")
        b.add("squat", squatKey, kind: "warmup")
        XCTAssertEqual(TodayActiveCard.countText(for: b.sets), "1 set \u{00B7} 1 warmup")
    }
}
