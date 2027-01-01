import Foundation
import AVFoundation
import Speech
import Observation

/// What a capture (`VoiceNoteCapture`, `VoiceNoteSessionCapture`) and the control row need of a recorder.
/// `VoiceNoteRecorder` is the real one; a unit test passes a stand-in, since it has no microphone.
@MainActor
protocol VoiceNoteRecording: AnyObject {
    var phase: VoiceNoteRecorder.Phase { get }
    var activeKey: String? { get }
    var elapsed: TimeInterval { get }
    func startRecording(for key: String) async -> VoiceNoteRecorder.StartOutcome
    func stopRecording() -> VoiceNoteRecorder.Recording?
    func finishTranscribing()
    func cancel()
}

/// Voice-note recording engine (schema v6 — no playback).
///
/// One recording at a time per instance. Records `.m4a` (AAC) to a temp file and hands it over the moment
/// it is stopped; the capture that owns the recorder puts the file in place, and only then has the STORED
/// file transcribed ON-DEVICE (`transcribe(url:)`, `requiresOnDeviceRecognition = true`).
///
/// Permissions: mic is requested THEN speech, both at the FIRST record tap. Mic
/// denied → recording does not start. Mic granted but speech denied/unsupported →
/// recording still works, transcript is skipped.
///
/// Device-only behavior (mic capture, Speech): NOT exercisable by the gate — see
/// docs/device-signoff.md.
@MainActor
@Observable
final class VoiceNoteRecorder: VoiceNoteRecording {

    enum Phase: Equatable { case idle, recording, transcribing }

    /// What a start came to. Only `.started` records anything.
    enum StartOutcome: Equatable {
        case started
        /// The user has not allowed the microphone.
        case microphoneNotAllowed
        /// A recording is running, or one is still being transcribed.
        case busy
        /// The audio session or the recorder could not start.
        case failed
    }

    /// A completed recording, consumed by the capture that stopped it.
    struct Recording { let tempURL: URL; let duration: Double }

    typealias PermissionRequest = @MainActor () async -> Bool
    /// Activates the audio session, then opens and starts a recorder that writes to the URL.
    typealias OpenRecorder = @MainActor (URL) throws -> AVAudioRecorder

    private(set) var phase: Phase = .idle
    /// The variationKey currently recording/transcribing, so only that card shows active UI.
    private(set) var activeKey: String?
    private(set) var elapsed: TimeInterval = 0

    private var recorder: AVAudioRecorder?
    private var tempURL: URL?
    private var timer: Timer?

    private let requestMicrophone: PermissionRequest
    private let requestSpeechRecognition: PermissionRequest
    private let openRecorder: OpenRecorder

    /// Every argument nil → the production step (resolved here: a default argument can't make a main-actor value).
    /// Only a unit test passes others, so that it can drive this recorder without a microphone.
    init(requestMicrophone: PermissionRequest? = nil, requestSpeechRecognition: PermissionRequest? = nil,
         openRecorder: OpenRecorder? = nil) {
        self.requestMicrophone = requestMicrophone ?? { await VoiceNoteRecorder.requestMic() }
        self.requestSpeechRecognition = requestSpeechRecognition ?? { await VoiceNoteRecorder.requestSpeech() }
        self.openRecorder = openRecorder ?? { try VoiceNoteRecorder.openAndStart($0) }
    }

    // MARK: - Record

    /// Request mic THEN speech, then start recording to a temp `.m4a`. Anything but `.started` records nothing:
    /// `.busy` leaves the recording or transcription under way alone, `.microphoneNotAllowed` and `.failed` leave the
    /// recorder idle. Speech denial does NOT block recording. The requests can take as long as the user does, so the
    /// caller checks after a `.started` that its screen is still there, and calls `cancel()` if not.
    func startRecording(for key: String) async -> StartOutcome {
        guard phase == .idle else { return .busy }

        guard await requestMicrophone() else { return .microphoneNotAllowed }
        _ = await requestSpeechRecognition()    // best-effort; recording proceeds regardless

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")
        do {
            recorder = try openRecorder(url)
            tempURL = url
            activeKey = key
            elapsed = 0
            phase = .recording
            startTimer()
            return .started
        } catch {
            print("[FitLog] ⚠️ Voice recording start failed: \(error)")
            recorder = nil
            tempURL = nil
            phase = .idle
            activeKey = nil
            return .failed
        }
    }

    private static func openAndStart(_ url: URL) throws -> AVAudioRecorder {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default)
        try session.setActive(true)

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        let rec = try AVAudioRecorder(url: url, settings: settings)
        guard rec.record() else { throw RecorderError.couldNotStart }
        return rec
    }

    /// Stop and hand over the temp file and its duration, at once: nothing is transcribed here, and from now on the
    /// recorder holds no file, so `cancel()` can no longer delete this recording. Phase → `.transcribing`, with
    /// `activeKey` kept (the card shows "Transcribing…"), until `finishTranscribing()`.
    func stopRecording() -> Recording? {
        guard phase == .recording, let rec = recorder, let url = tempURL else { return nil }
        stopTimer()
        let duration = rec.currentTime
        rec.stop()
        recorder = nil
        tempURL = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        phase = .transcribing
        return Recording(tempURL: url, duration: max(duration, 0))
    }

    /// The handed-over recording has its answer (or gets none): `.transcribing` → `.idle`. Nothing in any other phase.
    func finishTranscribing() {
        guard phase == .transcribing else { return }
        phase = .idle
        activeKey = nil
    }

    /// Abandon a recording IN PROGRESS (discard the temp file). Used when the finish screen goes away without a save,
    /// and for a start that finished after its screen had left; every other leave stops and KEEPS the recording
    /// (`stopRecording()`). After Stop there is nothing to abandon: the file was handed over, and
    /// `finishTranscribing()` ends the `.transcribing` phase.
    func cancel() {
        guard phase != .transcribing else { return }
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

    /// The words of the recording at `url`, or nil when there are none. Called by the captures with the STORED file.
    static func transcribe(url: URL) async -> String? {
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
