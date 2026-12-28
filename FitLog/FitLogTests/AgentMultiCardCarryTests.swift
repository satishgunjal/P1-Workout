import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent write-tools Slice 3b-1c — the N-proposal (multi-card) carry. NO API, NO
/// network, in the normal suite. Proves: the sink APPENDS (not last-write-wins); each proposal carries its
/// OWN lifecycle state keyed by a STABLE id; confirm/cancel resolve one card without disturbing siblings; id
/// targeting hits only its own card beside a cancelled sibling; the run() gate still throws per proposal; and the single-proposal
/// path is behaviorally unchanged (parity).
@MainActor
final class AgentMultiCardCarryTests: XCTestCase {

    // MARK: - Fixtures

    private func freshStore() throws -> (ModelContext, WorkoutSession) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let session = WorkoutSession(dayKey: "2026-09-03")
        context.insert(session)
        try context.save()
        return (context, session)
    }

    @discardableResult
    private func insertSet(_ context: ModelContext, _ session: WorkoutSession,
                           reps: Int = 5, loadKg: Double = 60, order: Int = 1) throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                             externalLoadKg: loadKg, reps: reps, rir: 2, orderIndex: order,
                             setKind: "working", loadMode: "external")
        context.insert(set)
        try context.save()
        return set
    }

    private func editProposal(_ set: WorkoutSet, loadKg: Double) -> WriteProposal {
        WriteProposal(command: .updateSet,
                      payload: .editSet(SetEditArgs(target: SetTargetArgs(setID: set.id.uuidString),
                                                    loadKg: loadKg, reps: nil, setKind: nil, loadMode: nil)),
                      summary: "Edit set")
    }
    private func deleteProposal(_ set: WorkoutSet) -> WriteProposal {
        WriteProposal(command: .deleteSet, payload: .deleteSet(SetTargetArgs(setID: set.id.uuidString)),
                      summary: "Delete set")
    }

    private func model(_ ctx: ModelContext, proposals: [WriteProposal]) -> CoachModel {
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        // A non-empty `answer` seeds ONE settled exchange carrying `pendingWrites` (the capture-seam path) —
        // no live turn needed to exercise confirm/cancel over the array.
        return CoachModel(context: ctx, consent: consent, makeProvider: { ScriptedAgentProvider(.text("")) },
                          answer: "Ready — confirm below.", question: "do stuff", pendingWrites: proposals)
    }

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    // MARK: - 2. Sink APPENDS (the bug the widening fixes)

    func testSink_appends_notLastWriteWins() {
        let sink = WriteProposalSink()
        let a = WriteProposal(command: .logSet,
                              payload: .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                                                          variationKey: "bench_press", reps: 5, rir: nil,
                                                          setKind: "working", loadKg: 60)),
                              summary: "A")
        let b = WriteProposal(command: .deleteSet, payload: .deleteSet(SetTargetArgs(setID: UUID().uuidString)),
                              summary: "B")
        sink.record(a)
        sink.record(b)
        XCTAssertEqual(sink.proposals.map(\.id), [a.id, b.id], "both proposals kept, in proposal order")
    }

    // MARK: - 1. PARITY — one proposal behaves as before

    /// A single-proposal exchange: one pending card, confirm writes and moves it to .confirmed(verb) — the
    /// same lifecycle as the pre-3b-1c scalar path, now expressed per-proposal.
    func testParity_oneProposal_confirmsAndWrites() throws {
        let (ctx, session) = try freshStore()
        let set = try insertSet(ctx, session, loadKg: 60)
        let m = model(ctx, proposals: [editProposal(set, loadKg: 62.5)])

        XCTAssertEqual(m.thread.count, 1)
        XCTAssertEqual(m.thread[0].proposals.count, 1)
        XCTAssertEqual(m.thread[0].proposals[0].state, .pending)

        m.confirmWrite(m.thread[0].id, m.thread[0].proposals[0].id)

        XCTAssertEqual(m.thread[0].proposals[0].state, .confirmed(verb: "Updated"))
        XCTAssertEqual(set.externalLoadKg, 62.5, "the single write happened, as before")
    }

    /// A no-text turn that CARRIED a recorded proposal now APPENDS its card (Phase 5.3c Mode-1 fix). The old
    /// settle guard (`if !turn.responseText.isEmpty`) mirrored the history inclusion rule back when "no text"
    /// meant "nothing to show" — true before write-tools. Once a no-text turn can carry a CONFIRM CARD, dropping
    /// it is the Mode-1 silent stall: the user's write card silently vanishes. So a turn now joins the thread
    /// when it produced TEXT **or** a card. Driven through a REAL turn whose tool records a proposal then
    /// answers empty. (The companion below pins the retained boundary: a truly-empty turn still drops.)
    func testParity_noTextTurn_withProposal_appendsItsCard() async throws {
        let (ctx, session) = try freshStore()
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        // A CANONICAL key — the log_set handler now refuses a partial one before any card exists (Issue 1 step 1).
        let argsJSON = "{\"sessionId\":\"\(session.id.uuidString)\",\"exerciseId\":\"bench_press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\",\"reps\":5}"
        let provider = ToolThenEmptyProvider(logSetArgsJSON: argsJSON)
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { provider })

        m.input = "log a set"
        m.sendTapped()
        await wait { m.phase == .completed }

        XCTAssertEqual(m.thread.count, 1, "a no-text turn carrying a proposal now joins the thread (Mode-1 fix)")
        XCTAssertEqual(m.thread[0].answer, "", "no prose — the exchange is card-only")
        XCTAssertTrue(m.thread[0].proposals.contains { $0.command == .logSet },
                      "its recorded confirm card is present, not dropped")
        // And the tool genuinely ran (not skipped): a tool RESULT item means the loop executed our log_set call.
        // Inspect the stored requests HERE, on the main actor.
        let requests = provider.requests
        let sawToolExecuted = requests.contains { req in
            req.messages.contains { if case .toolResult = $0.kind { return true }; return false }
        }
        XCTAssertTrue(sawToolExecuted, "the write tool ran and recorded the proposal now shown on the card")
    }

    /// COMPANION — the boundary the Mode-1 fix deliberately PRESERVES: a truly-empty no-text turn (NO text AND
    /// NO recorded proposal) still drops — it joins no exchange. This pins that only a CARD (or text) earns a
    /// place in the thread, so a future change cannot silently start appending genuinely-empty turns.
    func testParity_noTextTurn_noProposal_stillDrops() async throws {
        let (ctx, _) = try freshStore()
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        let provider = EmptyTurnProvider()   // no toolCall, no text
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { provider })

        m.input = "hmm"
        m.sendTapped()
        await wait { m.phase == .completed }

        XCTAssertEqual(m.thread.count, 0, "no text AND no proposal → nothing to show → the turn joins no exchange")
    }

    // MARK: - 3 & 4. Independent confirm / cancel

    func testTwoCards_confirmB_writesB_leavesAPending() throws {
        let (ctx, session) = try freshStore()
        let set1 = try insertSet(ctx, session, loadKg: 60, order: 1)
        let set2 = try insertSet(ctx, session, loadKg: 65, order: 2)
        let m = model(ctx, proposals: [editProposal(set1, loadKg: 61), editProposal(set2, loadKg: 66)])
        let ex = m.thread[0].id
        let (a, b) = (m.thread[0].proposals[0].id, m.thread[0].proposals[1].id)

        m.confirmWrite(ex, b)

        XCTAssertEqual(m.thread[0].proposals[1].state, .confirmed(verb: "Updated"), "B confirmed")
        XCTAssertEqual(set2.externalLoadKg, 66, "B wrote")
        XCTAssertEqual(m.thread[0].proposals[0].state, .pending, "A untouched, still pending")
        XCTAssertEqual(set1.externalLoadKg, 60, "A unwritten")
        _ = a
    }

    func testTwoCards_cancelA_marksACancelled_leavesBPending() throws {
        let (ctx, session) = try freshStore()
        let set1 = try insertSet(ctx, session, loadKg: 60, order: 1)
        let set2 = try insertSet(ctx, session, loadKg: 65, order: 2)
        let m = model(ctx, proposals: [editProposal(set1, loadKg: 61), editProposal(set2, loadKg: 66)])
        let ex = m.thread[0].id
        let (a, b) = (m.thread[0].proposals[0].id, m.thread[0].proposals[1].id)

        m.cancelWrite(ex, a)

        XCTAssertEqual(m.thread[0].proposals.map(\.id), [a, b], "A stays in its place on cancel; B untouched")
        XCTAssertEqual(m.thread[0].proposals[0].state, .cancelled, "A cancelled")
        XCTAssertEqual(m.thread[0].proposals[1].state, .pending, "B still pending")
        XCTAssertEqual(set1.externalLoadKg, 60, "cancel wrote nothing")
    }

    // MARK: - 5. Mixed outcomes — each proposal resolves independently

    func testMixedOutcomes_oneConfirmedOneGone() throws {
        let (ctx, session) = try freshStore()
        let set1 = try insertSet(ctx, session, loadKg: 60, order: 1)
        let set2 = try insertSet(ctx, session, loadKg: 65, order: 2)
        let m = model(ctx, proposals: [editProposal(set1, loadKg: 61), deleteProposal(set2)])
        let ex = m.thread[0].id
        // Confirm does NOT remove from the array (only cancel does), so A stays at index 0, B at index 1.
        let (a, b) = (m.thread[0].proposals[0].id, m.thread[0].proposals[1].id)

        // The delete's target vanishes between propose and tap.
        ctx.delete(set2); try ctx.save()

        m.confirmWrite(ex, a)   // A: a live set → writes
        m.confirmWrite(ex, b)   // B: target gone → .gone, no write

        XCTAssertEqual(m.thread[0].proposals[0].state, .confirmed(verb: "Updated"), "A confirmed")
        XCTAssertEqual(set1.externalLoadKg, 61, "A wrote")
        XCTAssertEqual(m.thread[0].proposals[1].state, .gone, "B independently shows set-gone")
    }

    // MARK: - 6. Id-not-index — confirm by id after a sibling was cancelled

    /// Cancel A (no compaction: A stays at index 0 as `.cancelled`, B at index 1), then confirm B BY ID. The id
    /// targets B alone: B confirms and writes; A stays cancelled and never writes.
    func testConfirmByID_afterASiblingWasCancelled_writesOnlyItsOwnCard() throws {
        let (ctx, session) = try freshStore()
        let set1 = try insertSet(ctx, session, loadKg: 60, order: 1)
        let set2 = try insertSet(ctx, session, loadKg: 65, order: 2)
        let m = model(ctx, proposals: [editProposal(set1, loadKg: 61), editProposal(set2, loadKg: 66)])
        let ex = m.thread[0].id
        let (a, b) = (m.thread[0].proposals[0].id, m.thread[0].proposals[1].id)

        m.cancelWrite(ex, a)                 // no compaction: [A (cancelled), B]
        XCTAssertEqual(m.thread[0].proposals.map(\.id), [a, b])

        m.confirmWrite(ex, b)                // by id → hits B

        XCTAssertEqual(m.thread[0].proposals[1].state, .confirmed(verb: "Updated"), "B confirmed")
        XCTAssertEqual(set2.externalLoadKg, 66, "B wrote — id targeting hit the right proposal")
        XCTAssertEqual(m.thread[0].proposals[0].state, .cancelled, "A still cancelled")
        XCTAssertEqual(set1.externalLoadKg, 60, "A (cancelled) never wrote")
    }

    // MARK: - 7. KEYSTONE — the run() gate still throws per proposal (no token)

    func testKeystone_agentWriteWithoutToken_stillThrows() throws {
        let (ctx, session) = try freshStore()
        let set = try insertSet(ctx, session)
        let executor = WriteCommandExecutor(context: ctx)
        // A confirmable .agent write with NO token throws — unchanged by the multi-card carry.
        XCTAssertThrowsError(try executor.deleteSet(set, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let c) = error else {
                return XCTFail("expected confirmationRequired, got \(error)")
            }
            XCTAssertEqual(c, .deleteSet)
        }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "nothing deleted")
    }

    // MARK: - Provider that fires a write tool then answers with empty text

    @MainActor private final class ToolThenEmptyProvider: LLMProvider {
        private var sends = 0
        /// STORE the requests (like `CoachTurnTests.RecordingProvider`); the test inspects `.messages`/`.kind`
        /// on the MAIN ACTOR afterwards, so the actor's `send` never crosses main-actor isolation.
        private(set) var requests: [LLMRequest] = []
        private let argsJSON: String
        init(logSetArgsJSON: String) { self.argsJSON = logSetArgsJSON }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            sends += 1
            let first = sends == 1
            let args = argsJSON
            return AsyncThrowingStream<LLMEvent, Error> { c in
                if first {
                    c.yield(.toolCall(id: "call_1", name: "log_set", argumentsJSON: args))
                    c.yield(.usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0))
                    c.yield(.completed)
                } else {
                    c.yield(.usage(inputTokens: 1, outputTokens: 0, reasoningTokens: 0))   // NO text
                    c.yield(.completed)
                }
                c.finish()
            }
        }
    }

    // MARK: - Provider that answers with NEITHER a tool call NOR text (a genuinely empty turn)

    @MainActor private final class EmptyTurnProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            AsyncThrowingStream<LLMEvent, Error> { c in
                c.yield(.usage(inputTokens: 1, outputTokens: 0, reasoningTokens: 0))   // no toolCall, no text
                c.yield(.completed)
                c.finish()
            }
        }
    }
}
