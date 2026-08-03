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

        try VoiceNoteStore.store(tempURL: src, at: dest)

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
        try VoiceNoteStore.store(tempURL: src, at: dest)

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
}
