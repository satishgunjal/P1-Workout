import Foundation
import AVFoundation
import Observation

/// Shared SINGLE audio player for voice-note playback (Build 2). ONE player across the
/// whole logger — starting playback on any note stops any other (no overlapping audio).
///
/// Playback must never outlive the screen that owns it: callers `stop()` it on
/// variation/exercise switch, workout finish, app backgrounding, and view teardown.
/// Inline play/pause + duration only — no scrubber, waveform, or speed control.
@MainActor
@Observable
final class VoiceNotePlayer: NSObject, AVAudioPlayerDelegate {

    /// The variationKey whose audio is loaded (playing or paused); nil = nothing loaded.
    private(set) var activeKey: String?
    /// Whether the loaded audio is currently playing (vs paused).
    private(set) var isPlaying: Bool = false

    private var player: AVAudioPlayer?

    /// Play/pause toggle for a note. Toggling the CURRENT note pauses/resumes it; starting
    /// a DIFFERENT note stops the current one first. No-op if the file cannot be opened
    /// (caller is responsible for only offering play when the file exists).
    func toggle(key: String, url: URL) {
        if activeKey == key, let p = player {
            if p.isPlaying { p.pause(); isPlaying = false }
            else { p.play(); isPlaying = true }
            return
        }
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch { return }
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.delegate = self
        guard p.play() else { return }
        player = p
        activeKey = key
        isPlaying = true
    }

    /// Full stop + unload. Idempotent — safe to call on any teardown path.
    func stop() {
        player?.stop()
        player = nil
        activeKey = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
