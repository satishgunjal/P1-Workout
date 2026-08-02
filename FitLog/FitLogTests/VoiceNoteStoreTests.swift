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
}
