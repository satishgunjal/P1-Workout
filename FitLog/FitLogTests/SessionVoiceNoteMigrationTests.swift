import XCTest
import SwiftData
@testable import FitLog

/// v7 migration-sim: opens the COMMITTED v6 store fixture under the CURRENT (v7) schema
/// and proves the lightweight migration is safe — sessions + notes survive, the session
/// `note` text is intact, an existing `ExerciseNote`'s audio is intact, and the new
/// `WorkoutSession.audioPath`/`durationSec` fields read nil.
///
/// This is the test the schema-guard clear-script must run for any future v7 clearance
/// (alongside the v5 and v6 tests).
///
/// DURABLE LEARNING (same as v6): a field-add cannot be simulated by excluding the model
/// from the old Schema — a REAL pre-v7 store is committed as a fixture
/// (`Fixtures/store-v6.sqlite`, a session WITH note text + a note WITH audio) and opened here.
final class SessionVoiceNoteMigrationTests: XCTestCase {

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
            .appendingPathComponent("Fixtures/store-v6.sqlite")
    }

    func testMigration_v6ToV7_opensFixture_sessionsAndNotesSurvive_newSessionFieldsNil() throws {
        // Copy the fixture to temp first — opening under v7 WRITES the migration, and the
        // committed fixture must stay a pristine v6 store.
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path),
                      "v6 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v6.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // Open under the CURRENT (v7) schema → real SwiftData lightweight migration.
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: dst, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)

        // Existing rows survived.
        let sessions = try ctx.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 2)
        let notes = try ctx.fetch(FetchDescriptor<ExerciseNote>())
        XCTAssertEqual(notes.count, 1)

        // Session-level note TEXT intact.
        XCTAssertTrue(sessions.compactMap { $0.note }.contains("Great session, felt strong"),
                      "pre-v7 session note text must survive")

        // Existing ExerciseNote audio intact (v6 feature carries through).
        let audioNote = try XCTUnwrap(notes.first { $0.audioPath != nil })
        XCTAssertEqual(audioNote.audioPath, "\(audioNote.id.uuidString).m4a")
        XCTAssertEqual(audioNote.durationSec, 12.0)
        XCTAssertEqual(audioNote.text, "left knee twinge")

        // The NEW session audio fields default nil for every pre-v7 session.
        for s in sessions {
            XCTAssertNil(s.audioPath, "pre-v7 session must migrate with audioPath nil")
            XCTAssertNil(s.durationSec, "pre-v7 session must migrate with durationSec nil")
        }

        // The new fields are writable post-migration (round-trip).
        let target = try XCTUnwrap(sessions.first)
        target.audioPath = "\(target.id.uuidString).m4a"
        target.durationSec = 4.2
        try ctx.save()
        let reread = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>())
            .first { $0.id == target.id })
        XCTAssertEqual(reread.audioPath, "\(target.id.uuidString).m4a")
        XCTAssertEqual(reread.durationSec, 4.2)
    }
}
