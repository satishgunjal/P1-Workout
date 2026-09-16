import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 2 Build 2a — the confirmable `start_session` agent tool + the shared
/// `SessionFactory`. NO API, NO network, in the normal suite. Covers: the start-half block flip (with a
/// genuine plant-and-catch), the one-active-max guard on confirm, the run() token gate, and the shared
/// factory both clients use.
@MainActor
final class AgentStartSessionTests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    // MARK: - 4. Start-half block flip (PLANT-AND-CATCH)

    /// A confirmed start flips the 3a active-session block from "No active workout session." to the new active
    /// session (present, zero sets).
    ///
    /// PLANT: the `before` assertion (block reports NO active session) is EXACTLY the state a no-op start would
    /// leave — so the post-start `XCTAssertNotNil(after)` is NOT vacuously green. If `confirmStartSession` wrote
    /// nothing, `after` would still be nil and that assertion goes RED. The test genuinely catches a no-op start.
    func testStart_flipsActiveSessionBlock_fromNoneToActive() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)

        let before = StoreActiveSessionContext(context: ctx).current()
        XCTAssertNil(before, "block reports no active session before start (this is the no-op baseline)")
        XCTAssertEqual(ActiveSessionContext.block(for: before), "No active workout session.")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmStartSession(context: ctx, executor: executor), .started)

        let after = StoreActiveSessionContext(context: ctx).current()
        XCTAssertNotNil(after, "start flipped the block to an active session (fails if start were a no-op)")
        XCTAssertEqual(after?.entries.count, 0, "the new session has no logged sets")
        XCTAssertNotEqual(ActiveSessionContext.block(for: after), "No active workout session.",
                          "the block no longer reports 'no active session'")
    }

    // MARK: - 2. One-active-max guard on confirm — already active → no write

    func testConfirm_whenAlreadyActive_writesNothing_reportsAlreadyActive() throws {
        let ctx = try freshStore()
        let existing = WorkoutSession(dayKey: "2026-09-03")   // status defaults "active"
        ctx.insert(existing); try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmStartSession(context: ctx, executor: executor)
        guard case .alreadyActive = outcome else { return XCTFail("expected .alreadyActive, got \(outcome)") }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), 1,
                       "no second session was started while one is active")
    }

    // MARK: - 3. KEYSTONE — .agent + confirmable start WITHOUT a token THROWS

    func testKeystone_agentStartWithoutToken_throws_writesNothing() throws {
        let ctx = try freshStore()
        let session = SessionFactory.newSession(in: ctx)
        let executor = WriteCommandExecutor(context: ctx)

        XCTAssertThrowsError(try executor.startSession(session, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let c) = error else {
                return XCTFail("expected confirmationRequired, got \(error)")
            }
            XCTAssertEqual(c, .startSession)
        }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), 0,
                       "a gated agent start inserted nothing")
    }

    // MARK: - 5. Start card summary shows the APP-FORMATTED date, not the raw ISO dayKey

    func testStartSummary_showsFormattedDate_notRawISO() async throws {
        let ctx = try freshStore()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink,
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))

        _ = try await exec.execute(name: "start_session", argumentsJSON: "{}")

        let summary = try XCTUnwrap(sink.proposals.first).summary
        XCTAssertTrue(summary.contains(SessionFormatting.dateLabel(Date())),
                      "start card shows the app-formatted date (e.g. Mon · Sep 14): \(summary)")
        XCTAssertFalse(summary.contains(DateFormatter.localDayKey(from: Date())),
                       "does NOT show the raw ISO dayKey: \(summary)")
    }

    // MARK: - 1. Shared factory — UI and agent build the session identically

    func testFactory_buildsActiveSession_withBodyweightSnapshotAndDayKey() throws {
        let ctx = try freshStore()
        ctx.insert(BodyweightEntry(weightKg: 80, loggedAt: Date(timeIntervalSince1970: 1_000)))
        ctx.insert(BodyweightEntry(weightKg: 82, loggedAt: Date()))   // most recent
        try ctx.save()

        let session = SessionFactory.newSession(in: ctx, now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(session.status, "active", "a fresh session is active")
        XCTAssertEqual(session.bodyweightKg, 82, "snapshots the MOST-RECENT bodyweight")
        XCTAssertEqual(session.dayKey, DateFormatter.localDayKey(from: Date(timeIntervalSince1970: 0)),
                       "stamps the given day")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), 0,
                       "the factory does not insert — the caller routes it through the executor")
    }
}
