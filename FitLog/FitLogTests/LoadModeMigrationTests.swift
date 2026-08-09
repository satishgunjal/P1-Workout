import XCTest
import SwiftData
@testable import FitLog

/// v9 migration-sim: opens the COMMITTED real-device v8 store fixture under the CURRENT (v9) schema
/// and proves the lightweight migration is safe — all 135 sets survive, the three new optional
/// fields migrate nil, and the guarded backfill (`LoadModeBackfill.run`) then resolves `loadMode`
/// for every row via the shared `resolveLoadMode`, leaving NONE nil.
///
/// Structured like `RoutineMigrationTests`: copy the pristine fixture to temp first (opening writes
/// the migration), open under `fitLogModels`, assert, then run the backfill and assert the resolved
/// distribution.
///
/// EXPECTED distribution (derived from the fixture's per-exercise load buckets + catalog loadKind —
/// see docs/data-model.md "Migration-test fixtures"):
///   - external loadKind (bench 27, squat 12, deadlift 12, ohp 16) → 67 .external
///   - externalAdded loadKind: dip (19 BW + 6 added), pull_up (37 BW + 6 added)
///       → 56 .bodyweight, 12 .added
///   - 0 .assisted (the fixture has NO negative-load rows — that branch is proven only synthetically
///     in LoadModeTests), 0 nil after the backfill.
final class LoadModeMigrationTests: XCTestCase {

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
            .appendingPathComponent("Fixtures/store-v8.sqlite")
    }

    func testMigration_v8ToV9_allSetsSurvive_backfillResolvesEveryLoadMode() throws {
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "v8 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v8.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v9) schema → real SwiftData lightweight migration.
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: dst, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)

        // All rows survived the migration untouched (per-model counts unchanged from the fixture).
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSession>()).count, 15)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 135)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseNote>()).count, 16)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<BodyweightEntry>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Routine>()).count, 6)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<RoutineExercise>()).count, 22)

        // The new fields migrate nil for every pre-v9 row.
        let before = try ctx.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(before.filter { $0.loadMode == nil }.count, 135, "all pre-v9 rows migrate loadMode nil")
        XCTAssertTrue(before.allSatisfy { $0.stackPosition == nil && $0.bandLabel == nil })

        // Capture a few pre-backfill fields to prove the backfill does not disturb other data.
        let sample = try XCTUnwrap(before.first)
        let sampleID = sample.id
        let sampleReps = sample.reps
        let sampleLoad = sample.externalLoadKg
        let sampleVK = sample.variationKey

        // Run the guarded backfill worker.
        let updated = try LoadModeBackfill.run(context: ctx)
        XCTAssertEqual(updated, 135, "backfill resolves every previously-nil row exactly once")

        // No row left nil; resolved distribution matches the fixture + catalog loadKind.
        let after = try ctx.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(after.count, 135)
        XCTAssertTrue(after.allSatisfy { $0.loadMode != nil }, "no set left unresolved after backfill")

        func count(_ mode: LoadMode) -> Int { after.filter { $0.loadMode == mode.rawValue }.count }
        XCTAssertEqual(count(.external), 67, "barbell/loaded lifts (external loadKind)")
        XCTAssertEqual(count(.bodyweight), 56, "dip 19 + pull_up 37 BW sets")
        XCTAssertEqual(count(.added), 12, "dip 6 + pull_up 6 added sets")
        XCTAssertEqual(count(.assisted), 0, "fixture has NO assisted rows")
        XCTAssertEqual(count(.stack), 0)
        XCTAssertEqual(count(.band), 0)

        // Other fields unchanged on the sampled row (backfill only writes loadMode).
        let reread = try XCTUnwrap(after.first { $0.id == sampleID })
        XCTAssertEqual(reread.reps, sampleReps)
        XCTAssertEqual(reread.externalLoadKg, sampleLoad)
        XCTAssertEqual(reread.variationKey, sampleVK)
        XCTAssertNil(reread.stackPosition)
        XCTAssertNil(reread.bandLabel)

        // Idempotent: a second run touches nothing.
        XCTAssertEqual(try LoadModeBackfill.run(context: ctx), 0, "re-running the backfill is a no-op")
    }
}
