import Foundation
import Observation
import SwiftData
import SwiftUI

/// The logger's voice-note capture: whose recording it is, where it is stored, and where its text goes
/// (docs/features/voice-notes.md, "Recording in the logger"). It holds no view, so unit tests drive it
/// (`VoiceNoteCaptureLoggerTests`, `VoiceNoteCaptureLeavingTests`, `VoiceNoteCaptureStartTests`) with a stand-in
/// recorder, transcription, store and save.
///
/// - The CARD is fixed at the tap on Record. The exercise shown at Stop, or later, never decides the note.
/// - At Stop, in one synchronous call, the file is put in place and the note saved. Only then is it transcribed.
/// - LEAVING while it records — Close, Finish, another exercise, the background — is a Stop: the recording is kept.
/// - The TEXT follows when it is ready: into the field if a logger on screen shows that session and exercise — this one
///   or one opened since — else straight into the stored note, and only if that has no text.
@MainActor
@Observable
final class VoiceNoteCapture {

    /// The variation card whose Record was tapped.
    struct Card {
        let sessionID: UUID
        let exerciseID: String
        let variationKey: String
    }

    /// "Replace note text?": the note it is about, and the transcript that would replace its text.
    struct ReplaceQuestion {
        let noteID: UUID
        let variationKey: String
        let text: String
    }

    /// What the capture needs of the logger on screen, by variation key. Released when the logger goes away.
    struct Screen {
        /// The note field's text; nil when the screen holds none for the key (not loaded yet).
        let fieldText: @MainActor (_ key: String) -> String?
        let showText: @MainActor (_ key: String, _ text: String) -> Void
        let takeNote: @MainActor (_ key: String, _ note: ExerciseNote) -> Void
        let askToReplace: @MainActor (ReplaceQuestion) -> Void
    }

    let recorder: any VoiceNoteRecording
    /// The "Microphone access needed" alert is up: a start was refused because the microphone is not allowed.
    var microphoneNeeded = false
    /// The transcription last started; a test awaits it.
    @ObservationIgnored private(set) var transcription: Task<Void, Never>?

    private let shared: VoiceNoteCaptureShared
    /// The save that attaches a recording to its note; nil → the context's own `save()`. In a debug build Developer Tools'
    /// "Fail the next save" (`DebugSaveFault`) is asked before it.
    private let saveRecording: VoiceNoteCaptureShared.Save?
    private let onScreen: VoiceNoteLoggerOnScreen

    /// The recording that is running: its card, and the context its note is saved in.
    @ObservationIgnored private var running: (card: Card, context: ModelContext)?
    /// What this capture's logger shows; nil when it is not on screen.
    @ObservationIgnored private var shown: (sessionID: UUID, exerciseID: String, screen: Screen)?

    /// Every argument nil → the production value (resolved here: a default argument can't make a main-actor value).
    init(recorder: (any VoiceNoteRecording)? = nil,
         transcribe: VoiceNoteCaptureShared.Transcribe? = nil,
         store: VoiceNoteCaptureShared.Store? = nil,
         saveRecording: VoiceNoteCaptureShared.Save? = nil,
         saveText: VoiceNoteCaptureShared.Save? = nil,
         reporter: ErrorReporter? = nil,
         onScreen: VoiceNoteLoggerOnScreen? = nil) {
        let shared = VoiceNoteCaptureShared(recorder: recorder, transcribe: transcribe, store: store,
                                            saveText: saveText, reporter: reporter)
        self.shared = shared
        self.recorder = shared.recorder
        self.saveRecording = saveRecording
        self.onScreen = onScreen ?? .shared
    }

    // MARK: - What the logger tells it

    /// The logger is on screen, showing `exerciseID` of the workout. Called again whenever it comes back.
    func loggerAppeared(sessionID: UUID, exerciseID: String, screen: Screen) {
        shown = (sessionID, exerciseID, screen)
        onScreen.appeared(self)
    }

    /// The logger shows this exercise. A recording running on another exercise's card is stopped and kept first; the
    /// same exercise picked again stops nothing.
    func loggerShows(exerciseID: String) {
        if let running, running.card.exerciseID != exerciseID { stopRecording() }
        shown?.exerciseID = exerciseID
    }

    /// Finish was tapped: a running recording is stopped and kept. The logger stays shown, under the finish screen.
    func finishScreenOpens() {
        stopRecording()
    }

    /// The background stops and keeps a running recording; merely inactive (Control Center, a banner) leaves it running.
    func appMoved(to phase: ScenePhase) {
        if phase == .background { stopRecording() }
    }

    /// The logger closed or disappeared: a running recording is stopped and kept while the logger still counts as shown,
    /// then its closures are released. A transcription under way goes on. Close and the disappearing after it both call
    /// this; the second finds nothing.
    func loggerWentAway() {
        stopRecording()
        shown = nil
        onScreen.wentAway(self)
    }

    // MARK: - Record and Stop

    /// Starts a recording for `card`; true only when it runs. The card is kept only once the recorder has started, so a
    /// refused start leaves the card of a running recording alone. The permissions are asked on the way, so the user may
    /// have left meanwhile: then the recorder is cancelled at once (nothing was said yet), never left running unseen.
    @discardableResult
    func startRecording(on card: Card, in context: ModelContext) async -> Bool {
        let outcome = await shared.startRecording(for: card.variationKey)
        if outcome == .microphoneNotAllowed { microphoneNeeded = true }
        guard outcome == .started else { return false }
        guard let shown, shown.sessionID == card.sessionID, shown.exerciseID == card.exerciseID else {
            recorder.cancel()
            return false
        }
        running = (card, context)
        return true
    }

    /// Stops the recording and, in this same call, stores it with the card it was started on. Nothing when none runs.
    func stopRecording() {
        guard let running, let recording = recorder.stopRecording() else { return }
        self.running = nil
        attachRecording(recording, to: running.card, in: running.context)
    }

    /// Puts the file in place as `<note id>.m4a`, attaches it to the card's note (a new one with empty text if there is
    /// none) and saves; then starts the transcription of the stored file. A failure on the way stores nothing of it: a
    /// new note is taken back out of the context and an existing one gets its audio fields back, so no later save stores
    /// what the user was told did not save.
    private func attachRecording(_ recording: VoiceNoteRecorder.Recording, to card: Card, in context: ModelContext) {
        let existing: ExerciseNote?
        do {
            existing = try Self.note(of: card, in: context)
        } catch {
            shared.recordingNotSaved("Voice-note lookup", error)
            return
        }
        let note = existing ?? ExerciseNote(sessionID: card.sessionID, exerciseID: card.exerciseID,
                                            variationKey: card.variationKey, text: "")

        // A re-record replaces the prior take in one step, never deleting it first (VN4).
        let filename = VoiceNoteStore.filename(for: note.id)
        let stored: URL
        do {
            stored = try shared.store(recording.tempURL, filename)
        } catch {
            shared.recordingNotSaved("Voice-note audio write", error)
            return
        }

        let before = (audioPath: note.audioPath, durationSec: note.durationSec)
        if existing == nil { context.insert(note) }   // only once its recording is in place
        note.audioPath = filename
        note.durationSec = recording.duration
        do {
            #if DEBUG
            try DebugSaveFault.shared.throwIfArmed()
            #endif
            if let saveRecording { try saveRecording() } else { try context.save() }
        } catch {
            if existing == nil {
                context.delete(note)   // a new, unsaved model is discarded by `delete`
            } else {
                note.audioPath = before.audioPath
                note.durationSec = before.durationSec
            }
            shared.recordingNotSaved("Voice-note attach save", error)
            return
        }
        shared.reporter.succeeded(FailureText.recordingSave)
        screenShowing(card)?.takeNote(card.variationKey, note)

        let noteID = note.id
        transcription = shared.startTranscription(of: stored) { words in
            self.transcriptArrived(words, for: noteID, of: card, in: context)
        }
    }

    // MARK: - The text

    /// The note is looked up again: it may be gone (deleted, or its workout discarded), and then the words are dropped.
    private func transcriptArrived(_ words: String, for noteID: UUID, of card: Card, in context: ModelContext) {
        guard let note = foundNote(noteID, in: context) else { return }
        let screen = screenShowing(card)
        // On screen, what the field shows counts; the stored text only while the field is not loaded, or moved on.
        let current = screen?.fieldText(card.variationKey) ?? note.text
        if VoiceNoteCaptureShared.isBlank(current) {
            guard write(words, to: note, in: context) else { return }
            screen?.takeNote(card.variationKey, note)
            screen?.showText(card.variationKey, words)
        } else {
            screen?.askToReplace(ReplaceQuestion(noteID: noteID, variationKey: card.variationKey, text: words))
        }
    }

    /// "Replace" was tapped: the transcript becomes the note's text, and the field shows it once it is saved.
    func replaceText(_ question: ReplaceQuestion, in context: ModelContext) {
        guard let note = foundNote(question.noteID, in: context),
              write(question.text, to: note, in: context) else { return }
        shown?.screen.showText(question.variationKey, question.text)
    }

    /// Saves `text` as the note's; a failed save puts the old text back.
    private func write(_ text: String, to note: ExerciseNote, in context: ModelContext) -> Bool {
        let before = note.text
        note.text = text
        return shared.savedText(in: context) { note.text = before }
    }

    // MARK: - Lookups

    /// The logger now on screen — this capture's or another's — if it shows the card's workout and exercise.
    private func screenShowing(_ card: Card) -> Screen? {
        guard let shown = onScreen.capture?.shown,
              shown.sessionID == card.sessionID, shown.exerciseID == card.exerciseID else { return nil }
        return shown.screen
    }

    /// The card's note, also one inserted and not yet saved. With more than one, the last — as `loadAllNotes` shows it.
    private static func note(of card: Card, in context: ModelContext) throws -> ExerciseNote? {
        let sessionID = card.sessionID
        let exerciseID = card.exerciseID
        let key = card.variationKey
        return try context.fetch(FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == sessionID && $0.exerciseID == exerciseID && $0.variationKey == key }
        )).last
    }

    /// The note by its id; nil when it is gone. A lookup that fails says so: the words can't be saved.
    private func foundNote(_ id: UUID, in context: ModelContext) -> ExerciseNote? {
        do {
            return try context.fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.id == id })).first
        } catch {
            shared.textNotSaved("Transcript note lookup", error)
            return nil
        }
    }
}

/// The capture of the logger now on screen. A transcript can arrive after its logger was closed and the same exercise
/// opened again: the new logger has loaded an EMPTY field for that note and would later save it over a transcript that
/// was written to the store alone, so the words must go through the logger on screen. Weak: it keeps no logger alive.
@MainActor
final class VoiceNoteLoggerOnScreen {
    static let shared = VoiceNoteLoggerOnScreen()
    private(set) weak var capture: VoiceNoteCapture?
    init() {}

    func appeared(_ capture: VoiceNoteCapture) { self.capture = capture }

    /// Clears the capture only if it is still the one held: a new logger may have appeared before the old one went.
    func wentAway(_ capture: VoiceNoteCapture) {
        if self.capture === capture { self.capture = nil }
    }
}
