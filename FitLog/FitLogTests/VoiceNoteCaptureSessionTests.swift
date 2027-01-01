import XCTest
import SwiftData
@testable import FitLog

/// THE FINISH SCREEN'S VOICE-NOTE CAPTURE (`VoiceNoteSessionCapture`, docs/features/voice-notes.md "The session note",
/// VN17): the recording is stored at Stop and held for Save, before any transcription (P25); its text goes into the
/// field while the screen is open, after a saved Save into a note that is still empty, and nowhere after Cancel (P27);
/// a recording that can't be stored changes nothing (P28). "Stored" is always read through a fresh `ModelContext`.
@MainActor
final class VoiceNoteCaptureSessionTests: XCTestCase {

    private let recordingFailed = "Couldn't save the recording — please try again"
    private let textFailed = "Couldn't save the note — please try again"
    private let words = "a steady session"

    private var bench: CaptureBench!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        bench = try CaptureBench(sandbox: makeTestSandbox())
    }

    // MARK: - Fixture

    /// What the finish screen holds: the note field's text and the questions it was asked to raise.
    @MainActor private final class StandInFinishScreen {
        var note: String
        private(set) var questions: [String] = []

        init(note: String = "") { self.note = note }

        var screen: VoiceNoteSessionCapture.Screen {
            VoiceNoteSessionCapture.Screen(
                noteText: { self.note },
                showText: { self.note = $0 },
                askToReplace: { self.questions.append($0) })
        }
    }

    private func storedActiveWorkout() throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-11-22")
        bench.context.insert(session)
        try bench.context.save()
        return session
    }

    private func makeCapture(of session: WorkoutSession, _ finish: StandInFinishScreen) -> VoiceNoteSessionCapture {
        let capture = bench.sessionCapture()
        capture.opened(session, in: bench.context, screen: finish.screen)
        return capture
    }

    private func start(_ capture: VoiceNoteSessionCapture, file: StaticString = #filePath, line: UInt = #line) async {
        let started = await capture.startRecording()
        XCTAssertTrue(started, "the recording did not start", file: file, line: line)
    }

    /// Record, Stop, and wait until the transcription is asked and held.
    private func record(_ capture: VoiceNoteSessionCapture, file: StaticString = #filePath, line: UInt = #line) async {
        await start(capture, file: file, line: line)
        capture.stopRecording()
        await bench.transcription.untilAsked(file: file, line: line)
    }

    private func answer(_ capture: VoiceNoteSessionCapture, _ transcript: String?) async {
        bench.transcription.release(transcript)
        await capture.transcription?.value
    }

    /// Save Workout as the finish screen does it: the finish, and only then `saved()`; the screen disappears after it.
    private func saveWorkout(_ session: WorkoutSession, _ finish: StandInFinishScreen,
                             _ capture: VoiceNoteSessionCapture) throws {
        try WriteCommandExecutor(context: bench.context, audioDirectoryOverride: bench.audio).finishSession(
            session, note: finish.note.isEmpty ? nil : finish.note, audioPath: capture.sessionAudioFilename,
            durationSec: capture.sessionAudioDuration, origin: .userUI)
        capture.saved()
        capture.wentAway()
    }

    private func stored(_ session: WorkoutSession, file: StaticString = #filePath,
                        line: UInt = #line) throws -> CaptureBench.StoredWorkout {
        try XCTUnwrap(try bench.storedWorkout(session.id), "the workout is not in the store", file: file, line: line)
    }

    // MARK: - P25 — stored before the transcription

    /// PLANT: a capture that holds the recording only after the transcription answered → RED.
    func testStop_storesTheFileAndHoldsIt_beforeTheTranscriptionAnswers() async throws {
        let bench = self.bench!
        let session = try storedActiveWorkout()
        let filename = "\(session.id.uuidString).m4a"
        let capture = makeCapture(of: session, StandInFinishScreen())
        bench.transcription.onAsked = { url in
            XCTAssertEqual(try? Data(contentsOf: url), bench.recorder.bytes,
                           "the transcription was asked before the recording was in place")
            XCTAssertEqual(capture.sessionAudioFilename, filename,
                           "the transcription was asked before the capture held the recording")
        }
        await start(capture)

        capture.stopRecording()   // synchronous: everything below holds before anything else can run

        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "the recorded bytes are not in the folder")
        XCTAssertEqual(capture.sessionAudioFilename, filename, "the capture does not hold the recording's name")
        XCTAssertEqual(capture.sessionAudioDuration, bench.recorder.duration, "the capture does not hold its duration")
        XCTAssertNil(session.audioPath, "the workout was written before Save Workout")
        XCTAssertNil(try stored(session).audioPath, "the recording was stored on the workout before Save Workout")

        await bench.transcription.untilAsked()
        XCTAssertEqual(bench.transcription.asked, [bench.audio.appendingPathComponent(filename)],
                       "not the STORED file was transcribed")
        bench.recorder.cancel()   // what the sheet does when it goes away or the app leaves the foreground
        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "cancel() after Stop deleted the recording")
        XCTAssertEqual(bench.recorder.phase, .transcribing, "\"Transcribing…\" ended before the answer")

        await answer(capture, nil)
        XCTAssertEqual(bench.recorder.phase, .idle, "the answer did not end \"Transcribing…\"")
    }

    func testSaveWorkout_whileTranscribing_savesTheRecording() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await record(capture)

        try saveWorkout(session, finish, capture)

        let saved = try stored(session)
        XCTAssertEqual(saved.status, "finished", "the workout is not finished")
        XCTAssertEqual(saved.audioPath, "\(session.id.uuidString).m4a", "the workout was saved without its recording")
        XCTAssertEqual(saved.durationSec, bench.recorder.duration, "the workout was saved without the duration")
        await answer(capture, nil)
    }

    /// The values are filled from the workout when the screen opens.
    func testOpened_holdsTheWorkoutsOwnRecording() throws {
        let session = try storedActiveWorkout()
        session.audioPath = "\(session.id.uuidString).m4a"
        session.durationSec = 4
        let capture = makeCapture(of: session, StandInFinishScreen())
        XCTAssertEqual(capture.sessionAudioFilename, session.audioPath, "the workout's recording was not taken over")
        XCTAssertEqual(capture.sessionAudioDuration, 4, "the recording's duration was not taken over")
    }

    // MARK: - P27 — the screen is open

    func testOpen_emptyField_isFilled_andNothingIsStored() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen(note: " ")
        let capture = makeCapture(of: session, finish)
        await record(capture)
        await answer(capture, " \(words)\n")

        XCTAssertEqual(finish.note, words, "the field does not show the trimmed transcript")
        XCTAssertEqual(finish.questions, [], "an empty field raised the question")
        XCTAssertNil(try stored(session).note, "the transcript was stored before Save Workout")
    }

    /// PLANT: a transcript written over a field's text → RED.
    func testOpen_fieldWithText_raisesTheQuestion_andChangesNothing() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen(note: "typed")
        let capture = makeCapture(of: session, finish)
        await record(capture)
        await answer(capture, words)

        XCTAssertEqual(finish.note, "typed", "the field's text was changed without asking")
        XCTAssertEqual(finish.questions, [words], "the question was not raised with the transcript")
        XCTAssertNil(try stored(session).note, "something was stored before Save Workout")
    }

    /// A Save Workout that failed leaves the screen open: the field still gets the transcript.
    func testAfterAFailedSaveWorkout_theOpenFieldIsFilled() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await record(capture)
        let failing = WriteCommandExecutor(context: bench.context, audioDirectoryOverride: bench.audio,
                                           saveSessionWrite: { throw CaptureBench.InjectedFault() })
        XCTAssertThrowsError(try failing.finishSession(session, note: nil, audioPath: capture.sessionAudioFilename,
                                                       durationSec: capture.sessionAudioDuration, origin: .userUI),
                             "the injected save did not fail")
        await answer(capture, words)

        XCTAssertEqual(finish.note, words, "the open field did not get the transcript")
        XCTAssertNil(try stored(session).note, "the transcript was stored although the workout was not saved")
    }

    // MARK: - P27 — after Save Workout

    /// PLANT: a transcript lost because the screen is closed → RED.
    func testAfterSave_anEmptyNoteGetsTheTranscript_andKeepsTheRecording() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await record(capture)
        try saveWorkout(session, finish, capture)
        await answer(capture, words)

        let saved = try stored(session)
        XCTAssertEqual(saved.note, words, "the transcript was lost after Save Workout")
        XCTAssertEqual(saved.audioPath, "\(session.id.uuidString).m4a", "the transcript's save lost the recording")
        XCTAssertEqual(saved.durationSec, bench.recorder.duration, "the transcript's save lost the duration")
        XCTAssertEqual(saved.status, "finished", "the transcript's save changed the workout's status")
        XCTAssertEqual(finish.note, "", "the closed screen's field was filled")
    }

    /// PLANT: a late transcript written over the saved note → RED.
    func testAfterSave_aTypedNoteStays_andNothingIsAsked() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen(note: "typed")
        let capture = makeCapture(of: session, finish)
        await record(capture)
        try saveWorkout(session, finish, capture)
        await answer(capture, words)

        XCTAssertEqual(try stored(session).note, "typed", "a late transcript overwrote the typed note")
        XCTAssertEqual(finish.questions, [], "a question was raised after Save Workout")
    }

    func testAfterSave_transcriptSaveFails_saysSo_andLeavesTheNoteAsItWas() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await record(capture)
        try saveWorkout(session, finish, capture)
        bench.textSaveFails = true
        await answer(capture, words)

        XCTAssertEqual(bench.reporter.messages, [textFailed], "the failed text save was not reported as such")
        XCTAssertNil(session.note, "the unsaved transcript stayed in memory")
        try bench.laterSave()
        XCTAssertNil(try stored(session).note, "a later save stored the failed transcript")
        XCTAssertNotNil(try stored(session).audioPath, "the failed text save lost the recording")
    }

    func testAfterSave_workoutDeletedMeanwhile_theTranscriptIsDropped() async throws {
        let session = try storedActiveWorkout()
        let id = session.id
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await record(capture)
        try saveWorkout(session, finish, capture)
        bench.context.delete(session)
        try bench.context.save()
        await answer(capture, words)

        XCTAssertNil(try bench.storedWorkout(id), "a deleted workout came back")
        XCTAssertEqual(bench.reporter.messages, [], "a deleted workout's transcript was reported as a failure")
    }

    // MARK: - P27 — gone without a save

    func testGoneWithoutASave_theTranscriptIsDropped() async throws {
        let session = try storedActiveWorkout()
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await record(capture)
        capture.wentAway()
        await answer(capture, words)

        XCTAssertNil(session.note, "a cancelled finish screen wrote the transcript")
        XCTAssertNil(try stored(session).note, "a cancelled finish screen stored the transcript")
        XCTAssertNil(try stored(session).audioPath, "a cancelled finish screen stored the recording on the workout")
        XCTAssertEqual(finish.note, "", "a closed screen's field was filled")
        XCTAssertEqual(finish.questions, [], "a closed screen raised the question")
        XCTAssertEqual(bench.reporter.messages, [], "a dropped transcript was reported as a failure")
    }

    // MARK: - P28 — the recording can't be stored

    func testStoringTheFileFails_firstTake_nothingIsHeld() async throws {
        let session = try storedActiveWorkout()
        let capture = makeCapture(of: session, StandInFinishScreen())
        bench.storeFails = true
        await start(capture)
        capture.stopRecording()

        XCTAssertEqual(bench.reporter.messages, [recordingFailed], "the failed recording was not reported as such")
        XCTAssertNil(capture.sessionAudioFilename, "the capture holds a recording that is not stored")
        XCTAssertNil(capture.sessionAudioDuration, "the capture holds the duration of a recording that is not stored")
        XCTAssertNil(capture.transcription, "a transcription was started for a recording that is not stored")
        XCTAssertEqual(bench.transcription.asked, [], "a recording that is not stored was transcribed")
        XCTAssertEqual(bench.recorder.phase, .idle, "the recorder is not idle after the failure")
    }

    func testStoringTheFileFails_onAReRecord_theEarlierTakeStays() async throws {
        let session = try storedActiveWorkout()
        let filename = "\(session.id.uuidString).m4a"
        let capture = makeCapture(of: session, StandInFinishScreen())
        let firstTake = bench.recorder.bytes
        await record(capture)
        await answer(capture, nil)

        bench.storeFails = true
        bench.recorder.bytes = Data("a second invented recording".utf8)
        bench.recorder.duration = 20
        await start(capture)
        capture.stopRecording()

        XCTAssertEqual(bench.reporter.messages, [recordingFailed], "the failed re-record was not reported as such")
        XCTAssertEqual(capture.sessionAudioFilename, filename, "the earlier take's name was lost")
        XCTAssertEqual(capture.sessionAudioDuration, 7.5, "the earlier take's duration was changed")
        XCTAssertEqual(bench.recording(filename), firstTake, "the earlier take's file was changed")
        XCTAssertEqual(bench.transcription.asked.count, 1, "the failed re-record was transcribed")
        XCTAssertEqual(bench.recorder.phase, .idle, "the recorder is not idle after the failure")
    }
}
