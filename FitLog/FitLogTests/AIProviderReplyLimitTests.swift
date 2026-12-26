import XCTest
import SwiftData
@testable import FitLog

/// P5 — the reply limit (feature "coach-claude-default", slice 3, decision 14). A loop built by `AgentLoop.live` with
/// no `maxOutputTokens` named — with Anthropic chosen and with OpenAI chosen — and a loop built directly with none
/// named, each send every request with `maxOutputTokens` 16000: on the first round and on the round after a tool call.
/// `ClaudeRequestBody`'s body for such a request holds `max_tokens` 16000, and `OpenAIResponsesProvider`'s body
/// `max_output_tokens` 16000. The figure is written here as a literal, never read from app code, so a default left
/// at 4096 (or changed to anything else) turns these RED.
///
/// NO live network and NO real key: every turn runs on a recording scripted provider passed in; the bodies are read
/// through the pure `ClaudeRequestBody.body(for:)` and `OpenAIResponsesProvider.requestBody(for:)`.
@MainActor
final class AIProviderReplyLimitTests: XCTestCase {

    // MARK: - Stubs

    /// Replays one scripted event sequence per `send` and repeats the last when exhausted; records every request.
    @MainActor private final class ScriptedProvider: LLMProvider {
        private let scripts: [[LLMEvent]]
        private var index = 0
        private(set) var receivedRequests: [LLMRequest] = []

        init(_ scripts: [[LLMEvent]]) { self.scripts = scripts }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            receivedRequests.append(request)
            let events = scripts[Swift.min(index, scripts.count - 1)]
            index += 1
            return AsyncThrowingStream { continuation in
                for event in events { continuation.yield(event) }
                continuation.finish()
            }
        }
    }

    private struct EchoExecutor: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "R|\(name)|\(argumentsJSON)" }
    }

    private let question = "how is my training going?"

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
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

    /// Round 1: one tool call; round 2: the answer. So each turn sends exactly two requests — the first round and
    /// the round after a tool call.
    private func recorder() -> ScriptedProvider {
        let usage = LLMEvent.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0)
        return ScriptedProvider([
            [.toolCall(id: "c1", name: "get_training_summary", argumentsJSON: #"{"range":"all"}"#), usage, .completed],
            [.textDelta("done"), usage, .completed],
        ])
    }

    private func choice(_ provider: AIProvider) -> InMemoryAIProviderChoiceStore {
        let store = InMemoryAIProviderChoiceStore()
        store.setProvider(provider)
        return store
    }

    /// Runs one turn through `AgentLoop.live` with `provider` chosen and no `maxOutputTokens` named; returns the
    /// recorded requests.
    private func liveRequests(chosen provider: AIProvider,
                              file: StaticString = #filePath, line: UInt = #line) async throws -> [LLMRequest] {
        let ctx = try makeContext()
        let recording = recorder()
        let loop = AgentLoop.live(context: ctx, provider: recording, consent: granted(),
                                  spendGate: UnlimitedAgentSpendGate(), choice: choice(provider))

        let outcome = await loop.perform(userText: question)
        guard case .ran = outcome else {
            XCTFail("the granted turn runs — got \(outcome)", file: file, line: line)
            return recording.receivedRequests
        }
        return recording.receivedRequests
    }

    // MARK: - a. The live loop, Anthropic chosen

    func testLive_noMaxOutputTokensNamed_anthropicChosen_everyRequestCarries16000() async throws {
        let requests = try await liveRequests(chosen: .anthropic)

        XCTAssertEqual(requests.count, 2, "the first round and the round after the tool call")
        XCTAssertEqual(requests.map(\.maxOutputTokens), [16000, 16000],
                       "every request of the live loop carries the 16,000-token reply limit")
    }

    // MARK: - b. The live loop, OpenAI chosen

    func testLive_noMaxOutputTokensNamed_openAIChosen_everyRequestCarries16000() async throws {
        let requests = try await liveRequests(chosen: .openAI)

        XCTAssertEqual(requests.count, 2, "the first round and the round after the tool call")
        XCTAssertEqual(requests.map(\.maxOutputTokens), [16000, 16000],
                       "every request of the live loop carries the 16,000-token reply limit")
    }

    // MARK: - c. A loop built directly

    func testDirectInit_noMaxOutputTokensNamed_everyRequestCarries16000() async throws {
        let ctx = try makeContext()
        let recording = recorder()
        let schema = LLMToolSchema(name: "get_training_summary", description: "d",
                                   parametersJSON: #"{"type":"object"}"#)
        let loop = AgentLoop(provider: recording, toolExecutor: EchoExecutor(), context: ctx,
                             tools: [schema], configuration: AgentConfiguration(), consent: granted(),
                             backoff: { _ in })

        let outcome = await loop.perform(userText: question)
        guard case .ran = outcome else { return XCTFail("the granted turn runs — got \(outcome)") }

        let requests = recording.receivedRequests
        XCTAssertEqual(requests.count, 2, "the first round and the round after the tool call")
        XCTAssertEqual(requests.map(\.maxOutputTokens), [16000, 16000],
                       "the initialiser's default reply limit is 16,000 tokens")
    }

    // MARK: - d. Claude's body: max_tokens

    func testClaudeBody_ofTheLiveLoopsRequests_holdsMaxTokens16000() async throws {
        let requests = try await liveRequests(chosen: .anthropic)

        XCTAssertEqual(requests.count, 2)
        for (round, request) in requests.enumerated() {
            XCTAssertEqual(ClaudeRequestBody.body(for: request)["max_tokens"] as? Int, 16000,
                           "round \(round + 1): Claude's max_tokens is 16000")
        }
    }

    // MARK: - e. OpenAI's body: max_output_tokens

    func testOpenAIBody_ofTheLiveLoopsRequests_holdsMaxOutputTokens16000() async throws {
        let requests = try await liveRequests(chosen: .openAI)

        XCTAssertEqual(requests.count, 2)
        for (round, request) in requests.enumerated() {
            XCTAssertEqual(OpenAIResponsesProvider.requestBody(for: request)["max_output_tokens"] as? Int, 16000,
                           "round \(round + 1): OpenAI's max_output_tokens is 16000")
        }
    }
}
