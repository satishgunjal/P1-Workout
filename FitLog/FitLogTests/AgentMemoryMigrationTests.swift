import XCTest
import SwiftData
@testable import FitLog

/// v12 migration-sim: opens the committed v11 store fixture under the CURRENT (v12) schema and proves
/// the lightweight migration (adding the `AgentMemory` model) is safe — all existing rows survive with
/// their values unchanged, and the new `AgentMemory` table exists, is EMPTY (no backfill), and is
/// writable.
///
/// `store-v11.sqlite` is this migration's OWN fixture (each schema change gets one — the recorded
/// lesson; do not reuse an earlier fixture). It was DERIVED from the committed `store-v10.sqlite` by
/// opening it under the v11 schema (the real v10→v11 model-add, which adds the empty `AgentTurn` table)
/// and WAL-checkpointing — so it carries store-v10's data (15/135/16/1/6/22 + empty CustomExercise) plus
/// the empty AgentTurn table, and predates v12 (no AgentMemory table).
///
/// Structured like `AgentTurnMigrationTests` / `CustomExerciseMigrationTests` (the other model-adds).
final class AgentMemoryMigrationTests: XCTestCase {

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
            .appendingPathComponent("Fixtures/store-v11.sqlite")
    }

    func testMigration_v11ToV12_allRowsSurvive_agentMemoryTableEmptyAndWritable() throws {
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "v11 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v11.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v12) schema → real SwiftData lightweight migration (model-add).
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
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomExercise>()).count, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0, "v11 store carried an empty AgentTurn table")

        // loadMode values UNCHANGED by the model-add migration (v9 backfill result preserved through v10/v11).
        let sets = try ctx.fetch(FetchDescriptor<WorkoutSet>())
        func count(_ m: LoadMode) -> Int { sets.filter { $0.loadMode == m.rawValue }.count }
        XCTAssertEqual(count(.external), 67)
        XCTAssertEqual(count(.bodyweight), 56)
        XCTAssertEqual(count(.added), 12)
        XCTAssertEqual(count(.assisted), 0)
        XCTAssertEqual(sets.filter { $0.loadMode == nil }.count, 0, "no set left unresolved")

        // The NEW table exists, is EMPTY (no backfill), and is writable.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentMemory>()).count, 0)
        let memory = AgentMemory(text: "Left shoulder gets cranky on overhead press.",
                                 provenance: .userStated)
        ctx.insert(memory)
        try ctx.save()
        let stored = try ctx.fetch(FetchDescriptor<AgentMemory>())
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.provenanceKind, .userStated)

        // Existing workout data untouched by the insert.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 135)
    }
}
