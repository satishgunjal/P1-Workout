import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 2 (discard) — the confirmable `discard_session` agent tool, which HARD-deletes
/// the ACTIVE session and its cascade (sets + notes + audio) through the same `WriteCommandExecutor.deleteSession`
/// funnel the UI discard uses. Active-only by design. NO API, NO network, in the normal suite.
@MainActor
final class AgentDiscardSessionTests: XCTestCase {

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
        let exec = WriteCommandExecutor(context: ctx)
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
        let exec = WriteCommandExecutor(context: ctx)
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
        let exec = WriteCommandExecutor(context: ctx)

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

        let summary = ConfirmedAgentWrite.summaryForDiscard(session: s, in: ctx)

        XCTAssertTrue(summary.contains("2 sets"), "summary names the set count being deleted: \(summary)")
        XCTAssertTrue(summary.contains("cannot be undone"), "summary states irreversibility: \(summary)")
        XCTAssertTrue(summary.contains(SessionFormatting.dateLabel(s.startedAt)),
                      "summary names the target day in the app format (e.g. Mon · Sep 14): \(summary)")
        XCTAssertFalse(summary.contains(s.dayKey), "does NOT show the raw ISO dayKey: \(summary)")
    }

    // MARK: - Token gate: .agent delete without a token THROWS

    func testTokenGate_agentDeleteSession_throwsWithoutToken() throws {
        let ctx = try freshStore()
        let s = try populatedActiveSession(in: ctx)
        let exec = WriteCommandExecutor(context: ctx)

        XCTAssertThrowsError(try exec.deleteSession(s, origin: .agent),
                             "deleteSession on .agent without a token must throw the gate error")
        XCTAssertFalse(try sessionRows(ctx).isEmpty, "the throwing gate must not have deleted anything")
    }
}
