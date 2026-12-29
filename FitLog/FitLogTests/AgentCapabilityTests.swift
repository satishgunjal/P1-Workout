import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 6 — provider capabilities (agent-layer #20). NO live API (LOCKED #5): scripted
/// stubs throughout.
///
/// The declaration exists so a provider swap degrades instead of failing at runtime. These tests hold
/// three things:
///   1. **No streaming → the turn does not start**, and says why. It does not hang on a spinner and it
///      does not crash.
///   2. **A smaller declared window CLAMPS the budget** to the provider's limit, not the configured
///      300k.
///   3. **The shipped adapter's declaration matches its code** — asserted claim by claim, because a
///      declaration that disagrees with the behaviour is worse than no declaration at all.
@MainActor
final class AgentCapabilityTests: XCTestCase {

    // MARK: - Stubs

    /// Records whether it was reached, so "the turn never started" is a hard zero-call assertion.
    @MainActor private final class CountingProvider: LLMProvider {
        private(set) var sendCount = 0
        private let caps: LLMProviderCapabilities
        private let usage: (input: Int, output: Int, reasoning: Int)
        /// true = every round also asks for a tool (the budget stops only a round that asks for tools).
        private let asksForTool: Bool

        init(capabilities: LLMProviderCapabilities,
             usage: (input: Int, output: Int, reasoning: Int) = (10, 5, 0),
             asksForTool: Bool = false) {
            self.caps = capabilities
            self.usage = usage
            self.asksForTool = asksForTool
        }

        nonisolated var capabilities: LLMProviderCapabilities { caps }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            sendCount += 1
            let usage = self.usage
            let asksForTool = self.asksForTool
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("An answer."))
                if asksForTool {
                    continuation.yield(.toolCall(id: "call_1", name: "get_training_summary",
                                                 argumentsJSON: #"{"range":"last_month"}"#))
                }
                continuation.yield(.usage(inputTokens: usage.input, outputTokens: usage.output,
                                          reasoningTokens: usage.reasoning))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    private struct NoTools: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "{}" }
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func loop(_ ctx: ModelContext, _ provider: LLMProvider) -> AgentLoop {
        AgentLoop(provider: provider, toolExecutor: NoTools(), context: ctx,
                  tools: [], consent: granted(), backoff: { _ in })
    }

    // MARK: - 1. The DEFAULT is today's behaviour

    /// A provider that declares nothing must be treated exactly as before #20 existed — otherwise
    /// adding the declaration would have silently degraded every adapter and stub already written.
    func testAProviderThatDeclaresNothing_getsThePreviousAssumptions() {
        struct Silent: LLMProvider {
            func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
                AsyncThrowingStream { $0.finish() }
            }
        }
        XCTAssertEqual(Silent().capabilities, .assumed)
        XCTAssertTrue(Silent().capabilities.supportsStreaming)
        XCTAssertNil(Silent().capabilities.maxContextTokens, "no declared window = use the configured budget")
    }

    // MARK: - 2. No streaming → degrade, do not hang and do not crash

    func testNoStreaming_theTurnNeverStarts_andSaysWhy() async throws {
        let ctx = try makeContext()
        let provider = CountingProvider(capabilities: LLMProviderCapabilities(supportsStreaming: false))

        let outcome = await loop(ctx, provider).perform(userText: "How did my last session go?")

        guard case .ran(let turn) = outcome else {
            return XCTFail("expected a recorded turn, got \(outcome)")
        }
        let calls = provider.sendCount
        XCTAssertEqual(calls, 0, "a non-streaming provider is never called — no tokens are spent")
        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(turn.responseText, "", "there is no answer to show")
        let message = try XCTUnwrap(turn.errorMessage)
        XCTAssertTrue(message.contains("stream"), "the reason names the missing capability: \(message)")
        XCTAssertFalse(message.isEmpty)
    }

    /// #13 — the turn is RECORDED, so the failure is diagnosable rather than invisible. (The consent
    /// and spend gates write nothing because they answer "should this user's turn run?"; this is an
    /// environment fault, which is a different question.)
    func testNoStreaming_recordsTheTurnWithZeroTokens() async throws {
        let ctx = try makeContext()
        let provider = CountingProvider(capabilities: LLMProviderCapabilities(supportsStreaming: false))

        _ = await loop(ctx, provider).perform(userText: "anything")

        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1, "exactly one turn recorded")
        XCTAssertEqual(turns[0].inputTokens, 0)
        XCTAssertEqual(turns[0].outputTokens, 0)
        XCTAssertEqual(turns[0].reasoningTokens, 0, "nothing was spent because nothing was sent")
    }

    func testStreamingDeclared_theTurnRunsNormally() async throws {
        let ctx = try makeContext()
        let provider = CountingProvider(capabilities: LLMProviderCapabilities(supportsStreaming: true))

        let outcome = await loop(ctx, provider).perform(userText: "How did my last session go?")

        guard case .ran(let turn) = outcome else { return XCTFail("expected .ran, got \(outcome)") }
        let calls = provider.sendCount
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "An answer.")
    }

    // MARK: - 3. A smaller declared window clamps the budget

    /// The provider reports usage above its OWN declared window but far below the configured 300k.
    /// Pre-#20 that ran happily and the provider would have rejected it; now the loop stops and
    /// degrades.
    func testSmallerContextWindow_clampsTheBudget() async throws {
        let ctx = try makeContext()
        let smallWindow = 1_000
        let provider = CountingProvider(
            capabilities: LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: smallWindow),
            usage: (input: 900, output: 200, reasoning: 100),   // 1,200 — over 1,000, under 300,000
            asksForTool: true)   // the budget stops only a round that asks for tools

        let outcome = await loop(ctx, provider).perform(userText: "anything")

        guard case .ran(let turn) = outcome else { return XCTFail("expected .ran, got \(outcome)") }
        XCTAssertLessThan(1_200, AgentLoop.tokenBudgetPerTurn,
                          "precondition: this usage is WELL under the configured budget…")
        XCTAssertEqual(turn.statusKind, .degraded,
                       "…so only the provider's declared window can have stopped it")
        XCTAssertEqual(turn.inputTokens + turn.outputTokens + turn.reasoningTokens, 1_200)
    }

    /// The same usage against a provider declaring NO window runs to completion — the clamp, and
    /// nothing else, is what made the previous test degrade.
    func testSameUsage_withNoDeclaredWindow_completes() async throws {
        let ctx = try makeContext()
        let provider = CountingProvider(
            capabilities: LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: nil),
            usage: (input: 900, output: 200, reasoning: 100))

        let outcome = await loop(ctx, provider).perform(userText: "anything")

        guard case .ran(let turn) = outcome else { return XCTFail("expected .ran, got \(outcome)") }
        XCTAssertEqual(turn.statusKind, .completed)
    }

    /// A window LARGER than the configured budget must not RAISE it — the budget is a cost bound we
    /// chose, and a roomy provider is not permission to spend more.
    func testALargerWindow_doesNotRaiseTheConfiguredBudget() async throws {
        let ctx = try makeContext()
        let provider = CountingProvider(
            capabilities: LLMProviderCapabilities(supportsStreaming: true,
                                                  maxContextTokens: 10_000_000),
            usage: (input: AgentLoop.tokenBudgetPerTurn + 1, output: 0, reasoning: 0),
            asksForTool: true)

        let outcome = await loop(ctx, provider).perform(userText: "anything")

        guard case .ran(let turn) = outcome else { return XCTFail("expected .ran, got \(outcome)") }
        XCTAssertEqual(turn.statusKind, .degraded,
                       "the smaller of (configured budget, declared window) wins — here the budget")
    }

    // MARK: - 4. The shipped adapter's declaration matches its code

    func testOpenAIAdapter_declaresWhatItActuallyDoes() throws {
        struct StubKey: KeyProvider {
            func apiKey() throws -> String { "sk-test" }
        }
        let adapter = OpenAIResponsesProvider(keyProvider: StubKey())

        XCTAssertTrue(adapter.capabilities.supportsStreaming,
                      "it sets \"stream\": true and consumes SSE — the claim must match")
        XCTAssertNil(adapter.capabilities.maxContextTokens,
                     "deliberately undeclared: the window belongs to the configured model, which this "
                     + "model-agnostic adapter does not know. A number here would go stale on a swap.")
    }

    /// The streaming claim, checked against the REQUEST THE ADAPTER ACTUALLY BUILDS rather than
    /// against its own doc comment — that is the difference between verifying a declaration and
    /// restating it.
    func testOpenAIAdapter_streamingClaim_matchesTheEmittedRequestBody() throws {
        let request = LLMRequest(messages: [LLMMessage(role: .user, content: "hi")],
                                 modelId: "m", reasoningEffort: "low", maxOutputTokens: 100)
        let urlRequest = try OpenAIResponsesProvider.makeURLRequest(
            request, endpoint: URL(string: "https://example.invalid/v1/responses")!, key: "sk-test")
        let body = try XCTUnwrap(urlRequest.httpBody)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])

        XCTAssertEqual(json["stream"] as? Bool, true,
                       "the adapter declares supportsStreaming — the body must actually ask for it")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "Accept"), "text/event-stream")
    }
}
