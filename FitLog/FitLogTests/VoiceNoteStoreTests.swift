import XCTest
@testable import FitLog

/// Filename-safety guard for `VoiceNoteStore` (security review #5, finding #2). Pure string
/// validation — a malformed / traversing `audioPath` must never resolve to a traversing path.
final class VoiceNoteStoreTests: XCTestCase {

    // MARK: - isValidAudioFilename (pure)

    func testValidUUIDFilename_passes() {
        let name = "\(UUID().uuidString).m4a"
        XCTAssertTrue(VoiceNoteStore.isValidAudioFilename(name))
        // The exact name we write is filename(for:) — must also pass.
        XCTAssertTrue(VoiceNoteStore.isValidAudioFilename(VoiceNoteStore.filename(for: UUID())))
    }

    func testTraversingAndMalformedFilenames_failSafely() {
        let bad = [
            "../secret.m4a",                 // relative traversal
            "../../etc/passwd.m4a",          // deeper traversal
            "/etc/passwd.m4a",               // absolute path
            "foo.m4a",                       // non-UUID stem
            "\(UUID().uuidString).mp3",      // wrong extension
            "\(UUID().uuidString)",          // no extension
            "..",                            // parent dir
            "",                              // empty
            "\(UUID().uuidString).m4a/../x", // suffix trick (doesn't end in .m4a)
            "subdir/\(UUID().uuidString).m4a" // separator in an otherwise-UUID name
        ]
        for name in bad {
            XCTAssertFalse(VoiceNoteStore.isValidAudioFilename(name),
                           "expected '\(name)' to be rejected")
        }
    }

    // MARK: - url(forFilename:) stays inside the VoiceNotes directory

    func testURL_validFilename_resolvesToNamedFileInDirectory() {
        let name = "\(UUID().uuidString).m4a"
        let dir = VoiceNoteStore.url(forFilename: name).deletingLastPathComponent()
        XCTAssertEqual(VoiceNoteStore.url(forFilename: name).lastPathComponent, name)
        XCTAssertEqual(dir.lastPathComponent, "VoiceNotes")
    }

    func testURL_traversingFilename_neverBuildsTraversingPath() {
        let url = VoiceNoteStore.url(forFilename: "../secret.m4a")
        // Resolves to a non-existent, sandbox-contained sentinel — NOT a traversing path.
        XCTAssertEqual(url.lastPathComponent, "invalid.m4a")
        XCTAssertFalse(url.path.contains("secret"), "must not carry the hostile component")
        XCTAssertFalse(url.standardizedFileURL.path.contains("/../"),
                       "resolved path must not traverse out of VoiceNotes/")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "VoiceNotes")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path),
                       "sentinel path must not exist → callers' 'Audio unavailable' degradation")
    }

    // MARK: - File protection (.complete) — security review #5, finding #3
    //
    // These exercise the URL-injectable cores against a temp directory (NOT the real
    // `VoiceNotes/`, which VoiceNoteStore.directory() resolves and is not test-injectable —
    // see docs/features/voice-notes.md "Testing limitations").
    //
    // File protection is not surfaced on the iOS SIMULATOR: `attributesOfItem[.protectionKey]`
    // returns nil there (verified — the gate runs on the simulator). So the FUNCTIONAL contract
    // (move / replace / enumerate-.m4a-only / idempotent count) is asserted strictly and gives
    // real gate signal, while the `.complete` VALUE is asserted only when the platform reports a
    // class (a real device) via `assertCompleteWhereObservable`. The true on-disk class is a
    // MANDATORY device-signoff item (docs/device-signoff.md Phase 3) — the gate cannot prove it.

    /// A temp dir unique to each test; removed on teardown.
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VoiceNoteStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func protectionClass(of url: URL) throws -> FileProtectionType? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType
    }

    /// Strict on a device (protection observable → must be `.complete`); a no-op on the simulator
    /// (protection returns nil → device sign-off proves the real class). Never tolerates a
    /// DIFFERENT, weaker class if one is reported.
    private func assertCompleteWhereObservable(_ url: URL, _ message: String = "",
                                               file: StaticString = #filePath, line: UInt = #line) throws {
        guard let cls = try protectionClass(of: url) else { return }   // simulator: unobservable
        XCTAssertEqual(cls, .complete, message, file: file, line: line)
    }

    func testStore_writesFileAndAppliesCompleteProtection() throws {
        let dir = try makeTempDir()
        // A stand-in "recorded temp file".
        let src = dir.appendingPathComponent("src-\(UUID().uuidString).m4a")
        try Data([0x00, 0x01, 0x02]).write(to: src)
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")

        try VoiceNoteStore.placeRecording(from: src, at: dest)

        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.path), "file must be moved into place")
        XCTAssertFalse(FileManager.default.fileExists(atPath: src.path), "temp source must be consumed by the move")
        try assertCompleteWhereObservable(dest, "a written .m4a must carry .complete file protection")
    }

    func testStore_replacesExistingFileAndProtectsResult() throws {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        // Pre-existing file at dest (a prior recording) with a weaker class.
        try Data([0xFF]).write(to: dest)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: dest.path)

        let src = dir.appendingPathComponent("src.m4a")
        try Data([0x0A, 0x0B]).write(to: src)
        try VoiceNoteStore.placeRecording(from: src, at: dest)

        XCTAssertEqual(try Data(contentsOf: dest), Data([0x0A, 0x0B]), "dest must be the new content")
        try assertCompleteWhereObservable(dest)
    }

    func testReprotectAll_upgradesFilesLackingComplete() throws {
        let dir = try makeTempDir()
        // Two .m4a lacking .complete + one non-audio file that must be ignored.
        let a = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        let b = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        let other = dir.appendingPathComponent("notes.txt")
        for u in [a, b] {
            try Data([0x01]).write(to: u)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: u.path)
        }
        try Data("x".utf8).write(to: other)

        let touched = VoiceNoteStore.reprotectAll(in: dir)

        XCTAssertEqual(touched, 2, "only the two .m4a files are re-protected; notes.txt is skipped")
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path), "non-audio file must be left in place")
        try assertCompleteWhereObservable(a)
        try assertCompleteWhereObservable(b)
    }

    func testReprotectAll_isIdempotentOnAlreadyComplete() throws {
        let dir = try makeTempDir()
        let a = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([0x01]).write(to: a)
        VoiceNoteStore.setCompleteProtection(at: a)

        // Second pass is a no-op (still .complete, still one file touched, content intact).
        let touched = VoiceNoteStore.reprotectAll(in: dir)
        XCTAssertEqual(touched, 1)
        XCTAssertEqual(try Data(contentsOf: a), Data([0x01]))
        try assertCompleteWhereObservable(a)
    }

    func testReprotectAll_emptyDirectory_returnsZero() throws {
        let dir = try makeTempDir()
        XCTAssertEqual(VoiceNoteStore.reprotectAll(in: dir), 0)
    }

    // MARK: - A re-record never loses the existing recording ((dc), DATA SAFETY)
    //
    // `placeRecording` (through `store`) replaces an existing recording in ONE step and never deletes it
    // first. A failing replace/move is injected through its `ops` seam — a real one can't be forced.

    private struct InjectedPlacementFailure: Error {}

    /// Placement ops whose replace and move always fail. Everything else (exists, remove, attributes) stays
    /// the real FileManager — so deleting the destination WOULD still work, which is what the plant relies on.
    private let failingPlacement = RecordingPlacementOps(
        replace: { _, _ in throw InjectedPlacementFailure() },
        move: { _, _ in throw InjectedPlacementFailure() })

    func testPlace_reRecordReplaceFails_oldRecordingSurvives_tempRemoved() throws {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data("old take".utf8).write(to: dest)
        let temp = dir.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        try Data("new take".utf8).write(to: temp)

        XCTAssertThrowsError(try VoiceNoteStore.placeRecording(from: temp, at: dest, ops: failingPlacement))
        XCTAssertEqual(try Data(contentsOf: dest), Data("old take".utf8), "the old recording's bytes survive")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path),
                       "the destination holds a recording, so the unplaced temp file is removed")
    }

    func testPlace_firstRecordingMoveFails_nothingInPlace_tempKept() throws {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        let temp = dir.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        try Data("new take".utf8).write(to: temp)

        XCTAssertThrowsError(try VoiceNoteStore.placeRecording(from: temp, at: dest, ops: failingPlacement))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dest.path), "no partial recording in place")
        XCTAssertEqual(try Data(contentsOf: temp), Data("new take".utf8),
                       "no recording at the destination, so the temp — the only copy — is KEPT")
    }

    func testPlace_reRecordReplaceSucceeds_newBytesInPlace_protected_tempConsumed() throws {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data("old take".utf8).write(to: dest)
        let temp = dir.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        try Data("new take".utf8).write(to: temp)

        try VoiceNoteStore.placeRecording(from: temp, at: dest)

        XCTAssertEqual(try Data(contentsOf: dest), Data("new take".utf8), "the new take is in place")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path), "the temp file was the replacement")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [dest.lastPathComponent],
                       "nothing else left in the folder — no backup copy of the old take")
        try assertCompleteWhereObservable(dest, "the replaced recording carries .complete")
    }

    func testPlace_firstRecording_noExistingFile_isMovedInPlace_protected() throws {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        let temp = dir.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        try Data("first take".utf8).write(to: temp)

        try VoiceNoteStore.placeRecording(from: temp, at: dest)

        XCTAssertEqual(try Data(contentsOf: dest), Data("first take".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        try assertCompleteWhereObservable(dest)
    }

    // MARK: - The REAL file operations (`.live`) — the destination is never left empty

    /// The new take's folder is made read-only, so the real replace can't move it out — while deleting the
    /// destination (in a writable folder) still WOULD work. Whatever the real `replaceItemAt` does here, the
    /// destination must never be left without a recording: the old take if it threw, the new one if not.
    func testPlace_liveOps_replaceCantMoveTheNewTake_destinationNeverLeftEmpty() throws {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data("old take".utf8).write(to: dest)
        let tempDir = dir.appendingPathComponent("recorder-tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let temp = tempDir.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        try Data("new take".utf8).write(to: temp)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tempDir.path)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempDir.path)
        }
        XCTAssertFalse(FileManager.default.isWritableFile(atPath: tempDir.path),
                       "test setup: the new take's folder must be read-only")

        var threw = false
        do { try VoiceNoteStore.placeRecording(from: temp, at: dest) } catch { threw = true }

        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.path), "the destination is never left empty")
        XCTAssertEqual(try Data(contentsOf: dest), Data((threw ? "old take" : "new take").utf8),
                       threw ? "it threw, so the old take must be intact" : "it succeeded, so the new take is in place")
    }

    // MARK: - The rare replace failure that has already moved the original aside (fix 2's branches)

    /// A replace that moves the original to `aside` and THEN fails — reporting `aside` in
    /// `NSFileOriginalItemLocationKey` only when `reportLocation` — and a move that fails for any source in
    /// `failMovesFrom`, real otherwise.
    private func strandingPlacement(aside: URL, reportLocation: Bool, failMovesFrom: Set<URL> = [])
        -> RecordingPlacementOps {
        RecordingPlacementOps(
            replace: { original, _ in
                try FileManager.default.moveItem(at: original, to: aside)
                throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                              userInfo: reportLocation ? [VoiceNoteStore.originalItemLocationKey: aside] : [:])
            },
            move: { source, destination in
                if failMovesFrom.contains(source) { throw InjectedPlacementFailure() }
                try FileManager.default.moveItem(at: source, to: destination)
            })
    }

    private func reRecordFixture() throws -> (dest: URL, temp: URL, aside: URL) {
        let dir = try makeTempDir()
        let dest = dir.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data("old take".utf8).write(to: dest)
        let temp = dir.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        try Data("new take".utf8).write(to: temp)
        return (dest, temp, dir.appendingPathComponent("aside-\(UUID().uuidString).m4a"))
    }

    /// (a) The original's location is reported → it is moved BACK; the new take is removed; it throws.
    func testPlace_replaceStrandsOriginal_locationReported_originalMovedBack() throws {
        let f = try reRecordFixture()
        XCTAssertThrowsError(try VoiceNoteStore.placeRecording(
            from: f.temp, at: f.dest, ops: strandingPlacement(aside: f.aside, reportLocation: true)))
        XCTAssertEqual(try Data(contentsOf: f.dest), Data("old take".utf8), "the original is back in place")
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.aside.path), "nothing left where it was stranded")
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.temp.path), "the unplaced new take is removed")
    }

    /// (b) No location reported → the NEW take goes in, so one survives; it returns normally.
    func testPlace_replaceStrandsOriginal_noLocation_newTakePutInPlace() throws {
        let f = try reRecordFixture()
        XCTAssertNoThrow(try VoiceNoteStore.placeRecording(
            from: f.temp, at: f.dest, ops: strandingPlacement(aside: f.aside, reportLocation: false)))
        XCTAssertEqual(try Data(contentsOf: f.dest), Data("new take".utf8), "the new take is in place")
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.temp.path), "the new take was moved, not copied")
    }

    /// (b) Location reported but moving it back fails → the NEW take goes in instead.
    func testPlace_replaceStrandsOriginal_moveBackFails_newTakePutInPlace() throws {
        let f = try reRecordFixture()
        XCTAssertNoThrow(try VoiceNoteStore.placeRecording(
            from: f.temp, at: f.dest,
            ops: strandingPlacement(aside: f.aside, reportLocation: true, failMovesFrom: [f.aside])))
        XCTAssertEqual(try Data(contentsOf: f.dest), Data("new take".utf8), "the new take is in place")
        XCTAssertEqual(try Data(contentsOf: f.aside), Data("old take".utf8),
                       "the original is left where it was reported, not deleted")
    }

    /// (c) Neither can be moved in → it throws, and the new take is KEPT (it may be the only copy).
    func testPlace_replaceStrandsOriginal_nothingCanBeMovedIn_newTakeKept() throws {
        let f = try reRecordFixture()
        XCTAssertThrowsError(try VoiceNoteStore.placeRecording(
            from: f.temp, at: f.dest,
            ops: strandingPlacement(aside: f.aside, reportLocation: true, failMovesFrom: [f.aside, f.temp])))
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.dest.path))
        XCTAssertEqual(try Data(contentsOf: f.temp), Data("new take".utf8), "the new take is KEPT")
        XCTAssertEqual(try Data(contentsOf: f.aside), Data("old take".utf8), "the original is not deleted")
    }
}
