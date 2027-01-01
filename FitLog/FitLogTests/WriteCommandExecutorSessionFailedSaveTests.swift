import XCTest
import SwiftData
@testable import FitLog

/// A FAILED START, FINISH OR RIR CHANGE IS UNDONE (feature "trust-fixes", slice 3, P13, P14 and P15;
/// docs/features/agent-layer.md, "Write tools and the command layer"): when the save of
/// `WriteCommandExecutor.startSession`, of either `finishSession` or of `updateSetRIR` throws, the executor undoes that
/// write's own change — the new workout taken back out, the workout's fields or the set's RIR put back — and nothing
/// else, so no later save stores what the user was told did not save, every other pending change of the context survives,
/// and a second call with a working save does the whole write. The failing save is the executor's injectable
/// `saveSessionWrite` (a real SwiftData save error can't be forced). Each test runs on a fresh IN-MEMORY store; "the
/// store" is read through a fresh `ModelContext` on the same container, which sees saved data only.
@MainActor
final class WriteCommandExecutorSessionFailedSaveTests: XCTestCase {

    private struct InjectedFault: Error {}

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

    // MARK: - Fixture

    private func freshContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A saved ACTIVE workout that already has a note, a recording's file name and its length.
    private func storedActiveSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-11-22", note: oldNote, audioPath: oldAudio, durationSec: oldDuration)
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// A saved bench set of `session`.
    private func storedSet(_ ctx: ModelContext, _ session: WorkoutSession, rir: Int?, reps: Int = 5,
                           orderIndex: Int = 1) throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: benchKey,
                             attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 80, reps: reps,
                             rir: rir, orderIndex: orderIndex, loadMode: LoadMode.external.rawValue)
        ctx.insert(set)
        try ctx.save()
        return set
    }

    /// An executor whose start / finish / RIR save always throws `InjectedFault`.
    private func failing(_ ctx: ModelContext, _ notifier: RecordingNotifier) -> WriteCommandExecutor {
        WriteCommandExecutor(context: ctx, notifier: notifier, saveSessionWrite: { throw InjectedFault() })
    }

    /// An executor whose saves are the context's own.
    private func working(_ ctx: ModelContext, _ notifier: RecordingNotifier) -> WriteCommandExecutor {
        WriteCommandExecutor(context: ctx, notifier: notifier)
    }

    /// A context that sees only what is saved.
    private func store(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func sessions(_ ctx: ModelContext) throws -> [WorkoutSession] {
        try ctx.fetch(FetchDescriptor<WorkoutSession>())
    }

    private func fetchSession(_ id: UUID, _ ctx: ModelContext) throws -> WorkoutSession? {
        try sessions(ctx).first { $0.id == id }
    }

    private func fetchSet(_ id: UUID, _ ctx: ModelContext) throws -> WorkoutSet? {
        try ctx.fetch(FetchDescriptor<WorkoutSet>()).first { $0.id == id }
    }

    private func assertInjected(_ error: Error, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(error is InjectedFault, "the save's own error is rethrown — got \(error)", file: file, line: line)
    }

    /// A later, successful save of the same context with another real change in it (an invented weigh-in).
    private func laterSave(_ ctx: ModelContext, file: StaticString = #filePath, line: UInt = #line) throws {
        ctx.insert(BodyweightEntry(weightKg: 70, loggedAt: Date()))
        try ctx.save()
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<BodyweightEntry>()), 1,
                       "sanity: the later save stored its own change", file: file, line: line)
    }

    /// `session` is as it was before the call: active, not finished, its old note, recording and length.
    private func assertAsBefore(_ session: WorkoutSession, _ whereRead: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(session.status, "active", "status \(whereRead)", file: file, line: line)
        XCTAssertNil(session.finishedAt, "finishedAt \(whereRead)", file: file, line: line)
        XCTAssertEqual(session.note, oldNote, "note \(whereRead)", file: file, line: line)
        XCTAssertEqual(session.audioPath, oldAudio, "audioPath \(whereRead)", file: file, line: line)
        XCTAssertEqual(session.durationSec, oldDuration, "durationSec \(whereRead)", file: file, line: line)
    }

    // MARK: - P13 — a failed start stores nothing; a second start stores one workout

    /// PLANT: a start that leaves its workout inserted after a failed save → RED.
    func testStart_saveFails_storesNothing_alsoAfterALaterSave_andASecondStartStoresOne() throws {
        let ctx = try freshContext()
        try assertFailedStartStoresNothing(ctx, save: { throw InjectedFault() })
    }

    /// The same when the context processed its pending changes before the save threw.
    func testStart_saveFailsAfterPendingChangesProcessed_storesNothing_andASecondStartStoresOne() throws {
        let ctx = try freshContext()
        try assertFailedStartStoresNothing(ctx, save: {
            ctx.processPendingChanges()
            throw InjectedFault()
        })
    }

    private func assertFailedStartStoresNothing(_ ctx: ModelContext, save: @escaping () throws -> Void) throws {
        let notifier = RecordingNotifier()
        let executor = WriteCommandExecutor(context: ctx, notifier: notifier, saveSessionWrite: save)

        XCTAssertThrowsError(try executor.startSession(WorkoutSession(dayKey: "2026-11-22"), origin: .userUI)) {
            assertInjected($0)
        }

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), 0, "the acting context holds no workout")
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSession>()), 0, "the store holds no workout")
        XCTAssertEqual(notifier.calls, [], "nothing is asked or scheduled after a failed save")

        try laterSave(ctx)
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSession>()), 0, "a later save stores no workout")

        let second = WorkoutSession(dayKey: "2026-11-22")
        try working(ctx, notifier).startSession(second, origin: .userUI)

        let stored = try sessions(store(ctx))
        XCTAssertEqual(stored.count, 1, "the second start stores exactly one workout")
        XCTAssertEqual(stored.first?.id, second.id, "the second one")
        XCTAssertEqual(stored.first?.status, "active", "and it is active")
        XCTAssertEqual(notifier.calls, [.requestPermission, .scheduleStale], "the start that saved, and only it")
    }

    // MARK: - P14 — a failed finish puts everything back

    /// Today's Finish. PLANT: `status` or `finishedAt` left changed → RED.
    func testPlainFinish_saveFails_putsStatusAndFinishedAtBack_andASecondFinishStoresIt() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let notifier = RecordingNotifier()

        XCTAssertThrowsError(try failing(ctx, notifier).finishSession(session, origin: .userUI)) { assertInjected($0) }

        assertAsBefore(session, "in memory after the failed finish")
        XCTAssertEqual(notifier.calls, [], "no alert is cancelled after a failed save")
        try laterSave(ctx)
        assertAsBefore(try XCTUnwrap(try fetchSession(session.id, store(ctx))), "in the store after a later save")

        try working(ctx, notifier).finishSession(session, origin: .userUI)

        let stored = try XCTUnwrap(try fetchSession(session.id, store(ctx)))
        XCTAssertEqual(stored.status, "finished", "the second finish is stored")
        XCTAssertNotNil(stored.finishedAt, "with its finish time")
        XCTAssertEqual(stored.note, oldNote, "the plain finish leaves the note")
        XCTAssertEqual(stored.audioPath, oldAudio, "and the recording")
        XCTAssertEqual(stored.durationSec, oldDuration, "and its length")
        XCTAssertEqual(notifier.calls, [.cancelStale, .cancelRestDone], "the finish that saved, and only it")
    }

    /// The finish screen's Save Workout. PLANT: any one of the five fields left changed → RED.
    func testFinishWithNoteAndRecording_saveFails_putsAllFiveFieldsBack_andASecondFinishStoresTheNewOnes() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let notifier = RecordingNotifier()

        XCTAssertThrowsError(try failing(ctx, notifier).finishSession(
            session, note: "a newer note", audioPath: "invented-new.m4a", durationSec: 30, origin: .userUI)) {
            assertInjected($0)
        }

        assertAsBefore(session, "in memory after the failed finish")
        XCTAssertEqual(notifier.calls, [], "no alert is cancelled after a failed save")
        try laterSave(ctx)
        assertAsBefore(try XCTUnwrap(try fetchSession(session.id, store(ctx))), "in the store after a later save")

        try working(ctx, notifier).finishSession(
            session, note: "a newer note", audioPath: "invented-new.m4a", durationSec: 30, origin: .userUI)

        let stored = try XCTUnwrap(try fetchSession(session.id, store(ctx)))
        XCTAssertEqual(stored.status, "finished", "the second finish is stored")
        XCTAssertNotNil(stored.finishedAt, "with its finish time")
        XCTAssertEqual(stored.note, "a newer note", "the new note")
        XCTAssertEqual(stored.audioPath, "invented-new.m4a", "the new recording")
        XCTAssertEqual(stored.durationSec, 30, "the new length")
        XCTAssertEqual(notifier.calls, [.cancelStale, .cancelRestDone], "the finish that saved, and only it")
    }

    // MARK: - P15 — a failed RIR change goes back

    /// PLANT: the RIR left at the new value → RED.
    func testRIRChange_saveFails_putsTheOldValueBack_andASecondChangeStoresIt() throws {
        try assertFailedRIRChangeGoesBack(from: 2, to: 0)
    }

    func testRIRCleared_saveFails_putsTheOldValueBack_andASecondChangeStoresIt() throws {
        try assertFailedRIRChangeGoesBack(from: 2, to: nil)
    }

    func testRIRSetWhereThereWasNone_saveFails_leavesNone_andASecondChangeStoresIt() throws {
        try assertFailedRIRChangeGoesBack(from: nil, to: 3)
    }

    private func assertFailedRIRChangeGoesBack(from old: Int?, to new: Int?,
                                               file: StaticString = #filePath, line: UInt = #line) throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let set = try storedSet(ctx, session, rir: old)
        let notifier = RecordingNotifier()

        XCTAssertThrowsError(try failing(ctx, notifier).updateSetRIR(set, to: new, origin: .userUI),
                             file: file, line: line) { assertInjected($0, file: file, line: line) }

        XCTAssertEqual(set.rir, old, "the old RIR in memory", file: file, line: line)
        try laterSave(ctx, file: file, line: line)
        let kept = try XCTUnwrap(try fetchSet(set.id, store(ctx)), file: file, line: line)
        XCTAssertEqual(kept.rir, old, "the old RIR in the store after a later save", file: file, line: line)

        try working(ctx, notifier).updateSetRIR(set, to: new, origin: .userUI)

        let stored = try XCTUnwrap(try fetchSet(set.id, store(ctx)), file: file, line: line)
        XCTAssertEqual(stored.rir, new, "the second change is stored", file: file, line: line)
        XCTAssertEqual(notifier.calls, [], "an RIR change makes no notifier call", file: file, line: line)
    }

    // MARK: - Only the failed change is undone

    /// Another set's unsaved reps survive a failed start, both failed finishes and a failed RIR change, and the later
    /// save stores them. PLANT: an undo through `context.rollback()` → RED.
    func testFailedStartFinishAndRIRChange_keepAnotherPendingChange_andTheLaterSaveStoresIt() throws {
        let ctx = try freshContext()
        let session = try storedActiveSession(ctx)
        let target = try storedSet(ctx, session, rir: 2, orderIndex: 1)
        let other = try storedSet(ctx, session, rir: 1, reps: 5, orderIndex: 2)
        let notifier = RecordingNotifier()
        let executor = failing(ctx, notifier)
        other.reps = 12   // pending, not saved

        XCTAssertThrowsError(try executor.startSession(WorkoutSession(dayKey: "2026-11-23"), origin: .userUI)) {
            assertInjected($0)
        }
        XCTAssertEqual(other.reps, 12, "the pending reps after the failed start")

        XCTAssertThrowsError(try executor.finishSession(session, origin: .userUI)) { assertInjected($0) }
        XCTAssertEqual(other.reps, 12, "the pending reps after the failed finish")

        XCTAssertThrowsError(try executor.finishSession(session, note: "a newer note", audioPath: nil, durationSec: nil,
                                                        origin: .userUI)) { assertInjected($0) }
        XCTAssertEqual(other.reps, 12, "the pending reps after the failed finish with a note")

        XCTAssertThrowsError(try executor.updateSetRIR(target, to: 0, origin: .userUI)) { assertInjected($0) }
        XCTAssertEqual(other.reps, 12, "the pending reps after the failed RIR change")

        XCTAssertEqual(try fetchSet(other.id, store(ctx))?.reps, 5, "sanity: the reps are not saved yet")
        try ctx.save()

        let fresh = store(ctx)
        XCTAssertEqual(try fetchSet(other.id, fresh)?.reps, 12, "the later save stores the other change")
        XCTAssertEqual(try fetchSet(target.id, fresh)?.rir, 2, "and not the failed RIR change")
        XCTAssertEqual(try sessions(fresh).count, 1, "nor the failed start's workout")
        assertAsBefore(try XCTUnwrap(try fetchSession(session.id, fresh)), "in the store after the later save")
        XCTAssertEqual(notifier.calls, [], "no notifier call")
    }
}
