import XCTest
import SwiftData
@testable import FitLog

/// THE LOGGER'S VOICE-NOTE CAPTURE (`VoiceNoteCapture`, docs/features/voice-notes.md "Recording in the logger"): a
/// recording is stored at Stop, before any transcription (P25); it stays with the exercise its Record was tapped on
/// (P26); its text goes into the field on screen or into the stored note, never over a text (P27); and a failed save
/// leaves no half-made note (P28). "Stored" is always read through a fresh `ModelContext` on the same container.
@MainActor
final class VoiceNoteCaptureLoggerTests: XCTestCase {

    private let recordingFailed = "Couldn't save the recording — please try again"
    private let textFailed = "Couldn't save the note — please try again"

    private let exerciseA = "bench_press"
    /// Not the exercise's default variation.
    private let keyA = "bench_press|angle=incline|equipment=dumbbell"
    private let exerciseB = "squat"
    private let sessionID = UUID()
    private let words = "elbows in on the way down"

    private var bench: CaptureBench!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        bench = try CaptureBench(sandbox: makeTestSandbox())
    }

    // MARK: - Fixture

    /// What the logger screen holds: each field's text, its note entities, and the questions it was asked to raise.
    @MainActor private final class StandInLogger {
        var texts: [String: String]
        private(set) var notes: [String: ExerciseNote] = [:]
        private(set) var questions: [VoiceNoteCapture.ReplaceQuestion] = []

        init(texts: [String: String] = [:]) { self.texts = texts }

        var screen: VoiceNoteCapture.Screen {
            VoiceNoteCapture.Screen(
                fieldText: { self.texts[$0] },
                showText: { self.texts[$0] = $1 },
                takeNote: { self.notes[$0] = $1 },
                askToReplace: { self.questions.append($0) })
        }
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

    private func startOnA(_ capture: VoiceNoteCapture, file: StaticString = #filePath, line: UInt = #line) async {
        let started = await capture.startRecording(on: cardA, in: bench.context)
        XCTAssertTrue(started, "the recording did not start", file: file, line: line)
    }

    /// Record on A's card, Stop, and wait until the transcription is asked and held.
    private func recordOnA(_ capture: VoiceNoteCapture, file: StaticString = #filePath, line: UInt = #line) async {
        await startOnA(capture, file: file, line: line)
        capture.stopRecording()
        await bench.transcription.untilAsked(file: file, line: line)
    }

    private func answer(_ capture: VoiceNoteCapture, _ transcript: String?) async {
        bench.transcription.release(transcript)
        await capture.transcription?.value
    }

    /// A stored note of A's card. With `audio`, its recording is in the folder with those bytes, 3 seconds long.
    private func storeNote(text: String, audio: Data? = nil) throws -> ExerciseNote {
        let note = ExerciseNote(sessionID: sessionID, exerciseID: exerciseA, variationKey: keyA, text: text)
        if let audio {
            note.audioPath = VoiceNoteStore.filename(for: note.id)
            note.durationSec = 3
            try audio.write(to: bench.audio.appendingPathComponent(VoiceNoteStore.filename(for: note.id)))
        }
        bench.context.insert(note)
        try bench.context.save()
        return note
    }

    private func onlyStoredNote(file: StaticString = #filePath, line: UInt = #line) throws -> CaptureBench.StoredNote {
        let notes = try bench.storedNotes()
        XCTAssertEqual(notes.count, 1, "the store does not hold exactly one note", file: file, line: line)
        return try XCTUnwrap(notes.first, "the store holds no note", file: file, line: line)
    }

    // MARK: - P25 — stored before the transcription

    /// PLANT: a capture that attaches the recording only after the transcription answered → RED.
    func testStop_storesTheFileAndTheNote_beforeTheTranscriptionAnswers() async throws {
        let bench = self.bench!
        let logger = StandInLogger()
        let capture = makeCapture(showing: logger)
        bench.transcription.onAsked = { url in
            XCTAssertEqual(try? Data(contentsOf: url), bench.recorder.bytes,
                           "the transcription was asked before the recording was in place")
            let stored = (try? bench.storedNotes()) ?? []
            XCTAssertEqual(stored.first?.audioPath, url.lastPathComponent,
                           "the transcription was asked before the note was stored with its recording")
        }
        await startOnA(capture)

        capture.stopRecording()   // synchronous: everything below holds before anything else can run

        let note = try onlyStoredNote()
        XCTAssertEqual(note.audioPath, "\(note.id.uuidString).m4a", "the stored note does not name its recording")
        XCTAssertEqual(note.durationSec, bench.recorder.duration, "the stored note has not the recording's duration")
        XCTAssertEqual(note.text, "", "a new voice note does not start with an empty text")
        let filename = try XCTUnwrap(note.audioPath)
        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "the recorded bytes are not in the folder")
        XCTAssertEqual(logger.notes[keyA]?.id, note.id, "the screen was not given the new note")

        await bench.transcription.untilAsked()
        XCTAssertEqual(bench.transcription.asked, [bench.audio.appendingPathComponent(filename)],
                       "not the STORED file was transcribed")

        bench.recorder.cancel()
        XCTAssertEqual(bench.recording(filename), bench.recorder.bytes, "cancel() after Stop deleted the recording")
        XCTAssertEqual(bench.recorder.phase, .transcribing, "\"Transcribing…\" ended before the answer")

        await answer(capture, words)
        XCTAssertEqual(bench.recorder.phase, .idle, "the answer did not end \"Transcribing…\"")
        XCTAssertEqual(bench.reporter.messages, [], "a saved recording reported a failure")
    }

    /// A re-record of a note that has a recording goes to the same note, over the old take.
    func testStop_onANoteWithARecording_replacesItsTake() async throws {
        let existing = try storeNote(text: "old words", audio: Data("the old take".utf8))
        let capture = makeCapture(showing: StandInLogger(texts: [keyA: "old words"]))

        await recordOnA(capture)

        let note = try onlyStoredNote()
        XCTAssertEqual(note.id, existing.id, "the re-record made another note")
        XCTAssertEqual(note.durationSec, bench.recorder.duration, "the note kept the old take's duration")
        XCTAssertEqual(note.text, "old words", "the re-record changed the note's text")
        XCTAssertEqual(bench.recording("\(existing.id.uuidString).m4a"), bench.recorder.bytes, "the old take is still there")
        await answer(capture, nil)
    }

    /// A note that is in the context and not yet saved is found, not doubled.
    func testStop_findsANoteThatIsNotSavedYet() async throws {
        let unsaved = ExerciseNote(sessionID: sessionID, exerciseID: exerciseA, variationKey: keyA, text: "typed")
        bench.context.insert(unsaved)
        let capture = makeCapture(showing: StandInLogger(texts: [keyA: "typed"]))

        await recordOnA(capture)

        XCTAssertEqual(try onlyStoredNote().id, unsaved.id, "the recording went to another note than the unsaved one")
        await answer(capture, nil)
    }

    // MARK: - P26 — the note keeps its exercise

    /// PLANT: the note made with the exercise shown at the end → RED.
    func testAnotherExerciseShownAfterStop_theNoteStaysWithItsOwn() async throws {
        let capture = makeCapture(showing: StandInLogger())
        await recordOnA(capture)
        capture.loggerShows(exerciseID: exerciseB)
        await answer(capture, words)
        try assertOnlyANoteOfA()
    }

    /// PLANT: the note made with the exercise shown at Stop → RED.
    func testAnotherExerciseShownBeforeStop_theNoteStaysWithItsOwn() async throws {
        let capture = makeCapture(showing: StandInLogger())
        await startOnA(capture)
        capture.loggerShows(exerciseID: exerciseB)
        capture.stopRecording()
        await bench.transcription.untilAsked()
        await answer(capture, words)
        try assertOnlyANoteOfA()
    }

    private func assertOnlyANoteOfA(file: StaticString = #filePath, line: UInt = #line) throws {
        let notes = try bench.storedNotes()
        let withAudio = notes.filter { $0.audioPath != nil }
        XCTAssertEqual(withAudio.count, 1, "not exactly one note has audio", file: file, line: line)
        XCTAssertEqual(withAudio.first?.exerciseID, exerciseA, "the recording moved to another exercise",
                       file: file, line: line)
        XCTAssertEqual(withAudio.first?.variationKey, keyA, "the recording moved to another variation",
                       file: file, line: line)
        XCTAssertFalse(notes.contains { $0.exerciseID == exerciseB }, "a note of the exercise shown later exists",
                       file: file, line: line)
    }

    /// A start the recorder refuses does not touch the card of the recording that is running.
    func testARefusedStart_leavesTheRunningRecordingsCardAlone() async throws {
        let capture = makeCapture(showing: StandInLogger())
        await startOnA(capture)

        let started = await capture.startRecording(
            on: VoiceNoteCapture.Card(sessionID: sessionID, exerciseID: exerciseB, variationKey: "squat"),
            in: bench.context)
        XCTAssertFalse(started, "a second recording started over the running one")

        capture.stopRecording()
        await bench.transcription.untilAsked()
        try assertOnlyANoteOfA()
        await answer(capture, nil)
    }

    // MARK: - P27 — where the text goes: still there

    func testStillThere_emptyField_getsTheTranscript_inTheFieldAndStored() async throws {
        let logger = StandInLogger(texts: [keyA: "  "])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        await answer(capture, " \(words)\n")

        XCTAssertEqual(logger.texts[keyA], words, "the field does not show the trimmed transcript")
        XCTAssertEqual(try onlyStoredNote().text, words, "the transcript is not stored")
        XCTAssertEqual(logger.questions.count, 0, "an empty field raised the question")
    }

    /// PLANT: a transcript written over a field's text → RED.
    func testStillThere_fieldWithText_raisesTheQuestion_andChangesNothing() async throws {
        let existing = try storeNote(text: "")
        let logger = StandInLogger(texts: [keyA: "typed, not saved yet"])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        await answer(capture, words)

        XCTAssertEqual(logger.texts[keyA], "typed, not saved yet", "the field's text was changed without asking")
        XCTAssertEqual(try onlyStoredNote().text, "", "the stored text was changed without asking")
        XCTAssertEqual(logger.questions.count, 1, "the question was not raised exactly once")
        XCTAssertEqual(logger.questions.first?.variationKey, keyA, "the question is about another card")
        XCTAssertEqual(logger.questions.first?.text, words, "the question does not carry the transcript")
        XCTAssertEqual(logger.questions.first?.noteID, existing.id, "the question is about another note")
    }

    /// The screen holds no text for the key yet (not loaded): the stored text counts.
    func testStillThere_fieldNotLoaded_theStoredTextCounts() async throws {
        _ = try storeNote(text: "stored words")
        let logger = StandInLogger()
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        await answer(capture, words)

        XCTAssertEqual(try onlyStoredNote().text, "stored words", "the stored text was overwritten")
        XCTAssertNil(logger.texts[keyA], "a field was filled although the note has a text")
        XCTAssertEqual(logger.questions.count, 1, "the question was not raised")
    }

    // MARK: - P27 — moved on

    /// PLANT: a transcript lost because its exercise is no longer shown → RED.
    func testMovedOn_toAnotherExercise_anEmptyStoredNoteGetsTheTranscript() async throws {
        let logger = StandInLogger()
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        capture.loggerShows(exerciseID: exerciseB)
        await answer(capture, words)

        XCTAssertEqual(try onlyStoredNote().text, words, "the transcript was lost")
        XCTAssertNil(logger.texts[keyA], "a field of an exercise that is not shown was filled")
        XCTAssertEqual(logger.questions.count, 0, "a question was raised after moving on")
    }

    func testMovedOn_loggerClosed_anEmptyStoredNoteGetsTheTranscript() async throws {
        let logger = StandInLogger(texts: [keyA: ""])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        capture.loggerWentAway()
        await answer(capture, words)

        XCTAssertEqual(try onlyStoredNote().text, words, "the transcript was lost")
        XCTAssertEqual(logger.texts[keyA], "", "a closed logger's field was filled")
        XCTAssertEqual(logger.questions.count, 0, "a closed logger raised a question")
    }

    /// PLANT: a late transcript written over a stored text → RED.
    func testMovedOn_toAnotherExercise_aStoredTextStays_andNothingIsAsked() async throws {
        try await assertStoredTextStays { $0.loggerShows(exerciseID: self.exerciseB) }
    }

    func testMovedOn_loggerClosed_aStoredTextStays_andNothingIsAsked() async throws {
        try await assertStoredTextStays { $0.loggerWentAway() }
    }

    private func assertStoredTextStays(after moveOn: @MainActor (VoiceNoteCapture) -> Void) async throws {
        _ = try storeNote(text: "typed earlier")
        let logger = StandInLogger(texts: [keyA: "typed earlier"])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        moveOn(capture)
        await answer(capture, words)

        let note = try onlyStoredNote()
        XCTAssertEqual(note.text, "typed earlier", "a late transcript overwrote the note's text")
        XCTAssertNotNil(note.audioPath, "the recording was lost")
        XCTAssertEqual(logger.questions.count, 0, "a question was raised after moving on")
    }

    /// Coming back: a logger that disappeared and appeared again is on screen again.
    func testLoggerThatCameBack_getsTheTranscriptInItsField() async throws {
        let logger = StandInLogger(texts: [keyA: ""])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        capture.loggerWentAway()
        capture.loggerAppeared(sessionID: sessionID, exerciseID: exerciseA, screen: logger.screen)
        await answer(capture, words)

        XCTAssertEqual(logger.texts[keyA], words, "the logger that came back did not get the transcript")
    }

    /// Going away releases the closures, and with them the screen.
    func testGoingAway_releasesTheScreen() {
        let capture = bench.loggerCapture()
        weak var released: StandInLogger?
        do {
            let logger = StandInLogger()
            released = logger
            capture.loggerAppeared(sessionID: sessionID, exerciseID: exerciseA, screen: logger.screen)
            capture.loggerWentAway()
        }
        XCTAssertNil(released, "the capture still holds the screen of a logger that went away")
    }

    // MARK: - P27 — a reopened logger

    /// The logger is closed and opened again on the same exercise before the transcript arrives. The new one appears
    /// before the old one has disappeared, and that late goodbye must not take it off screen.
    /// PLANT: a transcript written to the store only → the new logger's empty field would be saved over it → RED.
    func testReopenedLogger_emptyField_getsTheTranscript() async throws {
        let first = makeCapture(showing: StandInLogger(texts: [keyA: ""]))
        await recordOnA(first)
        let reopened = StandInLogger(texts: [keyA: ""])
        let second = makeCapture(showing: reopened)
        first.loggerWentAway()
        await answer(first, words)

        XCTAssertEqual(reopened.texts[keyA], words, "the reopened logger's field stayed empty")
        XCTAssertEqual(try onlyStoredNote().text, words, "the transcript is not stored")
        XCTAssertNotNil(reopened.notes[keyA], "the reopened logger was not given the note")
        withExtendedLifetime(second) {}
    }

    func testReopenedLogger_fieldWithText_raisesTheQuestionThere_andChangesNothing() async throws {
        let closed = StandInLogger(texts: [keyA: ""])
        let first = makeCapture(showing: closed)
        await recordOnA(first)
        first.loggerWentAway()
        let reopened = StandInLogger(texts: [keyA: "typed after reopening"])
        let second = makeCapture(showing: reopened)
        await answer(first, words)

        XCTAssertEqual(reopened.questions.count, 1, "the reopened logger did not raise the question")
        XCTAssertEqual(reopened.questions.first?.text, words, "the question does not carry the transcript")
        XCTAssertEqual(reopened.texts[keyA], "typed after reopening", "the field's text was changed without asking")
        XCTAssertEqual(try onlyStoredNote().text, "", "the stored text was changed without asking")
        XCTAssertEqual(closed.questions.count, 0, "the closed logger raised the question")
        withExtendedLifetime(second) {}
    }

    // MARK: - P27 — no transcript, no note

    func testNoTranscript_nil_keepsAudioAndText() async throws { try await assertNothingMoreHappens(nil) }
    func testNoTranscript_spacesOnly_keepsAudioAndText() async throws { try await assertNothingMoreHappens(" \n ") }

    private func assertNothingMoreHappens(_ transcript: String?) async throws {
        _ = try storeNote(text: "typed earlier")
        let logger = StandInLogger(texts: [keyA: "typed earlier"])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        await answer(capture, transcript)

        let note = try onlyStoredNote()
        XCTAssertNotNil(note.audioPath, "the recording was lost with the transcript")
        XCTAssertEqual(note.text, "typed earlier", "the note's text was changed without a transcript")
        XCTAssertEqual(logger.texts[keyA], "typed earlier", "the field was changed without a transcript")
        XCTAssertEqual(logger.questions.count, 0, "a question was raised without a transcript")
        XCTAssertEqual(bench.recorder.phase, .idle, "\"Transcribing…\" stays although there is no transcript")
        XCTAssertEqual(bench.reporter.messages, [], "a missing transcript was reported as a failure")
    }

    func testNoteDeletedMeanwhile_theTranscriptIsDropped_silently() async throws {
        let logger = StandInLogger(texts: [keyA: ""])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        for note in try bench.context.fetch(FetchDescriptor<ExerciseNote>()) { bench.context.delete(note) }
        try bench.context.save()
        await answer(capture, words)

        XCTAssertEqual(try bench.storedNotes().count, 0, "a deleted note came back")
        XCTAssertEqual(logger.texts[keyA], "", "the field shows the transcript of a deleted note")
        XCTAssertEqual(logger.questions.count, 0, "a question was raised about a deleted note")
        XCTAssertEqual(bench.reporter.messages, [], "a deleted note's transcript was reported as a failure")
    }

    // MARK: - P27 — a failing text save, and Replace

    func testTranscriptSaveFails_saysSo_andLeavesTheTextAsItWas() async throws {
        let logger = StandInLogger(texts: [keyA: ""])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        bench.textSaveFails = true
        await answer(capture, words)

        XCTAssertEqual(bench.reporter.messages, [textFailed], "the failed text save was not reported as such")
        XCTAssertEqual(logger.texts[keyA], "", "the field shows a transcript that is not saved")
        XCTAssertEqual(logger.notes[keyA]?.text, "", "the unsaved transcript stayed in memory")
        XCTAssertEqual(try onlyStoredNote().text, "", "the failed transcript was stored")
        try bench.laterSave()
        XCTAssertEqual(try onlyStoredNote().text, "", "a later save stored the failed transcript")
        XCTAssertNotNil(try onlyStoredNote().audioPath, "the failed text save lost the recording")
    }

    func testReplace_writesAndSaves_andTakesTheMessageAway() async throws {
        let (logger, capture, question) = try await raisedQuestion()
        bench.reporter.report(FailureText.noteSave)

        capture.replaceText(question, in: bench.context)

        XCTAssertEqual(logger.texts[keyA], words, "the field does not show the replacement")
        XCTAssertEqual(try onlyStoredNote().text, words, "the replacement is not stored")
        XCTAssertEqual(bench.reporter.messages, [], "a saved replacement left the failure message")
    }

    func testReplace_saveFails_putsTheOldTextBack() async throws {
        let (logger, capture, question) = try await raisedQuestion()
        bench.textSaveFails = true

        capture.replaceText(question, in: bench.context)

        XCTAssertEqual(bench.reporter.messages, [textFailed], "the failed replacement was not reported as such")
        XCTAssertEqual(logger.texts[keyA], "typed earlier", "the field shows a replacement that is not saved")
        XCTAssertEqual(logger.notes[keyA]?.text, "typed earlier", "the unsaved replacement stayed in memory")
        try bench.laterSave()
        XCTAssertEqual(try onlyStoredNote().text, "typed earlier", "a later save stored the failed replacement")
    }

    private func raisedQuestion() async throws
        -> (StandInLogger, VoiceNoteCapture, VoiceNoteCapture.ReplaceQuestion) {
        _ = try storeNote(text: "typed earlier")
        let logger = StandInLogger(texts: [keyA: "typed earlier"])
        let capture = makeCapture(showing: logger)
        await recordOnA(capture)
        await answer(capture, words)
        return (logger, capture, try XCTUnwrap(logger.questions.first, "the question was not raised"))
    }

    // MARK: - P28 — a failed save of the recording leaves no half-made note

    /// PLANT: a new note left inserted after the failed save → RED.
    func testAttachSaveFails_newNote_nothingIsLeft() async throws {
        bench.recordingSaveFails = true
        try await assertFailedRecordingLeavesNoNote()
    }

    /// The same when the context processed its pending changes before the save threw.
    func testAttachSaveFailsAfterPendingChangesProcessed_newNote_nothingIsLeft() async throws {
        bench.recordingSaveFails = true
        bench.processesPendingChangesFirst = true
        try await assertFailedRecordingLeavesNoNote()
    }

    func testStoringTheFileFails_newNote_nothingIsLeft() async throws {
        bench.storeFails = true
        try await assertFailedRecordingLeavesNoNote()
        let temp = try XCTUnwrap(bench.recorder.handedOver, "the recorder handed over no file")
        XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path),
                      "the capture deleted the temp file, which may be the only copy")
    }

    private func assertFailedRecordingLeavesNoNote(file: StaticString = #filePath, line: UInt = #line) async throws {
        let logger = StandInLogger()
        let capture = makeCapture(showing: logger)
        await startOnA(capture, file: file, line: line)
        capture.stopRecording()

        assertRecordingFailed(capture, file: file, line: line)
        XCTAssertEqual(try bench.context.fetchCount(FetchDescriptor<ExerciseNote>()), 0,
                       "the failed recording's new note is still in the context", file: file, line: line)
        XCTAssertNil(logger.notes[keyA], "the screen was given a note that is not saved", file: file, line: line)
        try bench.laterSave(file: file, line: line)
        XCTAssertEqual(try bench.storedNotes().count, 0, "a later save stored the failed recording's note",
                       file: file, line: line)
    }

    func testAttachSaveFails_existingNote_isAsBefore() async throws {
        bench.recordingSaveFails = true
        try await assertFailedRecordingLeavesTheNoteAsItWas()
    }

    func testAttachSaveFailsAfterPendingChangesProcessed_existingNote_isAsBefore() async throws {
        bench.recordingSaveFails = true
        bench.processesPendingChangesFirst = true
        try await assertFailedRecordingLeavesTheNoteAsItWas()
    }

    func testStoringTheFileFails_existingNote_isAsBefore_withItsOldTake() async throws {
        bench.storeFails = true
        let id = try await assertFailedRecordingLeavesTheNoteAsItWas()
        XCTAssertEqual(bench.recording("\(id.uuidString).m4a"), Data("the old take".utf8), "the old take was lost")
    }

    /// The same for a note that had no recording: it gets none.
    func testAttachSaveFails_existingTextNote_getsNoRecording() async throws {
        let note = try storeNote(text: "typed earlier")
        bench.recordingSaveFails = true
        let capture = makeCapture(showing: StandInLogger(texts: [keyA: "typed earlier"]))
        await startOnA(capture)
        capture.stopRecording()

        assertRecordingFailed(capture)
        XCTAssertNil(note.audioPath, "the failed recording stayed on the note in memory")
        XCTAssertNil(note.durationSec, "the failed recording's duration stayed on the note in memory")
        try bench.laterSave()
        XCTAssertNil(try onlyStoredNote().audioPath, "a later save stored the failed recording")
        XCTAssertEqual(try onlyStoredNote().text, "typed earlier", "the failed recording changed the text")
    }

    @discardableResult
    private func assertFailedRecordingLeavesTheNoteAsItWas(file: StaticString = #filePath,
                                                           line: UInt = #line) async throws -> UUID {
        let note = try storeNote(text: "old words", audio: Data("the old take".utf8))
        let filename = "\(note.id.uuidString).m4a"
        let capture = makeCapture(showing: StandInLogger(texts: [keyA: "old words"]))
        await startOnA(capture, file: file, line: line)
        capture.stopRecording()

        assertRecordingFailed(capture, file: file, line: line)
        XCTAssertEqual(note.text, "old words", "the text changed in memory", file: file, line: line)
        XCTAssertEqual(note.audioPath, filename, "the audio path changed in memory", file: file, line: line)
        XCTAssertEqual(note.durationSec, 3, "the duration changed in memory", file: file, line: line)
        try bench.laterSave(file: file, line: line)
        let stored = try onlyStoredNote(file: file, line: line)
        XCTAssertEqual(stored.text, "old words", "the stored text changed", file: file, line: line)
        XCTAssertEqual(stored.audioPath, filename, "the stored audio path changed", file: file, line: line)
        XCTAssertEqual(stored.durationSec, 3, "a later save stored the failed duration", file: file, line: line)
        return note.id
    }

    private func assertRecordingFailed(_ capture: VoiceNoteCapture, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(bench.reporter.messages, [recordingFailed], "the failed recording was not reported as such",
                       file: file, line: line)
        XCTAssertNil(capture.transcription, "a transcription was started for a recording that is not saved",
                     file: file, line: line)
        XCTAssertEqual(bench.transcription.asked, [], "a recording that is not saved was transcribed",
                       file: file, line: line)
        XCTAssertEqual(bench.recorder.phase, .idle, "the recorder is not idle after the failure", file: file, line: line)
    }

    /// The next recording that is saved takes the message away.
    func testARecordingSavedAfterAFailedOne_takesTheMessageAway() async throws {
        bench.recordingSaveFails = true
        let capture = makeCapture(showing: StandInLogger())
        await startOnA(capture)
        capture.stopRecording()
        XCTAssertEqual(bench.reporter.messages, [recordingFailed], "the failed recording was not reported as such")

        bench.recordingSaveFails = false
        await recordOnA(capture)
        XCTAssertEqual(bench.reporter.messages, [], "a saved recording left the failure message")
        XCTAssertNotNil(try onlyStoredNote().audioPath, "the second recording is not stored")
        await answer(capture, nil)
    }
}
