import XCTest
@testable import FitLog

// MARK: - StorePreservationTests

/// Verifies the non-destructive migration-failure path: FitLogApp.preserveCorruptStore
/// renames the three SQLite files aside and returns the timestamp; it does NOT delete them.
final class StorePreservationTests: XCTestCase {

    private var tempDir: URL!
    /// The recovery lists this folder's entries ((dm)) — a temp folder of its own, never the real `VoiceNotes/`,
    /// and outside `tempDir`, so `tempDir` holds only what the preservation itself writes.
    private var voiceNotesDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        voiceNotesDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StorePreservationTests-VoiceNotes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: voiceNotesDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
        try? FileManager.default.removeItem(at: voiceNotesDir)
    }

    // MARK: - Core preservation

    func testPreserve_renamesAllThreeFiles() throws {
        let storeURL = tempDir.appendingPathComponent("default.sqlite")
        let walURL   = tempDir.appendingPathComponent("default.sqlite-wal")
        let shmURL   = tempDir.appendingPathComponent("default.sqlite-shm")
        FileManager.default.createFile(atPath: storeURL.path, contents: Data([0x53, 0x51, 0x4C, 0x69]))
        FileManager.default.createFile(atPath: walURL.path,   contents: Data([0x01]))
        FileManager.default.createFile(atPath: shmURL.path,   contents: Data([0x02]))

        let ts = FitLogApp.preserveCorruptStore(at: storeURL, voiceNotesDirectory: voiceNotesDir, timestamp: 9999)

        XCTAssertEqual(ts, 9999, "Should return the timestamp used")

        // Originals must be gone
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path), "Original .sqlite must be moved")
        XCTAssertFalse(FileManager.default.fileExists(atPath: walURL.path),   "Original -wal must be moved")
        XCTAssertFalse(FileManager.default.fileExists(atPath: shmURL.path),   "Original -shm must be moved")

        // Renamed copies must exist
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("default.sqlite.corrupt-9999").path),     ".sqlite.corrupt-9999 must exist")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("default.sqlite-wal.corrupt-9999").path), ".sqlite-wal.corrupt-9999 must exist")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("default.sqlite-shm.corrupt-9999").path), ".sqlite-shm.corrupt-9999 must exist")
    }

    func testPreserve_missingWalAndShm_stillRenamesMain() throws {
        let storeURL = tempDir.appendingPathComponent("mystore.sqlite")
        FileManager.default.createFile(atPath: storeURL.path, contents: Data([0x01]))
        // WAL/SHM intentionally absent (common: WAL only exists after writes)

        let ts = FitLogApp.preserveCorruptStore(at: storeURL, voiceNotesDirectory: voiceNotesDir, timestamp: 1234)

        XCTAssertEqual(ts, 1234)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: tempDir.appendingPathComponent("mystore.sqlite.corrupt-1234").path))
    }

    func testPreserve_noStoreFile_returnsNil() throws {
        let storeURL = tempDir.appendingPathComponent("nonexistent.sqlite")
        let ts = FitLogApp.preserveCorruptStore(at: storeURL, voiceNotesDirectory: voiceNotesDir, timestamp: 5678)
        XCTAssertNil(ts, "Should return nil when the store file doesn't exist — nothing to preserve")
    }

    func testPreserve_contentIsIntact() throws {
        let storeURL = tempDir.appendingPathComponent("data.sqlite")
        let originalBytes = Data([0xDE, 0xAD, 0xBE, 0xEF])
        FileManager.default.createFile(atPath: storeURL.path, contents: originalBytes)

        FitLogApp.preserveCorruptStore(at: storeURL, voiceNotesDirectory: voiceNotesDir, timestamp: 42)

        let preservedURL = tempDir.appendingPathComponent("data.sqlite.corrupt-42")
        let restoredBytes = try Data(contentsOf: preservedURL)
        XCTAssertEqual(restoredBytes, originalBytes, "Preserved file must have identical contents")
    }

    // MARK: - Normal-launch unaffected

    func testPreserve_normalLaunch_noFilesCreated() throws {
        // Simulates normal launch: store file doesn't exist (fresh install) — nothing is touched.
        let storeURL = tempDir.appendingPathComponent("default.sqlite")
        // Do NOT create the file.

        let ts = FitLogApp.preserveCorruptStore(at: storeURL, voiceNotesDirectory: voiceNotesDir, timestamp: 7777)

        XCTAssertNil(ts)
        let contents = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertTrue(contents.isEmpty, "No files should be created when there is no store to preserve")
    }
}
