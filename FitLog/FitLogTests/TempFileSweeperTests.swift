import XCTest
import SwiftData
import UIKit
@testable import FitLog

/// FitLog's own temp-file cleanup (roadmap (bs), 2026-10-10): the sweep deletes EXACTLY FitLog's temp-name
/// patterns directly inside the given directory and nothing else; the pre-export sweep clears earlier
/// export copies; the share sheet deletes only ITS export copy once the share finishes. Every test runs
/// against its own temporary folder — never the app's real `tmp/` root.
@MainActor
final class TempFileSweeperTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private let fm = FileManager.default

    private func makeTempDir(_ label: String = "TempFileSweeperTests") throws -> URL {
        let dir = fm.temporaryDirectory
            .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    @discardableResult
    private func file(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data([0x01, 0x02]).write(to: url)
        return url
    }

    /// An export container shaped like the real one: payload.json + VoiceNotes/<UUID>.m4a.
    @discardableResult
    private func container(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name, isDirectory: true)
        let audio = url.appendingPathComponent("VoiceNotes", isDirectory: true)
        try fm.createDirectory(at: audio, withIntermediateDirectories: true)
        try file("payload.json", in: url)
        try file("\(UUID().uuidString).m4a", in: audio)
        return url
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    // MARK: - Each FitLog pattern is deleted

    func testSweep_deletesEachFitLogPattern() throws {
        let dir = try makeTempDir()
        let exportCopy = try container("fitlog-backup-2026-10-09", in: dir)
        let json = try file("fitlog-backup-2026-08-05.json", in: dir)
        let feedback = try file("fitlog-coach-feedback-2026-08-27.md", in: dir)
        let recording = try file("\(UUID().uuidString).m4a", in: dir)

        let removed = TempFileSweeper.sweep(directory: dir)

        for url in [exportCopy, json, feedback, recording] {
            XCTAssertFalse(exists(url), "\(url.lastPathComponent) is a FitLog leftover and must be deleted")
        }
        XCTAssertEqual(Set(removed.map(\.lastPathComponent)),
                       Set([exportCopy, json, feedback, recording].map(\.lastPathComponent)))
    }

    // MARK: - Nothing else is deleted

    func testSweep_deletesNothingElse() throws {
        let dir = try makeTempDir()
        // iOS's own item.
        let temporaryItems = dir.appendingPathComponent("TemporaryItems", isDirectory: true)
        try fm.createDirectory(at: temporaryItems, withIntermediateDirectories: true)
        try file("NSIRD_screencaptureui_abc.png", in: temporaryItems)
        // Unrelated files and near-miss names.
        let keep: [URL] = [
            try file("unrelated.txt", in: dir),
            try file("fitlog-backup-notes.txt", in: dir),
            try file("fitlog-backup-2026-10-1.json", in: dir),        // short date
            try file("fitlog-backup-2026-10-09.json.bak", in: dir),
            try file("fitlog-backup-2026-10-09", in: dir),            // a FILE with a container's name
            try file("fitlog-coach-feedback-2026-08-27.txt", in: dir),
            try file("\(UUID().uuidString.lowercased()).m4a", in: dir), // not the recorder's form
            try file("src-\(UUID().uuidString).m4a", in: dir),
            try file("\(UUID().uuidString).m4a.part", in: dir),
            try container("fitlog-backup-latest", in: dir),          // a directory near-miss
            try container("FitLogBackup.fitlogbackup", in: dir),     // the iCloud transport's temp
        ]
        // A recording-shaped .m4a inside a subfolder — the sweep never descends to choose.
        let sub = dir.appendingPathComponent("Sub", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        let nested = try file("\(UUID().uuidString).m4a", in: sub)

        let removed = TempFileSweeper.sweep(directory: dir)

        XCTAssertEqual(removed, [], "nothing here matches a FitLog pattern")
        XCTAssertTrue(exists(temporaryItems), "iOS's TemporaryItems/ must never be touched")
        for url in keep { XCTAssertTrue(exists(url), "\(url.lastPathComponent) must survive the sweep") }
        XCTAssertTrue(exists(nested), "a .m4a inside a subfolder must survive")
    }

    func testSweep_neverFollowsASymlink_targetSurvives() throws {
        let dir = try makeTempDir()
        let elsewhere = try makeTempDir("TempFileSweeperTests-elsewhere")
        let realFile = try file("real.json", in: elsewhere)
        let realContainer = try container("real-container", in: elsewhere)
        // Symlinks whose NAMES match FitLog patterns, pointing at real data elsewhere.
        let fileLink = dir.appendingPathComponent("fitlog-backup-2026-08-05.json")
        try fm.createSymbolicLink(at: fileLink, withDestinationURL: realFile)
        let dirLink = dir.appendingPathComponent("fitlog-backup-2026-10-09")
        try fm.createSymbolicLink(at: dirLink, withDestinationURL: realContainer)

        let removed = TempFileSweeper.sweep(directory: dir)

        XCTAssertEqual(removed, [], "a symlink is never a match")
        XCTAssertTrue(exists(realFile), "a symlink's target file must survive")
        XCTAssertTrue(exists(realContainer.appendingPathComponent("payload.json")),
                      "a symlink's target directory and its contents must survive")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: fileLink.path), "the link itself is left alone")
    }

    func testSweep_kindsFilter_limitsWhatIsRemoved() throws {
        let dir = try makeTempDir()
        let exportCopy = try container("fitlog-backup-2026-10-09", in: dir)
        let json = try file("fitlog-backup-2026-08-05.json", in: dir)
        let feedback = try file("fitlog-coach-feedback-2026-08-27.md", in: dir)
        let recording = try file("\(UUID().uuidString).m4a", in: dir)

        TempFileSweeper.sweep(directory: dir, kinds: TempFileSweeper.exportKinds)

        XCTAssertFalse(exists(exportCopy))
        XCTAssertFalse(exists(json))
        XCTAssertTrue(exists(feedback), "the export-only sweep leaves a feedback export")
        XCTAssertTrue(exists(recording), "the export-only sweep never deletes a recording temp")
    }

    func testSweep_cutoff_keepsEntriesModifiedAfterIt() throws {
        let dir = try makeTempDir()
        let old = try file("\(UUID().uuidString).m4a", in: dir)
        let live = try file("\(UUID().uuidString).m4a", in: dir)
        let cutoff = Date()
        try fm.setAttributes([.modificationDate: cutoff.addingTimeInterval(-3600)], ofItemAtPath: old.path)
        try fm.setAttributes([.modificationDate: cutoff.addingTimeInterval(60)], ofItemAtPath: live.path)

        TempFileSweeper.sweep(directory: dir, modifiedBefore: cutoff)

        XCTAssertFalse(exists(old), "a recording temp from before launch is an orphan")
        XCTAssertTrue(exists(live), "anything modified after the cutoff (this run's) must survive")
    }

    func testSweep_failedDelete_isSkippedNotThrown() throws {
        let dir = try makeTempDir()
        let stuck = try file("fitlog-backup-2026-08-05.json", in: dir)
        let other = try file("fitlog-coach-feedback-2026-08-27.md", in: dir)
        struct Boom: Error {}

        let removed = TempFileSweeper.sweep(directory: dir) { url in
            if url.lastPathComponent == stuck.lastPathComponent { throw Boom() }
            try FileManager.default.removeItem(at: url)
        }

        XCTAssertTrue(exists(stuck), "the failed delete leaves the file")
        XCTAssertFalse(exists(other), "a failed delete must not stop the rest of the sweep")
        XCTAssertEqual(removed.map(\.lastPathComponent), [other.lastPathComponent])
    }

    func testSweep_missingDirectory_returnsEmpty() {
        let missing = fm.temporaryDirectory.appendingPathComponent("absent-\(UUID().uuidString)")
        XCTAssertEqual(TempFileSweeper.sweep(directory: missing), [])
    }

    // MARK: - Pre-export sweep

    func testExportContainer_sweepsEarlierCopies_keepsTheNewOne() throws {
        let dir = try makeTempDir()
        let earlier = try container("fitlog-backup-2026-08-05", in: dir)
        let earlierJSON = try file("fitlog-backup-2026-07-16.json", in: dir)
        let feedback = try file("fitlog-coach-feedback-2026-08-27.md", in: dir)
        let recording = try file("\(UUID().uuidString).m4a", in: dir)
        let unrelated = try file("unrelated.txt", in: dir)

        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let new = try BackupService(context: ctx, includeAudio: false).isolated(sandbox).exportContainer(temporaryDirectory: dir)

        XCTAssertFalse(exists(earlier), "an earlier export container is swept before the new export")
        XCTAssertFalse(exists(earlierJSON), "an older JSON export is swept before the new export")
        XCTAssertTrue(exists(new.appendingPathComponent("payload.json")), "the new export is kept")
        XCTAssertEqual(new.deletingLastPathComponent().standardizedFileURL.path, dir.standardizedFileURL.path)
        XCTAssertTrue(exists(feedback), "the pre-export sweep leaves a feedback export")
        XCTAssertTrue(exists(recording), "the pre-export sweep never deletes a recording temp")
        XCTAssertTrue(exists(unrelated))
    }

    // MARK: - Share-completion cleanup

    func testShareSheet_finishedShare_deletesOnlyThisExportCopy() throws {
        let dir = try makeTempDir()
        let shared = try container("fitlog-backup-2026-10-10", in: dir)
        let other = try container("fitlog-backup-2026-10-09", in: dir)
        let unrelated = try file("unrelated.txt", in: dir)

        let av = ExportShareSheet.activityController(sharing: shared, temporaryDirectory: dir)
        let handler = try XCTUnwrap(av.completionWithItemsHandler, "the share sheet must carry a completion cleanup")
        handler(.airDrop, true, nil, nil)

        XCTAssertFalse(exists(shared), "the finished share's export copy is deleted")
        XCTAssertTrue(exists(other), "ONLY this export's copy — another container stays")
        XCTAssertTrue(exists(unrelated))
    }

    func testShareSheet_sheetClosedWithoutActivity_deletesCopy() throws {
        let dir = try makeTempDir()
        let shared = try container("fitlog-backup-2026-10-10", in: dir)
        let av = ExportShareSheet.activityController(sharing: shared, temporaryDirectory: dir)
        try XCTUnwrap(av.completionWithItemsHandler)(nil, false, nil, nil)
        XCTAssertFalse(exists(shared), "closing the sheet (cancelled) finishes the share")
    }

    func testShareSheet_incompleteActivity_keepsCopy() throws {
        let dir = try makeTempDir()
        let shared = try container("fitlog-backup-2026-10-10", in: dir)
        let av = ExportShareSheet.activityController(sharing: shared, temporaryDirectory: dir)
        try XCTUnwrap(av.completionWithItemsHandler)(.mail, false, nil, nil)
        XCTAssertTrue(exists(shared), "a chosen activity that didn't complete may leave the sheet open — keep the copy")
    }

    func testRemoveExportCopy_refusesAnythingButAContainerInTheDirectory() throws {
        let dir = try makeTempDir()
        let elsewhere = try makeTempDir("TempFileSweeperTests-elsewhere")
        let outside = try container("fitlog-backup-2026-10-10", in: elsewhere)
        let notAContainer = try file("unrelated.txt", in: dir)
        let nearMiss = try container("fitlog-backup-latest", in: dir)

        XCTAssertFalse(TempFileSweeper.removeExportCopy(outside, in: dir))
        XCTAssertFalse(TempFileSweeper.removeExportCopy(notAContainer, in: dir))
        XCTAssertFalse(TempFileSweeper.removeExportCopy(nearMiss, in: dir))
        for url in [outside, notAContainer, nearMiss] { XCTAssertTrue(exists(url)) }
    }

    func testRemoveExportCopy_failedDelete_returnsFalseNotThrown() throws {
        let dir = try makeTempDir()
        let shared = try container("fitlog-backup-2026-10-10", in: dir)
        struct Boom: Error {}
        XCTAssertFalse(TempFileSweeper.removeExportCopy(shared, in: dir) { _ in throw Boom() })
        XCTAssertTrue(exists(shared))
    }

    // MARK: - Pure name rules

    func testKind_exactPatterns() {
        let uuid = UUID().uuidString
        XCTAssertEqual(TempFileSweeper.kind(ofName: "fitlog-backup-2026-10-09", isDirectory: true), .exportContainer)
        XCTAssertEqual(TempFileSweeper.kind(ofName: "fitlog-backup-2026-08-05.json", isDirectory: false), .jsonExport)
        XCTAssertEqual(TempFileSweeper.kind(ofName: "fitlog-coach-feedback-2026-08-27.md", isDirectory: false),
                       .feedbackExport)
        XCTAssertEqual(TempFileSweeper.kind(ofName: "\(uuid).m4a", isDirectory: false), .recordingTemp)

        XCTAssertNil(TempFileSweeper.kind(ofName: "fitlog-backup-2026-10-09", isDirectory: false))
        XCTAssertNil(TempFileSweeper.kind(ofName: "fitlog-backup-2026-08-05.json", isDirectory: true))
        XCTAssertNil(TempFileSweeper.kind(ofName: "fitlog-backup-notes.txt", isDirectory: false))
        XCTAssertNil(TempFileSweeper.kind(ofName: "fitlog-backup-2026-1O-09", isDirectory: true))
        XCTAssertNil(TempFileSweeper.kind(ofName: "\(uuid).m4a", isDirectory: true))
        XCTAssertNil(TempFileSweeper.kind(ofName: "TemporaryItems", isDirectory: true))
    }
}
