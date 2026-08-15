import XCTest
import SwiftData
@testable import FitLog

/// v11 migration-sim: opens the committed v10 store fixture under the CURRENT (v11) schema and proves
/// the lightweight migration (adding the `AgentTurn` model) is safe — all existing rows survive, their
/// values are unchanged, and the new `AgentTurn` table exists, is EMPTY (no backfill), and is writable.
///
/// `store-v10.sqlite` is this migration's OWN fixture (each schema change gets one — the recorded
/// lesson; do not reuse an earlier fixture). It was DERIVED from the committed `store-v9.sqlite` by
/// opening it under the v10 schema (the real v9→v10 model-add) and WAL-checkpointing — so it carries
/// store-v9's data (15/135/16/1/6/22) plus the empty CustomExercise table, and predates v11.
///
/// Structured like `CustomExerciseMigrationTests` / `RoutineMigrationTests` (the other model-adds).
final class AgentTurnMigrationTests: XCTestCase {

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
            .appendingPathComponent("Fixtures/store-v10.sqlite")
    }

    func testMigration_v10ToV11_allRowsSurvive_agentTurnTableEmptyAndWritable() throws {
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "v10 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v10.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v11) schema → real SwiftData lightweight migration (model-add).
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

        // loadMode values UNCHANGED by the model-add migration (v9 backfill result preserved through v10).
        let sets = try ctx.fetch(FetchDescriptor<WorkoutSet>())
        func count(_ m: LoadMode) -> Int { sets.filter { $0.loadMode == m.rawValue }.count }
        XCTAssertEqual(count(.external), 67)
        XCTAssertEqual(count(.bodyweight), 56)
        XCTAssertEqual(count(.added), 12)
        XCTAssertEqual(count(.assisted), 0)
        XCTAssertEqual(sets.filter { $0.loadMode == nil }.count, 0, "no set left unresolved")

        // The NEW table exists, is EMPTY (no backfill), and is writable.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0)
        let turn = AgentTurn(userText: "How did last week go?",
                             responseText: "Volume was up ~8% on squat.",
                             status: .completed,
                             modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v1")
        ctx.insert(turn)
        try ctx.save()
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1)

        // Existing workout data untouched by the insert.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 135)
    }
}
