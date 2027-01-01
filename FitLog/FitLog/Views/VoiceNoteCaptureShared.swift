import Foundation
import SwiftData

/// What the logger's capture (`VoiceNoteCapture`) and the finish screen's (`VoiceNoteSessionCapture`) do in exactly the
/// same way: the production defaults, a start and its message, the failed-recording message, the transcription of a
/// STORED file, and the save of a transcript. Where a recording goes and where its text goes is each capture's own.
/// docs/features/voice-notes.md, "Recording in the logger" and "The session note".
@MainActor
struct VoiceNoteCaptureShared {
    typealias Transcribe = @MainActor (URL) async -> String?
    typealias Store = @MainActor (_ tempURL: URL, _ filename: String) throws -> URL
    typealias Save = @MainActor () throws -> Void

    let recorder: any VoiceNoteRecording
    let transcribe: Transcribe
    /// Puts a temp file in place and returns the stored file's URL. It CONSUMES the temp file, also on a failure
    /// (`VoiceNoteStore.placeRecording`): a capture never deletes it itself.
    let store: Store
    /// The save of a note's text; nil → the context's own `save()`.
    let saveText: Save?
    let reporter: ErrorReporter

    /// Each argument nil → the production value.
    init(recorder: (any VoiceNoteRecording)?, transcribe: Transcribe?, store: Store?, saveText: Save?,
         reporter: ErrorReporter?) {
        self.recorder = recorder ?? VoiceNoteRecorder()
        self.transcribe = transcribe ?? { await VoiceNoteRecorder.transcribe(url: $0) }
        self.store = store ?? { tempURL, filename in
            try VoiceNoteStore.store(tempURL: tempURL, as: filename)
            return VoiceNoteStore.url(forFilename: filename)
        }
        self.saveText = saveText
        self.reporter = reporter ?? .shared
    }

    /// Asks the recorder to start, and says so when it could not. A microphone that is not allowed has its own alert
    /// (each capture's `microphoneNeeded`), and a busy recorder needs no word: neither reports a message.
    func startRecording(for key: String) async -> VoiceNoteRecorder.StartOutcome {
        let outcome = await recorder.startRecording(for: key)
        switch outcome {
        case .started: reporter.succeeded(FailureText.recordingStart)
        case .failed: reporter.report(FailureText.recordingStart)
        case .microphoneNotAllowed, .busy: break
        }
        return outcome
    }

    /// The recording is not saved: log, tell the user, and end "Transcribing…" — there is nothing to transcribe.
    func recordingNotSaved(_ step: String, _ error: Error) {
        print("[FitLog] ⚠️ \(step) failed: \(error)")
        reporter.report(FailureText.recordingSave)   // the recording is user data
        recorder.finishTranscribing()
    }

    /// Transcribes the stored file, ends "Transcribing…", and hands over the words — trimmed, and only when there are
    /// any. The task keeps the capture alive until the answer, so a closed screen's transcript is not lost.
    func startTranscription(of stored: URL, words: @escaping @MainActor (String) -> Void) -> Task<Void, Never> {
        Task {
            let transcript = await transcribe(stored)
            recorder.finishTranscribing()
            let trimmed = (transcript ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { words(trimmed) }
        }
    }

    /// Saves a text the caller has just written. A failed save runs `putBack` (by hand, never a rollback, so the
    /// context's other pending changes stay) and tells the user. Returns whether it saved.
    func savedText(in context: ModelContext, putBack: () -> Void) -> Bool {
        do {
            if let saveText { try saveText() } else { try context.save() }
            reporter.succeeded(FailureText.noteSave)
            return true
        } catch {
            putBack()
            textNotSaved("Transcript save", error)
            return false
        }
    }

    func textNotSaved(_ step: String, _ error: Error) {
        print("[FitLog] ⚠️ \(step) failed: \(error)")
        reporter.report(FailureText.noteSave)
    }

    static func isBlank(_ text: String?) -> Bool {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
