import XCTest
import SwiftData
@testable import FitLog

/// v10 migration-sim: opens the DERIVED v9 store fixture under the CURRENT (v10) schema and proves the
/// lightweight migration (adding the `CustomExercise` model) is safe — all rows survive, `loadMode`
/// values are unchanged, and the new `CustomExercise` table exists, is EMPTY, and is writable.
///
/// The fixture `store-v9.sqlite` is DERIVED (not device-captured): the real `store-v8.sqlite` migrated
/// through v8→v9 + `LoadModeBackfill`, then checkpointed. It inherits store-v8's coverage gap
/// (no assisted, no nil loads). See docs/data-model.md "Migration-test fixtures".
///
/// Structured like `RoutineMigrationTests` (the other model-add migration).
final class CustomExerciseMigrationTests: XCTestCase {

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
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/store-v9.sqlite")
    }

    func testMigration_v9ToV10_allRowsSurvive_loadModeUnchanged_customTableEmptyAndWritable() throws {
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "v9 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v9.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v10) schema → real SwiftData lightweight migration (model-add).
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: dst, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)

        // All existing rows survived intact.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSession>()).count, 15)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 135)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseNote>()).count, 16)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<BodyweightEntry>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Routine>()).count, 6)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<RoutineExercise>()).count, 22)

        // loadMode values UNCHANGED by the model-add migration (v9 backfill result preserved).
        let sets = try ctx.fetch(FetchDescriptor<WorkoutSet>())
        func count(_ m: LoadMode) -> Int { sets.filter { $0.loadMode == m.rawValue }.count }
        XCTAssertEqual(count(.external), 67)
        XCTAssertEqual(count(.bodyweight), 56)
        XCTAssertEqual(count(.added), 12)
        XCTAssertEqual(count(.assisted), 0)
        XCTAssertEqual(sets.filter { $0.loadMode == nil }.count, 0, "no set left unresolved")

        // The NEW table exists, is EMPTY (no backfill), and is writable.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomExercise>()).count, 0)
        let ex = CustomExercise(name: "Cable Fly",
                                dimensionsJSON: CustomExercise.encodeDimensions([]),
                                loadType: "dumbbell-capable", loadKind: "external")
        ctx.insert(ex)
        try ctx.save()
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomExercise>()).count, 1)
        XCTAssertTrue(ex.id.hasPrefix("custom_"))

        // Existing workout data untouched by the insert.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 135)
    }
}
