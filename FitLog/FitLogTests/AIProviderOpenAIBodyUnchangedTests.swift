import XCTest
import SwiftData
@testable import FitLog

/// P12 — OpenAI is unchanged (feature "coach-claude-provider", slice 6, decision 14). `OpenAIResponsesProvider`'s
/// request body for a message list whose function-call echo carries an `assistantPayload` equals, byte for byte, its
/// body for the same list without it; the body for a plain user turn with one tool round is today's, item for item;
/// and no field of the body holds the payload. NO live network: only the pure `requestBody(for:)`, and a loop over a
/// recording stub provider.
@MainActor
final class AIProviderOpenAIBodyUnchangedTests: XCTestCase {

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

    // MARK: - Constants

    private static let payload =
        #"[{"type":"thinking","thinking":"","signature":"SIG-PAYLOAD-7f3a"},{"type":"text","text":"PAYLOAD-TEXT-91c2"},{"type":"tool_use","id":"call_1","name":"tool_a","input":{"range":"last_week"}},{"type":"tool_use","id":"call_2","name":"tool_b","input":{}}]"#
    private static let markers = ["SIG-PAYLOAD-7f3a", "PAYLOAD-TEXT-91c2", "tool_use", "thinking", "signature"]
    private static let summaryArgs = #"{"range":"last_month"}"#

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    private func bytes(_ body: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    private func schema() -> LLMToolSchema {
        LLMToolSchema(name: "t", description: "d", parametersJSON: #"{"type":"object"}"#)
    }

    private func request(_ messages: [LLMMessage]) -> LLMRequest {
        LLMRequest(messages: messages, tools: [schema()], modelId: "m", reasoningEffort: "low", maxOutputTokens: 4096)
    }

    /// A user turn with one tool round of two calls; `payload` rides the first echo.
    private func base(payload: String?) -> [LLMMessage] {
        [
            LLMMessage(role: .system, content: "S"),
            LLMMessage(role: .user, content: "Q"),
            LLMMessage(functionCallID: "call_1", name: "get_training_summary", argumentsJSON: Self.summaryArgs,
                       assistantPayload: payload),
            LLMMessage(functionCallID: "call_2", name: "tool_b", argumentsJSON: "{}"),
            LLMMessage(toolResultCallID: "call_1", output: #"{"ok":true}"#),
            LLMMessage(toolResultCallID: "call_2", output: "{}"),
        ]
    }

    /// The same messages with every payload removed.
    private func withoutPayload(_ messages: [LLMMessage]) -> [LLMMessage] {
        messages.map { message -> LLMMessage in
            if case .functionCall(let callID, let name, let args) = message.kind {
                return LLMMessage(functionCallID: callID, name: name, argumentsJSON: args)
            }
            return message
        }
    }

    private func assertNoMarker(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        for marker in Self.markers {
            XCTAssertFalse(text.contains(marker), "the OpenAI body must hold no part of the payload (\(marker))",
                           file: file, line: line)
        }
    }

    // MARK: - 1. With the payload on the echo == without, byte for byte

    func testBody_withPayloadOnTheEcho_equalsBodyWithout_byteForByte() throws {
        let carrying = base(payload: Self.payload)
        XCTAssertEqual(carrying.compactMap(\.assistantPayload), [Self.payload], "the list does carry the payload")

        let withPayload = try bytes(OpenAIResponsesProvider.requestBody(for: request(carrying)))
        let without = try bytes(OpenAIResponsesProvider.requestBody(for: request(base(payload: nil))))

        XCTAssertEqual(withPayload, without, "the OpenAI body is the same with or without the payload")
    }

    // MARK: - 2. A plain user turn with one tool round: today's body, item for item

    func testBody_plainUserTurnWithOneToolRound_isTodaysItemForItem() throws {
        let messages = [
            LLMMessage(role: .system, content: "S"),
            LLMMessage(role: .user, content: "Q"),
            LLMMessage(functionCallID: "call_1", name: "get_training_summary", argumentsJSON: Self.summaryArgs),
            LLMMessage(toolResultCallID: "call_1", output: #"{"ok":true}"#),
        ]
        let body = OpenAIResponsesProvider.requestBody(for: request(messages))

        XCTAssertEqual(Set(body.keys),
                       ["model", "input", "tools", "stream", "max_output_tokens", "store", "reasoning"])
        let input = try XCTUnwrap(body["input"] as? [[String: String]])
        XCTAssertEqual(input, [
            ["role": "system", "content": "S"],
            ["role": "user", "content": "Q"],
            ["type": "function_call", "call_id": "call_1", "name": "get_training_summary",
             "arguments": Self.summaryArgs],
            ["type": "function_call_output", "call_id": "call_1", "output": #"{"ok":true}"#],
        ])
        XCTAssertEqual(body["model"] as? String, "m")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(body["max_output_tokens"] as? Int, 4096)
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual(body["reasoning"] as? [String: String], ["effort": "low"])
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 1)
        let tool = try XCTUnwrap(tools.first)
        XCTAssertEqual(Set(tool.keys), ["type", "name", "description", "parameters"])
    }

    // MARK: - 3. No field holds the payload

    func testBody_noFieldHoldsThePayload() throws {
        let body = OpenAIResponsesProvider.requestBody(for: request(base(payload: Self.payload)))
        let data = try bytes(body)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))

        assertNoMarker(text)
        XCTAssertFalse(text.contains("assistantPayload"))
        let input = try XCTUnwrap(body["input"] as? [[String: String]])
        let calls = input.filter { $0["type"] == "function_call" }
        XCTAssertEqual(calls.count, 2)
        for call in calls {
            XCTAssertEqual(Set(call.keys), ["type", "call_id", "name", "arguments"])
        }
    }

    // MARK: - 4. The loop's round-2 request: the OpenAI body ignores the payload

    func testLoopsRoundTwoRequest_openAIBodyIgnoresThePayload() async throws {
        let modelSchema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: modelSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: modelSchema, configurations: [config]))
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        let usage = LLMEvent.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0)
        let provider = ScriptedProvider([
            [.toolCall(id: "call_1", name: "tool_a", argumentsJSON: #"{"range":"last_week"}"#),
             .toolCall(id: "call_2", name: "tool_b", argumentsJSON: "{}"),
             .assistantPayload(Self.payload), usage, .completed],
            [.textDelta("done"), usage, .completed],
        ])
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let loop = AgentLoop(
            provider: provider, toolExecutor: EchoExecutor(), context: ctx,
            tools: [schema()], configuration: AgentConfiguration(), consent: consent,
            now: { fixedNow }, backoff: { _ in })

        _ = await loop.perform(userText: "how was last week?")

        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 2)
        let second = requests[1]
        let firstEcho = try XCTUnwrap(second.messages.first(where: { message -> Bool in
            if case .functionCall = message.kind { return true }
            return false
        }))
        XCTAssertEqual(firstEcho.assistantPayload, Self.payload, "the loop did put the payload on the request")

        var stripped = second
        stripped.messages = withoutPayload(second.messages)
        let body = try bytes(OpenAIResponsesProvider.requestBody(for: second))
        let rebuilt = try bytes(OpenAIResponsesProvider.requestBody(for: stripped))
        XCTAssertEqual(body, rebuilt, "the body of the loop's request equals the body without the payload")
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        assertNoMarker(text)
    }
}
