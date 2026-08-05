import Foundation
import AVFoundation
import Speech
import Observation

/// Voice-note capture engine (schema v6, Build 1 = capture only — no playback).
///
/// One recording at a time across the whole logger. Records `.m4a` (AAC) to a temp
/// file, then transcribes ON-DEVICE (`requiresOnDeviceRecognition = true`). The
/// parent view moves the temp file into `VoiceNoteStore` and applies the transcript.
///
/// Permissions: mic is requested THEN speech, both at the FIRST record tap. Mic
/// denied → recording does not start. Mic granted but speech denied/unsupported →
/// recording still works, transcript is skipped.
///
/// Device-only behavior (mic capture, Speech): NOT exercisable by the gate — see
/// docs/device-signoff.md.
@MainActor
@Observable
final class VoiceNoteRecorder {

    enum Phase: Equatable { case idle, recording, transcribing }

    /// A completed recording, consumed by the parent view.
    struct Recording { let tempURL: URL; let duration: Double; let transcript: String? }

    private(set) var phase: Phase = .idle
    /// The variationKey currently recording/transcribing, so only that card shows active UI.
    private(set) var activeKey: String?
    private(set) var elapsed: TimeInterval = 0

    private var recorder: AVAudioRecorder?
    private var tempURL: URL?
    private var timer: Timer?

    // MARK: - Record

    /// Request mic THEN speech, then start recording to a temp `.m4a`. Returns false
    /// (and stays idle) if mic permission is denied or the session cannot start.
    /// Speech denial does NOT block recording.
    func startRecording(for key: String) async -> Bool {
        guard phase == .idle else { return false }

        guard await Self.requestMic() else { return false }
        _ = await Self.requestSpeech()          // best-effort; recording proceeds regardless

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + ".m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            guard rec.record() else { throw RecorderError.couldNotStart }

            recorder = rec
            tempURL = url
            activeKey = key
            elapsed = 0
            phase = .recording
            startTimer()
            return true
        } catch {
            recorder = nil
            tempURL = nil
            phase = .idle
            activeKey = nil
            return false
        }
    }

    /// Stop, compute duration, transcribe on-device (best-effort), return the result.
    /// Phase → `.transcribing` during recognition, then `.idle`.
    func stopRecording() async -> Recording? {
        guard phase == .recording, let rec = recorder, let url = tempURL else { return nil }
        stopTimer()
        let duration = rec.currentTime
        rec.stop()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        phase = .transcribing
        let transcript = await Self.transcribe(url: url)
        phase = .idle
        activeKey = nil
        tempURL = nil
        return Recording(tempURL: url, duration: max(duration, 0), transcript: transcript)
    }

    /// Abandon an in-flight recording (discard the temp file). Used when the view goes away.
    func cancel() {
        stopTimer()
        recorder?.stop()
        recorder = nil
        if let url = tempURL { try? FileManager.default.removeItem(at: url) }
        tempURL = nil
        phase = .idle
        activeKey = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Timer

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let rec = self.recorder else { return }
                self.elapsed = rec.currentTime
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Permissions

    private static func requestMic() async -> Bool {
        await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { granted in cont.resume(returning: granted) }
        }
    }

    private static func requestSpeech() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    // MARK: - Transcription (on-device only)

    /// Builds the on-device recognition request. Extracted so its config is unit-assertable.
    ///
    /// `shouldReportPartialResults = false` is the FIX for the transcription-truncation bug: the flag
    /// defaults to `true`, and with partials ON the on-device `SFSpeechURLRecognitionRequest` streams
    /// segmented results whose `isFinal` reflects only the LAST recognition segment (the last few
    /// words) — duration-independent, no error thrown. Disabling partials delivers ONE cumulative
    /// final over the whole file. (The earlier ~1-min on-device-ceiling hypothesis was DISPROVEN.)
    nonisolated static func makeRecognitionRequest(url: URL) -> SFSpeechURLRecognitionRequest {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        return request
    }

    private static func transcribe(url: URL) async -> String? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(), recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else { return nil }

        let request = Self.makeRecognitionRequest(url: url)

        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            var resumed = false
            var callbackCount = 0
            var finalCount = 0
            recognizer.recognitionTask(with: request) { result, error in
                callbackCount += 1
                if let result, result.isFinal {
                    finalCount += 1
                    // SUCCESS-path diagnostic: counts + text LENGTH only (never the note content), so a
                    // device run can confirm the fix is COMPLETE — expect ONE isFinal + full length.
                    // Multiple isFinal lines → the multi-utterance accumulation follow-up is needed.
                    print("[FitLog] 🎤 Transcription final — callbacks: \(callbackCount), isFinal: \(finalCount), textLength: \(result.bestTranscription.formattedString.count)")
                    if !resumed { resumed = true; cont.resume(returning: result.bestTranscription.formattedString) }
                } else if let error = error as NSError? {
                    // DIAGNOSTIC (kept from the earlier build): capture the otherwise-discarded error.
                    // Log-only — still resolves nil; the attach paths' `guard let transcript` unchanged.
                    print("[FitLog] ⚠️ Voice-note transcription failed — domain: \(error.domain), code: \(error.code), \(error.localizedDescription)")
                    if !resumed { resumed = true; cont.resume(returning: nil) }
                }
            }
        }
    }

    private enum RecorderError: Error { case couldNotStart }
}
