import XCTest
import AVFoundation
import SwiftData
@testable import FitLog

/// P30 — THE REAL REASON FOR A FAILED START (docs/features/voice-notes.md "Recording in the logger"). A microphone that
/// is not allowed raises the alert and no message; any other failure the message and no alert; a busy recorder neither.
/// The captures are driven with the stand-in recorder; the REAL `VoiceNoteRecorder` through its own seam, with no
/// microphone and no permission asked.
/// PLANT: the alert raised for every start that did not work → RED.
@MainActor
final class VoiceNoteCaptureStartTests: XCTestCase {

    private let startFailed = "Couldn't start the recording — please try again"
    private let otherMessage = "Couldn't save the set — please try again"

    private let sessionID = UUID()

    private var sandbox: TestSandbox!
    private var bench: CaptureBench!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
        bench = try CaptureBench(sandbox: sandbox)
    }

    // MARK: - Fixture

    private var card: VoiceNoteCapture.Card {
        VoiceNoteCapture.Card(sessionID: sessionID, exerciseID: "squat", variationKey: "squat|bar_position=front")
    }

    /// A capture whose logger is on screen, showing the card's exercise.
    private func loggerCapture() -> VoiceNoteCapture {
        let capture = bench.loggerCapture()
        capture.loggerAppeared(sessionID: sessionID, exerciseID: "squat", screen: VoiceNoteCapture.Screen(
            fieldText: { _ in nil }, showText: { _, _ in }, takeNote: { _, _ in }, askToReplace: { _ in }))
        return capture
    }

    private func start(_ capture: VoiceNoteCapture) async -> Bool {
        await capture.startRecording(on: card, in: bench.context)
    }

    /// A capture whose finish screen is open on a stored workout.
    private func finishCapture() throws -> VoiceNoteSessionCapture {
        let session = WorkoutSession(dayKey: "2026-11-25")
        bench.context.insert(session)
        try bench.context.save()
        let capture = bench.sessionCapture()
        capture.opened(session, in: bench.context, screen: VoiceNoteSessionCapture.Screen(
            noteText: { "" }, showText: { _ in }, askToReplace: { _ in }))
        return capture
    }

    // MARK: - The microphone is not allowed

    func testLogger_microphoneNotAllowed_raisesTheAlert_andNoMessage() async {
        let capture = loggerCapture()
        XCTAssertFalse(capture.microphoneNeeded, "the microphone alert is up before any start")
        bench.recorder.refusal = .microphoneNotAllowed
        let started = await start(capture)
        XCTAssertFalse(started, "a start without a microphone counts as started")
        XCTAssertTrue(capture.microphoneNeeded, "the microphone alert was not raised")
        XCTAssertEqual(bench.reporter.messages, [], "a microphone that is not allowed also reported a message")
    }

    func testFinishScreen_microphoneNotAllowed_raisesTheAlert_andNoMessage() async throws {
        let capture = try finishCapture()
        XCTAssertFalse(capture.microphoneNeeded, "the microphone alert is up before any start")
        bench.recorder.refusal = .microphoneNotAllowed
        let started = await capture.startRecording()
        XCTAssertFalse(started, "a start without a microphone counts as started")
        XCTAssertTrue(capture.microphoneNeeded, "the microphone alert was not raised")
        XCTAssertEqual(bench.reporter.messages, [], "a microphone that is not allowed also reported a message")
    }

    // MARK: - It failed for another reason

    func testLogger_failedForAnotherReason_saysSo_andRaisesNoAlert() async {
        let capture = loggerCapture()
        bench.recorder.refusal = .failed
        let started = await start(capture)
        XCTAssertFalse(started, "a failed start counts as started")
        XCTAssertEqual(bench.reporter.messages, [startFailed], "the failed start was not reported as such")
        XCTAssertFalse(capture.microphoneNeeded, "a failure that is not the microphone's raised the microphone alert")
    }

    func testFinishScreen_failedForAnotherReason_saysSo_andRaisesNoAlert() async throws {
        let capture = try finishCapture()
        bench.recorder.refusal = .failed
        let started = await capture.startRecording()
        XCTAssertFalse(started, "a failed start counts as started")
        XCTAssertEqual(bench.reporter.messages, [startFailed], "the failed start was not reported as such")
        XCTAssertFalse(capture.microphoneNeeded, "a failure that is not the microphone's raised the microphone alert")
    }

    // MARK: - The recorder is busy

    func testLogger_busy_raisesNeither() async {
        let capture = loggerCapture()
        let first = await start(capture)
        XCTAssertTrue(first, "the recording did not start")

        let whileRecording = await start(capture)
        XCTAssertFalse(whileRecording, "a second recording started over the running one")
        XCTAssertEqual(bench.recorder.phase, .recording, "the refused start stopped the running recording")
        assertNeither(capture.microphoneNeeded, "while recording")

        capture.stopRecording()
        XCTAssertEqual(bench.recorder.phase, .transcribing, "the recording is not being transcribed")
        let whileTranscribing = await start(capture)
        XCTAssertFalse(whileTranscribing, "a recording started while another was transcribed")
        assertNeither(capture.microphoneNeeded, "while transcribing")

        await bench.transcription.untilAsked()
        bench.transcription.release(nil)
        await capture.transcription?.value
    }

    func testFinishScreen_busy_raisesNeither() async throws {
        let capture = try finishCapture()
        let first = await capture.startRecording()
        XCTAssertTrue(first, "the recording did not start")

        let whileRecording = await capture.startRecording()
        XCTAssertFalse(whileRecording, "a second recording started over the running one")
        XCTAssertEqual(bench.recorder.phase, .recording, "the refused start stopped the running recording")
        assertNeither(capture.microphoneNeeded, "while recording")

        capture.stopRecording()
        XCTAssertEqual(bench.recorder.phase, .transcribing, "the recording is not being transcribed")
        let whileTranscribing = await capture.startRecording()
        XCTAssertFalse(whileTranscribing, "a recording started while another was transcribed")
        assertNeither(capture.microphoneNeeded, "while transcribing")

        await bench.transcription.untilAsked()
        bench.transcription.release(nil)
        await capture.transcription?.value
    }

    private func assertNeither(_ microphoneNeeded: Bool, _ when: String, file: StaticString = #filePath,
                               line: UInt = #line) {
        XCTAssertFalse(microphoneNeeded, "a busy recorder raised the microphone alert \(when)", file: file, line: line)
        XCTAssertEqual(bench.reporter.messages, [], "a busy recorder reported a message \(when)", file: file, line: line)
    }

    // MARK: - It works

    func testLogger_aStartThatWorks_takesTheStartMessageAway_andLeavesOthers() async {
        let capture = loggerCapture()
        bench.reporter.report(otherMessage)
        bench.recorder.refusal = .failed
        _ = await start(capture)
        XCTAssertEqual(bench.reporter.messages, [otherMessage, startFailed], "the failed start was not reported as such")

        bench.recorder.refusal = nil
        let started = await start(capture)
        XCTAssertTrue(started, "the recording did not start")
        XCTAssertEqual(bench.reporter.messages, [otherMessage], "a start that worked left its message, or took another's")
        XCTAssertFalse(capture.microphoneNeeded, "a start that worked raised the microphone alert")
        bench.recorder.cancel()
    }

    func testFinishScreen_aStartThatWorks_takesTheStartMessageAway_andLeavesOthers() async throws {
        let capture = try finishCapture()
        bench.reporter.report(otherMessage)
        bench.recorder.refusal = .failed
        _ = await capture.startRecording()
        XCTAssertEqual(bench.reporter.messages, [otherMessage, startFailed], "the failed start was not reported as such")

        bench.recorder.refusal = nil
        let started = await capture.startRecording()
        XCTAssertTrue(started, "the recording did not start")
        XCTAssertEqual(bench.reporter.messages, [otherMessage], "a start that worked left its message, or took another's")
        XCTAssertFalse(capture.microphoneNeeded, "a start that worked raised the microphone alert")
        bench.recorder.cancel()
    }

    // MARK: - The real recorder, through its seam

    /// The steps the real recorder took, in order.
    @MainActor private final class Steps {
        var taken: [String] = []
    }

    func testRealRecorder_microphoneRefused_saysSo_andOpensNothing() async {
        let steps = Steps()
        let recorder = VoiceNoteRecorder(
            requestMicrophone: { steps.taken.append("microphone"); return false },
            requestSpeechRecognition: { steps.taken.append("speech"); return true },
            openRecorder: { _ in steps.taken.append("open"); throw CaptureBench.InjectedFault() })

        let outcome = await recorder.startRecording(for: "a card")

        XCTAssertEqual(outcome, .microphoneNotAllowed, "a refused microphone is not named as the reason")
        XCTAssertEqual(steps.taken, ["microphone"], "the recorder went on without a microphone")
        XCTAssertEqual(recorder.phase, .idle, "the recorder is not idle after a refused start")
        XCTAssertNil(recorder.activeKey, "a card shows as recording after a refused start")
    }

    func testRealRecorder_openFails_isFailed_andIdle() async {
        let recorder = VoiceNoteRecorder(
            requestMicrophone: { true }, requestSpeechRecognition: { true },
            openRecorder: { _ in throw CaptureBench.InjectedFault() })

        let outcome = await recorder.startRecording(for: "a card")

        XCTAssertEqual(outcome, .failed, "a recorder that could not open is not a failed start")
        XCTAssertEqual(recorder.phase, .idle, "the recorder is not idle after a failed start")
        XCTAssertNil(recorder.activeKey, "a card shows as recording after a failed start")
    }

    /// A refused speech recognition never blocks the recording (VN7); a second start finds the recorder busy.
    func testRealRecorder_speechRefused_stillStarts_andASecondStartIsBusy() async {
        let url = sandbox.audio.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).m4a")
        let steps = Steps()
        let recorder = VoiceNoteRecorder(
            requestMicrophone: { steps.taken.append("microphone"); return true },
            requestSpeechRecognition: { steps.taken.append("speech"); return false },
            openRecorder: { _ in
                steps.taken.append("open")
                // Opened, never started: a unit test has no microphone.
                return try AVAudioRecorder(url: url, settings: [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                ])
            })

        let first = await recorder.startRecording(for: "a card")
        XCTAssertEqual(first, .started, "a refused speech recognition blocked the recording")
        XCTAssertEqual(steps.taken, ["microphone", "speech", "open"], "the steps of a start are not in their order")
        XCTAssertEqual(recorder.phase, .recording, "the recorder is not recording after a start")
        XCTAssertEqual(recorder.activeKey, "a card", "another card shows as recording")

        let second = await recorder.startRecording(for: "another card")
        XCTAssertEqual(second, .busy, "a start while recording is not refused as busy")
        XCTAssertEqual(steps.taken.count, 3, "a busy recorder asked for permissions again, or opened a second recorder")
        XCTAssertEqual(recorder.activeKey, "a card", "the refused start took the running recording's card")

        recorder.cancel()
        XCTAssertEqual(recorder.phase, .idle, "cancel() did not end the recording")
        XCTAssertNil(recorder.activeKey, "a card shows as recording after cancel()")
    }
}
