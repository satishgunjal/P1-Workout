import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 2 Build 2b — the confirmable `finish_session` agent tool and the full
/// start→finish active-session block round-trip. NO API, NO network, in the normal suite.
@MainActor
final class AgentFinishSessionTests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func target(_ session: WorkoutSession) -> SessionTargetArgs {
        SessionTargetArgs(sessionID: session.id.uuidString)
    }

    // MARK: - 3. Full round-trip block flip (PLANT-AND-CATCH on BOTH halves)

    /// none → start → block shows the active session → finish → block back to "No active workout session.".
    ///
    /// PLANT-AND-CATCH (both halves): the START-half assertion (`XCTAssertNotNil(active)`) is exactly what a
    /// no-op start would fail — a no-op start leaves the block nil. The FINISH-half assertion
    /// (`XCTAssertNil(afterFinish)`) is exactly what a no-op finish would fail — a no-op finish leaves the
    /// session active, so the block stays non-nil. Each is RED if its write is a no-op (verified out of band).
    func testRoundTrip_blockFlips_noneToActiveToNone() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)

        XCTAssertNil(StoreActiveSessionContext(context: ctx).current(), "no active session at the start")

        // START → active
        XCTAssertEqual(try ConfirmedAgentWrite.confirmStartSession(context: ctx, executor: executor), .started)
        let active = StoreActiveSessionContext(context: ctx).current()
        XCTAssertNotNil(active, "PLANT-START: the block shows the active session (RED if start were a no-op)")

        // FINISH → none
        let sid = try XCTUnwrap(active).sessionID
        XCTAssertEqual(try ConfirmedAgentWrite.confirmFinishSession(
            SessionTargetArgs(sessionID: sid.uuidString), context: ctx, executor: executor), .finished)

        let afterFinish = StoreActiveSessionContext(context: ctx).current()
        XCTAssertNil(afterFinish, "PLANT-FINISH: the block clears (RED if finish were a no-op)")
        XCTAssertEqual(ActiveSessionContext.block(for: afterFinish), "No active workout session.")
    }

    // MARK: - Finish: happy path writes through the chokepoint

    func testFinish_marksFinished_stampsFinishedAt() throws {
        let ctx = try freshStore()
        let session = WorkoutSession(dayKey: "2026-09-04")   // active
        ctx.insert(session); try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        XCTAssertEqual(try ConfirmedAgentWrite.confirmFinishSession(target(session), context: ctx, executor: executor), .finished)
        XCTAssertEqual(session.status, "finished")
        XCTAssertNotNil(session.finishedAt, "finish stamps an end time")
    }

    // MARK: - Finish WITH a session note (shape (b) — text-only via the bundled overload)

    func testFinishWithNote_setsVerbatimNote_textOnly() throws {
        let ctx = try freshStore()
        let session = WorkoutSession(dayKey: "2026-09-04")   // active
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                              externalLoadKg: 60, reps: 5, orderIndex: 0))   // non-empty
        try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)
        let target = SessionTargetArgs(sessionID: session.id.uuidString, note: "  Felt strong today  ")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmFinishSession(target, context: ctx, executor: executor), .finished)

        XCTAssertEqual(session.status, "finished")
        // PLANT-AND-CATCH RED line: routing the note-carrying finish through the PLAIN overload leaves note nil.
        XCTAssertEqual(session.note, "Felt strong today", "the trimmed verbatim note is saved")
        XCTAssertNil(session.audioPath, "text-only — no audio attached")
        XCTAssertNil(session.durationSec, "text-only — no duration")
    }

    func testFinishWithoutNote_plainFinish_noteStaysNil() throws {
        let ctx = try freshStore()
        let session = WorkoutSession(dayKey: "2026-09-04")
        ctx.insert(session); try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        // No note (and a whitespace-only note is treated as no note).
        XCTAssertEqual(try ConfirmedAgentWrite.confirmFinishSession(target(session), context: ctx, executor: executor), .finished)
        XCTAssertNil(session.note, "a plain finish leaves the session note nil")

        let s2 = WorkoutSession(dayKey: "2026-09-05"); ctx.insert(s2); try ctx.save()
        _ = try ConfirmedAgentWrite.confirmFinishSession(
            SessionTargetArgs(sessionID: s2.id.uuidString, note: "   "), context: ctx, executor: executor)
        XCTAssertNil(s2.note, "a whitespace-only note is a plain finish")
    }

    func testFinishSummary_withNote_showsVerbatim() throws {
        let ctx = try freshStore()
        let session = WorkoutSession(dayKey: "2026-09-04"); ctx.insert(session); try ctx.save()
        let summary = ConfirmedAgentWrite.summaryForFinish(session: session, in: ctx, note: "Felt strong today")
        XCTAssertTrue(summary.contains("Felt strong today"), "card shows the verbatim note: \(summary)")
        XCTAssertTrue(summary.contains("with note"), "card labels the note: \(summary)")
        // No note → no note clause.
        XCTAssertFalse(ConfirmedAgentWrite.summaryForFinish(session: session, in: ctx).contains("with note"))
    }

    // MARK: - Finish: no-write states (gone / already finished)

    func testFinish_gone_noWrite() throws {
        let ctx = try freshStore()
        let keep = WorkoutSession(dayKey: "2026-09-04")
        ctx.insert(keep); try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        let gone = SessionTargetArgs(sessionID: UUID().uuidString)
        guard case .gone = try ConfirmedAgentWrite.confirmFinishSession(gone, context: ctx, executor: executor) else {
            return XCTFail("expected .gone")
        }
        XCTAssertEqual(keep.status, "active", "the real session is untouched")
    }

    func testFinish_alreadyFinished_noWrite() throws {
        let ctx = try freshStore()
        let done = WorkoutSession(dayKey: "2026-09-04", status: "finished")
        ctx.insert(done); try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        guard case .alreadyFinished = try ConfirmedAgentWrite.confirmFinishSession(target(done), context: ctx, executor: executor) else {
            return XCTFail("expected .alreadyFinished")
        }
        XCTAssertEqual(done.status, "finished", "unchanged")
    }

    // MARK: - KEYSTONE — .agent + confirmable finish WITHOUT a token THROWS

    func testKeystone_agentFinishWithoutToken_throws_writesNothing() throws {
        let ctx = try freshStore()
        let session = WorkoutSession(dayKey: "2026-09-04")
        ctx.insert(session); try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        XCTAssertThrowsError(try executor.finishSession(session, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let c) = error else {
                return XCTFail("expected confirmationRequired, got \(error)")
            }
            XCTAssertEqual(c, .finishSession)
        }
        XCTAssertEqual(session.status, "active", "a gated agent finish wrote nothing")
    }

    // MARK: - Finish card names the target (app-formatted date + ALL-sets count, zero-set visible)

    func testFinishSummary_showsFormattedDateAndSetCount() throws {
        let ctx = try freshStore()
        // The stored day ("2026-09-04") differs from the day of startedAt (September 2025): the card names the
        // workout's STORED DAY via SessionFormatting.dateLabel(for: WorkoutDay), exactly like the Today/History cards.
        let started = Date(timeIntervalSince1970: 1_757_600_000)
        let session = WorkoutSession(startedAt: started, dayKey: "2026-09-04")
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                              externalLoadKg: 60, reps: 5, orderIndex: 1, setKind: "working", loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                              externalLoadKg: 60, reps: 5, orderIndex: 2, setKind: "warmup", loadMode: "external"))
        try ctx.save()

        let summary = ConfirmedAgentWrite.summaryForFinish(session: session, in: ctx)
        let line = SessionFormatting.dateLabel(for: WorkoutDay(session))
        XCTAssertEqual(summary, "Finish workout for " + line + " · 2 sets logged",
                       "names the workout's stored-day line: \(summary)")
        XCTAssertFalse(summary.contains(SessionFormatting.dateLabel(started)),
                       "does NOT name the day of startedAt: \(summary)")
        XCTAssertFalse(summary.contains("2026-09-04"), "does NOT show the raw ISO dayKey: \(summary)")
        XCTAssertTrue(summary.contains("2 sets"), "counts ALL sets (working + warmup): \(summary)")

        // Zero-set finish is visible.
        let empty = WorkoutSession(dayKey: "2026-09-05")
        ctx.insert(empty); try ctx.save()
        XCTAssertTrue(ConfirmedAgentWrite.summaryForFinish(session: empty, in: ctx).contains("0 sets"),
                      "a zero-set finish shows 0 sets")
    }
}
