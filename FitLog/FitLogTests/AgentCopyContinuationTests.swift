import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.3c orchestration fix — the continuation once failed at boundaries two ways. Mode 1 (silent stall):
/// `settle()` appended a continuation's exchange + confirm card ONLY when the turn also produced TEXT, so a
/// continuation that proposed a card but no prose was dropped. Mode 2 (fires-but-asks): the model asked the user for
/// the next step instead of proposing it.
///
/// These tests cover the CODE half (settle() appends a proposal-bearing continuation regardless of text, and keeps a
/// failed continuation's error — the plant-and-catch targets) and the STRING half (the continuation SIGNAL carries the
/// multi-step rule; as of coach-scope-12 it lives in the signal, not the base prompt). A unit test can only assert the
/// strings say the right thing, never that the model follows them (the Tier-2 device proof).
///
/// The harness starts from an ACTIVE workout and a pending `log_set` card for it; confirming that card through
/// `confirmWrite` fires the one continuation each test scripts. (The class keeps its name; the step-by-step copy it
/// once drove is gone — a copy is one card, coach.md C20.)
///
/// NO live network (LOCKED #5) — a queue-scripted provider throughout.
@MainActor
final class AgentCopyContinuationTests: XCTestCase {

    // MARK: - Stubs (scripted + request-recording)

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        /// Slice 1: when set, the NEXT send yields its script's events and then FAILS with this error (consumed).
        var failNextWith: Error?
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            let failure = failNextWith
            failNextWith = nil
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task {
                    for e in events { c.yield(e) }
                    if let failure { c.finish(throwing: failure) } else { c.finish() }
                }
                c.onTermination = { _ in t.cancel() }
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

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func model(_ ctx: ModelContext, _ provider: QueueProvider, pendingWrites: [WriteProposal] = []) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                   phase: .completed, answer: "ok", question: "log a bench set", pendingWrites: pendingWrites)
    }

    private func finishEvent(session: UUID) -> LLMEvent {
        .toolCall(id: "f-\(UUID().uuidString.prefix(4))", name: "finish_session",
                  argumentsJSON: "{\"sessionId\":\"\(session.uuidString)\"}")
    }

    /// Shared setup: an ACTIVE workout and a settled exchange holding ONE pending `log_set` card for it. Returns the
    /// exchange id + the card so the caller confirms it through `confirmWrite`, which fires the continuation the
    /// caller scripts in `provider.scripts`.
    private func activeWorkoutLogSetConfirmPoint(_ ctx: ModelContext, _ provider: QueueProvider)
        throws -> (model: CoachModel, exchangeID: UUID, cardID: UUID, active: UUID) {
        let session = WorkoutSession(dayKey: "2026-09-19", status: "active")
        ctx.insert(session)
        try ctx.save()
        let args = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              reps: 5, rir: 2, setKind: "working", loadKg: 60)
        let card = WriteProposal(command: .logSet, payload: .logSet(args),
                                 summary: ConfirmedAgentWrite.summary(for: args, displayUnit: "kg"))
        let m = model(ctx, provider, pendingWrites: [card])
        let ex = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(ex.proposals.first?.state, .pending, "sanity: the log_set card waits for Confirm")
        return (m, ex.id, card.id, session.id)
    }

    // MARK: - Mode 1 (settle render-gap) — pure code, PLANT-AND-CATCH TARGET

    /// THE Mode-1 fix. A continuation that returns a PROPOSAL with EMPTY response text still appends its
    /// exchange + confirm card. Before the fix `settle()` appended only when `!responseText.isEmpty`, so this
    /// card was dropped and the user saw a silent stall.
    func testContinuation_proposalOnlyEmptyText_stillAppendsItsCard() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let (m, exID, cardID, active) = try activeWorkoutLogSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count

        // The continuation: the model proposes finish_session (records a card) but emits NO prose on the
        // follow-up send — a genuine proposal-only, empty-text continuation.
        provider.scripts = [[finishEvent(session: active), .completed],  // send 1: tool call → bails to a card
                            [.completed]]                                // send 2: no text
        m.confirmWrite(exID, cardID)                                     // logs the set, fires the continuation
        await wait { m.thread.count > threadBefore }

        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertTrue(cont.userText.isEmpty, "a continuation carries no user text")
        XCTAssertTrue(cont.answer.isEmpty, "this continuation produced no prose")
        XCTAssertTrue(cont.proposals.contains { $0.command == .finishSession },
                      "the proposal-bearing continuation appended its confirm card despite empty text (Mode-1 fix)")
        XCTAssertEqual(m.thread.count, threadBefore + 1, "exactly one exchange was appended")
    }

    // MARK: - No double-render — a continuation WITH text AND a proposal appends exactly ONE exchange

    func testContinuation_textAndProposal_appendsExactlyOneExchange() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let (m, exID, cardID, active) = try activeWorkoutLogSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count

        provider.scripts = [[finishEvent(session: active), .completed],
                            [.textDelta("finishing up your workout"), .completed]]   // send 2: text this time
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > threadBefore }

        XCTAssertEqual(m.thread.count, threadBefore + 1, "text + a card still append exactly ONE exchange, not two")
        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(cont.answer, "finishing up your workout", "its text renders")
        XCTAssertTrue(cont.proposals.contains { $0.command == .finishSession }, "and its card is on the same exchange")
    }

    // MARK: - No text-only regression — a continuation with text and NO proposal still renders its text

    func testContinuation_textOnly_stillRendersItsText() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let (m, exID, cardID, _) = try activeWorkoutLogSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count

        provider.scripts = [[.textDelta("that set is logged"), .completed]]   // text, no tool call
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > threadBefore }

        XCTAssertEqual(m.thread.count, threadBefore + 1, "a text-only continuation appends its exchange as before")
        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(cont.answer, "that set is logged")
        XCTAssertTrue(cont.proposals.isEmpty, "no card, just the text")
    }

    // MARK: - A FAILED continuation shows its error (Slice 1, E5) — PLANT-AND-CATCH

    /// An out-of-credit failure, produced by the REAL HTTP classifier (429 + an insufficient_quota body).
    private func outOfCreditError() -> Error {
        OpenAIResponsesProvider.mapStatus(
            429, body: #"{"error":{"type":"insufficient_quota","code":"insufficient_quota","message":"x"}}"#)
    }

    /// A continuation that FAILS shows the approved ERROR line. RENAMED from
    /// `testCopy_failedContinuation_showsTheError_thenTheResumeLine`: the step-by-step copy and its resume line are
    /// gone, so only the error remains to show. PLANT: drop the failed-turn reason in settle → RED.
    func testContinuation_failed_showsTheError() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, _) = try activeWorkoutLogSetConfirmPoint(ctx, provider)
        provider.scripts = [[]]                       // nothing streamed…
        provider.failNextWith = outOfCreditError()    // …then the account is empty
        m.confirmWrite(exID, cardID)                  // fires the continuation
        await wait { m.phase == .failed }

        XCTAssertEqual(m.phase, .failed)
        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.",
                       "the error is shown")
    }

    /// THE DEVICE SHAPE: the continuation streamed its text, THEN failed. The text joins the thread and the error
    /// still shows. RENAMED from `testCopy_failedContinuationAfterText_keepsTheText_andShowsErrorThenResume` (the
    /// resume line is gone). PLANT: drop the text of a failed turn in settle → RED.
    func testContinuation_failedAfterText_keepsTheText_andShowsTheError() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, _) = try activeWorkoutLogSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count
        provider.scripts = [[.textDelta("Done — that set is logged.")]]
        provider.failNextWith = outOfCreditError()
        m.confirmWrite(exID, cardID)
        await wait { m.phase == .failed }

        XCTAssertEqual(m.thread.count, threadBefore + 1, "the streamed text is kept in the thread")
        XCTAssertEqual(m.thread.last?.answer, "Done — that set is logged.")
        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.")
    }

    // MARK: - coach-scope-12 (2026-09-29): the multi-step rule lives in the SIGNAL, not the base prompt

    /// The continuation signal carries the rule for what the request still needs (feature "coach-cards-whole-request",
    /// decision 11): propose ALL of it, in one card wherever a tool takes several items, never again what a card shows
    /// as SAVED or WAITING. RENAMED from `testNonCopyContinuationSignal_carriesMultiStepRule`: its premise reversed —
    /// the one-step rule it pinned is gone. PLANT: bring the one-step rule back, or drop a clause of the new one → RED.
    func testContinuationSignal_carriesTheRemainingWorkRule() throws {
        let ctx = try makeContext()
        let m = model(ctx, QueueProvider())
        let p = WriteProposal(command: .logSet,
                              payload: .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "dip",
                                                          variationKey: "dip", reps: 5, rir: nil, setKind: "working", loadKg: 0)),
                              summary: "Log Dip: BW × 5")
        let sig = m.continuationSignal(forConfirmed: p)
        XCTAssertTrue(sig.contains("propose ALL of it now"), "propose all that remains — got \(sig)")
        XCTAssertTrue(sig.contains("in ONE card wherever a tool takes several items, never one card for each item"),
                      "one card for a tool's several items")
        XCTAssertTrue(sig.contains("never proposing again what a card shows as SAVED or WAITING"), "no repeat of a card")
        XCTAssertTrue(sig.contains("never starting a new workout while one is active"), "no-new-workout guard preserved")
        XCTAssertTrue(sig.contains("CARDS note below"), "points to the cards note")
        XCTAssertFalse(sig.contains("ONE step at a time"), "the one-step rule is gone")
        XCTAssertFalse(sig.contains("propose ONLY the immediate next step"), "the one-step rule is gone")
        XCTAssertFalse(sig.contains("never more than one step at once"), "the one-step rule is gone")
    }

    // MARK: - Layer placement (STRING) — the multi-step rule lives in the SIGNAL now (coach-scope-12), not the
    //          base prompt.

    /// RENAMED from testBasePrompt_keepsAmbientDefault_andAddsCopyNoteException (2026-09-29): the continuation rule
    /// moved out of the base prompt into the signal, so the ambient default is asserted on the SIGNAL. The two
    /// base-prompt lines this test also guards — the ambient-state-source line and the ask-when-ambiguous line — were
    /// NOT moved and are still pinned here. (Its copy half went with the step-by-step copy; the name is kept.)
    func testSignals_nonCopyDerivesFromAmbient_copyOverridesWithExactValues() throws {
        let ctx = try makeContext()
        // The continuation derives the next step from the ACTIVE WORKOUT SESSION context.
        let m = model(ctx, QueueProvider())
        let p = WriteProposal(command: .logSet,
                              payload: .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "dip",
                                                          variationKey: "dip", reps: 5, rir: nil, setKind: "working", loadKg: 0)),
                              summary: "Log Dip: BW × 5")
        XCTAssertTrue(m.continuationSignal(forConfirmed: p).contains("ACTIVE WORKOUT SESSION context"),
                      "the continuation derives the next step from ambient")
        // The base-prompt lines that were NOT moved still stand (no blast radius).
        let t = CoachSystemPrompt.text
        XCTAssertTrue(t.contains("which IS a valid, current source for this workout's ids and state"),
                      "the ambient-state-source line is untouched")
        XCTAssertTrue(t.contains("ask which one the user means"), "the ask-when-ambiguous line is untouched")
    }

    // Version coverage lives in AgentLayeringTests.testPromptVersion_isCoachScope12 (exact) and
    // AgentLoopBoundsTests (the "coach-scope-" prefix); the old testPromptVersion_isCoachScope11_andKeepsPrefix
    // was removed 2026-09-29 as a stale duplicate.
}
