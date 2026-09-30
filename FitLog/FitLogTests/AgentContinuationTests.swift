import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.3c — Coach multi-step continuation (Issue A). After a user CONFIRMS a write and no confirm
/// card is left pending, Coach runs ONE continuation turn so the model proposes the next step of a
/// multi-step request — or says the task is done and stops — with no user nudge. Confirmations STAY: a
/// continuation only makes the model PROPOSE; it never auto-executes a write.
///
/// NO live network (LOCKED #5): a scripted, request-recording provider throughout. These are structured
/// for plant-and-catch — each asserts the BEFORE/AFTER of the invariant it guards.
@MainActor
final class AgentContinuationTests: XCTestCase {

    // MARK: - Stubs

    /// Returns a scripted event list per `send`, in order, and RECORDS every request so the continuation's
    /// message shape can be inspected. A missing script falls back to a plain text answer (so an unexpected
    /// extra round completes rather than hangs).
    @MainActor private final class ScriptedRecordingProvider: LLMProvider {
        private var scripts: [[LLMEvent]]
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }

        init(_ scripts: [[LLMEvent]]) { self.scripts = scripts }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task {
                    for event in events { continuation.yield(event) }
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// An active session in the store; returns it so a `log_set`/`finish_session` can target its id.
    @discardableResult
    private func activeSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-09-21")   // status defaults "active"
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// A settled Coach model carrying `proposals` on ONE injected exchange (via the production
    /// `pendingWrites:` seam), consent granted, wired to `provider`. No AgentTurn is inserted — the
    /// injected exchange is a thread entry only, so `StoreConversationHistory` sees an empty log.
    private func model(_ ctx: ModelContext, provider: LLMProvider,
                       proposals: [WriteProposal]) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                   phase: .completed, answer: "Ready.", question: "do the thing",
                   pendingWrites: proposals)
    }

    private func logSetProposal(session: WorkoutSession, reps: Int) -> WriteProposal {
        // The CANONICAL key — these proposals are CONFIRMED, and confirmLogSet refuses a partial key (Issue 1 step 1).
        let args = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", reps: reps, rir: nil,
                              setKind: "working", loadKg: 60)
        return WriteProposal(command: .logSet, payload: .logSet(args), summary: "Log Bench Press: 60 × \(reps)")
    }

    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// Give any not-expected continuation a chance to fire, so "fires NO continuation" is a real wait, not
    /// a race that passes by checking too early.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    private func role(of message: LLMMessage) -> LLMMessage.Role? {
        if case .text(let r, _) = message.kind { return r }
        return nil
    }
    private func content(of message: LLMMessage) -> String {
        if case .text(_, let c) = message.kind { return c }
        return ""
    }

    // MARK: - 1. D1/D2 — a confirm clearing the LAST pending card fires exactly one continuation

    func testConfirmClearingLastPendingCard_firesOneContinuationThroughPerform() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = ScriptedRecordingProvider([[.textDelta("Next up: I'll log your squats."), .completed]])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await wait { provider.sendCount == 1 && m.phase == .completed }

        // The write applied...
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 1, "the confirmed set was written")
        // ...and EXACTLY ONE continuation ran, through the loop.
        XCTAssertEqual(provider.sendCount, 1, "exactly one continuation turn")
        XCTAssertEqual(m.continuationDepth, 1, "one continuation since the confirm")
        // A new exchange (the continuation's answer) joined the thread — self-driven, no question.
        XCTAssertEqual(m.thread.count, 2, "the continuation's answer joined the thread")
        XCTAssertEqual(m.thread.last?.userText, "", "a continuation carries no user question")
        XCTAssertEqual(m.thread.last?.answer, "Next up: I'll log your squats.")
    }

    // MARK: - 2. D1 — a confirm that leaves a pending card fires NO continuation

    func testConfirmWithAnotherCardPending_firesNoContinuation() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = ScriptedRecordingProvider([])
        let m = model(ctx, provider: provider,
                      proposals: [logSetProposal(session: session, reps: 5),
                                  logSetProposal(session: session, reps: 8)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let first = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, first)      // one of TWO cards
        await settleQuiet()

        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 1, "the confirmed set was written")
        XCTAssertEqual(provider.sendCount, 0, "a card is still pending — no continuation yet")
        XCTAssertEqual(m.continuationDepth, 0)
        XCTAssertTrue(m.thread.last?.proposals.contains { $0.state == .pending } ?? false,
                      "the second card is still awaiting the user")
    }

    // MARK: - 3. D6 — a resolved-no-write (reject/gone) confirm fires NO continuation

    func testGoneConfirm_firesNoContinuation() async throws {
        let ctx = try makeContext()
        let provider = ScriptedRecordingProvider([])
        // A change_set_rir targeting a set that does not exist → confirm resolves to .gone, writes nothing.
        let rir = WriteProposal(command: .updateSetRIR,
                                payload: .setRIR(SetRIRArgs(target: SetTargetArgs(setID: UUID().uuidString), rir: 1)),
                                summary: "RIR change")
        let m = model(ctx, provider: provider, proposals: [rir])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await settleQuiet()

        XCTAssertEqual(m.thread.last?.proposals.first?.state, .gone, "nothing was written")
        XCTAssertEqual(provider.sendCount, 0, "a no-write confirm does not continue (D6)")
        XCTAssertEqual(m.continuationDepth, 0)
    }

    // MARK: - 4. D6 — cancelling a card fires NO continuation

    func testCancel_firesNoContinuation() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = ScriptedRecordingProvider([])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.cancelWrite(exchangeID, proposalID)
        await settleQuiet()

        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 0, "cancel writes nothing")
        XCTAssertEqual(provider.sendCount, 0, "cancel is the user steering — no continuation (D6)")
    }

    // MARK: - 5. D3d — a continuation persists NO user text and re-sends assistant-only

    func testContinuation_persistsEmptyUserText_andHistoryReSendsAssistantOnly() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = ScriptedRecordingProvider([[.textDelta("All done — your workout is copied."), .completed]])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await wait { provider.sendCount == 1 && m.phase == .completed }

        // The persisted continuation turn carries NO user text.
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1, "the continuation wrote exactly one AgentTurn")
        XCTAssertEqual(turns.first?.userText, "", "a continuation persists empty user text (D3d)")
        XCTAssertEqual(turns.first?.responseText, "All done — your workout is copied.")

        // And the history provider re-sends it as an ASSISTANT-only message — never a fabricated user turn.
        let history = StoreConversationHistory(context: ctx).priorExchanges(limit: 10)
        XCTAssertFalse(history.contains { role(of: $0) == .user },
                       "no fabricated user message enters the re-sent history (D3d)")
        XCTAssertTrue(history.contains { role(of: $0) == .assistant && content(of: $0) == "All done — your workout is copied." },
                      "the continuation's answer is carried forward for continuity")
    }

    // MARK: - 6. Crux + D3d — the continuation turn is driven by a trailing SYSTEM signal, no user message

    func testContinuationRequest_endsWithSystemSignal_neverAUserMessage() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = ScriptedRecordingProvider([[.textDelta("Logging squats next."), .completed]])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await wait { provider.sendCount == 1 }

        let messages = try XCTUnwrap(provider.requests.first).messages
        // The turn is driven with NO user message at all — the last item is the SYSTEM continuation signal.
        XCTAssertFalse(messages.contains { role(of: $0) == .user },
                       "a continuation request carries no user message (D3d): \(messages.map { role(of: $0) })")
        XCTAssertEqual(role(of: try XCTUnwrap(messages.last)), .system, "the trailing item is a system message")
        XCTAssertTrue(content(of: messages.last!).contains("CONTINUATION"),
                      "the trailing system message is the outcome signal")
        XCTAssertTrue(content(of: messages.last!).contains("Logged"),
                      "the signal names the action that was just applied (D3b)")
    }

    // MARK: - 7. Safety — a continuation's own write still BAILS to a proposal; nothing auto-executes

    func testContinuationWriteTool_bailsToProposal_doesNotAutoExecute() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        // The continuation proposes a finish_session (round 1 = tool call, round 2 = text after the bail).
        let finishArgs = "{\"sessionId\":\"\(session.id.uuidString)\"}"
        let provider = ScriptedRecordingProvider([
            [.toolCall(id: "c1", name: "finish_session", argumentsJSON: finishArgs), .completed],
            [.textDelta("Want me to finish this workout?"), .completed],
        ])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await wait { m.thread.count == 2 && m.phase == .completed }

        // The session is STILL active — the continuation's finish proposal was NOT auto-applied.
        let refreshed = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>()).first)
        XCTAssertEqual(refreshed.status, "active", "a continuation NEVER auto-executes a write")
        // It surfaced a pending confirm card instead (bail-and-restart, inherited through the continuation).
        let continuationProposals = try XCTUnwrap(m.thread.last?.proposals)
        XCTAssertTrue(continuationProposals.contains { $0.command == .finishSession && $0.state == .pending },
                      "the continuation's write bailed to a pending confirm card")
    }

    // MARK: - 8. D5 — one confirm ⇒ at most one continuation; continuations cannot chain

    func testOneConfirmFiresAtMostOneContinuation_andCannotChain() async throws {
        XCTAssertEqual(CoachModel.maxConsecutiveContinuations, 2, "the continuation cap value (D5)")

        let ctx = try makeContext()
        let session = try activeSession(ctx)
        // The continuation answers with plain text (no new card), so nothing else is pending afterward.
        let provider = ScriptedRecordingProvider([[.textDelta("Done — nothing left to do."), .completed]])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await wait { provider.sendCount == 1 && m.phase == .completed }
        // Give any (buggy) self-chained continuation time to fire.
        await settleQuiet()

        XCTAssertEqual(provider.sendCount, 1,
                       "the continuation did NOT chain into another — a continuation never fires a continuation")
        XCTAssertEqual(m.continuationDepth, 1, "still one since the confirm; a fresh confirm is required to continue again")
    }

    // MARK: - 9. A user message resets the chain counter (D5)

    func testUserMessageResetsContinuationDepth() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let provider = ScriptedRecordingProvider([
            [.textDelta("Continued."), .completed],   // the continuation
            [.textDelta("New answer."), .completed],  // the later user send
        ])
        let m = model(ctx, provider: provider, proposals: [logSetProposal(session: session, reps: 5)])
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        let proposalID = try XCTUnwrap(m.thread.last?.proposals.first?.id)

        m.confirmWrite(exchangeID, proposalID)
        await wait { m.continuationDepth == 1 && m.phase == .completed }

        m.input = "actually, how did last week go?"
        m.sendTapped()
        XCTAssertEqual(m.continuationDepth, 0, "a fresh user message resets the continuation chain (D5)")
    }
}
