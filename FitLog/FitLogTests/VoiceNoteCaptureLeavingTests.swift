import XCTest
import SwiftData
import SwiftUI
@testable import FitLog

/// P29 — A RECORDING IN PROGRESS IS KEPT (docs/features/voice-notes.md "Recording in the logger", "The session note",
/// VN19). Leaving while it records is a Stop: the logger's Close, Finish, another exercise, going away and the
/// background; the finish screen's Save Workout and the background. Merely inactive leaves it recording. The finish
/// screen's Cancel and Discard drop it. "Stored" is always read through a fresh `ModelContext`.
/// PLANT: a leave that drops the recording, or an inactive app that stops it → RED.
@MainActor
final class VoiceNoteCaptureLeavingTests: XCTestCase {

    private let recordingFailed = "Couldn't save the recording — please try again"
    private let words = "slower on the last two"

    private let exerciseA = "bench_press"
    /// Not the exercise's default variation.
    private let keyA = "bench_press|angle=incline|equipment=dumbbell"
    private let exerciseB = "squat"
    private let sessionID = UUID()

    private var bench: CaptureBench!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        bench = try CaptureBench(sandbox: makeTestSandbox())
    }

    // MARK: - Fixture: both screens

    private func answer(_ transcription: Task<Void, Never>?, _ transcript: String?) async {
        bench.transcription.release(transcript)
        await transcription?.value
    }

    private func filesInTheFolder() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: bench.audio.path)
    }

    /// The temp file of the last start: is it on disk?
    private func lastTempExists(file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let temp = try XCTUnwrap(bench.recorder.lastTemp, "no recording ever began", file: file, line: line)
        return FileManager.default.fileExists(atPath: temp.path)
    }

    // MARK: - Fixture: the logger

    /// What the logger screen holds: each field's text and its note entities.
    @MainActor private final class StandInLogger {
        var texts: [String: String] = [:]
        private(set) var notes: [String: ExerciseNote] = [:]
        private(set) var questions = 0

        var screen: VoiceNoteCapture.Screen {
            VoiceNoteCapture.Screen(
                fieldText: { self.texts[$0] },
                showText: { self.texts[$0] = $1 },
                takeNote: { self.notes[$0] = $1 },
                askToReplace: { _ in self.questions += 1 })
        }
    }

    /// One way to leave the logger.
    private struct Leave {
        let name: String
        let run: @MainActor (VoiceNoteCapture) -> Void
    }

    /// Every event that stops and keeps a running recording.
    private var leaves: [Leave] {
        let other = exerciseB
        return [
            Leave(name: "Close or going away") { $0.loggerWentAway() },
            Leave(name: "Finish") { $0.finishScreenOpens() },
            Leave(name: "another exercise") { $0.loggerShows(exerciseID: other) },
            Leave(name: "the background") { $0.appMoved(to: .background) },
        ]
    }

    private var cardA: VoiceNoteCapture.Card {
        VoiceNoteCapture.Card(sessionID: sessionID, exerciseID: exerciseA, variationKey: keyA)
    }

    /// A capture whose logger is on screen, showing exercise A.
    private func makeCapture(showing logger: StandInLogger) -> VoiceNoteCapture {
        let capture = bench.loggerCapture()
        capture.loggerAppeared(sessionID: sessionID, exerciseID: exerciseA, screen: logger.screen)
        return capture
    }

    /// A capture that is recording on A's card.
    private func recordingCapture(showing logger: StandInLogger, file: StaticString = #filePath,
                                  line: UInt = #line) async -> VoiceNoteCapture {
        let capture = makeCapture(showing: logger)
        let started = await capture.startRecording(on: cardA, in: bench.context)
        XCTAssertTrue(started, "the recording did not start", file: file, line: line)
        XCTAssertEqual(bench.recorder.phase, .recording, "the recorder is not recording", file: file, line: line)
        return capture
    }

    /// KEPT, as after a Stop. Called right after the synchronous leave, before any transcription can have answered.
    private func assertKept(file: StaticString = #filePath, line: UInt = #line) throws {
        let notes = try bench.storedNotes()
        XCTAssertEqual(notes.count, 1, "the store does not hold exactly one note: the recording was dropped or doubled",
                       file: file, line: line)
        let note = try XCTUnwrap(notes.first, "the running recording was dropped", file: file, line: line)
        XCTAssertEqual(note.exerciseID, exerciseA, "the recording is on another exercise", file: file, line: line)
        XCTAssertEqual(note.variationKey, keyA, "the recording is on another variation", file: file, line: line)
        XCTAssertEqual(note.audioPath, "\(note.id.uuidString).m4a", "the note does not name its own recording",
                       file: file, line: line)
        XCTAssertEqual(note.durationSec, bench.recorder.duration, "the note has not the recording's duration",
                       file: file, line: line)
        XCTAssertEqual(bench.recording("\(note.id.uuidString).m4a"), bench.recorder.bytes,
                       "the recorded bytes are not in the folder", file: file, line: line)
        XCTAssertNotEqual(bench.recorder.phase, .recording, "the recorder still records", file: file, line: line)
        XCTAssertEqual(bench.reporter.messages, [], "a kept recording reported a failure", file: file, line: line)
    }

    /// Waits until the transcription is asked: once, for the STORED file of the one note.
    private func assertTheStoredFileIsTranscribed(file: StaticString = #filePath, line: UInt = #line) async throws {
        await bench.transcription.untilAsked(file: file, line: line)
        let audioPath = try XCTUnwrap(try bench.storedNotes().first?.audioPath, "no note has a recording",
                                      file: file, line: line)
        XCTAssertEqual(bench.transcription.asked, [bench.audio.appendingPathComponent(audioPath)],
                       "not exactly the STORED file was transcribed", file: file, line: line)
    }

    private func assertStoredText(_ text: String, _ message: String, file: StaticString = #filePath,
                                  line: UInt = #line) throws {
        XCTAssertEqual(try bench.storedNotes().map(\.text), [text], message, file: file, line: line)
    }

    // MARK: - The logger: kept

    func testLogger_closeOrGoingAway_keepsTheRunningRecording() async throws {
        let logger = StandInLogger()
        let capture = await recordingCapture(showing: logger)

        capture.loggerWentAway()   // synchronous: the recording is kept before anything else can run

        try assertKept()
        XCTAssertNotNil(logger.notes[keyA], "the logger was released before the recording was kept")
        capture.loggerWentAway()   // Close, and then the view disappears
        try assertKept()
        try await assertTheStoredFileIsTranscribed()

        await answer(capture.transcription, words)
        try assertStoredText(words, "the transcript was lost after the logger closed")
        XCTAssertNil(logger.texts[keyA], "a closed logger's field was filled")
    }

    func testLogger_finish_keepsTheRunningRecording() async throws {
        let logger = StandInLogger()
        let capture = await recordingCapture(showing: logger)

        capture.finishScreenOpens()

        try assertKept()
        try await assertTheStoredFileIsTranscribed()
        await answer(capture.transcription, words)
        XCTAssertEqual(logger.texts[keyA], words, "the logger under the finish screen did not get the transcript")
        try assertStoredText(words, "the transcript is not stored")
    }

    func testLogger_anotherExercise_keepsTheRunningRecording_onItsOwnExercise() async throws {
        let logger = StandInLogger()
        let capture = await recordingCapture(showing: logger)

        capture.loggerShows(exerciseID: exerciseB)

        try assertKept()   // exactly one note, and it is A's: B has none
        try await assertTheStoredFileIsTranscribed()
        await answer(capture.transcription, words)
        try assertStoredText(words, "the transcript was lost after the exercise switch")
        XCTAssertEqual(try bench.storedNotes().map(\.exerciseID), [exerciseA], "the transcript moved to another exercise")
        XCTAssertNil(logger.texts[keyA], "a field of an exercise that is not shown was filled")
    }

    func testLogger_background_keepsTheRunningRecording() async throws {
        let logger = StandInLogger()
        let capture = await recordingCapture(showing: logger)

        capture.appMoved(to: .background)

        try assertKept()
        try await assertTheStoredFileIsTranscribed()
        await answer(capture.transcription, words)
        XCTAssertEqual(logger.texts[keyA], words, "the logger still shown did not get the transcript")
    }

    // MARK: - The logger: runs on

    func testLogger_sameExerciseAgain_leavesItRecording() async throws {
        let capture = await recordingCapture(showing: StandInLogger())

        capture.loggerShows(exerciseID: exerciseA)

        try await assertStillRecording_andAStopKeepsIt(capture, after: "the same exercise picked again")
    }

    func testLogger_inactive_leavesItRecording() async throws {
        let capture = await recordingCapture(showing: StandInLogger())

        capture.appMoved(to: .inactive)
        XCTAssertEqual(bench.recorder.phase, .recording, "an inactive app stopped the recording")
        capture.appMoved(to: .active)

        try await assertStillRecording_andAStopKeepsIt(capture, after: "inactive, then active")
    }

    private func assertStillRecording_andAStopKeepsIt(_ capture: VoiceNoteCapture, after event: String,
                                                      file: StaticString = #filePath, line: UInt = #line) async throws {
        XCTAssertEqual(bench.recorder.phase, .recording, "the recording was stopped: \(event)", file: file, line: line)
        XCTAssertEqual(try bench.storedNotes().count, 0, "a note was stored: \(event)", file: file, line: line)
        XCTAssertTrue(try lastTempExists(file: file, line: line), "the running recording's file is gone: \(event)",
                      file: file, line: line)
        capture.stopRecording()
        try assertKept(file: file, line: line)
        await bench.transcription.untilAsked(file: file, line: line)
        await answer(capture.transcription, nil)
    }

    // MARK: - The logger: nothing to keep, or it can't be kept

    func testLogger_leavingWithoutARecording_doesNothing() async throws {
        for leave in leaves {
            let capture = makeCapture(showing: StandInLogger())
            leave.run(capture)
            XCTAssertEqual(try bench.storedNotes().count, 0, "a note was made without a recording: \(leave.name)")
            XCTAssertEqual(bench.reporter.messages, [], "a message without a recording: \(leave.name)")
            XCTAssertNil(capture.transcription, "a transcription without a recording: \(leave.name)")
            XCTAssertEqual(bench.recorder.phase, .idle, "the recorder is not idle: \(leave.name)")
        }
        XCTAssertEqual(bench.transcription.asked, [], "something was transcribed without a recording")
    }

    func testLogger_leaving_whenTheFileCantBeStored_saysSo() async throws {
        bench.storeFails = true
        for leave in leaves {
            bench.reporter.clear()
            let capture = await recordingCapture(showing: StandInLogger())
            leave.run(capture)
            XCTAssertEqual(bench.reporter.messages, [recordingFailed],
                           "the recording that was not kept was not reported as such: \(leave.name)")
            XCTAssertEqual(try bench.storedNotes().count, 0, "a note without its recording is stored: \(leave.name)")
            XCTAssertNil(capture.transcription, "a recording that is not stored is transcribed: \(leave.name)")
            XCTAssertEqual(bench.recorder.phase, .idle, "the recorder is not idle after the failure: \(leave.name)")
        }
    }

    /// The user left while the start was still asking for the permissions.
    /// PLANT: a recorder left running after its logger had gone → RED.
    func testLogger_aStartThatFinishesAfterTheLoggerLeft_recordsNothing() async throws {
        let other = exerciseB
        let early = [
            Leave(name: "the logger went away") { $0.loggerWentAway() },
            Leave(name: "another exercise") { $0.loggerShows(exerciseID: other) },
        ]
        for leave in early {
            let capture = makeCapture(showing: StandInLogger())
            bench.recorder.onStart = { leave.run(capture) }

            let started = await capture.startRecording(on: cardA, in: bench.context)

            bench.recorder.onStart = nil
            XCTAssertFalse(started, "a recording counts as started on a card that is gone: \(leave.name)")
            XCTAssertEqual(bench.recorder.phase, .idle, "the recorder runs on unseen: \(leave.name)")
            XCTAssertFalse(try lastTempExists(), "the dropped start left its temp file: \(leave.name)")
            capture.stopRecording()
            XCTAssertEqual(try bench.storedNotes().count, 0, "the dropped start made a note: \(leave.name)")
            XCTAssertEqual(bench.reporter.messages, [], "the dropped start reported a failure: \(leave.name)")
        }
    }

    // MARK: - Fixture: the finish screen

    /// What the finish screen holds: the note field's text.
    @MainActor private final class StandInFinishScreen {
        var note = ""
        private(set) var questions: [String] = []

        var screen: VoiceNoteSessionCapture.Screen {
            VoiceNoteSessionCapture.Screen(
                noteText: { self.note },
                showText: { self.note = $0 },
                askToReplace: { self.questions.append($0) })
        }
    }

    private func storedActiveWorkout() throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-11-24")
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
        XCTAssertEqual(bench.recorder.phase, .recording, "the recorder is not recording", file: file, line: line)
    }

    private func executor(saveSessionWrite: (() throws -> Void)? = nil) -> WriteCommandExecutor {
        WriteCommandExecutor(context: bench.context, audioDirectoryOverride: bench.audio,
                             saveSessionWrite: saveSessionWrite)
    }

    /// Save Workout as the finish screen does it: take the recording, finish, and only then `saved()`; the screen
    /// disappears after it.
    private func saveWorkout(_ session: WorkoutSession, _ finish: StandInFinishScreen,
                             _ capture: VoiceNoteSessionCapture) throws {
        let recording = capture.recordingToSave()
        try executor().finishSession(session, note: finish.note.isEmpty ? nil : finish.note,
                                     audioPath: recording.filename, durationSec: recording.durationSec, origin: .userUI)
        capture.saved()
        capture.wentAway()
    }

    private func stored(_ session: WorkoutSession, file: StaticString = #filePath,
                        line: UInt = #line) throws -> CaptureBench.StoredWorkout {
        try XCTUnwrap(try bench.storedWorkout(session.id), "the workout is not in the store", file: file, line: line)
    }

    // MARK: - The finish screen: Save Workout

    func testFinishScreen_saveWorkout_savesTheRunningRecording() async throws {
        let session = try storedActiveWorkout()
        let filename = "\(session.id.uuidString).m4a"
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await start(capture)

        try saveWorkout(session, finish, capture)

        let saved = try stored(session)
        XCTAssertEqual(saved.status, "finished", "the workout is not finished")
        XCTAssertEqual(saved.audioPath, filename, "the workout was saved without the running recording")
        XCTAssertEqual(saved.durationSec, bench.recorder.duration, "the workout was saved without the duration")
        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "the recorded bytes are not in the folder")
        XCTAssertEqual(bench.reporter.messages, [], "a kept recording reported a failure")

        await bench.transcription.untilAsked()
        await answer(capture.transcription, words)
        XCTAssertEqual(try stored(session).note, words, "the transcript was lost after Save Workout")
        XCTAssertEqual(try stored(session).audioPath, filename, "the transcript's save lost the recording")
    }

    func testFinishScreen_aFailedSaveWorkout_keepsTheRecordingForTheSecondTry() async throws {
        let session = try storedActiveWorkout()
        let filename = "\(session.id.uuidString).m4a"
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await start(capture)

        let first = capture.recordingToSave()
        let failing = executor(saveSessionWrite: { throw CaptureBench.InjectedFault() })
        XCTAssertThrowsError(try failing.finishSession(session, note: nil, audioPath: first.filename,
                                                       durationSec: first.durationSec, origin: .userUI),
                             "the injected save did not fail")
        XCTAssertNil(try stored(session).audioPath, "the failed save stored the recording on the workout")

        let second = capture.recordingToSave()
        XCTAssertEqual(first.filename, filename, "the first try did not get the running recording")
        XCTAssertEqual(second.filename, first.filename, "the second try lost the recording")
        XCTAssertEqual(second.durationSec, first.durationSec, "the second try lost the duration")

        try saveWorkout(session, finish, capture)
        let saved = try stored(session)
        XCTAssertEqual(saved.status, "finished", "the second try did not finish the workout")
        XCTAssertEqual(saved.audioPath, filename, "the second try saved the workout without the recording")
        XCTAssertEqual(saved.durationSec, bench.recorder.duration, "the second try saved it without the duration")
        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "the recorded bytes are not in the folder")
        await bench.transcription.untilAsked()
        XCTAssertEqual(bench.transcription.asked.count, 1, "the recording was transcribed more than once")
        await answer(capture.transcription, nil)
    }

    func testFinishScreen_saveWorkout_withoutARecording_returnsWhatIsHeld() async throws {
        let session = try storedActiveWorkout()
        let capture = makeCapture(of: session, StandInFinishScreen())

        let none = capture.recordingToSave()
        XCTAssertNil(none.filename, "a recording is saved although there is none")
        XCTAssertNil(none.durationSec, "a duration is saved although there is no recording")
        XCTAssertEqual(try filesInTheFolder(), [], "a file was stored although there is no recording")

        await start(capture)
        capture.stopRecording()
        await bench.transcription.untilAsked()
        await answer(capture.transcription, nil)
        let held = capture.recordingToSave()
        XCTAssertEqual(held.filename, "\(session.id.uuidString).m4a", "the stored take's name is not returned")
        XCTAssertEqual(held.durationSec, bench.recorder.duration, "the stored take's duration is not returned")
        XCTAssertEqual(bench.transcription.asked.count, 1, "taking the held recording transcribed it again")
    }

    // MARK: - The finish screen: the background, and merely inactive

    func testFinishScreen_background_keepsTheRunningRecording() async throws {
        let session = try storedActiveWorkout()
        let filename = "\(session.id.uuidString).m4a"
        let finish = StandInFinishScreen()
        let capture = makeCapture(of: session, finish)
        await start(capture)

        capture.appMoved(to: .background)   // synchronous: everything below holds before anything else can run

        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "the background dropped the recording")
        XCTAssertEqual(capture.sessionAudioFilename, filename, "the capture does not hold the recording's name")
        XCTAssertEqual(capture.sessionAudioDuration, bench.recorder.duration, "the capture does not hold its duration")
        XCTAssertNotEqual(bench.recorder.phase, .recording, "the recorder still records in the background")
        XCTAssertNil(session.audioPath, "the workout was written before Save Workout")
        XCTAssertNil(try stored(session).audioPath, "the recording was stored on the workout before Save Workout")
        XCTAssertEqual(bench.reporter.messages, [], "a kept recording reported a failure")

        await bench.transcription.untilAsked()
        await answer(capture.transcription, words)
        XCTAssertEqual(finish.note, words, "the open field did not get the transcript")
    }

    func testFinishScreen_inactive_leavesItRecording() async throws {
        let session = try storedActiveWorkout()
        let capture = makeCapture(of: session, StandInFinishScreen())
        await start(capture)

        capture.appMoved(to: .inactive)
        XCTAssertEqual(bench.recorder.phase, .recording, "an inactive app stopped the recording")
        capture.appMoved(to: .active)

        XCTAssertEqual(bench.recorder.phase, .recording, "the recording was stopped on the way back to active")
        XCTAssertNil(capture.sessionAudioFilename, "a recording that is still running is held for Save Workout")
        XCTAssertEqual(try filesInTheFolder(), [], "a recording that is still running was stored")
        XCTAssertTrue(try lastTempExists(), "the running recording's file is gone")

        capture.stopRecording()
        XCTAssertEqual(bench.recording("\(session.id.uuidString).m4a"), bench.recorder.bytes,
                       "the Stop afterwards did not store the recording")
        await bench.transcription.untilAsked()
        await answer(capture.transcription, nil)
    }

    // MARK: - The finish screen: dropped

    func testFinishScreen_cancel_dropsTheRunningRecording() async throws {
        let session = try storedActiveWorkout()
        let capture = makeCapture(of: session, StandInFinishScreen())
        await start(capture)

        capture.wentAway()

        XCTAssertEqual(bench.recorder.phase, .idle, "the recorder runs on behind the cancelled finish screen")
        XCTAssertFalse(try lastTempExists(), "the dropped recording left its temp file")
        XCTAssertEqual(try filesInTheFolder(), [], "the dropped recording was stored")
        XCTAssertNil(try stored(session).audioPath, "Cancel stored a recording on the workout")
        XCTAssertNil(try stored(session).durationSec, "Cancel stored a duration on the workout")
        XCTAssertNil(capture.transcription, "the dropped recording is transcribed")
        XCTAssertEqual(bench.transcription.asked, [], "the dropped recording was transcribed")
        XCTAssertEqual(bench.reporter.messages, [], "a recording dropped by Cancel reported a failure")
    }

    /// One take is stored, a re-record is running; Discard removes both.
    func testFinishScreen_discard_dropsTheRunningRecording() async throws {
        let session = try storedActiveWorkout()
        let id = session.id
        let capture = makeCapture(of: session, StandInFinishScreen())
        await start(capture)
        capture.stopRecording()
        await bench.transcription.untilAsked()
        await answer(capture.transcription, nil)
        XCTAssertEqual(try filesInTheFolder(), ["\(id.uuidString).m4a"], "the first take is not stored")
        await start(capture)

        try executor().deleteSession(session, origin: .userUI)   // as the sheet does it: the delete first
        capture.wentAway()

        XCTAssertNil(try bench.storedWorkout(id), "the discarded workout is still stored")
        XCTAssertEqual(try filesInTheFolder(), [], "the discarded workout left a recording")
        XCTAssertFalse(try lastTempExists(), "the dropped re-record left its temp file")
        XCTAssertEqual(bench.recorder.phase, .idle, "the recorder runs on behind the discarded workout")
        XCTAssertEqual(bench.transcription.asked.count, 1, "the dropped re-record was transcribed")
        XCTAssertEqual(bench.reporter.messages, [], "a recording dropped by Discard reported a failure")
    }

    func testFinishScreen_aStartThatFinishesAfterTheScreenLeft_recordsNothing() async throws {
        let session = try storedActiveWorkout()
        // `wentAway()` cancels the recorder itself, here already started. `saved()` does not, so there only the
        // capture's own check after the start can stop it.
        let goodbyes: [(name: String, run: @MainActor (VoiceNoteSessionCapture) -> Void)] = [
            ("the screen went away", { $0.wentAway() }),
            ("the screen had saved", { $0.saved() }),
        ]
        for goodbye in goodbyes {
            let capture = makeCapture(of: session, StandInFinishScreen())
            bench.recorder.onStart = { goodbye.run(capture) }

            let started = await capture.startRecording()

            bench.recorder.onStart = nil
            XCTAssertFalse(started, "a recording counts as started on a screen that is gone: \(goodbye.name)")
            XCTAssertEqual(bench.recorder.phase, .idle, "the recorder runs on unseen: \(goodbye.name)")
            XCTAssertFalse(try lastTempExists(), "the dropped start left its temp file: \(goodbye.name)")
            XCTAssertEqual(try filesInTheFolder(), [], "the dropped start was stored: \(goodbye.name)")
            XCTAssertNil(capture.recordingToSave().filename, "the dropped start is held for Save: \(goodbye.name)")
            XCTAssertNil(try stored(session).audioPath, "the dropped start is on the workout: \(goodbye.name)")
            XCTAssertEqual(bench.reporter.messages, [], "the dropped start reported a failure: \(goodbye.name)")
        }
    }
}
