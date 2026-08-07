import XCTest
import SwiftData
@testable import FitLog

/// v8 migration-sim: opens the COMMITTED v7 store fixture under the CURRENT (v8) schema and
/// proves the lightweight migration is safe — existing sessions/sets/notes survive intact,
/// and the two NEW model tables (`Routine`, `RoutineExercise`) exist, are empty, and are
/// writable. Adding two new models is the v5 BodyweightEntry pattern (no field-add).
///
/// This is the test the schema-guard clear-script must run for any future v8 clearance
/// (alongside the v5, v6, and v7 tests).
///
/// DURABLE LEARNING (same as v5–v7): a real pre-v8 store is committed as a fixture
/// (`Fixtures/store-v7.sqlite`, captured while the schema was still v7) and opened here;
/// the test copies it to temp first so opening — which writes the migration — never mutates
/// the pristine fixture.
final class RoutineMigrationTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()                 // .../FitLogTests
            .appendingPathComponent("Fixtures/store-v7.sqlite")
    }

    func testMigration_v7ToV8_opensFixture_existingDataSurvives_newTablesEmptyAndWritable() throws {
        // Copy the fixture to temp first — opening under v8 WRITES the migration, and the
        // committed fixture must stay a pristine v7 store.
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path),
                      "v7 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v7.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v8) schema → real SwiftData lightweight migration.
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: dst, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)

        // Existing rows survived intact.
        let sessions = try ctx.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 2)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseNote>()).count, 1)
        XCTAssertTrue(sessions.compactMap { $0.note }.contains("Solid v7 session"),
                      "pre-v8 session note text must survive")

        // The NEW tables exist, are queryable, and are EMPTY (routines are not backfilled).
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Routine>()).count, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<RoutineExercise>()).count, 0)

        // The new tables are writable post-migration (round-trip an ID-linked pair).
        let routine = Routine(name: "Push Day", sortOrder: 0)
        ctx.insert(routine)
        ctx.insert(RoutineExercise(
            routineID: routine.id, orderIndex: 0,
            exerciseID: "bench_press",
            variationKey: "bench_press|angle=flat|equipment=barbell"))
        try ctx.save()

        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Routine>()).count, 1)
        let rid = routine.id
        let entries = try ctx.fetch(FetchDescriptor<RoutineExercise>(
            predicate: #Predicate { $0.routineID == rid }))
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.exerciseID, "bench_press")

        // Existing workout data is untouched by the new-model insert.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSession>()).count, 2)
    }
}
