import SwiftUI

/// Read-only voice-note playback for the session-detail view (both the Today last-workout card and
/// History open the SAME `SessionDetailView`). Reuses the shared `VoiceNotePlayer` engine and the
/// `VoiceNoteStore` resolver (which applies the `isValidAudioFilename` guard). LISTEN-ONLY — no
/// record / re-record / delete. Play/pause + `durationSec`, matching the active-workout player;
/// missing or guard-failing audio → "Audio unavailable" (never a dead button). See
/// docs/features/voice-notes.md.
struct NotePlaybackControl: View {
    /// Owner id string (note id for v6, session id for v7) — the one-at-a-time playback key.
    let audioKey: String
    let audioFilename: String?
    let durationSec: Double?
    let player: VoiceNotePlayer

    enum PlaybackState: Equatable {
        case none                                        // no audio → render nothing
        case playable(filename: String, duration: Double?)
        case unavailable                                 // audioPath set but file missing / name rejected
    }

    /// Pure decision (no SwiftUI). `VoiceNoteStore.url(forFilename:)` already applies the
    /// `isValidAudioFilename` guard — a malformed/traversing name resolves to a NON-EXISTENT sentinel
    /// path inside `VoiceNotes/`, so `exists` is false for it → `.unavailable`. `exists` is injectable
    /// for tests.
    static func state(audioFilename: String?, durationSec: Double?,
                      exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> PlaybackState {
        guard let filename = audioFilename else { return .none }
        let url = VoiceNoteStore.url(forFilename: filename)
        return exists(url.path) ? .playable(filename: filename, duration: durationSec) : .unavailable
    }

    static func timeString(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private var isThisPlaying: Bool { player.activeKey == audioKey && player.isPlaying }

    var body: some View {
        switch Self.state(audioFilename: audioFilename, durationSec: durationSec) {
        case .none:
            EmptyView()
        case .playable(let filename, let duration):
            HStack(spacing: 6) {
                Button {
                    player.toggle(key: audioKey, url: VoiceNoteStore.url(forFilename: filename))
                } label: {
                    Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                        .accessibilityLabel(isThisPlaying ? "Pause voice note" : "Play voice note")
                }
                .buttonStyle(.bordered)
                if let duration {
                    Text(Self.timeString(duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        case .unavailable:
            HStack(spacing: 6) {
                Image(systemName: "waveform.slash").foregroundStyle(.tertiary)
                Text("Audio unavailable").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}
