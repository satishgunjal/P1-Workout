import XCTest
import SwiftData
@testable import FitLog

/// THE SWITCH "FAIL THE NEXT SAVE" FAILS ONE SAVE AND TURNS ITSELF OFF (feature "trust-fixes", slice 8, P31;
/// docs/features/settings-export.md, "The Developer Tools screen"): with `DebugSaveFault.shared` armed, each kind of save
/// it is meant for throws once — a set's log, update and delete, the sets card, an RIR change, a workout's start and both
/// finishes, the save of a recording's note — nothing of it is stored, also after a later save, the fault is off again,
/// and the same write made again is stored. A save of another kind is stored and leaves the fault armed. The executor is
/// built with NO injected save, so the fault alone makes the failure. "The store" is read through a fresh `ModelContext`
/// on the same in-memory container, which sees saved data only. Every figure and text is invented.
///
/// PLANTS: a fault that fails twice, one that stays armed after it fired, or one asked by a save of another kind → RED.
@MainActor
final class DebugSaveFaultTests: XCTestCase {

    private final class RecordingNotifier: WorkoutNotifying {
        enum Call: Equatable { case requestPermission, scheduleStale, cancelStale, cancelRestDone }
        private(set) var calls: [Call] = []
        func requestPermission() { calls.append(.requestPermission) }
        func scheduleStaleWorkoutAlert() { calls.append(.scheduleStale) }
        func cancelStaleWorkoutAlert() { calls.append(.cancelStale) }
        func cancelRestDoneAlert() { calls.append(.cancelRestDone) }
    }

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let oldNote = "an older note"
    private let oldAudio = "invented-old.m4a"
    private let oldDuration = 12.5
    /// A whole-second date, so a value read back from the store compares exactly.
    private let oldLoggedAt = Date(timeIntervalSinceReferenceDate: 800_000_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        DebugSaveFault.shared.isArmed = false
    }

    override func tearDownWithError() throws {
        DebugSaveFault.shared.isArmed = false
        try super.tearDownWithError()
    }

    // MARK: - Fixture

    private func freshContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// An executor with no injected save: each save is the context's own.
    private func makeExecutor(_ ctx: ModelContext,_ notifier: RecordingNotifier) -> WriteCommandExecutor {
        WriteCommandExecutor(context: ctx, notifier: notifier)
    }

    /// A saved ACTIVE workout that already has a note, a recording's file name and its length.
    private func storedActiveSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-11-22", note: oldNote, audioPath: oldAudio, durationSec: oldDuration)
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// A bench set of `session` — not inserted.
    private func benchSet(_ session: WorkoutSession, reps: Int = 5, orderIndex: Int = 1) -> WorkoutSet {
        WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: benchKey,
                   attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 80, reps: reps, rir: 2,
                   orderIndex: orderIndex, setKind: "working", loggedAt: oldLoggedAt,
                   loadMode: LoadMode.external.rawValue)
    }

    /// A saved bench set of `session`: external, 80 kg, 5 reps, working, RIR 2.
    private func storedSet(_ ctx: ModelContext, _ session: WorkoutSession) throws -> WorkoutSet {
        let set = benchSet(session)
        ctx.insert(set)
        try ctx.save()
        return set
    }

    /// A context that sees only what is saved.
    private func store(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func sets(_ ctx: ModelContext) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(sortBy: [SortDescriptor(\.orderIndex)]))
    }

    private func sessions(_ ctx: ModelContext) throws -> [WorkoutSession] {
        try ctx.fetch(FetchDescriptor<WorkoutSession>())
    }

    /// A later, successful save of the same context with another real change in it (an invented weigh-in).
    private func laterSave(_ ctx: ModelContext, file: StaticString = #filePath, line: UInt = #line) throws {
        ctx.insert(BodyweightEntry(weightKg: 70, loggedAt: Date()))
        try ctx.save()
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<BodyweightEntry>()), 1,
                       "sanity: the later save stored its own change", file: file, line: line)
    }

    /// Arms the fault and makes `write`: it throws the fault's own error, and the fault is off again.
    private func assertFailsOnPurpose(_ what: String, file: StaticString = #filePath, line: UInt = #line,
                                      _ write: @MainActor () throws -> Void) {
        DebugSaveFault.shared.isArmed = true
        XCTAssertThrowsError(try write(), "\(what) fails", file: file, line: line) { error in
            XCTAssertTrue(error is DebugSaveFault.FailedOnPurpose, "\(what) throws the fault's error — got \(error)",
                          file: file, line: line)
        }
        XCTAssertFalse(DebugSaveFault.shared.isArmed, "the fault is off after \(what)", file: file, line: line)
    }

    // MARK: - Sets

    func testSetLog_failsOnce_thenIsStored() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let notifier = RecordingNotifier()
        let executor = makeExecutor(ctx,notifier)

        assertFailsOnPurpose("a set's log") { try executor.logSet(benchSet(session), in: session, origin: .userUI) }

        XCTAssertEqual(try sets(store(ctx)).count, 0, "no set is stored")
        XCTAssertEqual(notifier.calls, [], "no notifier call follows the failed save")
        try laterSave(ctx)
        XCTAssertEqual(try sets(store(ctx)).count, 0, "nor by a later save")

        let second = benchSet(session)
        try executor.logSet(second, in: session, origin: .userUI)
        XCTAssertEqual(try sets(store(ctx)).map(\.id), [second.id], "the same log again stores exactly one set")
    }

    func testSetUpdate_failsOnce_thenIsStored() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let set = try storedSet(ctx, session)
        let executor = makeExecutor(ctx,RecordingNotifier())
        func update() throws {
            try executor.updateSet(set, loadMode: LoadMode.stack.rawValue, externalLoadKg: 90, stackPosition: 7,
                                   bandLabel: "Green", reps: 9, setKind: "warmup", rir: nil, in: session, origin: .userUI)
        }

        assertFailsOnPurpose("a set's update") { try update() }

        try assertOldSetStored(ctx, "right after the failure")
        try laterSave(ctx)
        try assertOldSetStored(ctx, "after a later save")

        try update()
        let stored = try XCTUnwrap(try sets(store(ctx)).first, "the set is stored")
        XCTAssertEqual(stored.loadMode, LoadMode.stack.rawValue, "the new load mode")
        XCTAssertEqual(stored.externalLoadKg, 90, "the new load")
        XCTAssertEqual(stored.stackPosition, 7, "the new stack position")
        XCTAssertEqual(stored.bandLabel, "Green", "the new band label")
        XCTAssertEqual(stored.reps, 9, "the new reps")
        XCTAssertEqual(stored.setKind, "warmup", "the new kind")
        XCTAssertNil(stored.rir, "the new RIR: none")
        XCTAssertNotEqual(stored.loggedAt, oldLoggedAt, "the new log time")
    }

    /// The store holds one set with every value `storedSet` gave it.
    private func assertOldSetStored(_ ctx: ModelContext, _ when: String,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        let all = try sets(store(ctx))
        XCTAssertEqual(all.count, 1, "one set is stored \(when)", file: file, line: line)
        let stored = try XCTUnwrap(all.first, file: file, line: line)
        XCTAssertEqual(stored.loadMode, LoadMode.external.rawValue, "the old load mode \(when)", file: file, line: line)
        XCTAssertEqual(stored.externalLoadKg, 80, "the old load \(when)", file: file, line: line)
        XCTAssertNil(stored.stackPosition, "no stack position \(when)", file: file, line: line)
        XCTAssertNil(stored.bandLabel, "no band label \(when)", file: file, line: line)
        XCTAssertEqual(stored.reps, 5, "the old reps \(when)", file: file, line: line)
        XCTAssertEqual(stored.setKind, "working", "the old kind \(when)", file: file, line: line)
        XCTAssertEqual(stored.rir, 2, "the old RIR \(when)", file: file, line: line)
        XCTAssertEqual(stored.loggedAt, oldLoggedAt, "the old log time \(when)", file: file, line: line)
    }

    func testSetDelete_failsOnce_thenTheSetIsGone() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let set = try storedSet(ctx, session)
        let executor = makeExecutor(ctx,RecordingNotifier())

        assertFailsOnPurpose("a set's delete") { try executor.deleteSet(set, origin: .userUI) }

        try assertOldSetStored(ctx, "right after the failure")
        try laterSave(ctx)
        try assertOldSetStored(ctx, "after a later save")

        let kept = try XCTUnwrap(try sets(ctx).first, "the acting context still holds the set")
        try executor.deleteSet(kept, origin: .userUI)
        XCTAssertEqual(try sets(store(ctx)).count, 0, "the same delete again takes the set away")
    }

    /// Coach's sets card. It saves through the same batch save as the routine cards, which never ask the fault.
    func testSetsCard_failsOnce_thenBothSetsAreStored() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let notifier = RecordingNotifier()
        let executor = makeExecutor(ctx,notifier)
        func twoSets() -> [WorkoutSet] {
            [benchSet(session, reps: 8, orderIndex: 1), benchSet(session, reps: 6, orderIndex: 2)]
        }

        assertFailsOnPurpose("the sets card") { try executor.logSets(twoSets(), in: session, origin: .userUI) }

        XCTAssertEqual(try sets(store(ctx)).count, 0, "no set of the card is stored")
        XCTAssertEqual(notifier.calls, [], "no notifier call follows the failed save")
        try laterSave(ctx)
        XCTAssertEqual(try sets(store(ctx)).count, 0, "nor by a later save")

        try executor.logSets(twoSets(), in: session, origin: .userUI)
        XCTAssertEqual(try sets(store(ctx)).map(\.reps), [8, 6], "the same card again stores both sets")
    }

    func testRIRChange_failsOnce_thenIsStored() throws {
        let ctx = try freshContext()
        let set = try storedSet(ctx, try storedActiveSession(ctx))
        let executor = makeExecutor(ctx,RecordingNotifier())

        assertFailsOnPurpose("an RIR change") { try executor.updateSetRIR(set, to: 0, origin: .userUI) }

        XCTAssertEqual(try sets(store(ctx)).map(\.rir), [2], "the old RIR is stored")
        try laterSave(ctx)
        XCTAssertEqual(try sets(store(ctx)).map(\.rir), [2], "also after a later save")

        try executor.updateSetRIR(set, to: 0, origin: .userUI)
        XCTAssertEqual(try sets(store(ctx)).map(\.rir), [0], "the same change again is stored")
    }

    // MARK: - Start and finish

    func testStart_failsOnce_thenOneActiveWorkoutIsStored() throws {
        let ctx = try freshContext()
        let notifier = RecordingNotifier()
        let executor = makeExecutor(ctx,notifier)

        assertFailsOnPurpose("a workout's start") {
            try executor.startSession(WorkoutSession(dayKey: "2026-11-22"), origin: .userUI)
        }

        XCTAssertEqual(try sessions(store(ctx)).count, 0, "no workout is stored")
        XCTAssertEqual(notifier.calls, [], "no notifier call follows the failed save")
        try laterSave(ctx)
        XCTAssertEqual(try sessions(store(ctx)).count, 0, "nor by a later save")

        try executor.startSession(WorkoutSession(dayKey: "2026-11-22"), origin: .userUI)
        XCTAssertEqual(try sessions(store(ctx)).map(\.status), ["active"], "the same start again stores one active workout")
    }

    func testTodaysFinish_failsOnce_thenIsStored() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let notifier = RecordingNotifier()
        let executor = makeExecutor(ctx,notifier)

        assertFailsOnPurpose("Today's finish") { try executor.finishSession(session, origin: .userUI) }

        try assertOldWorkoutStored(ctx, "right after the failure")
        XCTAssertEqual(notifier.calls, [], "no notifier call follows the failed save")
        try laterSave(ctx)
        try assertOldWorkoutStored(ctx, "after a later save")

        try executor.finishSession(session, origin: .userUI)
        let stored = try XCTUnwrap(try sessions(store(ctx)).first, "the workout is stored")
        XCTAssertEqual(stored.status, "finished", "the same finish again is stored")
        XCTAssertNotNil(stored.finishedAt, "with its finish time")
    }

    func testFinishScreensFinish_failsOnce_thenAllFiveFieldsAreStored() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let notifier = RecordingNotifier()
        let executor = makeExecutor(ctx,notifier)
        func finish() throws {
            try executor.finishSession(session, note: "a newer note", audioPath: "invented-new.m4a", durationSec: 30,
                                       origin: .userUI)
        }

        assertFailsOnPurpose("the finish screen's finish") { try finish() }

        try assertOldWorkoutStored(ctx, "right after the failure")
        XCTAssertEqual(notifier.calls, [], "no notifier call follows the failed save")
        try laterSave(ctx)
        try assertOldWorkoutStored(ctx, "after a later save")

        try finish()
        let stored = try XCTUnwrap(try sessions(store(ctx)).first, "the workout is stored")
        XCTAssertEqual(stored.status, "finished", "the same finish again is stored")
        XCTAssertNotNil(stored.finishedAt, "with its finish time")
        XCTAssertEqual(stored.note, "a newer note", "the new note")
        XCTAssertEqual(stored.audioPath, "invented-new.m4a", "the new recording")
        XCTAssertEqual(stored.durationSec, 30, "the new length")
    }

    /// The store holds one workout, active, with the old note, recording and length.
    private func assertOldWorkoutStored(_ ctx: ModelContext, _ when: String,
                                        file: StaticString = #filePath, line: UInt = #line) throws {
        let all = try sessions(store(ctx))
        XCTAssertEqual(all.count, 1, "one workout is stored \(when)", file: file, line: line)
        let stored = try XCTUnwrap(all.first, file: file, line: line)
        XCTAssertEqual(stored.status, "active", "it is active \(when)", file: file, line: line)
        XCTAssertNil(stored.finishedAt, "it has no finish time \(when)", file: file, line: line)
        XCTAssertEqual(stored.note, oldNote, "the old note \(when)", file: file, line: line)
        XCTAssertEqual(stored.audioPath, oldAudio, "the old recording \(when)", file: file, line: line)
        XCTAssertEqual(stored.durationSec, oldDuration, "the old length \(when)", file: file, line: line)
    }

    // MARK: - A recording's note

    func testRecordingsNote_failsOnce_thenIsStored() async throws {
        let bench = try CaptureBench(sandbox: makeTestSandbox())
        let card = VoiceNoteCapture.Card(sessionID: UUID(), exerciseID: "bench_press", variationKey: benchKey)
        let capture = captureOnScreen(bench, card, fieldText: "")

        await assertRecordingFailsOnPurpose(capture, card, bench)

        XCTAssertEqual(try bench.storedNotes().count, 0, "no note is stored")
        try bench.laterSave()
        XCTAssertEqual(try bench.storedNotes().count, 0, "nor by a later save")

        await recordAgain(capture, card, bench)
        let notes = try bench.storedNotes()
        XCTAssertEqual(notes.count, 1, "the second recording stores exactly one note")
        let note = try XCTUnwrap(notes.first)
        XCTAssertEqual(note.audioPath, "\(note.id.uuidString).m4a", "with its recording")
        XCTAssertEqual(note.durationSec, bench.recorder.duration, "and its duration")
    }

    func testRecordingOnANoteWithText_failsOnce_leavesTheNoteAsItWas() async throws {
        let bench = try CaptureBench(sandbox: makeTestSandbox())
        let card = VoiceNoteCapture.Card(sessionID: UUID(), exerciseID: "bench_press", variationKey: benchKey)
        let existing = ExerciseNote(sessionID: card.sessionID, exerciseID: card.exerciseID,
                                    variationKey: card.variationKey, text: "typed earlier")
        bench.context.insert(existing)
        try bench.context.save()
        let capture = captureOnScreen(bench, card, fieldText: "typed earlier")

        await assertRecordingFailsOnPurpose(capture, card, bench)

        try assertOnlyTheTextIsStored(bench, "right after the failure")
        try bench.laterSave()
        try assertOnlyTheTextIsStored(bench, "after a later save")

        await recordAgain(capture, card, bench)
        let notes = try bench.storedNotes()
        XCTAssertEqual(notes.map(\.id), [existing.id], "the second recording goes to the same note")
        XCTAssertEqual(notes.first?.text, "typed earlier", "its text stays")
        XCTAssertEqual(notes.first?.audioPath, "\(existing.id.uuidString).m4a", "it has the recording")
        XCTAssertEqual(notes.first?.durationSec, bench.recorder.duration, "and its duration")
    }

    private func assertOnlyTheTextIsStored(_ bench: CaptureBench, _ when: String,
                                           file: StaticString = #filePath, line: UInt = #line) throws {
        let notes = try bench.storedNotes()
        XCTAssertEqual(notes.count, 1, "one note is stored \(when)", file: file, line: line)
        let note = try XCTUnwrap(notes.first, file: file, line: line)
        XCTAssertEqual(note.text, "typed earlier", "its text \(when)", file: file, line: line)
        XCTAssertNil(note.audioPath, "no recording \(when)", file: file, line: line)
        XCTAssertNil(note.durationSec, "no duration \(when)", file: file, line: line)
    }

    /// The bench's capture, its logger on screen showing the card, whose field reads `fieldText`.
    private func captureOnScreen(_ bench: CaptureBench, _ card: VoiceNoteCapture.Card,
                                 fieldText: String) -> VoiceNoteCapture {
        let capture = bench.loggerCapture()
        let screen = VoiceNoteCapture.Screen(fieldText: { _ in fieldText }, showText: { _, _ in },
                                             takeNote: { _, _ in }, askToReplace: { _ in })
        capture.loggerAppeared(sessionID: card.sessionID, exerciseID: card.exerciseID, screen: screen)
        return capture
    }

    /// Record and Stop with the fault armed: the failure is told, nothing is transcribed, and the fault is off again.
    private func assertRecordingFailsOnPurpose(_ capture: VoiceNoteCapture, _ card: VoiceNoteCapture.Card,
                                               _ bench: CaptureBench, file: StaticString = #filePath,
                                               line: UInt = #line) async {
        DebugSaveFault.shared.isArmed = true
        let started = await capture.startRecording(on: card, in: bench.context)
        XCTAssertTrue(started, "the recording starts", file: file, line: line)
        XCTAssertTrue(DebugSaveFault.shared.isArmed, "a start of a recording saves nothing", file: file, line: line)
        capture.stopRecording()

        XCTAssertEqual(bench.reporter.messages, [FailureText.recordingSave], "the failure is told, and only it",
                       file: file, line: line)
        XCTAssertNil(capture.transcription, "no transcription is started", file: file, line: line)
        XCTAssertEqual(bench.transcription.asked, [], "nor asked", file: file, line: line)
        XCTAssertFalse(DebugSaveFault.shared.isArmed, "the fault is off after the failure", file: file, line: line)
    }

    /// Record and Stop once more, with no transcript: the save works and takes the message away.
    private func recordAgain(_ capture: VoiceNoteCapture, _ card: VoiceNoteCapture.Card, _ bench: CaptureBench,
                             file: StaticString = #filePath, line: UInt = #line) async {
        let started = await capture.startRecording(on: card, in: bench.context)
        XCTAssertTrue(started, "the second recording starts", file: file, line: line)
        capture.stopRecording()
        await bench.transcription.untilAsked(file: file, line: line)
        bench.transcription.release(nil)
        await capture.transcription?.value
        XCTAssertEqual(bench.reporter.messages, [], "the saved recording takes the message away", file: file, line: line)
    }

    // MARK: - The saves it is not meant for, and the fault at rest

    /// PLANT: the fault asked in `saveBatch()`, which the sets card shares with the routine cards → RED.
    func testAnotherKindOfSave_isStored_andTheFaultStaysArmed() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let executor = makeExecutor(ctx,RecordingNotifier())
        DebugSaveFault.shared.isArmed = true

        try executor.createRoutine(name: "Invented A", origin: .userUI)
        XCTAssertEqual(try routineNames(ctx), ["Invented A"], "the routine is stored")
        XCTAssertTrue(DebugSaveFault.shared.isArmed, "still armed after a routine")

        let entries = [AgentRoutineCardKeyedEntry(exerciseID: "bench_press", variationKey: benchKey),
                       AgentRoutineCardKeyedEntry(exerciseID: "dip", variationKey: "dip")]
        try executor.createRoutineWithEntries(name: "Invented B", entries: entries, origin: .userUI)
        XCTAssertEqual(try routineNames(ctx), ["Invented A", "Invented B"], "the routine with entries is stored")
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<RoutineExercise>()), 2, "with both entries")
        XCTAssertTrue(DebugSaveFault.shared.isArmed, "still armed after a routine with entries")

        try executor.logBodyweight(BodyweightEntry(weightKg: 70, loggedAt: Date()), origin: .userUI)
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<BodyweightEntry>()), 1, "the weigh-in is stored")
        XCTAssertTrue(DebugSaveFault.shared.isArmed, "still armed after a weigh-in")

        XCTAssertThrowsError(try executor.logSet(benchSet(session), in: session, origin: .userUI),
                             "a set's log still fails") { error in
            XCTAssertTrue(error is DebugSaveFault.FailedOnPurpose, "with the fault's error — got \(error)")
        }
        XCTAssertFalse(DebugSaveFault.shared.isArmed, "and only then is the fault off")
        XCTAssertEqual(try sets(store(ctx)).count, 0, "no set is stored")
    }

    private func routineNames(_ ctx: ModelContext) throws -> [String] {
        try store(ctx).fetch(FetchDescriptor<Routine>()).map(\.name).sorted()
    }

    func testAFreshFault_isNotArmed_andAWriteWithTheFaultOff_isStored() throws {
        let fresh = DebugSaveFault()
        XCTAssertFalse(fresh.isArmed, "a fresh fault is off")
        XCTAssertNoThrow(try fresh.throwIfArmed(), "and does nothing when asked")

        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        XCTAssertFalse(DebugSaveFault.shared.isArmed, "sanity: the shared fault is off")
        try makeExecutor(ctx, RecordingNotifier()).logSet(benchSet(session), in: session, origin: .userUI)
        XCTAssertEqual(try sets(store(ctx)).count, 1, "the set is stored")
        XCTAssertFalse(DebugSaveFault.shared.isArmed, "and the fault is still off")
    }
}
