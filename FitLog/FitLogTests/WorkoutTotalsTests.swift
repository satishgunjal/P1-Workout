import XCTest
import SwiftData
@testable import FitLog

/// The P23 fixture, shared by `WorkoutTotalsTests` and `ActiveSessionContextTotalsTests`: an in-memory store with ONE
/// active workout (body weight 80 kg) of two exercises, a warm-up and a stack set. Its sets, in orderIndex order:
///   0: Bench Press flat barbell, WARM-UP 40 kg × 5
///   1: Bench Press flat barbell, working 60 × 5
///   2: Squat high bar, working, STACK position 9 × 10 (no kg)
///   3: Bench Press flat barbell, working 62.5 × 5
///   4: Bench Press INCLINE barbell, working 50 × 5
@MainActor
struct ActiveWorkoutTotalsFixture {
    static let flatBench = "bench_press|angle=flat|equipment=barbell"
    static let inclineBench = "bench_press|angle=incline|equipment=barbell"
    static let squat = "squat|bar=high|stance=medium"

    let context: ModelContext
    let session: WorkoutSession
    /// In orderIndex order (0…4).
    let sets: [WorkoutSet]

    var benchSets: [WorkoutSet] { sets.filter { $0.exerciseID == "bench_press" } }
    var squatSets: [WorkoutSet] { sets.filter { $0.exerciseID == "squat" } }
    var repo: WorkoutRepository { WorkoutRepository(context: context) }

    static func make() throws -> ActiveWorkoutTotalsFixture {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let session = WorkoutSession(startedAt: start, dayKey: "2026-12-22", status: "active",
                                     lastInteractionAt: start, bodyweightKg: 80)
        context.insert(session)
        let external = LoadMode.external.rawValue
        let sets = [
            WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: flatBench,
                       externalLoadKg: 40, reps: 5, orderIndex: 0, setKind: "warmup",
                       loggedAt: start.addingTimeInterval(60), loadMode: external),
            WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: flatBench,
                       externalLoadKg: 60, reps: 5, orderIndex: 1, setKind: "working",
                       loggedAt: start.addingTimeInterval(120), loadMode: external),
            WorkoutSet(sessionID: session.id, exerciseID: "squat", variationKey: squat,
                       reps: 10, orderIndex: 2, setKind: "working",
                       loggedAt: start.addingTimeInterval(180), loadMode: LoadMode.stack.rawValue, stackPosition: 9),
            WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: flatBench,
                       externalLoadKg: 62.5, reps: 5, orderIndex: 3, setKind: "working",
                       loggedAt: start.addingTimeInterval(240), loadMode: external),
            WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: inclineBench,
                       externalLoadKg: 50, reps: 5, orderIndex: 4, setKind: "working",
                       loggedAt: start.addingTimeInterval(300), loadMode: external),
        ]
        sets.forEach { context.insert($0) }
        try context.save()
        return ActiveWorkoutTotalsFixture(context: context, session: session, sets: sets)
    }
}

/// P23 — the shared function of the workout in progress (`WorkoutTotals.of`): the working and warm-up counts, the
/// volume over WORKING sets only (movedLoadKg × reps), whether a working set brought no kg, and the stack/band
/// working sets left out. The logger's strip and variation cards and Coach's block all read it.
/// PLANT: count a warm-up into the volume (or the counts) → RED.
@MainActor
final class WorkoutTotalsTests: XCTestCase {

    func testOf_wholeWorkout_countsWorkingOnlyIntoTheVolume() throws {
        let f = try ActiveWorkoutTotalsFixture.make()
        XCTAssertEqual(WorkoutTotals.of(f.sets, bodyweightKg: f.session.bodyweightKg, repo: f.repo),
                       WorkoutTotals(workingCount: 4, warmupCount: 1, volumeKg: 862.5, hadUnweighted: true,
                                     excludedCount: 1))
    }

    func testOf_oneExercise_allItsVariationsTogether() throws {
        let f = try ActiveWorkoutTotalsFixture.make()
        XCTAssertEqual(f.benchSets.count, 4)
        XCTAssertEqual(WorkoutTotals.of(f.benchSets, bodyweightKg: f.session.bodyweightKg, repo: f.repo),
                       WorkoutTotals(workingCount: 3, warmupCount: 1, volumeKg: 862.5, hadUnweighted: false,
                                     excludedCount: 0))
    }

    func testOf_stackSetOnly_bringsNoKg() throws {
        let f = try ActiveWorkoutTotalsFixture.make()
        XCTAssertEqual(WorkoutTotals.of(f.squatSets, bodyweightKg: f.session.bodyweightKg, repo: f.repo),
                       WorkoutTotals(workingCount: 1, warmupCount: 0, volumeKg: 0, hadUnweighted: true,
                                     excludedCount: 1))
    }

    /// The strip's line from the shared totals — what the logger shows for each exercise.
    func testStripLine_fromTheSharedTotals() throws {
        let f = try ActiveWorkoutTotalsFixture.make()
        func line(_ name: String, _ sets: [WorkoutSet]) -> String {
            let t = WorkoutTotals.of(sets, bodyweightKg: f.session.bodyweightKg, repo: f.repo)
            return ActiveWorkoutTotalsLine.line(exercise: name, working: t.workingCount, warmup: t.warmupCount,
                                                volumeKg: t.volumeKg, hadUnweighted: t.hadUnweighted, displayUnit: "kg")
        }
        XCTAssertEqual(line("Bench Press", f.benchSets), "Bench Press · 3 sets · 1 warmup · 862.5 kg")
        XCTAssertEqual(line("Squat", f.squatSets), "Squat · 1 working set")
    }
}
