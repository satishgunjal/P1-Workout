import XCTest
import SwiftData
@testable import FitLog

/// v6 migration-sim: opens the COMMITTED v5 store fixture under the CURRENT (v6)
/// schema and proves the lightweight migration is safe — notes survive, `text` is
/// intact, and the new optional fields (`audioPath`/`durationSec`) read nil.
///
/// This is the test the schema-guard clear-script must run for any future v6
/// clearance (alongside the v5 test).
///
/// DURABLE LEARNING: the v4→v5 "exclude a model from the old Schema" trick does NOT
/// generalize to field-adds — once `ExerciseNote` has the new fields, you cannot
/// build an old-shaped store in-process (the class carries the columns). So a REAL
/// pre-v6 store is committed as a fixture (`Fixtures/store-v5.sqlite`) and opened
/// here. Every schema change that adds fields needs its own captured fixture + test.
final class VoiceNoteMigrationTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// The committed v5 store, located relative to this source file (works wherever
    /// the sources are compiled — no bundle-resource wiring).
    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()                 // .../FitLogTests
            .appendingPathComponent("Fixtures/store-v5.sqlite")
    }

    func testMigration_v5ToV6_opensFixture_notesSurvive_newFieldsNil() throws {
        // Copy the fixture into a temp dir first — opening under v6 WRITES the
        // migration, and the committed fixture must stay a pristine v5 store.
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path),
                      "v5 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v5.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v6) schema → real SwiftData lightweight migration.
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: dst, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)

        // Existing rows survived the migration untouched.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSession>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 1)
        let notes = try ctx.fetch(FetchDescriptor<ExerciseNote>())
        XCTAssertEqual(notes.count, 1)

        // Note text intact; the new optional fields default nil for a pre-v6 note.
        let note = try XCTUnwrap(notes.first)
        XCTAssertEqual(note.text, "felt strong")
        XCTAssertNil(note.audioPath, "pre-v6 note must migrate with audioPath nil")
        XCTAssertNil(note.durationSec, "pre-v6 note must migrate with durationSec nil")

        // The new fields are writable post-migration (round-trip).
        note.audioPath = "\(note.id.uuidString).m4a"
        note.durationSec = 3.5
        try ctx.save()
        let reread = try XCTUnwrap(try ctx.fetch(FetchDescriptor<ExerciseNote>()).first)
        XCTAssertEqual(reread.audioPath, "\(note.id.uuidString).m4a")
        XCTAssertEqual(reread.durationSec, 3.5)
    }
}
