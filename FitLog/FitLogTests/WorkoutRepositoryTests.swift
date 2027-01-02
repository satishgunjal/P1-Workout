import XCTest
import SwiftData
@testable import FitLog

/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class WorkoutRepositoryTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    // Fixed IDs for deterministic tests
    let prevSessionID  = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let currentSessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    // Canonical variation keys
    let flatBench    = "bench_press|angle=flat|equipment=barbell"
    let inclineBench = "bench_press|angle=incline|equipment=barbell"
    let dipKey       = "dip"

    // MARK: - Setup / Teardown

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)

        // Push day session — finished, 2026-03-30
        let prevSession = WorkoutSession(
            id: prevSessionID,
            startedAt: makeDate("2026-03-30 10:05"),
            finishedAt: makeDate("2026-03-30 11:12"),
            dayKey: "2026-03-30",
            status: "finished",
            lastInteractionAt: makeDate("2026-03-30 11:05")
        )
        context.insert(prevSession)

        // 9 working sets — flat bench, incline bench, dips
        let sets: [(Int, String, String, Double, Int)] = [
            (1, "bench_press", flatBench,    31.75, 7),
            (2, "bench_press", flatBench,    36.29, 6),
            (3, "bench_press", flatBench,    40.82, 5),
            (4, "bench_press", inclineBench, 27.22, 8),
            (5, "bench_press", inclineBench, 29.48, 7),
            (6, "bench_press", inclineBench, 31.75, 6),
            (7, "dip",         dipKey,       11.34, 10),
            (8, "dip",         dipKey,       15.88, 8),
            (9, "dip",         dipKey,       20.41, 6),
        ]
        for (index, exerciseID, vk, load, reps) in sets {
            context.insert(WorkoutSet(
                sessionID: prevSessionID,
                exerciseID: exerciseID,
                variationKey: vk,
                externalLoadKg: load,
                reps: reps,
                orderIndex: index
            ))
        }

        // Current active session — 2026-03-31, no sets yet
        let currentSession = WorkoutSession(
            id: currentSessionID,
            dayKey: "2026-03-31",
            status: "active"
        )
        context.insert(currentSession)

        try context.save()
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
        repo = nil
    }

    // MARK: - Query 1: Previous Workout Context Card

    func testQ1_flatBench() throws {
        let sets = try repo.previousWorkoutSets(variationKey: flatBench, beforeDayKey: "2026-03-31")
        XCTAssertEqual(sets.count, 3)
        XCTAssertEqual(sets[0].orderIndex, 1)
        XCTAssertEqual(sets[0].externalLoadKg, 31.75)
        XCTAssertEqual(sets[0].reps, 7)
        XCTAssertEqual(sets[1].externalLoadKg, 36.29)
        XCTAssertEqual(sets[1].reps, 6)
        XCTAssertEqual(sets[2].externalLoadKg, 40.82)
        XCTAssertEqual(sets[2].reps, 5)
    }

    func testQ1_inclineBench() throws {
        let sets = try repo.previousWorkoutSets(variationKey: inclineBench, beforeDayKey: "2026-03-31")
        XCTAssertEqual(sets.count, 3)
        XCTAssertEqual(sets[0].externalLoadKg, 27.22)
        XCTAssertEqual(sets[1].externalLoadKg, 29.48)
        XCTAssertEqual(sets[2].externalLoadKg, 31.75)
    }

    func testQ1_unknownVariation_returnsEmpty() throws {
        let sets = try repo.previousWorkoutSets(
            variationKey: "bench_press|angle=decline|equipment=barbell",
            beforeDayKey: "2026-03-31"
        )
        XCTAssertTrue(sets.isEmpty)
    }

    func testQ1_sameDayIncluded() throws {
        // beforeDayKey == session's dayKey — <= means same-day finished sessions ARE included
        // This supports the use case: two sessions on the same day, second should see first as context
        let sets = try repo.previousWorkoutSets(variationKey: flatBench, beforeDayKey: "2026-03-30")
        XCTAssertEqual(sets.count, 3, "Same-day finished session should appear as previous workout context")
    }

    func testQ1_strictlyBeforeDayExcluded() throws {
        // beforeDayKey is before any session — should return empty
        let sets = try repo.previousWorkoutSets(variationKey: flatBench, beforeDayKey: "2026-03-29")
        XCTAssertTrue(sets.isEmpty)
    }

    func testQ1_activeSameDaySessionExcluded() throws {
        // Active session on the same day should NOT appear as previous workout
        // (it's excluded by status == "finished" filter, not by dayKey)
        let activeSameDayID = UUID()
        let activeSession = WorkoutSession(id: activeSameDayID, dayKey: "2026-03-30", status: "active")
        context.insert(activeSession)
        context.insert(WorkoutSet(
            sessionID: activeSameDayID, exerciseID: "bench_press",
            variationKey: flatBench, externalLoadKg: 99.0, reps: 1, orderIndex: 1
        ))
        try context.save()

        let sets = try repo.previousWorkoutSets(variationKey: flatBench, beforeDayKey: "2026-03-30")
        XCTAssertEqual(sets.count, 3, "Active session sets must not appear — only finished sessions count")
        XCTAssertFalse(sets.contains { $0.externalLoadKg == 99.0 })
    }

    func testQ1_discardedSessionExcluded() throws {
        let discardedID = UUID()
        let discarded = WorkoutSession(
            id: discardedID,
            dayKey: "2026-03-29",
            status: "discarded"
        )
        context.insert(discarded)
        context.insert(WorkoutSet(
            sessionID: discardedID,
            exerciseID: "bench_press",
            variationKey: flatBench,
            externalLoadKg: 50.0,
            reps: 5,
            orderIndex: 1
        ))
        try context.save()

        let sets = try repo.previousWorkoutSets(variationKey: flatBench, beforeDayKey: "2026-03-31")
        // Should return the 2026-03-30 session's sets, NOT the discarded one
        XCTAssertEqual(sets.count, 3)
        XCTAssertEqual(sets[0].externalLoadKg, 31.75)
    }

    // MARK: - Query 2: Smart Default

    func testQ2_noCurrentSessionHistory() throws {
        // No sets in current session — should fall back to last set of push day
        let result = try repo.smartDefault(variationKey: flatBench, currentSessionID: currentSessionID)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.externalLoadKg, 40.82, "Last performed set (orderIndex 3) should win, not first")
        XCTAssertEqual(result?.reps, 5)
    }

    func testQ2_prefersCurrentSession() throws {
        context.insert(WorkoutSet(
            sessionID: currentSessionID,
            exerciseID: "bench_press",
            variationKey: flatBench,
            externalLoadKg: 42.0,
            reps: 5,
            orderIndex: 1
        ))
        try context.save()

        let result = try repo.smartDefault(variationKey: flatBench, currentSessionID: currentSessionID)
        XCTAssertEqual(result?.externalLoadKg, 42.0)
        XCTAssertEqual(result?.reps, 5)
    }

    func testQ2_lastSetInCurrentSessionWins() throws {
        context.insert(WorkoutSet(
            sessionID: currentSessionID,
            exerciseID: "bench_press",
            variationKey: flatBench,
            externalLoadKg: 40.82,
            reps: 5,
            orderIndex: 1
        ))
        context.insert(WorkoutSet(
            sessionID: currentSessionID,
            exerciseID: "bench_press",
            variationKey: flatBench,
            externalLoadKg: 43.09,
            reps: 4,
            orderIndex: 2
        ))
        try context.save()

        let result = try repo.smartDefault(variationKey: flatBench, currentSessionID: currentSessionID)
        XCTAssertEqual(result?.externalLoadKg, 43.09, "Higher orderIndex should win")
        XCTAssertEqual(result?.reps, 4)
    }

    func testQ2_warmupSetsExcluded() throws {
        // Warmup in current session — should fall through to finished session history
        context.insert(WorkoutSet(
            sessionID: currentSessionID,
            exerciseID: "bench_press",
            variationKey: flatBench,
            externalLoadKg: 20.0,
            reps: 10,
            orderIndex: 1,
            setKind: "warmup"
        ))
        try context.save()

        let result = try repo.smartDefault(variationKey: flatBench, currentSessionID: currentSessionID)
        XCTAssertEqual(result?.externalLoadKg, 40.82, "Warmup set ignored — should fall back to last working set from history")
    }

    func testQ2_noHistory_returnsNil() throws {
        let result = try repo.smartDefault(
            variationKey: "overhead_press|equipment=barbell|position=standing",
            currentSessionID: currentSessionID
        )
        XCTAssertNil(result)
    }

    // MARK: - Query 3: Filtered Logged Sets

    func testQ3_allVariationsIncluded() throws {
        // Insert flat bench, incline bench, and a dip into current session
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: flatBench, externalLoadKg: 40.82, reps: 5, orderIndex: 1
        ))
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: inclineBench, externalLoadKg: 31.75, reps: 6, orderIndex: 2
        ))
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "dip",
            variationKey: dipKey, externalLoadKg: 11.34, reps: 10, orderIndex: 3
        ))
        try context.save()

        let sets = try repo.loggedSets(exerciseID: "bench_press", sessionID: currentSessionID)
        XCTAssertEqual(sets.count, 2, "Both flat and incline variations should be returned")
        XCTAssertFalse(sets.contains { $0.exerciseID == "dip" }, "Dip should not be included")
    }

    func testQ3_includesWarmupSets() throws {
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: flatBench, externalLoadKg: 20.0, reps: 10,
            orderIndex: 1, setKind: "warmup"
        ))
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: flatBench, externalLoadKg: 40.82, reps: 5,
            orderIndex: 2, setKind: "working"
        ))
        try context.save()

        let sets = try repo.loggedSets(exerciseID: "bench_press", sessionID: currentSessionID)
        XCTAssertEqual(sets.count, 2, "Warmup and working sets both returned")
    }

    func testQ3_orderedByOrderIndex() throws {
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: flatBench, externalLoadKg: 40.82, reps: 5, orderIndex: 3
        ))
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: inclineBench, externalLoadKg: 31.75, reps: 6, orderIndex: 1
        ))
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "bench_press",
            variationKey: flatBench, externalLoadKg: 36.29, reps: 6, orderIndex: 2
        ))
        try context.save()

        let sets = try repo.loggedSets(exerciseID: "bench_press", sessionID: currentSessionID)
        XCTAssertEqual(sets.map { $0.orderIndex }, [1, 2, 3])
    }

    func testQ3_emptyForUnknownSession() throws {
        let sets = try repo.loggedSets(exerciseID: "bench_press", sessionID: UUID())
        XCTAssertTrue(sets.isEmpty)
    }

    // MARK: - Query 4: Progress Chart

    func testQ4_singleSession() throws {
        let groups = try repo.progressSets(variationKey: dipKey)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].dayKey, "2026-03-30")
        XCTAssertEqual(groups[0].sets.count, 3)
        XCTAssertEqual(groups[0].sets[0].externalLoadKg, 11.34)
        XCTAssertEqual(groups[0].sets[1].externalLoadKg, 15.88)
        XCTAssertEqual(groups[0].sets[2].externalLoadKg, 20.41)
    }

    func testQ4_multipleSessionsGrouped() throws {
        let secondSessionID = UUID()
        let secondSession = WorkoutSession(
            id: secondSessionID, dayKey: "2026-04-07", status: "finished"
        )
        context.insert(secondSession)
        context.insert(WorkoutSet(
            sessionID: secondSessionID, exerciseID: "dip", variationKey: dipKey,
            externalLoadKg: 22.68, reps: 8, orderIndex: 1
        ))
        context.insert(WorkoutSet(
            sessionID: secondSessionID, exerciseID: "dip", variationKey: dipKey,
            externalLoadKg: 24.95, reps: 7, orderIndex: 2
        ))
        try context.save()

        let groups = try repo.progressSets(variationKey: dipKey)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].dayKey, "2026-03-30")
        XCTAssertEqual(groups[1].dayKey, "2026-04-07")
        XCTAssertEqual(groups[1].sets.count, 2)
    }

    func testQ4_activeSessionExcluded() throws {
        // Insert dip sets into the current active session
        context.insert(WorkoutSet(
            sessionID: currentSessionID, exerciseID: "dip", variationKey: dipKey,
            externalLoadKg: 22.68, reps: 8, orderIndex: 1
        ))
        try context.save()

        let groups = try repo.progressSets(variationKey: dipKey)
        XCTAssertEqual(groups.count, 1, "Active session should not appear in progress chart")
        XCTAssertEqual(groups[0].dayKey, "2026-03-30")
    }

    func testQ4_discardedSessionExcluded() throws {
        let discardedID = UUID()
        context.insert(WorkoutSession(id: discardedID, dayKey: "2026-04-01", status: "discarded"))
        context.insert(WorkoutSet(
            sessionID: discardedID, exerciseID: "dip", variationKey: dipKey,
            externalLoadKg: 22.68, reps: 8, orderIndex: 1
        ))
        try context.save()

        let groups = try repo.progressSets(variationKey: dipKey)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].dayKey, "2026-03-30")
    }

    func testQ4_warmupSetsExcluded() throws {
        context.insert(WorkoutSet(
            sessionID: prevSessionID, exerciseID: "dip", variationKey: dipKey,
            externalLoadKg: 0, reps: 15, orderIndex: 10, setKind: "warmup"
        ))
        try context.save()

        let groups = try repo.progressSets(variationKey: dipKey)
        XCTAssertEqual(groups[0].sets.count, 3, "Warmup set should not appear in progress chart")
    }

    func testQ4_noData_returnsEmpty() throws {
        let groups = try repo.progressSets(variationKey: "squat|bar_position=low_bar")
        XCTAssertTrue(groups.isEmpty)
    }
}

// MARK: - VariationKeyGenerator Tests

final class VariationKeyGeneratorTests: XCTestCase {

    func testKey_benchFlatBarbell() {
        let key = VariationKeyGenerator.key(
            exerciseID: "bench_press",
            attributes: ["angle": "Flat", "equipment": "Barbell"]
        )
        XCTAssertEqual(key, "bench_press|angle=flat|equipment=barbell")
    }

    func testKey_benchInclineBarbell() {
        let key = VariationKeyGenerator.key(
            exerciseID: "bench_press",
            attributes: ["angle": "Incline", "equipment": "Barbell"]
        )
        XCTAssertEqual(key, "bench_press|angle=incline|equipment=barbell")
    }

    func testKey_benchInclineDumbbell() {
        let key = VariationKeyGenerator.key(
            exerciseID: "bench_press",
            attributes: ["angle": "Incline", "equipment": "Dumbbell"]
        )
        XCTAssertEqual(key, "bench_press|angle=incline|equipment=dumbbell")
    }

    func testKey_squat() {
        // New: single bar_position dimension; "Low bar" → "low_bar" (space normalized)
        let key = VariationKeyGenerator.key(
            exerciseID: "squat",
            attributes: ["bar_position": "Low bar"]
        )
        XCTAssertEqual(key, "squat|bar_position=low_bar")
    }

    func testKey_squatHighBarSpaceNormalization() {
        let key = VariationKeyGenerator.key(
            exerciseID: "squat",
            attributes: ["bar_position": "High bar"]
        )
        XCTAssertEqual(key, "squat|bar_position=high_bar")
    }

    func testKey_deadlift() {
        // New: single bar_type dimension
        let key = VariationKeyGenerator.key(
            exerciseID: "deadlift",
            attributes: ["bar_type": "Standard"]
        )
        XCTAssertEqual(key, "deadlift|bar_type=standard")
    }

    func testKey_deadliftTrapBarSpaceNormalization() {
        let key = VariationKeyGenerator.key(
            exerciseID: "deadlift",
            attributes: ["bar_type": "Trap bar"]
        )
        XCTAssertEqual(key, "deadlift|bar_type=trap_bar")
    }

    func testKey_overheadPress() {
        let key = VariationKeyGenerator.key(
            exerciseID: "overhead_press",
            attributes: ["position": "Standing", "equipment": "Barbell"]
        )
        XCTAssertEqual(key, "overhead_press|equipment=barbell|position=standing")
    }

    func testKey_pullUp() {
        // New: two dimensions; sorted alphabetically → grip_direction before grip_width
        let key = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_width": "Standard", "grip_direction": "Neutral"]
        )
        XCTAssertEqual(key, "pull_up|grip_direction=neutral|grip_width=standard")
    }

    func testKey_pullUpWideOverhand() {
        let key = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_width": "Wide", "grip_direction": "Overhand"]
        )
        XCTAssertEqual(key, "pull_up|grip_direction=overhand|grip_width=wide")
    }

    func testKey_pullUpMultiDimSortIndependent() {
        // Supply the two dimensions in both orders — output must be identical & sorted
        let a = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_direction": "Underhand", "grip_width": "Narrow"]
        )
        let b = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_width": "Narrow", "grip_direction": "Underhand"]
        )
        XCTAssertEqual(a, "pull_up|grip_direction=underhand|grip_width=narrow")
        XCTAssertEqual(a, b)
    }

    func testKey_dip() {
        // New: zero dimensions → bare exerciseID
        let key = VariationKeyGenerator.key(exerciseID: "dip", attributes: [:])
        XCTAssertEqual(key, "dip")
    }

    func testKey_sortOrderIndependent() {
        // Attributes supplied in reverse alphabetical order — output must still be sorted
        let key = VariationKeyGenerator.key(
            exerciseID: "bench_press",
            attributes: ["equipment": "Barbell", "angle": "Flat"]  // equipment before angle
        )
        XCTAssertEqual(key, "bench_press|angle=flat|equipment=barbell")
    }

    func testKey_noAttributes() {
        let key = VariationKeyGenerator.key(exerciseID: "bench_press", attributes: [:])
        XCTAssertEqual(key, "bench_press")
    }
}

// MARK: - Catalog Tests

final class ExerciseCatalogTests: XCTestCase {

    func testCatalog_sixExercisesInSortOrder() {
        // COUNT PIN — RELAXED in Build 3a to the BUNDLED side (the merged `all` may now contain custom
        // exercises). The bundled JSON asset must still be exactly the six in sortOrder [1…6]; this is
        // still the proof the asset is intact. Uses `.bundled` so a registered custom provider can't
        // affect it.
        XCTAssertEqual(ExerciseCatalog.bundled.count, 6)
        XCTAssertEqual(ExerciseCatalog.bundled.map { $0.sortOrder }, [1, 2, 3, 4, 5, 6])
    }

    func testCatalog_dipHasNoDimensions() {
        let dip = ExerciseCatalog.exercise(id: "dip")
        XCTAssertEqual(dip?.dimensions.count, 0, "Dip is a zero-dimension exercise")
    }

    func testCatalog_benchDimensionsAndDefaults() {
        let bench = ExerciseCatalog.exercise(id: "bench_press")!
        XCTAssertEqual(bench.dimensions.map { $0.key }, ["angle", "equipment"])
        XCTAssertEqual(bench.dimensions.first { $0.key == "angle" }?.defaultValue, "Flat")
        XCTAssertEqual(bench.dimensions.first { $0.key == "equipment" }?.defaultValue, "Barbell")
    }

    func testCatalog_squatDefaultBarPosition() {
        let squat = ExerciseCatalog.exercise(id: "squat")!
        XCTAssertEqual(squat.dimensions.map { $0.key }, ["bar_position"])
        XCTAssertEqual(squat.dimensions.first?.defaultValue, "Low bar")
    }

    func testCatalog_pullUpDefaults() {
        let pullUp = ExerciseCatalog.exercise(id: "pull_up")!
        XCTAssertEqual(pullUp.dimensions.first { $0.key == "grip_width" }?.defaultValue, "Standard")
        XCTAssertEqual(pullUp.dimensions.first { $0.key == "grip_direction" }?.defaultValue, "Neutral")
    }

    func testCatalog_loadTypes() {
        XCTAssertEqual(ExerciseCatalog.exercise(id: "bench_press")?.loadType, "dumbbell-capable")
        XCTAssertEqual(ExerciseCatalog.exercise(id: "squat")?.loadType, "barbell")
        XCTAssertEqual(ExerciseCatalog.exercise(id: "pull_up")?.loadType, "bodyweight")
        XCTAssertEqual(ExerciseCatalog.exercise(id: "dip")?.loadType, "bodyweight")
    }

    func testCatalog_restSeconds() {
        XCTAssertEqual(ExerciseCatalog.exercise(id: "bench_press")?.defaultRestSeconds, 120)
        XCTAssertEqual(ExerciseCatalog.exercise(id: "squat")?.defaultRestSeconds, 180)
        XCTAssertEqual(ExerciseCatalog.exercise(id: "deadlift")?.defaultRestSeconds, 180)
    }

    func testCatalog_incrementScalarForAll() {
        for ex in ExerciseCatalog.all {
            XCTAssertEqual(ex.defaultIncrementKg, 2.5, "\(ex.id) increment")
        }
    }

    func testCatalog_defaultVariationKeysMatchGenerator() {
        // Build each exercise's default variationKey from its declared dimensions.
        func defaultKey(_ id: String) -> String {
            let ex = ExerciseCatalog.exercise(id: id)!
            let attrs = Dictionary(uniqueKeysWithValues: ex.dimensions.map { ($0.key, $0.defaultValue) })
            return VariationKeyGenerator.key(exerciseID: id, attributes: attrs)
        }
        XCTAssertEqual(defaultKey("bench_press"), "bench_press|angle=flat|equipment=barbell")
        XCTAssertEqual(defaultKey("squat"), "squat|bar_position=low_bar")
        XCTAssertEqual(defaultKey("deadlift"), "deadlift|bar_type=standard")
        XCTAssertEqual(defaultKey("overhead_press"), "overhead_press|equipment=barbell|position=standing")
        XCTAssertEqual(defaultKey("pull_up"), "pull_up|grip_direction=neutral|grip_width=standard")
        XCTAssertEqual(defaultKey("dip"), "dip")
    }
}

// MARK: - WorkoutSet attributes round-trip

final class WorkoutSetAttributesTests: XCTestCase {

    func testAttributesRoundTripThroughStore() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let set = WorkoutSet(
            sessionID: UUID(),
            exerciseID: "bench_press",
            variationKey: "bench_press|angle=flat|equipment=barbell",
            attributes: ["angle": "Flat", "equipment": "Barbell"],
            externalLoadKg: 100, reps: 5, orderIndex: 1
        )
        context.insert(set)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<WorkoutSet>()).first!
        XCTAssertEqual(fetched.attributes, ["angle": "Flat", "equipment": "Barbell"])
    }

    func testRirRoundTrip() throws {
        let set = WorkoutSet(
            sessionID: UUID(), exerciseID: "squat",
            variationKey: "squat|bar_position=low_bar",
            externalLoadKg: 140, reps: 3, rir: 2, orderIndex: 1
        )
        XCTAssertEqual(set.rir, 2)
    }
}

// MARK: - Metrics Tests (load model, volume, e1RM, PRs, progress series)

final class WorkoutMetricsTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    let flatBarbell  = "bench_press|angle=flat|equipment=barbell"
    let flatDumbbell = "bench_press|angle=flat|equipment=dumbbell"
    let pullUpKey    = "pull_up|grip_direction=neutral|grip_width=standard"

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
    }

    override func tearDownWithError() throws {
        container = nil; context = nil; repo = nil
    }

    // MARK: helpers

    @discardableResult
    private func session(_ dayKey: String, status: String = "finished", bodyweightKg: Double? = nil) -> UUID {
        let id = UUID()
        context.insert(WorkoutSession(id: id, dayKey: dayKey, status: status, bodyweightKg: bodyweightKg))
        return id
    }

    private func insert(
        session: UUID, exerciseID: String, variationKey: String,
        attributes: [String: String] = [:], load: Double?, reps: Int, order: Int,
        kind: String = "working", loggedAt: Date = makeDate("2026-05-01 10:00")
    ) {
        context.insert(WorkoutSet(
            sessionID: session, exerciseID: exerciseID, variationKey: variationKey,
            attributes: attributes, externalLoadKg: load, reps: reps,
            orderIndex: order, setKind: kind, loggedAt: loggedAt
        ))
    }

    // MARK: movedLoadKg (signed bodyweight load model + dumbbell ×2)

    func testMovedLoad_barbellIsLoadAsEntered() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "squat",
                             variationKey: "squat|bar_position=low_bar",
                             attributes: ["bar_position": "Low bar"],
                             externalLoadKg: 140, reps: 3, orderIndex: 1)
        XCTAssertEqual(repo.movedLoadKg(for: set, bodyweightKg: 80), 140)
    }

    func testMovedLoad_dumbbellDoubles() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press",
                             variationKey: flatDumbbell,
                             attributes: ["angle": "Flat", "equipment": "Dumbbell"],
                             externalLoadKg: 30, reps: 10, orderIndex: 1)
        XCTAssertEqual(repo.movedLoadKg(for: set, bodyweightKg: nil), 60, "Both dumbbells counted")
    }

    func testMovedLoad_bodyweightZeroIsBodyweight() {
        let set = bwSet(load: 0)
        XCTAssertEqual(repo.movedLoadKg(for: set, bodyweightKg: 70), 70)
    }

    func testMovedLoad_bodyweightAddedPositive() {
        let set = bwSet(load: 10)
        XCTAssertEqual(repo.movedLoadKg(for: set, bodyweightKg: 70), 80)
    }

    func testMovedLoad_bodyweightAssistedNegative() {
        let set = bwSet(load: -15)
        XCTAssertEqual(repo.movedLoadKg(for: set, bodyweightKg: 70), 55)
    }

    func testMovedLoad_bodyweightNoBodyweightReturnsNil() {
        let set = bwSet(load: 0)
        XCTAssertNil(repo.movedLoadKg(for: set, bodyweightKg: nil), "Never compute against 0")
    }

    private func bwSet(load: Double) -> WorkoutSet {
        WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: pullUpKey,
                   attributes: ["grip_width": "Standard", "grip_direction": "Neutral"],
                   externalLoadKg: load, reps: 5, orderIndex: 1)
    }

    // MARK: sessionVolume

    func testSessionVolume_barbellPlusDumbbell() throws {
        let s = session("2026-05-01", bodyweightKg: 70)
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 100, reps: 5, order: 1)
        insert(session: s, exerciseID: "bench_press", variationKey: flatDumbbell,
               attributes: ["angle": "Flat", "equipment": "Dumbbell"], load: 30, reps: 10, order: 2)
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 40, reps: 12, order: 3, kind: "warmup")
        try context.save()

        let result = try repo.sessionVolume(sessionID: s)
        // 100×5 + (30×2)×10 = 500 + 600 = 1100; warmup excluded
        XCTAssertEqual(result.volumeKg, 1100, accuracy: 0.001)
        XCTAssertFalse(result.usedRepsOnlyFallback)
    }

    func testSessionVolume_bodyweightUsesBodyweight() throws {
        let s = session("2026-05-01", bodyweightKg: 80)
        insert(session: s, exerciseID: "pull_up", variationKey: pullUpKey, load: 10, reps: 5, order: 1)
        insert(session: s, exerciseID: "pull_up", variationKey: pullUpKey, load: 0, reps: 8, order: 2)
        try context.save()

        let result = try repo.sessionVolume(sessionID: s)
        // (80+10)×5 + (80+0)×8 = 450 + 640 = 1090
        XCTAssertEqual(result.volumeKg, 1090, accuracy: 0.001)
        XCTAssertFalse(result.usedRepsOnlyFallback)
    }

    func testSessionVolume_missingBodyweightFlagsFallback() throws {
        let s = session("2026-05-01", bodyweightKg: nil)
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 100, reps: 5, order: 1)
        insert(session: s, exerciseID: "pull_up", variationKey: pullUpKey, load: 0, reps: 8, order: 2)
        try context.save()

        let result = try repo.sessionVolume(sessionID: s)
        XCTAssertEqual(result.volumeKg, 500, accuracy: 0.001, "Only the barbell set is computable")
        XCTAssertTrue(result.usedRepsOnlyFallback, "Bodyweight set with no bodyweight flags fallback")
    }

    // MARK: e1RM

    func testE1RM_loadedEpley() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: flatBarbell,
                             attributes: ["angle": "Flat", "equipment": "Barbell"],
                             externalLoadKg: 100, reps: 5, orderIndex: 1)
        XCTAssertEqual(repo.e1RM(for: set)!, 116.6667, accuracy: 0.001)
    }

    func testE1RM_dumbbellUsesPerHand() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: flatDumbbell,
                             attributes: ["angle": "Flat", "equipment": "Dumbbell"],
                             externalLoadKg: 30, reps: 10, orderIndex: 1)
        XCTAssertEqual(repo.e1RM(for: set)!, 40.0, accuracy: 0.001, "Per-hand, never doubled")
    }

    func testE1RM_bodyweightReturnsNil() {
        XCTAssertNil(repo.e1RM(for: bwSet(load: 20)))
    }

    func testBestE1RM_excludesActiveSession() throws {
        let f = session("2026-05-01", bodyweightKg: 70)
        insert(session: f, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1) // 116.67
        insert(session: f, exerciseID: "bench_press", variationKey: flatBarbell, load: 90, reps: 8, order: 2)  // 114
        let active = session("2026-05-08", status: "active", bodyweightKg: 70)
        insert(session: active, exerciseID: "bench_press", variationKey: flatBarbell, load: 120, reps: 5, order: 1) // 140
        try context.save()

        XCTAssertEqual(try repo.bestE1RM(variationKey: flatBarbell)!, 116.6667, accuracy: 0.001)
    }

    // MARK: PR detection

    func testPersonalRecords_perCategory() throws {
        let s = session("2026-05-01", bodyweightKg: 70)
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1) // e1RM 116.67, vol 500
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 90, reps: 8, order: 2)  // e1RM 114, vol 720
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 110, reps: 3, order: 3) // e1RM 121, heaviest, vol 330
        try context.save()

        let prs = try repo.personalRecords(variationKey: flatBarbell)
        XCTAssertEqual(prs.bestE1RM?.value ?? 0, 121.0, accuracy: 0.001)
        XCTAssertEqual(prs.heaviest?.value, 110)
        XCTAssertEqual(prs.bestVolume?.value, 720)        // 90×8
        XCTAssertEqual(prs.mostReps?.value, 8)
    }

    func testNewPRs_heavierSetSetsHeaviestAndE1RM() throws {
        let f = session("2026-05-01", bodyweightKg: 70)
        insert(session: f, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1)
        try context.save()

        // New set in an active session: 120×3 → heaviest & e1RM PR; not reps (3<5), not volume (360<500)
        let active = session("2026-05-08", status: "active", bodyweightKg: 70)
        let newSet = WorkoutSet(sessionID: active, exerciseID: "bench_press", variationKey: flatBarbell,
                                attributes: ["angle": "Flat", "equipment": "Barbell"],
                                externalLoadKg: 120, reps: 3, orderIndex: 1)
        context.insert(newSet)
        try context.save()

        let prs = try repo.newPRs(for: newSet)
        XCTAssertTrue(prs.contains(.heaviest))
        XCTAssertTrue(prs.contains(.e1RM))
        XCTAssertFalse(prs.contains(.reps))
        XCTAssertFalse(prs.contains(.volume))
    }

    func testNewPRs_firstEverLoadedSetIsAllPRs() throws {
        let active = session("2026-05-08", status: "active", bodyweightKg: 70)
        let newSet = WorkoutSet(sessionID: active, exerciseID: "bench_press", variationKey: flatBarbell,
                                attributes: ["angle": "Flat", "equipment": "Barbell"],
                                externalLoadKg: 100, reps: 5, orderIndex: 1)
        context.insert(newSet)
        try context.save()

        let prs = try repo.newPRs(for: newSet)
        XCTAssertEqual(prs, [.e1RM, .heaviest, .volume, .reps])
    }

    func testNewPRs_intraSessionLivePR_noFinishedHistory() throws {
        // Live PR within the current active session, before it is finished.
        let active = session("2026-05-08", status: "active", bodyweightKg: 70)
        insert(session: active, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 100, reps: 5, order: 1)
        let heavier = WorkoutSet(sessionID: active, exerciseID: "bench_press", variationKey: flatBarbell,
                                 attributes: ["angle": "Flat", "equipment": "Barbell"],
                                 externalLoadKg: 110, reps: 3, orderIndex: 2)
        context.insert(heavier)
        try context.save()

        // vs the earlier same-session 100×5: heavier load & e1RM, but fewer reps and less volume
        let prs = try repo.newPRs(for: heavier)
        XCTAssertTrue(prs.contains(.heaviest))
        XCTAssertTrue(prs.contains(.e1RM))
        XCTAssertFalse(prs.contains(.reps), "3 < 5 reps")
        XCTAssertFalse(prs.contains(.volume), "330 < 500")
    }

    func testNewPRs_equalValueDoesNotRetrigger() throws {
        // A second identical set in the same session must not re-trigger any PR.
        let active = session("2026-05-08", status: "active", bodyweightKg: 70)
        insert(session: active, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 110, reps: 3, order: 1)
        let duplicate = WorkoutSet(sessionID: active, exerciseID: "bench_press", variationKey: flatBarbell,
                                   attributes: ["angle": "Flat", "equipment": "Barbell"],
                                   externalLoadKg: 110, reps: 3, orderIndex: 2)
        context.insert(duplicate)
        try context.save()

        XCTAssertTrue(try repo.newPRs(for: duplicate).isEmpty, "Strictly-greater: equal set is not a PR")
    }

    func testNewPRs_intraSessionBeatsFinishedHistoryToo() throws {
        // Prior comparison spans BOTH finished history and earlier same-session sets.
        let finished = session("2026-05-01", bodyweightKg: 70)
        insert(session: finished, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 105, reps: 3, order: 1) // e1RM 115.5
        let active = session("2026-05-08", status: "active", bodyweightKg: 70)
        insert(session: active, exerciseID: "bench_press", variationKey: flatBarbell,
               attributes: ["angle": "Flat", "equipment": "Barbell"], load: 100, reps: 5, order: 1) // e1RM 116.67
        let top = WorkoutSet(sessionID: active, exerciseID: "bench_press", variationKey: flatBarbell,
                             attributes: ["angle": "Flat", "equipment": "Barbell"],
                             externalLoadKg: 120, reps: 3, orderIndex: 2) // e1RM 132, heaviest
        context.insert(top)
        try context.save()

        let prs = try repo.newPRs(for: top)
        XCTAssertTrue(prs.contains(.heaviest), "120 > 105 (finished) and 100 (same session)")
        XCTAssertTrue(prs.contains(.e1RM), "132 > both 116.67 (same session) and 115.5 (finished)")
    }

    // MARK: progress series

    func testProgressSeries_e1RMPerDay() throws {
        let d1 = session("2026-05-01", bodyweightKg: 70)
        insert(session: d1, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1,
               loggedAt: makeDate("2026-05-01 10:00")) // 116.67
        let d2 = session("2026-05-08", bodyweightKg: 70)
        insert(session: d2, exerciseID: "bench_press", variationKey: flatBarbell, load: 110, reps: 3, order: 1,
               loggedAt: makeDate("2026-05-08 10:00")) // 121
        insert(session: d2, exerciseID: "bench_press", variationKey: flatBarbell, load: 90, reps: 5, order: 2,
               loggedAt: makeDate("2026-05-08 10:05")) // 105
        try context.save()

        let series = try repo.progressSeries(variationKey: flatBarbell, metric: .e1RM)
        XCTAssertEqual(series.map { $0.dayKey }, ["2026-05-01", "2026-05-08"])
        XCTAssertEqual(series[0].value, 116.6667, accuracy: 0.001)
        XCTAssertEqual(series[1].value, 121.0, accuracy: 0.001, "Best e1RM that day")
    }

    func testProgressSeries_topSetAndVolume() throws {
        let d = session("2026-05-01", bodyweightKg: 70)
        insert(session: d, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1)
        insert(session: d, exerciseID: "bench_press", variationKey: flatBarbell, load: 110, reps: 3, order: 2)
        try context.save()

        let top = try repo.progressSeries(variationKey: flatBarbell, metric: .topSet)
        XCTAssertEqual(top.first?.value, 110)

        let vol = try repo.progressSeries(variationKey: flatBarbell, metric: .volume)
        XCTAssertEqual(vol.first?.value ?? 0, 100 * 5 + 110 * 3, accuracy: 0.001) // 830
    }

    func testProgressSeries_bodyweightHasNoE1RMButHasAddedLoad() throws {
        let d = session("2026-05-01", bodyweightKg: 80)
        insert(session: d, exerciseID: "pull_up", variationKey: pullUpKey, load: 10, reps: 5, order: 1)
        insert(session: d, exerciseID: "pull_up", variationKey: pullUpKey, load: 20, reps: 3, order: 2)
        try context.save()

        let e1rm = try repo.progressSeries(variationKey: pullUpKey, metric: .e1RM)
        XCTAssertTrue(e1rm.isEmpty, "e1RM not applicable to bodyweight lifts")

        let added = try repo.progressSeries(variationKey: pullUpKey, metric: .addedLoad)
        XCTAssertEqual(added.first?.value, 20, "Heaviest added load")

        let reps = try repo.progressSeries(variationKey: pullUpKey, metric: .topReps)
        XCTAssertEqual(reps.first?.value, 5)
    }

    func testProgressSeries_rangeFilter() throws {
        let d1 = session("2026-01-01", bodyweightKg: 70)
        insert(session: d1, exerciseID: "bench_press", variationKey: flatBarbell, load: 80, reps: 5, order: 1,
               loggedAt: makeDate("2026-01-01 10:00"))
        let d2 = session("2026-05-08", bodyweightKg: 70)
        insert(session: d2, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1,
               loggedAt: makeDate("2026-05-08 10:00"))
        try context.save()

        let range = DateInterval(start: makeDate("2026-04-01 00:00"), end: makeDate("2026-06-01 00:00"))
        let series = try repo.progressSeries(variationKey: flatBarbell, metric: .topSet, range: range)
        XCTAssertEqual(series.map { $0.dayKey }, ["2026-05-08"], "January day filtered out by range")
    }
}

// MARK: - SetFormatting Tests

final class SetFormattingTests: XCTestCase {

    private func bench(_ kg: Double, reps: Int) -> WorkoutSet {
        WorkoutSet(sessionID: UUID(), exerciseID: "bench_press",
                   variationKey: "bench_press|angle=flat|equipment=barbell",
                   externalLoadKg: kg, reps: reps, orderIndex: 1)
    }

    private func pullUp(_ kg: Double, reps: Int) -> WorkoutSet {
        WorkoutSet(sessionID: UUID(), exerciseID: "pull_up",
                   variationKey: "pull_up|grip_direction=neutral|grip_width=standard",
                   externalLoadKg: kg, reps: reps, orderIndex: 1)
    }

    func testNotation_loadedShowsWeight() {
        XCTAssertEqual(SetFormatting.notation(for: bench(70, reps: 5), displayUnit: "kg"), "70 × 5")
    }

    func testNotation_bodyweightZeroIsBW() {
        XCTAssertEqual(SetFormatting.notation(for: pullUp(0, reps: 8), displayUnit: "kg"), "BW × 8")
    }

    func testNotation_bodyweightAddedIsPlus() {
        XCTAssertEqual(SetFormatting.notation(for: pullUp(25, reps: 5), displayUnit: "kg"), "+25 × 5")
    }

    func testNotation_bodyweightAssistedIsMinus() {
        // Uses the U+2212 minus sign
        XCTAssertEqual(SetFormatting.notation(for: pullUp(-20, reps: 6), displayUnit: "kg"), "\u{2212}20 × 6")
    }

    func testRecap_joinsWithMiddot() {
        let sets = [pullUp(0, reps: 8), pullUp(25, reps: 5), pullUp(-20, reps: 6)]
        XCTAssertEqual(SetFormatting.recap(sets, displayUnit: "kg"), "BW × 8 · +25 × 5 · \u{2212}20 × 6")
    }

    func testLoadLabel_rawBodyweightValue() {
        XCTAssertEqual(SetFormatting.loadLabel(kg: 0, isBodyweight: true, displayUnit: "kg"), "BW")
        XCTAssertEqual(SetFormatting.loadLabel(kg: 25, isBodyweight: true, displayUnit: "kg"), "+25")
        XCTAssertEqual(SetFormatting.loadLabel(kg: nil, isBodyweight: false, displayUnit: "kg"), "—")
    }
}

// MARK: - History Derivations Tests

final class HistoryDerivationsTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    let flatBarbell  = "bench_press|angle=flat|equipment=barbell"
    let inclineBarbell = "bench_press|angle=incline|equipment=barbell"
    let squatLowBar  = "squat|bar_position=low_bar"
    let pullUpKey    = "pull_up|grip_direction=neutral|grip_width=standard"
    let dipKey       = "dip"

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
    }

    override func tearDownWithError() throws {
        container = nil; context = nil; repo = nil
    }

    @discardableResult
    private func session(
        _ dayKey: String, status: String = "finished", bodyweightKg: Double? = nil,
        startedAt: Date = makeDate("2026-03-30 10:05"), finishedAt: Date? = makeDate("2026-03-30 11:12")
    ) -> UUID {
        let id = UUID()
        context.insert(WorkoutSession(
            id: id, startedAt: startedAt, finishedAt: status == "finished" ? finishedAt : nil,
            dayKey: dayKey, status: status, bodyweightKg: bodyweightKg
        ))
        return id
    }

    private func insert(
        session: UUID, exerciseID: String, variationKey: String,
        attributes: [String: String] = [:], load: Double?, reps: Int, order: Int, kind: String = "working"
    ) {
        context.insert(WorkoutSet(
            sessionID: session, exerciseID: exerciseID, variationKey: variationKey,
            attributes: attributes, externalLoadKg: load, reps: reps, orderIndex: order, setKind: kind
        ))
    }

    // MARK: month scoping

    func testFinishedSessionsAndTrainedDays_scopedToMonth() throws {
        session("2026-03-30")
        session("2026-03-31")
        session("2026-04-07")
        try context.save()

        XCTAssertEqual(try repo.finishedSessions(year: 2026, month: 3).count, 2)
        XCTAssertEqual(try repo.trainedDays(year: 2026, month: 3), [30, 31])
        XCTAssertEqual(try repo.trainedDays(year: 2026, month: 4), [7])
        XCTAssertTrue(try repo.trainedDays(year: 2026, month: 5).isEmpty)
    }

    func testTrainedDays_excludesActiveAndDiscarded() throws {
        session("2026-03-30", status: "finished")
        session("2026-03-15", status: "active")
        session("2026-03-20", status: "discarded")
        try context.save()

        XCTAssertEqual(try repo.trainedDays(year: 2026, month: 3), [30], "Only finished sessions get a dot")
    }

    // MARK: per-session derivations

    func testWorkingSetCount_excludesWarmups() throws {
        let s = session("2026-03-30")
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 60, reps: 5, order: 1, kind: "warmup")
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 2)
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 4, order: 3)
        try context.save()

        XCTAssertEqual(try repo.workingSetCount(sessionID: s), 2)
    }

    func testDurationMinutes() throws {
        let finished = WorkoutSession(
            startedAt: makeDate("2026-03-30 10:05"), finishedAt: makeDate("2026-03-30 11:12"),
            dayKey: "2026-03-30", status: "finished"
        )
        XCTAssertEqual(repo.durationMinutes(for: finished), 67)

        let active = WorkoutSession(dayKey: "2026-03-30", status: "active")
        XCTAssertNil(repo.durationMinutes(for: active))
    }

    func testExerciseNames_distinctInFirstAppearanceOrder() throws {
        let s = session("2026-03-30")
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1)
        insert(session: s, exerciseID: "dip", variationKey: dipKey, load: 0, reps: 8, order: 2)
        insert(session: s, exerciseID: "bench_press", variationKey: inclineBarbell, load: 80, reps: 6, order: 3)
        try context.save()

        // One entry per exercise, first-appearance order; bench's two angles share only "Barbell" (HI7, 2026-11-02).
        XCTAssertEqual(try repo.exerciseNames(sessionID: s), ["Bench Press · Barbell", "Dip"])
        XCTAssertEqual(try repo.distinctLiftCount(sessionID: s), 2)
    }

    // MARK: per-variation-in-a-session

    func testBestE1RM_scopedToSessionAndVariation() throws {
        let s = session("2026-03-30")
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1) // 116.67
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 110, reps: 3, order: 2) // 121
        insert(session: s, exerciseID: "bench_press", variationKey: inclineBarbell, load: 200, reps: 1, order: 3) // other variation
        // A different session with a higher flat-barbell e1RM must not leak in.
        let other = session("2026-04-01")
        insert(session: other, exerciseID: "bench_press", variationKey: flatBarbell, load: 200, reps: 3, order: 1)
        try context.save()

        XCTAssertEqual(try repo.bestE1RM(variationKey: flatBarbell, sessionID: s)!, 121.0, accuracy: 0.001)
    }

    func testBestE1RM_bodyweightVariationIsNil() throws {
        let s = session("2026-03-30", bodyweightKg: 80)
        insert(session: s, exerciseID: "pull_up", variationKey: pullUpKey, load: 20, reps: 5, order: 1)
        try context.save()

        XCTAssertNil(try repo.bestE1RM(variationKey: pullUpKey, sessionID: s))
    }

    func testVariationVolume_scopedAndExcludesWarmups() throws {
        let s = session("2026-03-30", bodyweightKg: 80)
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 100, reps: 5, order: 1) // 500
        insert(session: s, exerciseID: "bench_press", variationKey: flatBarbell, load: 40, reps: 12, order: 2, kind: "warmup") // excluded
        insert(session: s, exerciseID: "bench_press", variationKey: inclineBarbell, load: 80, reps: 6, order: 3) // other variation
        try context.save()

        let result = try repo.variationVolume(variationKey: flatBarbell, sessionID: s)
        XCTAssertEqual(result.volumeKg, 500, accuracy: 0.001)
        XCTAssertFalse(result.usedRepsOnlyFallback)
    }

    func testVariationVolume_bodyweightNilFlagsFallback() throws {
        let s = session("2026-03-30", bodyweightKg: nil)
        insert(session: s, exerciseID: "pull_up", variationKey: pullUpKey, load: 0, reps: 8, order: 1)
        try context.save()

        let result = try repo.variationVolume(variationKey: pullUpKey, sessionID: s)
        XCTAssertEqual(result.volumeKg, 0, accuracy: 0.001, "No bodyweight → set excluded, not counted against 0")
        XCTAssertTrue(result.usedRepsOnlyFallback)
    }

    // MARK: variation subtitle (generic, ordered by catalog dimensions)

    func testVariationSubtitle_ordersByCatalogDimensions() {
        let bench = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: flatBarbell,
                               attributes: ["equipment": "Barbell", "angle": "Flat"], // supplied out of order
                               externalLoadKg: 100, reps: 5, orderIndex: 1)
        XCTAssertEqual(SetFormatting.variationSubtitle(for: bench), "Flat · Barbell")
    }

    func testVariationSubtitle_squatDeadliftPullup_notBlank() {
        let squat = WorkoutSet(sessionID: UUID(), exerciseID: "squat", variationKey: squatLowBar,
                               attributes: ["bar_position": "Low bar"], externalLoadKg: 140, reps: 3, orderIndex: 1)
        XCTAssertEqual(SetFormatting.variationSubtitle(for: squat), "Low bar")

        let deadlift = WorkoutSet(sessionID: UUID(), exerciseID: "deadlift", variationKey: "deadlift|bar_type=trap_bar",
                                  attributes: ["bar_type": "Trap bar"], externalLoadKg: 180, reps: 3, orderIndex: 1)
        XCTAssertEqual(SetFormatting.variationSubtitle(for: deadlift), "Trap bar")

        let pullUp = WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: pullUpKey,
                                attributes: ["grip_width": "Standard", "grip_direction": "Neutral"],
                                externalLoadKg: 0, reps: 8, orderIndex: 1)
        XCTAssertEqual(SetFormatting.variationSubtitle(for: pullUp), "Standard · Neutral")
    }

    func testVariationSubtitle_dipIsEmpty() {
        let dip = WorkoutSet(sessionID: UUID(), exerciseID: "dip", variationKey: dipKey,
                             externalLoadKg: 0, reps: 8, orderIndex: 1)
        XCTAssertEqual(SetFormatting.variationSubtitle(for: dip), "")
    }
}

// MARK: - Progress Helpers Tests

final class ProgressHelpersTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    let flatBarbell = "bench_press|angle=flat|equipment=barbell"
    let pullUpKey   = "pull_up|grip_direction=neutral|grip_width=standard"

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
    }

    override func tearDownWithError() throws {
        container = nil; context = nil; repo = nil
    }

    @discardableResult
    private func session(_ dayKey: String, startedAt: Date, bodyweightKg: Double? = nil) -> UUID {
        let id = UUID()
        context.insert(WorkoutSession(
            id: id, startedAt: startedAt, finishedAt: startedAt.addingTimeInterval(3600),
            dayKey: dayKey, status: "finished", bodyweightKg: bodyweightKg
        ))
        return id
    }

    private func insert(session: UUID, exerciseID: String, variationKey: String,
                        load: Double?, reps: Int, order: Int, loggedAt: Date) {
        context.insert(WorkoutSet(
            sessionID: session, exerciseID: exerciseID, variationKey: variationKey,
            externalLoadKg: load, reps: reps, orderIndex: order, setKind: "working", loggedAt: loggedAt
        ))
    }

    /// Three flat-barbell bench days: Jan 100×5, Mar 110×3, May 120×5.
    private func seedThreeBenchDays() {
        let d1 = session("2026-01-05", startedAt: makeDate("2026-01-05 10:00"))
        insert(session: d1, exerciseID: "bench_press", variationKey: flatBarbell,
               load: 100, reps: 5, order: 1, loggedAt: makeDate("2026-01-05 10:00"))
        let d2 = session("2026-03-05", startedAt: makeDate("2026-03-05 10:00"))
        insert(session: d2, exerciseID: "bench_press", variationKey: flatBarbell,
               load: 110, reps: 3, order: 1, loggedAt: makeDate("2026-03-05 10:00"))
        let d3 = session("2026-05-05", startedAt: makeDate("2026-05-05 10:00"))
        insert(session: d3, exerciseID: "bench_press", variationKey: flatBarbell,
               load: 120, reps: 5, order: 1, loggedAt: makeDate("2026-05-05 10:00"))
    }

    // MARK: the delta of one series (ProgressUI.delta(of:))

    func testWindowDelta_allTimeVsWindow_differ() throws {
        seedThreeBenchDays()
        try context.save()

        // e1RM: Jan 100×5 → 116.667, Mar 110×3 → 121, May 120×5 → 140
        let allSeries = try repo.progressSeries(variationKey: flatBarbell, metric: .e1RM, range: nil)
        let all = ProgressUI.delta(of: allSeries)
        XCTAssertEqual(all!, 140 - 116.6667, accuracy: 0.001, "All-time last − first")

        let window = DateInterval(start: makeDate("2026-02-01 00:00"), end: makeDate("2026-06-01 00:00"))
        let windowSeries = try repo.progressSeries(variationKey: flatBarbell, metric: .e1RM, range: window)
        let scoped = ProgressUI.delta(of: windowSeries)
        XCTAssertEqual(scoped!, 140 - 121, accuracy: 0.001, "In-window (Mar→May), NOT all-time")
    }

    func testWindowDelta_singlePointIsNil() throws {
        let d = session("2026-05-05", startedAt: makeDate("2026-05-05 10:00"))
        insert(session: d, exerciseID: "bench_press", variationKey: flatBarbell,
               load: 100, reps: 5, order: 1, loggedAt: makeDate("2026-05-05 10:00"))
        try context.save()

        let series = try repo.progressSeries(variationKey: flatBarbell, metric: .e1RM, range: nil)
        XCTAssertNil(ProgressUI.delta(of: series), "One data point → no delta chip")
    }

    func testWindowDelta_emptyIsNil() throws {
        let series = try repo.progressSeries(variationKey: flatBarbell, metric: .volume, range: nil)
        XCTAssertNil(ProgressUI.delta(of: series))
    }

    // MARK: the current value of one series (ProgressUI.currentValue(of:))

    func testCurrentValue_isMostRecentInWindow() throws {
        seedThreeBenchDays()
        try context.save()

        let allSeries = try repo.progressSeries(variationKey: flatBarbell, metric: .e1RM, range: nil)
        XCTAssertEqual(ProgressUI.currentValue(of: allSeries)!, 140, accuracy: 0.001)
        let janOnly = DateInterval(start: makeDate("2026-01-01 00:00"), end: makeDate("2026-02-01 00:00"))
        let janSeries = try repo.progressSeries(variationKey: flatBarbell, metric: .e1RM, range: janOnly)
        XCTAssertEqual(ProgressUI.currentValue(of: janSeries)!, 116.6667, accuracy: 0.001)
    }

    // MARK: topAddedLoadSet

    func testTopAddedLoadSet_heaviestAddedInWindow() throws {
        let d = session("2026-05-05", startedAt: makeDate("2026-05-05 10:00"), bodyweightKg: 80)
        insert(session: d, exerciseID: "pull_up", variationKey: pullUpKey, load: 0, reps: 8, order: 1, loggedAt: makeDate("2026-05-05 10:00"))
        insert(session: d, exerciseID: "pull_up", variationKey: pullUpKey, load: 20, reps: 5, order: 2, loggedAt: makeDate("2026-05-05 10:00"))
        insert(session: d, exerciseID: "pull_up", variationKey: pullUpKey, load: -10, reps: 6, order: 3, loggedAt: makeDate("2026-05-05 10:00"))
        try context.save()

        let top = try repo.topAddedLoadSet(variationKey: pullUpKey)
        XCTAssertEqual(top?.externalLoadKg, 20)
        XCTAssertEqual(top?.reps, 5)
    }

    // MARK: totalVolume + finishedSessionCount (range)

    func testTotalVolumeAndCount_respectRange() throws {
        seedThreeBenchDays()
        try context.save()

        // volumes: Jan 500, Mar 330, May 600 → all-time 1430
        XCTAssertEqual(try repo.totalVolume().volumeKg, 1430, accuracy: 0.001)
        XCTAssertEqual(try repo.finishedSessionCount(), 3)

        let window = DateInterval(start: makeDate("2026-04-01 00:00"), end: makeDate("2026-06-01 00:00"))
        XCTAssertEqual(try repo.totalVolume(range: window).volumeKg, 600, accuracy: 0.001, "Only May")
        XCTAssertEqual(try repo.finishedSessionCount(range: window), 1)
    }

    // MARK: newPRCount

    func testNewPRCount_allTimeAndWindowed() throws {
        seedThreeBenchDays()
        try context.save()

        // Jan 100×5 (first-ever) → 4; Mar 110×3 → e1RM+heaviest = 2;
        // May 120×5 → e1RM+heaviest+volume = 3 (reps 5 not > 5). Total 9.
        XCTAssertEqual(try repo.newPRCount(), 9)

        // Window Feb→Jun counts only Mar (2) + May (3) = 5, running bests still seeded by Jan.
        let window = DateInterval(start: makeDate("2026-02-01 00:00"), end: makeDate("2026-06-01 00:00"))
        XCTAssertEqual(try repo.newPRCount(range: window), 5)

        // Window Apr→Jun counts only May = 3.
        let mayWindow = DateInterval(start: makeDate("2026-04-01 00:00"), end: makeDate("2026-06-01 00:00"))
        XCTAssertEqual(try repo.newPRCount(range: mayWindow), 3)
    }

    func testNewPRCount_bodyweightSkipsE1RM() throws {
        let d = session("2026-05-05", startedAt: makeDate("2026-05-05 10:00"), bodyweightKg: 80)
        insert(session: d, exerciseID: "pull_up", variationKey: pullUpKey, load: 0, reps: 8, order: 1, loggedAt: makeDate("2026-05-05 10:00"))
        try context.save()

        // First-ever bodyweight set: heaviest + volume + reps = 3 (e1RM N/A for bodyweight).
        XCTAssertEqual(try repo.newPRCount(), 3)
    }
}

// MARK: - Home Derivations Tests

final class HomeDerivationsTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    let flat = "bench_press|angle=flat|equipment=barbell"

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
    }

    override func tearDownWithError() throws {
        container = nil; context = nil; repo = nil
    }

    private func dayKey(_ offset: Int, from now: Date) -> String {
        DateFormatter.localDayKey(from: Calendar.current.date(byAdding: .day, value: offset, to: now)!)
    }

    @discardableResult
    private func finished(dayKey: String, startedAt: Date, status: String = "finished") -> UUID {
        let id = UUID()
        context.insert(WorkoutSession(id: id, startedAt: startedAt, dayKey: dayKey, status: status))
        return id
    }

    private func addWorking(_ sessionID: UUID, count: Int, warmups: Int = 0) {
        for i in 0..<count {
            context.insert(WorkoutSet(sessionID: sessionID, exerciseID: "bench_press", variationKey: flat,
                                      externalLoadKg: 100, reps: 5, orderIndex: i + 1, setKind: "working"))
        }
        for i in 0..<warmups {
            context.insert(WorkoutSet(sessionID: sessionID, exerciseID: "bench_press", variationKey: flat,
                                      externalLoadKg: 40, reps: 10, orderIndex: 100 + i, setKind: "warmup"))
        }
    }

    // MARK: streak

    func testStreak_todayAnchor_threeConsecutive() throws {
        let now = makeDate("2026-06-15 12:00")
        finished(dayKey: dayKey(0, from: now), startedAt: now)
        finished(dayKey: dayKey(-1, from: now), startedAt: now)
        finished(dayKey: dayKey(-2, from: now), startedAt: now)
        try context.save()
        XCTAssertEqual(try repo.currentStreak(now: now), 3)
    }

    func testStreak_yesterdayAnchor_todayNotYetTrained() throws {
        let now = makeDate("2026-06-15 12:00")
        // No session today; yesterday + day-before → streak anchors on yesterday.
        finished(dayKey: dayKey(-1, from: now), startedAt: now)
        finished(dayKey: dayKey(-2, from: now), startedAt: now)
        try context.save()
        XCTAssertEqual(try repo.currentStreak(now: now), 2, "Untrained today must not break the streak")
    }

    func testStreak_broken_gapYesterday() throws {
        let now = makeDate("2026-06-15 12:00")
        finished(dayKey: dayKey(0, from: now), startedAt: now)   // today
        finished(dayKey: dayKey(-2, from: now), startedAt: now)  // gap at -1
        try context.save()
        XCTAssertEqual(try repo.currentStreak(now: now), 1, "Gap yesterday stops the run at today")
    }

    func testStreak_none() throws {
        let now = makeDate("2026-06-15 12:00")
        XCTAssertEqual(try repo.currentStreak(now: now), 0)
        // A session two days ago with nothing today/yesterday → 0.
        finished(dayKey: dayKey(-2, from: now), startedAt: now)
        try context.save()
        XCTAssertEqual(try repo.currentStreak(now: now), 0)
    }

    func testStreak_ignoresActiveSession() throws {
        let now = makeDate("2026-06-15 12:00")
        finished(dayKey: dayKey(0, from: now), startedAt: now, status: "active")
        try context.save()
        XCTAssertEqual(try repo.currentStreak(now: now), 0, "Active session doesn't count toward streak")
    }

    // MARK: trainedDaysThisWeek

    func testTrainedDaysThisWeek_scopesToWeekAndFinished() throws {
        let now = makeDate("2026-06-17 12:00")   // mid-week (Wed)
        let today = dayKey(0, from: now)
        let yesterday = dayKey(-1, from: now)
        finished(dayKey: today, startedAt: now)
        finished(dayKey: yesterday, startedAt: Calendar.current.date(byAdding: .day, value: -1, to: now)!)
        // Last week (10 days ago) — excluded.
        finished(dayKey: dayKey(-10, from: now), startedAt: Calendar.current.date(byAdding: .day, value: -10, to: now)!)
        // Active today — excluded (not finished).
        finished(dayKey: dayKey(-2, from: now), startedAt: Calendar.current.date(byAdding: .day, value: -2, to: now)!, status: "active")
        try context.save()

        XCTAssertEqual(try repo.trainedDaysThisWeek(now: now), [today, yesterday])
    }

    // MARK: workingSetsThisWeek

    func testWorkingSetsThisWeek_sumsThisWeekFinishedWorkingSets() throws {
        let now = makeDate("2026-06-17 12:00")
        let thisWeek = finished(dayKey: dayKey(0, from: now), startedAt: now)
        addWorking(thisWeek, count: 2, warmups: 1)   // warmup excluded
        let lastWeek = finished(dayKey: dayKey(-10, from: now), startedAt: Calendar.current.date(byAdding: .day, value: -10, to: now)!)
        addWorking(lastWeek, count: 3)               // excluded (last week)
        let active = finished(dayKey: dayKey(0, from: now), startedAt: now, status: "active")
        addWorking(active, count: 4)                 // excluded (not finished)
        try context.save()

        XCTAssertEqual(try repo.workingSetsThisWeek(now: now), 2)
    }

    // MARK: stale helper

    func testIsSessionStale_usesLastInteraction() throws {
        let now = makeDate("2026-06-17 12:00")
        let s = WorkoutSession(dayKey: "2026-06-17", status: "active")

        s.lastInteractionAt = now.addingTimeInterval(-3600)   // 1h ago
        XCTAssertFalse(repo.isSessionStale(s, now: now))

        s.lastInteractionAt = now.addingTimeInterval(-7200)   // exactly 2h ago
        XCTAssertTrue(repo.isSessionStale(s, now: now), ">= 2h is stale")

        s.lastInteractionAt = now.addingTimeInterval(-9000)   // 2.5h ago
        XCTAssertTrue(repo.isSessionStale(s, now: now))
    }
}

// MARK: - Backup Round-Trip Tests

/// `@MainActor` (Build 6b): `BackupPayload`'s `Decodable` conformance is main-actor-isolated, so a
/// NONISOLATED caller cannot use it — an error under the Swift 6 language mode. The caller's isolation
/// is what fixes it. **This file holds ELEVEN test classes, and annotating the first one does not
/// reach this one** — which is why two warnings survived the first pass at the other nine files.
@MainActor
final class BackupServiceTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    func testRoundTrip_preservesExerciseNotes() throws {
        // Source context with a session, a set, and an ExerciseNote.
        let src = try makeContext()
        let sessionID = UUID()
        src.insert(WorkoutSession(id: sessionID, dayKey: "2026-06-01", status: "finished", bodyweightKg: 80))
        src.insert(WorkoutSet(sessionID: sessionID, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              attributes: ["angle": "Flat", "equipment": "Barbell"],
                              externalLoadKg: 100, reps: 5, orderIndex: 1))
        let noteID = UUID()
        src.insert(ExerciseNote(id: noteID, sessionID: sessionID, exerciseID: "bench_press",
                                text: "Paused reps felt strong", createdAt: makeDate("2026-06-01 11:00")))
        try src.save()

        let data = try BackupService(context: src).isolated(sandbox).export()

        // Import into a fresh context.
        let dst = try makeContext()
        try BackupService(context: dst).isolated(sandbox).importData(from: data)

        let notes = try dst.fetch(FetchDescriptor<ExerciseNote>())
        XCTAssertEqual(notes.count, 1, "ExerciseNote preserved across export→import")
        XCTAssertEqual(notes.first?.id, noteID)
        XCTAssertEqual(notes.first?.text, "Paused reps felt strong")
        XCTAssertEqual(notes.first?.exerciseID, "bench_press")
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1)
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSet>()).count, 1)
    }

    func testRoundTrip_skipsDuplicateNotes() throws {
        let src = try makeContext()
        let sessionID = UUID()
        src.insert(WorkoutSession(id: sessionID, dayKey: "2026-06-01", status: "finished"))
        let noteID = UUID()
        src.insert(ExerciseNote(id: noteID, sessionID: sessionID, exerciseID: "squat", text: "beltless", createdAt: Date()))
        try src.save()
        let data = try BackupService(context: src).isolated(sandbox).export()

        // Import twice into the same context — second import must not duplicate.
        let dst = try makeContext()
        try BackupService(context: dst).isolated(sandbox).importData(from: data)
        try BackupService(context: dst).isolated(sandbox).importData(from: data)

        XCTAssertEqual(try dst.fetch(FetchDescriptor<ExerciseNote>()).count, 1, "Duplicate note IDs skipped")
    }

    func testExport_excludesDiscardedSessions() throws {
        let ctx = try makeContext()
        let finished = WorkoutSession(dayKey: "2026-03-01", status: "finished")
        finished.finishedAt = makeDate("2026-03-01 11:00")
        ctx.insert(finished)
        ctx.insert(WorkoutSet(sessionID: finished.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, orderIndex: 1))

        let discarded = WorkoutSession(dayKey: "2026-03-02", status: "discarded")
        ctx.insert(discarded)
        ctx.insert(WorkoutSet(sessionID: discarded.id, exerciseID: "squat",
                              variationKey: "squat|bar_position=low bar",
                              externalLoadKg: 80, reps: 5, orderIndex: 1))
        try ctx.save()

        let data = try BackupService(context: ctx).isolated(sandbox).export()
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(BackupPayload.self, from: data)

        XCTAssertEqual(payload.sessions.count, 1, "Export must exclude discarded sessions")
        XCTAssertEqual(payload.sessions.first?.status, "finished")
        XCTAssertEqual(payload.sets.count, 1, "Export must exclude sets from discarded sessions")
        XCTAssertEqual(payload.sets.first?.sessionID, finished.id)
    }

    func testExport_excludesActiveSessions() throws {
        let ctx = try makeContext()
        let active = WorkoutSession(dayKey: "2026-03-03", status: "active")
        ctx.insert(active)
        ctx.insert(WorkoutSet(sessionID: active.id, exerciseID: "deadlift",
                              variationKey: "deadlift|bar_type=standard",
                              externalLoadKg: 100, reps: 5, orderIndex: 1))
        try ctx.save()

        let data = try BackupService(context: ctx).isolated(sandbox).export()
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(BackupPayload.self, from: data)

        XCTAssertTrue(payload.sessions.isEmpty, "Active sessions must not appear in export")
        XCTAssertTrue(payload.sets.isEmpty, "Sets from active sessions must not appear in export")
    }

    func testImport_oldPayloadWithoutNotesArray() throws {
        // Encode a schema-2.0 style payload with NO notes key.
        struct OldPayload: Codable {
            let schemaVersion: String
            let exportedAt: Date
            let sessions: [SessionBackup]
            let sets: [SetBackup]
        }
        let sessionID = UUID()
        let old = OldPayload(
            schemaVersion: "2.0",
            exportedAt: Date(),
            sessions: [SessionBackup(id: sessionID, startedAt: makeDate("2026-05-01 10:00"),
                                     finishedAt: makeDate("2026-05-01 11:00"), dayKey: "2026-05-01",
                                     status: "finished", lastInteractionAt: makeDate("2026-05-01 11:00"),
                                     note: nil, bodyweightKg: 75)],
            sets: [SetBackup(id: UUID(), sessionID: sessionID, exerciseID: "squat",
                             variationKey: "squat|bar_position=low_bar", attributes: ["bar_position": "Low bar"],
                             externalLoadKg: 140, reps: 3, rir: 1, orderIndex: 1, setKind: "working",
                             loggedAt: makeDate("2026-05-01 10:30"))]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(old)

        // Must import cleanly (missing notes array treated as empty).
        let dst = try makeContext()
        XCTAssertNoThrow(try BackupService(context: dst).isolated(sandbox).importData(from: data))
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1)
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSet>()).count, 1)
        XCTAssertEqual(try dst.fetch(FetchDescriptor<ExerciseNote>()).count, 0, "No notes in an old backup")
    }
}

// MARK: - Delete operation tests

final class WorkoutDeleteTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    override func setUpWithError() throws {
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
        repo.audioDirectoryOverride = sandbox.audio
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
        repo = nil
    }

    func testDiscard_deletesSetsAndNotes() throws {
        // Active session as it is when the user taps Discard (Part 1 fix: calls repo.deleteSession)
        let active = WorkoutSession(dayKey: "2026-04-01", status: "active")
        context.insert(active)
        let aid = active.id
        context.insert(WorkoutSet(sessionID: aid, exerciseID: "bench_press",
                                  variationKey: "bench_press|angle=flat|equipment=barbell",
                                  externalLoadKg: 60, reps: 5, orderIndex: 1))
        context.insert(ExerciseNote(sessionID: aid, exerciseID: "bench_press",
                                    variationKey: "bench_press|angle=flat|equipment=barbell",
                                    text: "discard me"))

        // Finished session — must be completely untouched by the discard
        let finished = WorkoutSession(dayKey: "2026-04-02", status: "finished")
        context.insert(finished)
        let fid = finished.id
        context.insert(WorkoutSet(sessionID: fid, exerciseID: "squat",
                                  variationKey: "squat|bar_position=low bar",
                                  externalLoadKg: 80, reps: 5, orderIndex: 1))
        context.insert(ExerciseNote(sessionID: fid, exerciseID: "squat",
                                    variationKey: "squat|bar_position=low bar",
                                    text: "keep this"))
        try context.save()

        try repo.deleteSession(active)

        // Discarded session: completely gone
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == aid }
        )).isEmpty, "Discard must delete all sets for the discarded session")
        XCTAssertTrue(try context.fetch(FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == aid }
        )).isEmpty, "Discard must delete all notes for the discarded session")
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == aid }
        )).isEmpty, "Discard must delete the session itself")

        // Finished session: sets and notes completely untouched
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == fid }
        )).count, 1, "Finished session's set must survive discard of a different session")
        XCTAssertEqual(try context.fetch(FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == fid }
        )).count, 1, "Finished session's note must survive discard of a different session")
    }

    func testDeleteSession_removesAllSetsAndNotes() throws {
        let session = WorkoutSession(dayKey: "2026-01-01", status: "finished")
        context.insert(session)
        let sid = session.id
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                  variationKey: "bench_press|angle=flat|equipment=barbell",
                                  externalLoadKg: 60, reps: 5, orderIndex: 1))
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "squat",
                                  variationKey: "squat|bar_position=low bar",
                                  externalLoadKg: 80, reps: 5, orderIndex: 2))
        context.insert(ExerciseNote(sessionID: sid, exerciseID: "bench_press",
                                    variationKey: "bench_press|angle=flat|equipment=barbell",
                                    text: "felt good"))
        try context.save()

        try repo.deleteSession(session)

        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSet>()).isEmpty, "All sets must be deleted with session")
        XCTAssertTrue(try context.fetch(FetchDescriptor<ExerciseNote>()).isEmpty, "All notes must be deleted with session")
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSession>()).isEmpty, "Session must be deleted")
    }

    func testDeleteVariation_removesSetsAndNoteLeavesSiblings() throws {
        let session = WorkoutSession(dayKey: "2026-01-02", status: "finished")
        context.insert(session)
        let sid = session.id
        let flatVK = "bench_press|angle=flat|equipment=barbell"
        let inclineVK = "bench_press|angle=incline|equipment=barbell"
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                  variationKey: flatVK, externalLoadKg: 60, reps: 5, orderIndex: 1))
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                  variationKey: inclineVK, externalLoadKg: 50, reps: 6, orderIndex: 2))
        context.insert(ExerciseNote(sessionID: sid, exerciseID: "bench_press",
                                    variationKey: flatVK, text: "flat note"))
        context.insert(ExerciseNote(sessionID: sid, exerciseID: "bench_press",
                                    variationKey: inclineVK, text: "incline note"))
        try context.save()

        let sessionDeleted = try repo.deleteVariation(variationKey: flatVK, from: session)

        XCTAssertFalse(sessionDeleted, "Session should NOT be deleted when another variation remains")
        let remainingSets = try context.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(remainingSets.count, 1, "Only the sibling variation's set should remain")
        XCTAssertEqual(remainingSets.first?.variationKey, inclineVK)
        let remainingNotes = try context.fetch(FetchDescriptor<ExerciseNote>())
        XCTAssertEqual(remainingNotes.count, 1, "Only the sibling variation's note should remain")
        XCTAssertEqual(remainingNotes.first?.variationKey, inclineVK)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "Session must still exist")
    }

    /// Issue 3 (logger per-set delete): deleting a SINGLE logged set — the same
    /// `context.delete(set)` + save the logger's `deleteSet` performs (there is no repository
    /// set-delete method; a set is a flat row with no dependent cleanup, and History deletes whole
    /// VARIATIONS not individual sets) — leaves sibling sets intact and the live-derived metrics
    /// (volume, best e1RM) recompute over the remainder.
    func testDeleteSingleSet_recomputesDerivedValuesLeavesSiblings() throws {
        let session = WorkoutSession(dayKey: "2026-03-01", status: "finished")
        context.insert(session)
        let sid = session.id
        let vk = "bench_press|angle=flat|equipment=barbell"
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                  variationKey: vk, externalLoadKg: 100, reps: 5, orderIndex: 1))
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                  variationKey: vk, externalLoadKg: 60, reps: 5, orderIndex: 2))
        try context.save()

        // Baseline over BOTH sets: volume = 100×5 + 60×5 = 800; best e1RM = 100×(1+5/30) = 116.667.
        XCTAssertEqual(try repo.sessionVolume(sessionID: sid).volumeKg, 800, accuracy: 0.001)
        XCTAssertEqual(try repo.bestE1RM(variationKey: vk)!, 116.6667, accuracy: 0.001)

        // Delete the heavier set exactly as the logger does: fetch it, context.delete, save.
        let heavy = try context.fetch(FetchDescriptor<WorkoutSet>())
            .first { $0.externalLoadKg == 100 }
        context.delete(try XCTUnwrap(heavy))
        try context.save()

        // Sibling survives; derived values recompute over the remaining 60×5 set.
        let remaining = try context.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.externalLoadKg, 60)
        XCTAssertEqual(try repo.sessionVolume(sessionID: sid).volumeKg, 300, accuracy: 0.001)
        XCTAssertEqual(try repo.bestE1RM(variationKey: vk)!, 70.0, accuracy: 0.001)
    }

    func testGhostCleanup_removesDiscardedLeavesFinished() throws {
        let discarded = WorkoutSession(dayKey: "2026-02-01", status: "discarded")
        context.insert(discarded)
        context.insert(WorkoutSet(sessionID: discarded.id, exerciseID: "bench_press",
                                  variationKey: "bench_press|angle=flat|equipment=barbell",
                                  externalLoadKg: 50, reps: 5, orderIndex: 1))
        context.insert(ExerciseNote(sessionID: discarded.id, exerciseID: "bench_press",
                                    variationKey: "bench_press|angle=flat|equipment=barbell",
                                    text: "ghost note"))

        let finished = WorkoutSession(dayKey: "2026-02-02", status: "finished")
        context.insert(finished)
        context.insert(WorkoutSet(sessionID: finished.id, exerciseID: "squat",
                                  variationKey: "squat|bar_position=low bar",
                                  externalLoadKg: 80, reps: 5, orderIndex: 1))
        try context.save()

        // Simulate runGhostCleanupIfNeeded
        let discardedSessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "discarded" })
        )
        for s in discardedSessions { try repo.deleteSession(s) }

        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.count, 1, "Discarded session must be removed")
        XCTAssertEqual(sessions.first?.status, "finished", "Finished session must survive")
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(sets.count, 1, "Finished session's set must survive")
        XCTAssertEqual(sets.first?.sessionID, finished.id)
        let notes = try context.fetch(FetchDescriptor<ExerciseNote>())
        XCTAssertTrue(notes.isEmpty, "Ghost note from discarded session must be removed")
    }

    func testDeleteLastVariation_removesSession() throws {
        let session = WorkoutSession(dayKey: "2026-01-03", status: "finished")
        context.insert(session)
        let sid = session.id
        let vk = "squat|bar_position=low bar"
        context.insert(WorkoutSet(sessionID: sid, exerciseID: "squat",
                                  variationKey: vk, externalLoadKg: 80, reps: 5, orderIndex: 1))
        context.insert(ExerciseNote(sessionID: sid, exerciseID: "squat",
                                    variationKey: vk, text: "only exercise"))
        try context.save()

        let sessionDeleted = try repo.deleteVariation(variationKey: vk, from: session)

        XCTAssertTrue(sessionDeleted, "Session must be deleted when last variation is removed")
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSet>()).isEmpty, "All sets must be deleted")
        XCTAssertTrue(try context.fetch(FetchDescriptor<ExerciseNote>()).isEmpty, "All notes must be deleted")
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSession>()).isEmpty, "Session must be deleted")
    }
}

// MARK: - Helpers

private func makeDate(_ string: String) -> Date {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    return formatter.date(from: string)!
}
