import XCTest
@testable import FitLog

/// The finish sheet's exercise chips, `FinishWorkoutChips.chips(for:)` (docs/features/logger.md, "Finishing and
/// discarding"): one chip per exercise, named as the session title names it (HI7), standing in the order each exercise
/// was first logged (its lowest `orderIndex`, warm-ups counted), each counting only its OWN exercise's working and
/// warm-up sets through `SetFormatting.setCountText`.
///
/// Sets are unattached `WorkoutSet`s, as in `SessionExerciseEntriesTests`: the function is pure, so no store.
final class FinishWorkoutChipsTests: XCTestCase {

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let squatKey = "squat|bar_position=low_bar"

    /// Builds a session's sets in the order given (`orderIndex` follows that order).
    private struct Builder {
        var sets: [WorkoutSet] = []
        private let sessionID = UUID()

        mutating func add(_ exerciseID: String, _ variationKey: String, kind: String) {
            sets.append(WorkoutSet(sessionID: sessionID, exerciseID: exerciseID, variationKey: variationKey,
                                   externalLoadKg: 60, reps: 5, orderIndex: sets.count + 1, setKind: kind))
        }
    }

    /// Fixture A, in log order: Bench Press 1 warm-up; Squat 1 warm-up, then 2 working.
    private func fixtureA() -> [WorkoutSet] {
        var b = Builder()
        b.add("bench_press", benchKey, kind: "warmup")
        b.add("squat", squatKey, kind: "warmup")
        b.add("squat", squatKey, kind: "working")
        b.add("squat", squatKey, kind: "working")
        return b.sets
    }

    private func chip(_ id: String, in chips: [FinishWorkoutChip],
                      file: StaticString = #filePath, line: UInt = #line) throws -> FinishWorkoutChip {
        try XCTUnwrap(chips.first { $0.id == id }, "a chip for \(id)", file: file, line: line)
    }

    /// PLANT: count every set of the session, or only working sets, for a chip → RED.
    func testSquatChip_countsItsOwnWorkingAndWarmupSets() throws {
        let squat = try chip("squat", in: FinishWorkoutChips.chips(for: fixtureA()))
        XCTAssertEqual(squat.workingCount, 2)
        XCTAssertEqual(squat.warmupCount, 1)
        XCTAssertEqual(squat.countText, "2 sets \u{00B7} 1 warmup")
    }

    /// A warm-up-only exercise names its warm-up, never "0 sets". PLANT: show `setCountLabel(workingCount)` → RED.
    func testBenchChip_warmupOnly_reads1WarmupSet_notZeroSets() throws {
        let bench = try chip("bench_press", in: FinishWorkoutChips.chips(for: fixtureA()))
        XCTAssertEqual(bench.workingCount, 0)
        XCTAssertEqual(bench.warmupCount, 1)
        XCTAssertEqual(bench.countText, "1 warmup set")
        XCTAssertNotEqual(bench.countText, "0 sets")
    }

    /// One chip per exercise, each named by the session title's rule. The name is kept for now: the chips stand in
    /// first-logged order, and fixture A logs Bench Press first.
    func testChips_oneChipPerExercise_sortedByName_namedAsTheSessionTitle() {
        let sets = fixtureA()
        let chips = FinishWorkoutChips.chips(for: sets)
        XCTAssertEqual(chips.map(\.id), ["bench_press", "squat"])
        let labels = Dictionary(VariationFormatting.sessionExerciseEntries(sets).map { ($0.exerciseID, $0.label) },
                                uniquingKeysWith: { first, _ in first })
        for chip in chips {
            XCTAssertEqual(chip.name, labels[chip.id], "\(chip.id)'s chip is named as the session title names it")
        }
    }

    /// Interleaved sets of three exercises with unequal counts: each chip counts only its own.
    func testChips_eachCountsOnlyItsOwnSets_unequalCounts() throws {
        var b = Builder()
        b.add("squat", squatKey, kind: "working")
        b.add("bench_press", benchKey, kind: "warmup")
        b.add("dip", "dip", kind: "working")
        b.add("squat", squatKey, kind: "working")
        b.add("bench_press", benchKey, kind: "warmup")
        b.add("dip", "dip", kind: "warmup")
        b.add("squat", squatKey, kind: "working")
        let chips = FinishWorkoutChips.chips(for: b.sets)
        XCTAssertEqual(chips.count, 3, "one chip per exercise")
        XCTAssertEqual(try chip("squat", in: chips).countText, "3 sets")
        XCTAssertEqual(try chip("bench_press", in: chips).countText, "2 warmup sets")
        XCTAssertEqual(try chip("dip", in: chips).countText, "1 set \u{00B7} 1 warmup")
    }

    /// P3: Squat logged first, Bench Press second → Squat's chip first. PLANT: sort by the bare exercise name → RED
    /// (Bench Press first).
    func testChips_standInFirstLoggedOrder_notByName() {
        var b = Builder()
        b.add("squat", squatKey, kind: "working")
        b.add("squat", squatKey, kind: "working")
        b.add("bench_press", benchKey, kind: "working")
        XCTAssertEqual(FinishWorkoutChips.chips(for: b.sets).map(\.id), ["squat", "bench_press"],
                       "Squat was logged first, so its chip stands first")
    }

    /// P3: a warm-up counts as the exercise's first logged set. Squat warmed up first, Bench Press worked, then Squat
    /// worked → Squat first. PLANT: order by each exercise's first WORKING set, or by name → RED (Bench Press first).
    func testChips_order_countsWarmups() {
        XCTAssertEqual(FinishWorkoutChips.chips(for: warmupFirstFixture()).map(\.id), ["squat", "bench_press"],
                       "Squat's warm-up was the session's first set, so its chip stands first")
    }

    /// The order comes from `orderIndex`, not from the order of the array passed in. PLANT: keep the input's
    /// first-seen order → RED (Bench Press stands first in the shuffled array).
    func testChips_order_followsOrderIndex_notArrayOrder() {
        let logged = warmupFirstFixture()
        let shuffled = [logged[1], logged[2], logged[0]]
        XCTAssertEqual(shuffled.map(\.exerciseID), ["bench_press", "squat", "squat"],
                       "the fixture, shuffled so Bench Press comes first in the array")
        XCTAssertEqual(shuffled.map(\.orderIndex), [2, 3, 1], "the shuffle keeps each set's orderIndex")
        XCTAssertEqual(FinishWorkoutChips.chips(for: shuffled).map(\.id), ["squat", "bench_press"],
                       "the chips follow orderIndex whatever the array's order")
    }

    /// In `orderIndex` order: Squat warm-up, Bench Press working, Squat working.
    private func warmupFirstFixture() -> [WorkoutSet] {
        var b = Builder()
        b.add("squat", squatKey, kind: "warmup")
        b.add("bench_press", benchKey, kind: "working")
        b.add("squat", squatKey, kind: "working")
        return b.sets
    }

    func testChips_noSets_isEmpty() {
        XCTAssertTrue(FinishWorkoutChips.chips(for: []).isEmpty)
    }
}
