import XCTest
import SwiftData
@testable import FitLog

/// Follow-up (aw), 2026-10-06 — every notification side effect of a workout write runs in ONE place,
/// `WriteCommandExecutor`, so Today, the finish sheet, the logger and Coach behave identically:
/// - start → ask for permission, then schedule the stale-workout alert;
/// - finish (both overloads) or discard of an ACTIVE workout → cancel the stale-workout and rest-done alerts;
/// - deleting a workout that was NOT active (a finished one from History, a ghost row at launch) → no cancel;
/// - a set logged or edited in an ACTIVE workout → reschedule the stale-workout alert;
/// - and all of it only AFTER the write succeeded.
/// Each case runs for BOTH origins: `.userUI` (the screens) and `.agent` (Coach, through `ConfirmedAgentWrite`).
///
/// A recording notifier stands in for `NotificationService`, and at each call it records whether the write had
/// already been SAVED — so "after the save" is asserted, not assumed. Delivery itself is device-only. No live
/// network. Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class WorkoutNotificationSideEffectsTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    /// A write executor whose deletes use this test's own recordings folder ((ga)), never the real one.
    private func executor(_ ctx: ModelContext, _ notifier: WorkoutNotifying? = nil) -> WriteCommandExecutor {
        guard let notifier else { return WriteCommandExecutor(context: ctx, audioDirectoryOverride: sandbox.audio) }
        return WriteCommandExecutor(context: ctx, notifier: notifier, audioDirectoryOverride: sandbox.audio)
    }

    // MARK: - Harness

    /// Records each call, and the result of `savedState` at the moment of the call.
    final class RecordingNotifier: WorkoutNotifying {
        enum Call: Equatable { case requestPermission, scheduleStale, cancelStale, cancelRestDone }
        private(set) var calls: [Call] = []
        private(set) var savedAtCall: [Bool] = []
        /// What "the write is saved" means for the test in hand; checked at every call.
        var savedState: () -> Bool = { true }
        private func record(_ c: Call) { calls.append(c); savedAtCall.append(savedState()) }
        func requestPermission() { record(.requestPermission) }
        func scheduleStaleWorkoutAlert() { record(.scheduleStale) }
        func cancelStaleWorkoutAlert() { record(.cancelStale) }
        func cancelRestDoneAlert() { record(.cancelRestDone) }
    }

    private let flat = "bench_press|angle=flat|equipment=barbell"

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func session(_ ctx: ModelContext, status: String = "active") throws -> WorkoutSession {
        let s = WorkoutSession(dayKey: "2026-10-06", status: status)
        ctx.insert(s); try ctx.save()
        return s
    }
    private func benchSet(_ ctx: ModelContext, in s: WorkoutSession, saved: Bool = true) throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: flat,
                             externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working", loadMode: "external")
        if saved { ctx.insert(set); try ctx.save() }
        return set
    }
    private func count<T: PersistentModel>(_ ctx: ModelContext, _ type: T.Type) throws -> Int {
        try ctx.fetchCount(FetchDescriptor<T>())
    }
    private func assertAllAfterTheSave(_ n: RecordingNotifier, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(n.calls.isEmpty, "expected notifier calls", file: file, line: line)
        XCTAssertEqual(n.savedAtCall, Array(repeating: true, count: n.calls.count),
                       "every call came AFTER the write was saved", file: file, line: line)
    }

    // MARK: - Start (PLANT P3: remove the schedule in startSession → RED)

    func testStart_userUI_requestsPermission_thenSchedulesTheStaleAlert_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = SessionFactory.newSession(in: ctx)
        let id = s.id
        n.savedState = { !ctx.hasChanges && ((try? ctx.fetchCount(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == id }))) ?? 0) == 1 }
        try executor(ctx, n).startSession(s, origin: .userUI)
        XCTAssertEqual(n.calls, [.requestPermission, .scheduleStale])
        assertAllAfterTheSave(n)
    }

    /// A Coach start ALSO asks for permission, exactly as Today's start does (operator decision, 2026-10-06).
    func testStart_agent_requestsPermission_thenSchedulesTheStaleAlert_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        n.savedState = { !ctx.hasChanges && ((try? ctx.fetchCount(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" }))) ?? 0) == 1 }
        XCTAssertEqual(try ConfirmedAgentWrite.confirmStartSession(
            context: ctx, executor: executor(ctx, n)), .started)
        XCTAssertEqual(n.calls, [.requestPermission, .scheduleStale])
        assertAllAfterTheSave(n)
    }

    // MARK: - Finish, both overloads (PLANT P1: remove the cancels in finishSession → RED)

    func testFinish_userUI_plain_activeWorkout_cancelsBothAlerts_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && s.status == "finished" }
        try executor(ctx, n).finishSession(s, origin: .userUI)
        XCTAssertEqual(n.calls, [.cancelStale, .cancelRestDone])
        assertAllAfterTheSave(n)
    }

    func testFinish_userUI_withNote_activeWorkout_cancelsBothAlerts_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && s.status == "finished" && s.note == "Good session" }
        try executor(ctx, n).finishSession(
            s, note: "Good session", audioPath: nil, durationSec: nil, origin: .userUI)
        XCTAssertEqual(n.calls, [.cancelStale, .cancelRestDone])
        assertAllAfterTheSave(n)
    }

    func testFinish_agent_plain_activeWorkout_cancelsBothAlerts_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && s.status == "finished" }
        XCTAssertEqual(try ConfirmedAgentWrite.confirmFinishSession(
            SessionTargetArgs(sessionID: s.id.uuidString), context: ctx,
            executor: executor(ctx, n)), .finished)
        XCTAssertEqual(n.calls, [.cancelStale, .cancelRestDone])
        assertAllAfterTheSave(n)
    }

    func testFinish_agent_withNote_activeWorkout_cancelsBothAlerts_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && s.status == "finished" && s.note == "Felt strong" }
        XCTAssertEqual(try ConfirmedAgentWrite.confirmFinishSession(
            SessionTargetArgs(sessionID: s.id.uuidString, note: "Felt strong"), context: ctx,
            executor: executor(ctx, n)), .finished)
        XCTAssertEqual(n.calls, [.cancelStale, .cancelRestDone])
        assertAllAfterTheSave(n)
    }

    /// An already-finished workout refused at a Coach finish confirm is not a write: no calls.
    func testFinish_agent_alreadyFinished_isRefused_noCalls() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx, status: "finished")
        if case .finished = try ConfirmedAgentWrite.confirmFinishSession(
            SessionTargetArgs(sessionID: s.id.uuidString), context: ctx,
            executor: executor(ctx, n)) { XCTFail("a finished workout is not finished again") }
        XCTAssertEqual(n.calls, [])
    }

    // MARK: - Discard of the ACTIVE workout

    func testDiscard_userUI_activeWorkout_cancelsBothAlerts_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && ((try? ctx.fetchCount(FetchDescriptor<WorkoutSession>())) ?? -1) == 0 }
        try executor(ctx, n).deleteSession(s, origin: .userUI)
        XCTAssertEqual(n.calls, [.cancelStale, .cancelRestDone])
        assertAllAfterTheSave(n)
    }

    func testDiscard_agent_activeWorkout_cancelsBothAlerts_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && ((try? ctx.fetchCount(FetchDescriptor<WorkoutSession>())) ?? -1) == 0 }
        XCTAssertEqual(try ConfirmedAgentWrite.confirmDiscardSession(
            SessionTargetArgs(sessionID: s.id.uuidString), context: ctx,
            executor: executor(ctx, n)), .discarded)
        XCTAssertEqual(n.calls, [.cancelStale, .cancelRestDone])
        assertAllAfterTheSave(n)
    }

    // MARK: - Deleting a workout that was NOT active (PLANT P2: drop the "was ACTIVE" guard → RED)

    /// History deletes a FINISHED workout while another is in progress: the current workout's alerts must stay.
    func testDeleteFinishedWorkout_userUI_cancelsNothing() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        _ = try session(ctx)                                    // the workout in progress
        let finished = try session(ctx, status: "finished")
        try executor(ctx, n).deleteSession(finished, origin: .userUI)
        XCTAssertEqual(try count(ctx, WorkoutSession.self), 1, "the finished workout was deleted")
        XCTAssertEqual(n.calls, [], "the current workout's alerts are left alone")
    }

    /// Coach cannot discard a finished workout: the confirm refuses it, and nothing is cancelled.
    func testDiscardFinishedWorkout_agent_isRefused_cancelsNothing() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let finished = try session(ctx, status: "finished")
        XCTAssertNotEqual(try ConfirmedAgentWrite.confirmDiscardSession(
            SessionTargetArgs(sessionID: finished.id.uuidString), context: ctx,
            executor: executor(ctx, n)), .discarded)
        XCTAssertEqual(n.calls, [])
    }

    /// The launch-time ghost cleanup (`.system`) deletes old "discarded" rows: it must never cancel anything.
    func testGhostCleanup_system_cancelsNothing() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        _ = try session(ctx)
        let ghost = try session(ctx, status: "discarded")
        try executor(ctx, n).deleteSession(ghost, origin: .system)
        XCTAssertEqual(n.calls, [])
    }

    // MARK: - Set writes in the active workout (PLANT P5: remove the reschedule in logSet → RED)

    func testLogSet_userUI_activeWorkout_reschedulesTheStaleAlert_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        let set = try benchSet(ctx, in: s, saved: false)
        n.savedState = { !ctx.hasChanges && ((try? ctx.fetchCount(FetchDescriptor<WorkoutSet>())) ?? 0) == 1 }
        try executor(ctx, n).logSet(set, in: s, origin: .userUI)
        XCTAssertEqual(n.calls, [.scheduleStale])
        assertAllAfterTheSave(n)
    }

    func testLogSet_agent_activeWorkout_reschedulesTheStaleAlert_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        n.savedState = { !ctx.hasChanges && ((try? ctx.fetchCount(FetchDescriptor<WorkoutSet>())) ?? 0) == 1 }
        let args = LogSetArgs(sessionID: s.id.uuidString, exerciseID: "bench_press", variationKey: flat,
                              reps: 5, rir: 2, setKind: "working", loadKg: 60)
        _ = try ConfirmedAgentWrite.confirmLogSet(args, context: ctx, executor: executor(ctx, n))
        XCTAssertEqual(n.calls, [.scheduleStale])
        assertAllAfterTheSave(n)
    }

    func testUpdateSet_userUI_activeWorkout_reschedulesTheStaleAlert_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        let set = try benchSet(ctx, in: s)
        n.savedState = { !ctx.hasChanges && set.reps == 8 }
        try executor(ctx, n).updateSet(
            set, loadMode: "external", externalLoadKg: 60, stackPosition: nil, bandLabel: nil,
            reps: 8, setKind: "working", rir: 2, in: s, origin: .userUI)
        XCTAssertEqual(n.calls, [.scheduleStale])
        assertAllAfterTheSave(n)
    }

    func testUpdateSet_agent_activeWorkout_reschedulesTheStaleAlert_afterTheSave() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx)
        let set = try benchSet(ctx, in: s)
        n.savedState = { !ctx.hasChanges && set.externalLoadKg == 62.5 }
        let args = SetEditArgs(target: SetTargetArgs(setID: set.id.uuidString), loadKg: 62.5, reps: nil,
                               setKind: nil, loadMode: nil)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetEdit(
            args, context: ctx, executor: executor(ctx, n)), .wrote)
        XCTAssertEqual(n.calls, [.scheduleStale])
        assertAllAfterTheSave(n)
    }

    /// A set write into a workout that is not active (no screen or tool does this today) reschedules nothing.
    func testLogSet_inAFinishedWorkout_reschedulesNothing() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let s = try session(ctx, status: "finished")
        try executor(ctx, n).logSet(try benchSet(ctx, in: s, saved: false), in: s, origin: .userUI)
        XCTAssertEqual(n.calls, [])
    }

    // MARK: - A write that throws makes no calls (PLANT P4: run the side effects before the write, or regardless
    //          of its result → RED)

    /// A save failure can't be forced on an in-memory store, so the failed-write path is driven by the one throw a
    /// test CAN force: an agent write with no confirmation token, which `run` refuses before the body. Every side
    /// effect sits AFTER `try run(…)`, so any throw out of the write — the gate's or `context.save()`'s — skips it.
    func testAWriteThatThrows_makesNoNotifierCalls() throws {
        let ctx = try freshStore(); let n = RecordingNotifier()
        let exec = executor(ctx, n)
        let active = try session(ctx)
        let set = try benchSet(ctx, in: active)
        XCTAssertThrowsError(try exec.startSession(WorkoutSession(dayKey: "2026-10-07"), origin: .agent))
        XCTAssertThrowsError(try exec.finishSession(active, origin: .agent))
        XCTAssertThrowsError(try exec.finishSession(active, note: "x", audioPath: nil, durationSec: nil, origin: .agent))
        XCTAssertThrowsError(try exec.deleteSession(active, origin: .agent))
        XCTAssertThrowsError(try exec.logSet(try benchSet(ctx, in: active, saved: false), in: active, origin: .agent))
        XCTAssertThrowsError(try exec.updateSet(set, loadMode: "external", externalLoadKg: 70, stackPosition: nil,
                                                bandLabel: nil, reps: 5, setKind: "working", rir: 2, in: active,
                                                origin: .agent))
        XCTAssertEqual(active.status, "active", "nothing was written")
        XCTAssertEqual(n.calls, [], "a write that throws makes no notifier calls")
    }
}
