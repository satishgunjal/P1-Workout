import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 9b — the memory-proposal card behaviour on `CoachModel` (L13 / #17).
///
/// The card is offered by the model (a marker) and CONFIRMED by the user; memory is written only on that
/// confirmation. These tests pin: the marker becomes a card and never displayed text; Remember writes a
/// `confirmedProposal` memory and No thanks writes nothing; malformed/duplicate markers behave; the offer
/// is TRANSIENT (gone on reopen); and a failed write toasts without ever showing the fact as remembered.
@MainActor
final class CoachProposalTests: XCTestCase {

    private enum WriteFailure: Error { case forced }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private struct UnusedProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("proposal handling must not reach the provider"); throw LLMError.failure(AgentFailure(.unknown, detail: "unreachable"))
        }
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// A model whose single injected exchange carries `answer` (used for the settle-shaped parse path).
    private func completedModel(_ ctx: ModelContext, answer: String,
                                memoryWriter: ((String) throws -> Void)? = nil) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { UnusedProvider() },
                   memoryWriter: memoryWriter, phase: .completed, answer: answer,
                   question: "I have a bad shoulder")
    }

    private func storedMemories(_ ctx: ModelContext) throws -> [AgentMemory] {
        try ctx.fetch(FetchDescriptor<AgentMemory>())
    }

    // MARK: - 1. A marker becomes a card and is absent from the displayed text

    func testMarker_producesACard_andIsStrippedFromTheAnswer() throws {
        let ctx = try makeContext()
        let m = completedModel(ctx, answer: "Noted.\n\n⟦REMEMBER: Bad left shoulder — no overhead.⟧")
        XCTAssertEqual(m.thread.count, 1)
        XCTAssertEqual(m.thread[0].proposedMemory, "Bad left shoulder — no overhead.")
        XCTAssertEqual(m.thread[0].answer, "Noted.", "the marker is stripped from what the user sees")
        XCTAssertFalse(m.thread[0].answer.contains("REMEMBER"))
    }

    // MARK: - 2. Remember writes confirmedProposal; No thanks writes nothing

    func testRemember_writesConfirmedProposal_dismissesCard() throws {
        let ctx = try makeContext()
        let m = completedModel(ctx, answer: "x ⟦REMEMBER: Train Tue/Thu/Sat.⟧")
        let id = m.thread[0].id

        m.confirmProposal(id)

        XCTAssertNil(m.thread[0].proposedMemory, "the card is dismissed after a successful write")
        XCTAssertTrue(m.thread[0].memoryConfirmed, "a brief saved-state replaces it")
        let mems = try storedMemories(ctx)
        XCTAssertEqual(mems.count, 1)
        XCTAssertEqual(mems.first?.text, "Train Tue/Thu/Sat.")
        XCTAssertEqual(mems.first?.provenanceKind, .confirmedProposal,
                       "a confirmed proposal is stored with exactly that provenance (the Build 8 distinction)")
    }

    func testNoThanks_writesNothing_andDismisses() throws {
        let ctx = try makeContext()
        let m = completedModel(ctx, answer: "x ⟦REMEMBER: A fact⟧")
        let id = m.thread[0].id

        m.dismissProposal(id)

        XCTAssertNil(m.thread[0].proposedMemory)
        XCTAssertFalse(m.thread[0].memoryConfirmed, "declining is not a save")
        XCTAssertTrue(try storedMemories(ctx).isEmpty, "No thanks writes NOTHING (#17)")
    }

    // MARK: - 3. Malformed → no card, no marker text; two markers → one card

    func testMalformedMarker_producesNoCard_andNoVisibleMarkerText() throws {
        let ctx = try makeContext()
        let m = completedModel(ctx, answer: "Body text ⟦REMEMBER: truncated, no closer")
        XCTAssertNil(m.thread[0].proposedMemory, "a truncated marker offers nothing")
        XCTAssertFalse(m.thread[0].answer.contains("REMEMBER"))
        XCTAssertFalse(m.thread[0].answer.contains("⟦"), "no marker character leaks")
        XCTAssertEqual(m.thread[0].answer, "Body text")
    }

    func testTwoMarkers_produceOneCard_theEndMarker() throws {
        let ctx = try makeContext()
        // Two markers, the offer at the END (its own emission); the first is mid-text and ignored.
        let m = completedModel(ctx, answer: "a ⟦REMEMBER: First⟧ b ⟦REMEMBER: Second⟧")
        XCTAssertEqual(m.thread[0].proposedMemory, "Second", "one proposal per answer — the end marker wins")
        XCTAssertFalse(m.thread[0].answer.contains("REMEMBER"), "both markers are stripped")
    }

    // MARK: - 4. Transience — an un-actioned offer does not survive a reopen

    func testProposal_doesNotSurviveReopen_whenUnactioned() throws {
        let ctx = try makeContext()
        // A stored turn whose answer HELD a marker.
        let turn = AgentTurn(createdAt: Date(), userText: "q",
                             responseText: "Answer body ⟦REMEMBER: Something durable⟧",
                             status: AgentTurnStatus.completed.rawValue,
                             modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-5")
        ctx.insert(turn); try ctx.save()

        // A FRESH model reloads the thread from the store (the reopen path).
        let reopened = CoachModel(context: ctx, consent: granted(), makeProvider: { UnusedProvider() })
        XCTAssertEqual(reopened.thread.count, 1)
        XCTAssertNil(reopened.thread[0].proposedMemory,
                     "reload NEVER re-offers — the card is transient, nothing stores it")
        XCTAssertFalse(reopened.thread[0].answer.contains("REMEMBER"),
                       "the marker is still stripped from the reloaded display")
    }

    // MARK: - 5. A failed write toasts and does NOT show the fact as remembered

    func testFailedWrite_toasts_andLeavesTheCardUp() throws {
        let ctx = try makeContext()
        let m = completedModel(ctx, answer: "x ⟦REMEMBER: A fact⟧",
                               memoryWriter: { _ in throw WriteFailure.forced })
        let id = m.thread[0].id
        let baseToken = ErrorReporter.shared.token

        m.confirmProposal(id)

        XCTAssertEqual(m.thread[0].proposedMemory, "A fact",
                       "a failed write leaves the card up — nothing is shown as remembered")
        XCTAssertFalse(m.thread[0].memoryConfirmed)
        XCTAssertEqual(ErrorReporter.shared.token, baseToken + 1, "the failure surfaces the toast")
        XCTAssertTrue(try storedMemories(ctx).isEmpty, "nothing was written")
    }

    // MARK: - 5b. The LIVE path — a scripted turn whose answer carries the marker produces a card

    /// Polls the main actor until `condition` holds or the budget runs out (the CoachTurnTests idiom).
    private func wait(_ seconds: Double = 10, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// The screenshot path in miniature: a real turn through `AgentLoop.live` with the SAME scripted
    /// provider the `-uitestCoachProposal` launch state uses. Proves the marker survives the loop (a
    /// word-split stream, the system prompt, the tool schemas) and settles into a proposal — the gap the
    /// injected-path tests above do not cover. Compiles only where `CoachUITestState` exists (DEBUG simulator
    /// builds, 2026-10-04).
    #if DEBUG && targetEnvironment(simulator)
    func testLiveScriptedTurn_withMarker_producesProposal() async throws {
        let ctx = try makeContext()
        let provider = ScriptedAgentProvider(.text(CoachUITestState.fixtureProposalAnswerDoNotCopy))
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider })

        m.input = "I've got a bad left shoulder that flares up on overhead press"
        m.sendTapped()
        await wait(10) { m.phase == .completed }

        let stored = try ctx.fetch(FetchDescriptor<AgentTurn>()).first
        XCTAssertEqual(m.phase, .completed, "the scripted turn settled")
        XCTAssertTrue(stored?.responseText.contains("⟦REMEMBER") ?? false,
                      "the loop stored the marker in responseText; got: \(stored?.responseText ?? "nil")")
        XCTAssertEqual(m.thread.last?.proposedMemory,
                       "Bad left shoulder — avoid overhead pressing when it flares up.",
                       "the live settle parses the marker into a proposal")
        XCTAssertFalse(m.thread.last?.answer.contains("REMEMBER") ?? true,
                       "the displayed answer has no marker text")
    }
    #endif

    // MARK: - 6. Regression — an answer with no marker is unchanged

    func testNoMarker_answerRendersByteIdentically() throws {
        let ctx = try makeContext()
        let plain = "A normal answer.\n\n- one\n- two\n"
        let m = completedModel(ctx, answer: plain)
        XCTAssertEqual(m.thread[0].answer, plain, "no marker → the displayed answer is unchanged")
        XCTAssertNil(m.thread[0].proposedMemory)
    }
}
