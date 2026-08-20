import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 2b — Coach runs a real turn. NO live network (LOCKED #5): a scripted stub provider
/// throughout. Two assertions here are the reason this build exists:
///   1. a running turn SURVIVES the cover being dismissed (L17), and
///   2. the conversation window actually REACHES the provider (L10) — the failure mode that would
///      otherwise be silent, because an empty history is legitimate for the note-analysis card.
@MainActor
final class CoachTurnTests: XCTestCase {

    // MARK: - Stubs

    /// Records every request it is sent, so the history threading can be inspected.
    private actor RecordingProvider: LLMProvider {
        private let text: String
        private let stall: Bool
        private(set) var requests: [LLMRequest] = []
        private(set) var sendCount = 0

        init(text: String = "Answer.", stall: Bool = false) { self.text = text; self.stall = stall }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            sendCount += 1
            let text = self.text, stall = self.stall
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task {
                    continuation.yield(.textDelta(text))
                    if stall {
                        try? await Task.sleep(nanoseconds: 60_000_000_000)   // hang → stays running
                    }
                    continuation.yield(.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0))
                    continuation.yield(.completed)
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

    private func model(_ ctx: ModelContext, provider: LLMProvider,
                       consent: AgentConsentStore? = nil) -> CoachModel {
        CoachModel(context: ctx, consent: consent ?? granted(), makeProvider: { provider })
    }

    /// Poll the main actor until `condition` holds or the budget runs out.
    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func text(_ m: LLMMessage) -> String {
        if case .text(_, let content) = m.kind { return content }
        return ""
    }
    private func kind(_ m: LLMMessage) -> String {
        switch m.kind {
        case .text(let role, _): return "text:\(role.rawValue)"
        case .functionCall: return "functionCall"
        case .toolResult: return "toolResult"
        }
    }

    // MARK: - 1. L17 — a running turn survives the cover being dismissed

    /// The model is owned ABOVE the cover, so dismissing the cover must not touch the turn. The cover
    /// is a `View`; a unit test cannot dismiss one — but it can prove the property that matters: the
    /// turn runs to completion with NO view in existence at all, and the answer is on the model
    /// afterwards, ready for whatever re-presents it.
    func testTurnSurvivesWithNoViewAtAll_andCompletes() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "Squat volume is up 8%.")
        let m = model(ctx, provider: provider)

        m.input = "how did last week go?"
        m.sendTapped()
        XCTAssertEqual(m.phase, .running, "the turn started")

        // Nothing holds a view. If the turn were owned by one, this is where it would die.
        await wait { m.phase == .completed }

        XCTAssertEqual(m.phase, .completed, "the turn completed without any view retaining it")
        XCTAssertEqual(m.answer, "Squat volume is up 8%.", "the answer is on the model, ready to re-present")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1)
    }

    /// The shell hands out the SAME model every time, which is what makes re-presenting the cover
    /// re-attach to a turn already in flight instead of showing a fresh, empty surface.
    func testShellReturnsTheSameCoachModel_soReopeningReattaches() throws {
        let ctx = try makeContext()
        let shell = AppShellModel()
        let first = shell.coach(context: ctx)
        let second = shell.coach(context: ctx)
        XCTAssertTrue(first === second, "re-presenting the cover must not create a second model")
    }

    // MARK: - 2. L10 — the conversation window actually reaches the provider

    /// THE load-bearing assertion of this build. A second turn's request must carry the first turn's
    /// user text AND answer text — and must carry NO `.functionCall` / `.toolResult` from it (L10b:
    /// past exchanges are TEXT ONLY, because a stale tool figure is indistinguishable from a fresh one).
    ///
    /// If Coach's loop were built directly instead of through `AgentLoop.live`, history would be the
    /// empty default and this test is the only thing that would notice.
    func testSecondTurn_carriesFirstTurnsTextOnly_noToolMessages() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "First answer.")
        let m = model(ctx, provider: provider)

        m.input = "first question"
        m.sendTapped()
        await wait { m.phase == .completed }
        XCTAssertEqual(m.phase, .completed)

        m.input = "second question"
        m.sendTapped()
        await wait { m.phase == .completed }
        XCTAssertEqual(m.phase, .completed)

        let requests = await provider.requests
        XCTAssertEqual(requests.count, 2, "two turns, two provider rounds")

        let second = requests[1].messages
        let texts = second.map(text)
        XCTAssertTrue(texts.contains("first question"), "the prior turn's USER text is sent: \(texts)")
        XCTAssertTrue(texts.contains("First answer."), "the prior turn's ANSWER text is sent: \(texts)")
        XCTAssertEqual(texts.last, "second question", "the current message is last")

        let kinds = second.map(kind)
        XCTAssertFalse(kinds.contains("functionCall"),
                       "a past turn's tool CALL must never be resent (L10b): \(kinds)")
        XCTAssertFalse(kinds.contains("toolResult"),
                       "a past turn's tool RESULT must never be resent — it is a stale figure: \(kinds)")
    }

    /// And the first turn carries no history, because there is none yet.
    func testFirstTurn_carriesOnlyTheCurrentMessage() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let m = model(ctx, provider: provider)

        m.input = "only me"
        m.sendTapped()
        await wait { m.phase == .completed }

        let requests = await provider.requests
        XCTAssertEqual(try XCTUnwrap(requests.first).messages.map(text), ["only me"])
    }

    // MARK: - 3. Consent

    func testConsentUngranted_firstSendAsks_andMakesNoProviderCall() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let m = model(ctx, provider: provider, consent: InMemoryAgentConsentStore())   // NOT granted

        m.input = "anything"
        m.sendTapped()

        XCTAssertEqual(m.phase, .consentPrompt, "the first send ASKS rather than running")
        let count = await provider.sendCount
        XCTAssertEqual(count, 0, "no provider call while the prompt is up")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0)
    }

    func testConsentDeclined_zeroProviderCalls_andNoAgentTurn() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let store = InMemoryAgentConsentStore()
        let m = model(ctx, provider: provider, consent: store)

        m.input = "anything"
        m.sendTapped()
        m.declineConsent()

        XCTAssertEqual(m.phase, .consentDeclined)
        XCTAssertFalse(store.isGranted(.workout), "the decline is recorded, not just displayed")
        let count = await provider.sendCount
        XCTAssertEqual(count, 0, "declining must make ZERO provider calls")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0, "and write NO AgentTurn")
    }

    func testConsentGranted_runsAndWritesExactlyOneAgentTurn() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "Done.")
        let store = InMemoryAgentConsentStore()
        let m = model(ctx, provider: provider, consent: store)

        m.input = "go"
        m.sendTapped()
        XCTAssertEqual(m.phase, .consentPrompt)
        m.grantConsentAndSend()
        await wait { m.phase == .completed }

        XCTAssertTrue(store.isGranted(.workout))
        XCTAssertEqual(m.phase, .completed)
        XCTAssertEqual(m.answer, "Done.")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "exactly one AgentTurn")
    }

    // MARK: - 4. The send/stop control (L16)

    func testStopCancelsARunningTurn() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "partial ", stall: true)
        let m = model(ctx, provider: provider)

        m.input = "long one"
        m.sendTapped()
        await wait { m.phase == .running }
        XCTAssertEqual(m.sendButtonState, .stop, "running turns the control into stop")

        m.sendTapped()   // the square
        await wait { m.phase == .cancelled }

        XCTAssertEqual(m.phase, .cancelled, "the stop button cancels the turn")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1,
                       "a cancelled turn is still recorded")
    }

    func testSendClearsTheInputField() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: RecordingProvider())
        m.input = "a question"
        m.sendTapped()
        XCTAssertEqual(m.input, "", "the field empties when the turn starts")
    }

    // MARK: - 5. States render from a settled turn

    func testFailedProviderYieldsFailedPhaseWithAReason() async throws {
        let ctx = try makeContext()
        struct Failing: LLMProvider {
            func send(_ r: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
                throw LLMError.permanent("scripted failure")
            }
        }
        let m = model(ctx, provider: Failing())
        m.input = "boom"
        m.sendTapped()
        await wait { m.phase == .failed }

        XCTAssertEqual(m.phase, .failed)
        XCTAssertEqual(m.reason, "scripted failure")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1)
    }
}
