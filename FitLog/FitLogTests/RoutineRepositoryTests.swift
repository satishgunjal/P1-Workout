import XCTest
import SwiftData
@testable import FitLog

/// Unit tests for the v8 Routines repository methods (create/rename/delete/reorder + entry
/// add/remove/reorder/fetch-ordered). Pure logic over an in-memory store. Also proves
/// `deleteRoutine` is explicit-cleanup only and never touches workout history.
final class RoutineRepositoryTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    let benchKey = "bench_press|angle=flat|equipment=barbell"
    let squatKey = "squat|bar_position=low bar"
    let dipKey   = "dip"

    override func setUpWithError() throws {
        // Include workout models so the "deleteRoutine leaves history intact" test is real.
        let schema = Schema([Routine.self, RoutineExercise.self,
                             WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
        repo = nil
    }

    // MARK: - Routine CRUD

    func testCreateRoutine_appendsWithIncreasingSortOrder() throws {
        let a = try repo.createRoutine(name: "Push")
        let b = try repo.createRoutine(name: "Pull")
        let c = try repo.createRoutine(name: "Legs")
        XCTAssertEqual(a.sortOrder, 0)
        XCTAssertEqual(b.sortOrder, 1)
        XCTAssertEqual(c.sortOrder, 2)
        XCTAssertEqual(try repo.allRoutines().map(\.name), ["Push", "Pull", "Legs"])
    }

    func testCreateRoutine_emptyIsValid_noEntriesRequired() throws {
        let r = try repo.createRoutine(name: "Empty")
        XCTAssertEqual(try repo.entries(for: r).count, 0)
        XCTAssertEqual(try repo.allRoutines().count, 1)
    }

    func testRenameRoutine() throws {
        let r = try repo.createRoutine(name: "Old")
        try repo.renameRoutine(r, to: "New")
        XCTAssertEqual(try repo.allRoutines().first?.name, "New")
    }

    func testAllRoutines_orderedBySortOrder() throws {
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")
        let c = try repo.createRoutine(name: "C")
        // Scramble sortOrder directly, then confirm allRoutines re-sorts.
        a.sortOrder = 5; b.sortOrder = 1; c.sortOrder = 3
        try context.save()
        XCTAssertEqual(try repo.allRoutines().map(\.name), ["B", "C", "A"])
    }

    func testReorderRoutines_reassignsSortOrderByPosition() throws {
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")
        let c = try repo.createRoutine(name: "C")
        try repo.reorderRoutines([c, a, b])   // new visual order
        XCTAssertEqual(c.sortOrder, 0)
        XCTAssertEqual(a.sortOrder, 1)
        XCTAssertEqual(b.sortOrder, 2)
        XCTAssertEqual(try repo.allRoutines().map(\.name), ["C", "A", "B"])
    }

    // MARK: - deleteRoutine (explicit cleanup, no cascade, no history touch)

    func testDeleteRoutine_removesRoutineAndItsEntries() throws {
        let r = try repo.createRoutine(name: "Push")
        try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        try repo.addEntry(to: r, exerciseID: "dip", variationKey: dipKey)
        XCTAssertEqual(try context.fetch(FetchDescriptor<RoutineExercise>()).count, 2)

        try repo.deleteRoutine(r)

        XCTAssertEqual(try repo.allRoutines().count, 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<RoutineExercise>()).count, 0,
                       "deleteRoutine must loop-delete its entries (no cascade)")
    }

    func testDeleteRoutine_onlyDeletesOwnEntries() throws {
        let keep = try repo.createRoutine(name: "Keep")
        let drop = try repo.createRoutine(name: "Drop")
        try repo.addEntry(to: keep, exerciseID: "squat", variationKey: squatKey)
        try repo.addEntry(to: drop, exerciseID: "bench_press", variationKey: benchKey)

        try repo.deleteRoutine(drop)

        XCTAssertEqual(try repo.allRoutines().map(\.name), ["Keep"])
        XCTAssertEqual(try repo.entries(for: keep).count, 1,
                       "the other routine's entries must be untouched")
    }

    func testDeleteRoutine_leavesWorkoutHistoryIntact() throws {
        // A finished session + set exists.
        let s = WorkoutSession(dayKey: "2026-07-30", status: "finished")
        context.insert(s)
        context.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                                  variationKey: benchKey, reps: 5, orderIndex: 0))
        try context.save()

        let r = try repo.createRoutine(name: "Push")
        try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        try repo.deleteRoutine(r)

        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSession>()).count, 1,
                       "routines are templates — deleteRoutine must not touch history")
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSet>()).count, 1)
    }

    // MARK: - Entries

    func testAddEntry_appendsAtNextOrderIndex() throws {
        let r = try repo.createRoutine(name: "Push")
        let e0 = try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        let e1 = try repo.addEntry(to: r, exerciseID: "dip", variationKey: dipKey)
        XCTAssertEqual(e0.orderIndex, 0)
        XCTAssertEqual(e1.orderIndex, 1)
        XCTAssertEqual(try repo.entries(for: r).map(\.exerciseID), ["bench_press", "dip"])
    }

    func testAddEntry_duplicatesAllowed() throws {
        let r = try repo.createRoutine(name: "Push")
        try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        let entries = try repo.entries(for: r)
        XCTAssertEqual(entries.count, 2, "duplicate exercise+variation entries are allowed")
        XCTAssertEqual(entries.map(\.variationKey), [benchKey, benchKey])
    }

    func testEntries_orderedByOrderIndex() throws {
        let r = try repo.createRoutine(name: "Push")
        let a = try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        let b = try repo.addEntry(to: r, exerciseID: "squat", variationKey: squatKey)
        let c = try repo.addEntry(to: r, exerciseID: "dip", variationKey: dipKey)
        a.orderIndex = 2; b.orderIndex = 0; c.orderIndex = 1
        try context.save()
        XCTAssertEqual(try repo.entries(for: r).map(\.exerciseID), ["squat", "dip", "bench_press"])
    }

    func testRemoveEntry() throws {
        let r = try repo.createRoutine(name: "Push")
        let a = try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        try repo.addEntry(to: r, exerciseID: "dip", variationKey: dipKey)
        try repo.removeEntry(a)
        XCTAssertEqual(try repo.entries(for: r).map(\.exerciseID), ["dip"])
    }

    func testReorderEntries_reassignsOrderIndexByPosition() throws {
        let r = try repo.createRoutine(name: "Push")
        let a = try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)
        let b = try repo.addEntry(to: r, exerciseID: "squat", variationKey: squatKey)
        let c = try repo.addEntry(to: r, exerciseID: "dip", variationKey: dipKey)
        try repo.reorderEntries([c, a, b])
        XCTAssertEqual(c.orderIndex, 0)
        XCTAssertEqual(a.orderIndex, 1)
        XCTAssertEqual(b.orderIndex, 2)
        XCTAssertEqual(try repo.entries(for: r).map(\.exerciseID), ["dip", "bench_press", "squat"])
    }

    func testAddEntry_afterRemoval_usesMaxPlusOne_noIndexCollision() throws {
        let r = try repo.createRoutine(name: "Push")
        try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: benchKey)   // idx 0
        let b = try repo.addEntry(to: r, exerciseID: "squat", variationKey: squatKey) // idx 1
        try repo.removeEntry(b)                                                        // remove idx 1
        let c = try repo.addEntry(to: r, exerciseID: "dip", variationKey: dipKey)     // idx 1 (max 0 + 1)
        XCTAssertEqual(c.orderIndex, 1)
        XCTAssertEqual(try repo.entries(for: r).map(\.exerciseID), ["bench_press", "dip"])
    }
}
