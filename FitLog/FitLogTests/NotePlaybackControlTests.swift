import XCTest
@testable import FitLog

/// Read-only session-detail voice-note playback decision (`NotePlaybackControl.state`). The real
/// audio playback is device-only; only the "render play / render unavailable / render nothing"
/// decision + the filename-safety guard are unit-tested. Applies identically to v6 per-variation
/// notes and the v7 session-level note (same audioPath/durationSec shape).
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class NotePlaybackControlTests: XCTestCase {

    func testNoAudio_rendersNothing() {
        XCTAssertEqual(
            NotePlaybackControl.state(audioFilename: nil, durationSec: nil, exists: { _ in true }),
            .none, "a text-only note has no play control")
    }

    func testAudioPresentAndFileExists_playable() {
        let name = "\(UUID().uuidString).m4a"
        let s = NotePlaybackControl.state(audioFilename: name, durationSec: 12.5, exists: { _ in true })
        XCTAssertEqual(s, .playable(filename: name, duration: 12.5))
    }

    func testAudioPresentButFileMissing_unavailable() {
        let name = "\(UUID().uuidString).m4a"
        XCTAssertEqual(
            NotePlaybackControl.state(audioFilename: name, durationSec: 8, exists: { _ in false }),
            .unavailable, "audioPath set but file gone → Audio unavailable, not a dead button")
    }

    /// A v7 session-level filename is the same shape and resolves identically.
    func testSessionLevelAudio_playableSameAsNote() {
        let name = "\(UUID().uuidString).m4a"   // "<session.id>.m4a"
        XCTAssertEqual(
            NotePlaybackControl.state(audioFilename: name, durationSec: 30, exists: { _ in true }),
            .playable(filename: name, duration: 30))
    }

    /// A malformed / traversing filename is routed by `VoiceNoteStore.url(forFilename:)` to the
    /// non-existent sentinel inside `VoiceNotes/` — so even a caller that would "find" the hostile
    /// file gets `.unavailable`, and the resolved path never traverses out.
    func testTraversingFilename_guardYieldsUnavailable_noTraversal() {
        // `exists` returns true for anything containing the hostile component; the guard must have
        // stripped it so the resolved path does NOT contain it → exists(resolved) is false.
        let s = NotePlaybackControl.state(audioFilename: "../evil.m4a", durationSec: 5,
                                          exists: { $0.contains("evil") })
        XCTAssertEqual(s, .unavailable, "guard-failing name degrades to Audio unavailable")

        let resolved = VoiceNoteStore.url(forFilename: "../evil.m4a")
        XCTAssertFalse(resolved.path.contains("evil"), "resolved path must not carry the hostile component")
        XCTAssertEqual(resolved.deletingLastPathComponent().lastPathComponent, "VoiceNotes",
                       "resolved path stays inside VoiceNotes/")
    }
}
