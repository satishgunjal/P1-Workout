import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for the SOFT empty-workout-finish rule (2026-09-16) on the AGENT surface: finishing a
/// ZERO-set session does NOT emit a single silent finish card — it emits the TWO-card OFFER (finish-anyway +
/// discard) and returns the "empty" choice message. A non-empty finish is unchanged. Also pins the SHARED
/// `WorkoutRepository.isSessionEmpty` helper both the agent and the UI gate on. NO API, NO network.
@MainActor
final class AgentEmptyFinishTests: XCTestCase {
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

    @discardableResult
    private func activeSession(in ctx: ModelContext) throws -> WorkoutSession {
        let s = WorkoutSession(dayKey: "2026-09-16")   // active
        ctx.insert(s); try ctx.save()
        return s
    }

    private func logASet(_ s: WorkoutSession, in ctx: ModelContext) throws {
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, orderIndex: 0))
        try ctx.save()
    }

    private func proposeFinish(_ s: WorkoutSession, in ctx: ModelContext) async throws -> WriteProposalSink {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink,
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        _ = try await exec.execute(name: "finish_session",
                                   argumentsJSON: #"{"sessionId":"\#(s.id.uuidString)"}"#)
        return sink
    }

    // MARK: - Shared helper

    func testSharedHelper_isSessionEmpty_trueAtZero_falseAtOne() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let repo = WorkoutRepository(context: ctx)
        XCTAssertTrue(repo.isSessionEmpty(s), "no sets → empty")
        try logASet(s, in: ctx)
        XCTAssertFalse(repo.isSessionEmpty(s), "one set → not empty")
    }

    // MARK: - Empty finish → the TWO-card offer (finish-anyway + discard)

    func testEmptyFinish_emitsTwoCardOffer_notSilentFinish() async throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)   // ZERO sets

        let sink = try await proposeFinish(s, in: ctx)

        // PLANT-AND-CATCH RED line: with the empty-check forced to report non-empty, this emits ONE finish card
        // and count == 2 fails.
        XCTAssertEqual(sink.proposals.count, 2, "an empty finish must offer BOTH finish-anyway and discard")
        XCTAssertEqual(sink.proposals[0].command, .finishSession, "card A = finish anyway")
        XCTAssertEqual(sink.proposals[1].command, .deleteSession, "card B = discard")
        guard case .finishSession = sink.proposals[0].payload else { return XCTFail("A must carry a finish payload") }
        guard case .discardSession = sink.proposals[1].payload else { return XCTFail("B must carry a discard payload") }
        // The discard card conveys irreversibility.
        XCTAssertTrue(sink.proposals[1].summary.contains("cannot be undone"),
                      "the discard card states irreversibility: \(sink.proposals[1].summary)")
        // Both cards are still pending (nothing written yet).
        XCTAssertTrue(sink.proposals.allSatisfy { $0.state == .pending })
    }

    // MARK: - Non-empty finish → the single normal finish card (unchanged)

    func testNonEmptyFinish_singleFinishCard_unchanged() async throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        try logASet(s, in: ctx)   // one set → not empty

        let sink = try await proposeFinish(s, in: ctx)

        XCTAssertEqual(sink.proposals.count, 1, "a non-empty finish is a single card")
        XCTAssertEqual(sink.proposals[0].command, .finishSession)
    }

    // MARK: - The offer's cards write correctly when confirmed

    func testEmptyOffer_finishAnywayCard_finishesTheEmptySession() async throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let sink = try await proposeFinish(s, in: ctx)
        guard case let .finishSession(finishTarget) = sink.proposals[0].payload else { return XCTFail("no finish payload") }

        let outcome = try ConfirmedAgentWrite.confirmFinishSession(finishTarget, context: ctx,
                                                                   executor: executor(ctx))

        XCTAssertEqual(outcome, .finished)
        XCTAssertEqual(s.status, "finished", "finish-anyway finishes the empty workout")
    }

    func testEmptyOffer_discardCard_discardsTheEmptySession() async throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let sink = try await proposeFinish(s, in: ctx)
        guard case let .discardSession(discardTarget) = sink.proposals[1].payload else { return XCTFail("no discard payload") }

        let outcome = try ConfirmedAgentWrite.confirmDiscardSession(discardTarget, context: ctx,
                                                                    executor: executor(ctx))

        XCTAssertEqual(outcome, .discarded)
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<WorkoutSession>()).isEmpty, "discard removes the empty session")
    }

    // MARK: - Empty + a supplied note → the note rides finish-anyway; discard ignores it

    func testEmptyOffer_withNote_finishAnywayCarriesNote_discardIgnores() async throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)   // ZERO sets
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink,
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        _ = try await exec.execute(name: "finish_session",
                                   argumentsJSON: #"{"sessionId":"\#(s.id.uuidString)","note":"leg day done"}"#)

        XCTAssertEqual(sink.proposals.count, 2, "still the two-card offer")
        guard case let .finishSession(finishTarget) = sink.proposals[0].payload else { return XCTFail("no finish payload") }
        guard case let .discardSession(discardTarget) = sink.proposals[1].payload else { return XCTFail("no discard payload") }
        XCTAssertEqual(finishTarget.note, "leg day done", "the finish-anyway card carries the note")
        XCTAssertNil(discardTarget.note, "the discard card carries NO note")
        XCTAssertTrue(sink.proposals[0].summary.contains("leg day done"), "the offer's finish card shows the verbatim note")

        // Confirming finish-anyway finishes WITH the note.
        let outcome = try ConfirmedAgentWrite.confirmFinishSession(finishTarget, context: ctx,
                                                                   executor: executor(ctx))
        XCTAssertEqual(outcome, .finished)
        XCTAssertEqual(s.status, "finished")
        XCTAssertEqual(s.note, "leg day done", "finish-anyway saved the note")
    }
}
