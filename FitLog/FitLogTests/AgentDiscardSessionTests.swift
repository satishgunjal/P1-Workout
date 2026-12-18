import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 2 (discard) — the confirmable `discard_session` agent tool, which HARD-deletes
/// the ACTIVE session and its cascade (sets + notes + audio) through the same `WriteCommandExecutor.deleteSession`
/// funnel the UI discard uses. Active-only by design. NO API, NO network, in the normal suite.
@MainActor
final class AgentDiscardSessionTests: XCTestCase {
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

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func target(_ session: WorkoutSession) -> SessionTargetArgs {
        SessionTargetArgs(sessionID: session.id.uuidString)
    }

    /// An ACTIVE session with two logged sets and a text note — the realistic discard target + its cascade.
    @discardableResult
    private func populatedActiveSession(in ctx: ModelContext) throws -> WorkoutSession {
        let s = WorkoutSession(dayKey: "2026-09-16")   // status defaults "active"
        ctx.insert(s)
        let vk = "bench_press|angle=flat|equipment=barbell"
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: vk,
                              externalLoadKg: 60, reps: 5, orderIndex: 0))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: vk,
                              externalLoadKg: 60, reps: 5, orderIndex: 1))
        ctx.insert(ExerciseNote(sessionID: s.id, exerciseID: "bench_press", variationKey: vk, text: "felt strong"))
        try ctx.save()
        return s
    }

    private func sessionRows(_ ctx: ModelContext) throws -> [WorkoutSession] {
        try ctx.fetch(FetchDescriptor<WorkoutSession>())
    }
    private func setRows(for sid: UUID, in ctx: ModelContext) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid }))
    }
    private func noteRows(for sid: UUID, in ctx: ModelContext) throws -> [ExerciseNote] {
        try ctx.fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.sessionID == sid }))
    }

    // MARK: - Discard an active session → the session AND its cascade are gone

    func testDiscard_activeSession_deletesSessionAndChildren() throws {
        let ctx = try freshStore()
        let s = try populatedActiveSession(in: ctx)
        let sid = s.id
        let exec = executor(ctx)
        XCTAssertEqual(try setRows(for: sid, in: ctx).count, 2, "precondition: 2 sets logged")

        let outcome = try ConfirmedAgentWrite.confirmDiscardSession(target(s), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .discarded)
        // PLANT-AND-CATCH RED line: a confirmDiscardSession that skips the executor delete (or the token mint)
        // leaves the session live, and these three assertions fail.
        XCTAssertTrue(try sessionRows(ctx).isEmpty, "the WorkoutSession row must be gone after discard")
        XCTAssertTrue(try setRows(for: sid, in: ctx).isEmpty, "its sets must be cascade-deleted")
        XCTAssertTrue(try noteRows(for: sid, in: ctx).isEmpty, "its notes must be cascade-deleted")
    }

    // MARK: - Gone session → rejected, no delete

    func testDiscard_goneSession_rejected() throws {
        let ctx = try freshStore()
        let exec = executor(ctx)
        let bogus = SessionTargetArgs(sessionID: UUID().uuidString)

        let outcome = try ConfirmedAgentWrite.confirmDiscardSession(bogus, context: ctx, executor: exec)

        XCTAssertEqual(outcome, .unavailable(ConfirmedAgentWrite.sessionGoneMessage))
    }

    // MARK: - Finished session → rejected (active-only), no delete

    func testDiscard_finishedSession_rejected_notDeleted() throws {
        let ctx = try freshStore()
        let s = try populatedActiveSession(in: ctx)
        s.status = "finished"; s.finishedAt = Date()
        try ctx.save()
        let sid = s.id
        let exec = executor(ctx)

        let outcome = try ConfirmedAgentWrite.confirmDiscardSession(target(s), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .unavailable(ConfirmedAgentWrite.sessionGoneMessage),
                       "a finished workout is not a discardable ACTIVE target")
        XCTAssertFalse(try sessionRows(ctx).isEmpty, "a finished session must NOT be deleted")
        XCTAssertEqual(try setRows(for: sid, in: ctx).count, 2, "its sets must be untouched")
    }

    // MARK: - Confirm card names the set count + states irreversibility

    func testDiscard_summary_namesCountAndIrreversibility() throws {
        let ctx = try freshStore()
        let s = try populatedActiveSession(in: ctx)   // 2 sets
        // The stored day differs from the day of startedAt (September 2025): the card names the STORED DAY.
        s.dayKey = "2026-09-04"
        s.startedAt = Date(timeIntervalSince1970: 1_757_600_000)
        try ctx.save()
        let line = SessionFormatting.dateLabel(for: WorkoutDay(s))

        let summary = ConfirmedAgentWrite.summaryForDiscard(session: s, in: ctx)

        XCTAssertEqual(summary, line + " — 2 sets will be permanently deleted. This cannot be undone.",
                       "summary names the workout's stored-day line, the count and irreversibility: \(summary)")
        XCTAssertFalse(summary.contains(SessionFormatting.dateLabel(s.startedAt)),
                       "does NOT name the day of startedAt: \(summary)")
        XCTAssertTrue(summary.contains("2 sets"), "summary names the set count being deleted: \(summary)")
        XCTAssertTrue(summary.contains("cannot be undone"), "summary states irreversibility: \(summary)")
        XCTAssertTrue(summary.contains(line),
                      "summary names the target day in the app format (e.g. Fri · Sep 4): \(summary)")
        XCTAssertFalse(summary.contains(s.dayKey), "does NOT show the raw ISO dayKey: \(summary)")
    }

    // MARK: - Token gate: .agent delete without a token THROWS

    func testTokenGate_agentDeleteSession_throwsWithoutToken() throws {
        let ctx = try freshStore()
        let s = try populatedActiveSession(in: ctx)
        let exec = executor(ctx)

        XCTAssertThrowsError(try exec.deleteSession(s, origin: .agent),
                             "deleteSession on .agent without a token must throw the gate error")
        XCTAssertFalse(try sessionRows(ctx).isEmpty, "the throwing gate must not have deleted anything")
    }

    // MARK: - (ga) The audio seams: a discard removes its recording from the TEST's folder, never the real one

    /// An active session holding a recording in this test's own folder; returns the recording's URL there.
    private func activeSessionWithRecording(in ctx: ModelContext) throws -> (WorkoutSession, URL) {
        let s = try populatedActiveSession(in: ctx)
        let name = VoiceNoteStore.filename(for: s.id)
        s.audioPath = name; s.durationSec = 3
        try ctx.save()
        let file = sandbox.audio.appendingPathComponent(name)
        try Data("take".utf8).write(to: file)
        return (s, file)
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// `WriteCommandExecutor(…, audioDirectoryOverride:)` reaches the delete: the confirmed discard removes the
    /// session's recording from the test's folder. Without the seam the delete would look in the real `VoiceNotes/`
    /// and this file would stay.
    func testDiscard_throughTheExecutorsAudioSeam_removesTheRecordingFromTheTestsFolder() throws {
        let ctx = try freshStore()
        let (s, file) = try activeSessionWithRecording(in: ctx)

        XCTAssertEqual(try ConfirmedAgentWrite.confirmDiscardSession(target(s), context: ctx, executor: executor(ctx)),
                       .discarded)
        XCTAssertTrue(try sessionRows(ctx).isEmpty, "the session is discarded")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path),
                       "the recording is removed from the folder the executor was given")
    }

    /// `CoachModel(…, audioDirectoryOverride:)` reaches its confirm's executor: a discard card confirmed in Coach removes
    /// the session's recording from the test's folder. Without the seam the confirm's executor would look in the real
    /// `VoiceNotes/` and this file would stay.
    func testDiscard_confirmedInCoach_throughCoachModelsAudioSeam_removesTheRecordingFromTheTestsFolder() throws {
        let ctx = try freshStore()
        let (s, file) = try activeSessionWithRecording(in: ctx)
        let discard = WriteProposal(command: .deleteSession, payload: .discardSession(target(s)), summary: "Discard")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { ScriptedAgentProvider(.text("")) },
                           phase: .completed, answer: "Ready.", question: "discard my workout", pendingWrites: [discard],
                           audioDirectoryOverride: sandbox.audio)

        m.confirmWrite(try XCTUnwrap(m.thread.last).id, discard.id)

        XCTAssertTrue(try sessionRows(ctx).isEmpty, "the confirmed card discarded the session")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path),
                       "the recording is removed from the folder Coach was given")
    }
}
