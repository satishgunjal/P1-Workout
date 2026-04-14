import XCTest
import SwiftData
@testable import FitLog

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
    let dipKey       = "dip|variation=parallel_bar"

    // MARK: - Setup / Teardown

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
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
        let groups = try repo.progressSets(variationKey: "squat|equipment=barbell|variation=back_squat")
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
        let key = VariationKeyGenerator.key(
            exerciseID: "squat",
            attributes: ["variation": "Back Squat", "equipment": "Barbell"]
        )
        XCTAssertEqual(key, "squat|equipment=barbell|variation=back_squat")
    }

    func testKey_deadlift() {
        let key = VariationKeyGenerator.key(
            exerciseID: "deadlift",
            attributes: ["variation": "Conventional", "equipment": "Barbell"]
        )
        XCTAssertEqual(key, "deadlift|equipment=barbell|variation=conventional")
    }

    func testKey_overheadPress() {
        let key = VariationKeyGenerator.key(
            exerciseID: "overhead_press",
            attributes: ["position": "Standing", "equipment": "Barbell"]
        )
        XCTAssertEqual(key, "overhead_press|equipment=barbell|position=standing")
    }

    func testKey_pullUp() {
        let key = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip": "Neutral"]
        )
        XCTAssertEqual(key, "pull_up|grip=neutral")
    }

    func testKey_dip() {
        let key = VariationKeyGenerator.key(
            exerciseID: "dip",
            attributes: ["variation": "Parallel Bar"]
        )
        XCTAssertEqual(key, "dip|variation=parallel_bar")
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

// MARK: - Helpers

private func makeDate(_ string: String) -> Date {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    return formatter.date(from: string)!
}
