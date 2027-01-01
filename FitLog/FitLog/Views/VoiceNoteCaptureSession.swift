import Foundation
import Observation
import SwiftData
import SwiftUI

/// The finish screen's voice-note capture: the workout's own recording (docs/features/voice-notes.md, "The session
/// note"). Unit-tested without the view (`VoiceNoteCaptureSessionTests`, `VoiceNoteCaptureLeavingTests`,
/// `VoiceNoteCaptureStartTests`).
///
/// - At Stop, in one synchronous call, the file is put in place as `<workout id>.m4a` and held here with its duration, so
///   a Save Workout tapped while the card still says "Transcribing…" saves the workout WITH the recording. The workout
///   itself is not written before Save (VN17).
/// - LEAVING while it records (VN19): Save Workout and the background stop it and keep it; Cancel, a swipe down and a
///   discard drop it.
/// - The TEXT follows: into the note field while the screen is open; after a saved Save Workout into the workout's note,
///   and only when that is still empty; after Cancel or a discard nowhere.
@MainActor
@Observable
final class VoiceNoteSessionCapture {

    /// What the capture needs of the finish screen. Released when the screen saves or goes away.
    struct Screen {
        let noteText: @MainActor () -> String
        let showText: @MainActor (String) -> Void
        let askToReplace: @MainActor (String) -> Void
    }

    private enum Stage {
        case open(Screen)
        /// Save Workout saved: one more write may follow (VN17).
        case saved
        /// Not opened yet, or gone without a save: a transcript is dropped.
        case closed
    }

    let recorder: any VoiceNoteRecording
    /// The "Microphone access needed" alert is up: a start was refused because the microphone is not allowed.
    var microphoneNeeded = false
    /// The recording that Save Workout saves, from the moment it is stored.
    private(set) var sessionAudioFilename: String?
    private(set) var sessionAudioDuration: Double?
    /// The transcription last started; a test awaits it.
    @ObservationIgnored private(set) var transcription: Task<Void, Never>?

    private let shared: VoiceNoteCaptureShared
    @ObservationIgnored private var workout: (id: UUID, context: ModelContext)?
    @ObservationIgnored private var stage: Stage = .closed

    /// Every argument nil → the production value (resolved here: a default argument can't make a main-actor value).
    init(recorder: (any VoiceNoteRecording)? = nil,
         transcribe: VoiceNoteCaptureShared.Transcribe? = nil,
         store: VoiceNoteCaptureShared.Store? = nil,
         saveText: VoiceNoteCaptureShared.Save? = nil,
         reporter: ErrorReporter? = nil) {
        let shared = VoiceNoteCaptureShared(recorder: recorder, transcribe: transcribe, store: store,
                                            saveText: saveText, reporter: reporter)
        self.shared = shared
        self.recorder = shared.recorder
    }

    // MARK: - What the finish screen tells it

    func opened(_ session: WorkoutSession, in context: ModelContext, screen: Screen) {
        workout = (session.id, context)
        sessionAudioFilename = session.audioPath
        sessionAudioDuration = session.durationSec
        stage = .open(screen)
    }

    /// Save Workout saved. Called before the screen is dismissed, so its disappearing changes nothing.
    func saved() {
        stage = .saved
    }

    /// The background stops and keeps a running recording; merely inactive (Control Center, a banner) leaves it running.
    func appMoved(to phase: ScenePhase) {
        if phase == .background { stopRecording() }
    }

    /// The screen went away. A recording still running is dropped; one already stopped is stored and stays. Without a
    /// save before it — Cancel, a swipe down, a discard — a transcript is dropped too.
    func wentAway() {
        recorder.cancel()
        if case .open = stage { stage = .closed }
    }

    // MARK: - Record and Stop

    /// Starts a recording; true only when it runs. The permissions are asked on the way, so the screen may have saved or
    /// gone meanwhile: then the recorder is cancelled at once (nothing was said yet), never left running unseen.
    @discardableResult
    func startRecording() async -> Bool {
        guard let workout else { return false }
        let outcome = await shared.startRecording(for: workout.id.uuidString)
        if outcome == .microphoneNotAllowed { microphoneNeeded = true }
        guard outcome == .started else { return false }
        guard case .open = stage else {
            recorder.cancel()
            return false
        }
        return true
    }

    /// What Save Workout saves. A recording still running is stopped and stored first, as at Stop; when it can't be
    /// stored the user is told, and the earlier take — or nothing — is returned.
    func recordingToSave() -> (filename: String?, durationSec: Double?) {
        stopRecording()
        return (sessionAudioFilename, sessionAudioDuration)
    }

    /// Stops the recording and, in this same call, stores it. Nothing when none runs.
    func stopRecording() {
        guard let workout, let recording = recorder.stopRecording() else { return }
        attachSessionRecording(recording, to: workout.id, in: workout.context)
    }

    /// Puts the file in place as `<workout id>.m4a` (replacing any prior take in one step, never deleting it first) and
    /// holds its name and duration for Save. When it can't be stored nothing changes: the prior take, name and duration
    /// stay.
    private func attachSessionRecording(_ recording: VoiceNoteRecorder.Recording, to id: UUID,
                                        in context: ModelContext) {
        let filename = VoiceNoteStore.filename(for: id)
        let stored: URL
        do {
            stored = try shared.store(recording.tempURL, filename)
        } catch {
            shared.recordingNotSaved("Session voice-note audio write", error)
            return
        }
        shared.reporter.succeeded(FailureText.recordingSave)
        sessionAudioFilename = filename
        sessionAudioDuration = recording.duration

        transcription = shared.startTranscription(of: stored) { words in
            self.transcriptArrived(words, for: id, in: context)
        }
    }

    // MARK: - The text

    private func transcriptArrived(_ words: String, for id: UUID, in context: ModelContext) {
        switch stage {
        case .open(let screen):
            // Nothing is stored here: Save Workout stores the field.
            if VoiceNoteCaptureShared.isBlank(screen.noteText()) {
                screen.showText(words)
            } else {
                screen.askToReplace(words)
            }
        case .saved:
            writeAfterSave(words, to: id, in: context)
        case .closed:
            break
        }
    }

    /// The one write after the finish (VN17): only into a note that is still empty. A workout that is gone gets nothing.
    private func writeAfterSave(_ words: String, to id: UUID, in context: ModelContext) {
        let found: WorkoutSession?
        do {
            found = try context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })).first
        } catch {
            shared.textNotSaved("Transcript workout lookup", error)
            return
        }
        guard let session = found, VoiceNoteCaptureShared.isBlank(session.note) else { return }
        let before = session.note
        session.note = words
        _ = shared.savedText(in: context) { session.note = before }
    }
}
