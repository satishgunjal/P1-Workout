import XCTest
@testable import FitLog

/// Phase 5.1 Build B — LLM provider adapter. NO live network (LOCKED #5): the SSE parser is driven
/// from committed recorded streams (`Fixtures/agent/*.sse`), the key path is exercised with a stub,
/// and the request-body builder is a pure function inspected directly.
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class AgentProviderTests: XCTestCase {

    // MARK: - Fixtures

    private func fixtureLines(_ name: String) throws -> [String] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/agent/\(name)")
        return try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
    }

    /// Decode every line of a fixture in order (throws if any line is an error event).
    private func decodeAll(_ name: String) throws -> [LLMEvent] {
        var events: [LLMEvent] = []
        for line in try fixtureLines(name) {
            events.append(contentsOf: try ResponsesStreamDecoder.events(forSSELine: line))
        }
        return events
    }

    // MARK: - Parser: plain text

    func testParse_plainText() throws {
        let events = try decodeAll("text.sse")
        XCTAssertEqual(events, [
            .textDelta("Squat "),
            .textDelta("volume up 8%."),
            .usage(inputTokens: 120, outputTokens: 14, reasoningTokens: 0),
            .completed,
        ])
    }

    // MARK: - Parser: tool calls

    func testParse_toolCall() throws {
        let events = try decodeAll("toolcall.sse")
        XCTAssertEqual(events, [
            .toolCall(id: "call_abc", name: "get_training_summary",
                      argumentsJSON: #"{"range":"last_month"}"#),
            .textDelta("Let me check."),
            .usage(inputTokens: 200, outputTokens: 30, reasoningTokens: 64),
            .completed,
        ])
    }

    // MARK: - Parser: reasoning tokens are separate and non-zero

    func testParse_usageWithReasoningTokens() throws {
        let events = try decodeAll("reasoning.sse")
        // The Q4 shape: a short visible answer with a large invisible reasoning spend.
        XCTAssertTrue(events.contains(.usage(inputTokens: 1234, outputTokens: 1452, reasoningTokens: 10_725)),
                      "reasoning tokens must be surfaced as their own field, never folded into output")
        XCTAssertEqual(events.last, .completed)
    }

    // MARK: - Parser: malformed stream (skip junk, throw on error event)

    func testParse_malformed_skipsJunk_thenThrowsOnErrorEvent() throws {
        var collected: [LLMEvent] = []
        var thrown: Error?
        do {
            for line in try fixtureLines("malformed.sse") {
                collected.append(contentsOf: try ResponsesStreamDecoder.events(forSSELine: line))
            }
        } catch {
            thrown = error
        }
        // The unparseable data line was skipped without crashing; the valid delta still came through.
        XCTAssertEqual(collected, [.textDelta("partial")])
        // The explicit error event surfaced as a thrown, NON-retryable failure (Slice 1: the fixture's
        // `response.failed` carries no code, so it classifies as `unknown` — the old "permanent" — and its raw
        // payload is kept in the detail).
        guard case .failure(let failure) = (thrown as? LLMError) else {
            return XCTFail("expected LLMError.failure, got \(String(describing: thrown))")
        }
        XCTAssertEqual(failure.category, .unknown)
        XCTAssertFalse(failure.category.isRetryable, "an explicit error event with no known code is never retried")
        XCTAssertTrue(failure.detail.contains("\"message\":\"boom\""), "raw payload kept — got \(failure.detail)")
    }

    // MARK: - Key provider

    private struct StubKeyProvider: KeyProvider {
        let key: String?
        func apiKey() throws -> String {
            guard let key else { throw LLMError.missingKey }
            return key
        }
    }

    func testKeyProvider_missingKeyThrows_noCrash() {
        XCTAssertThrowsError(try StubKeyProvider(key: nil).apiKey()) {
            XCTAssertEqual($0 as? LLMError, .missingKey)
        }
        XCTAssertEqual(try? StubKeyProvider(key: "sk-test").apiKey(), "sk-test")
    }

    func testSend_withMissingKey_throwsMissingKeyBeforeAnyNetwork() async {
        let provider = OpenAIResponsesProvider(keyProvider: StubKeyProvider(key: nil))
        let request = LLMRequest(messages: [LLMMessage(role: .user, content: "hi")],
                                 modelId: "m", reasoningEffort: "low", maxOutputTokens: 100)
        do {
            _ = try await provider.send(request)
            XCTFail("expected send to throw before any network")
        } catch {
            XCTAssertEqual(error as? LLMError, .missingKey)
        }
    }

    // MARK: - Request body: configured model / effort / tools reach the wire

    func testRequestBody_carriesConfiguredModelEffortToolsAndLimit() {
        let tool = LLMToolSchema(
            name: "get_training_summary",
            description: "High-level summary for a range.",
            parametersJSON: #"{"type":"object","properties":{"range":{"type":"string"}},"required":["range"]}"#)
        let request = LLMRequest(
            messages: [LLMMessage(role: .system, content: "primer"),
                       LLMMessage(role: .user, content: "how did last week go?")],
            tools: [tool], modelId: "probe-model", reasoningEffort: "high", maxOutputTokens: 512)

        let body = OpenAIResponsesProvider.requestBody(for: request)
        XCTAssertEqual(body["model"] as? String, "probe-model")
        XCTAssertEqual((body["reasoning"] as? [String: String])?["effort"], "high")
        XCTAssertEqual(body["max_output_tokens"] as? Int, 512)
        XCTAssertEqual(body["stream"] as? Bool, true)

        let input = body["input"] as? [[String: String]]
        XCTAssertEqual(input?.count, 2)
        XCTAssertEqual(input?.first?["role"], "system")
        XCTAssertEqual(input?.last?["content"], "how did last week go?")

        let tools = body["tools"] as? [[String: Any]]
        XCTAssertEqual(tools?.count, 1)
        XCTAssertEqual(tools?.first?["type"] as? String, "function")
        XCTAssertEqual(tools?.first?["name"] as? String, "get_training_summary")
        XCTAssertNotNil(tools?.first?["parameters"], "parametersJSON is parsed into a JSON object")
    }

    func testRequestBody_effortNoneOmitsReasoning() {
        let request = LLMRequest(messages: [LLMMessage(role: .user, content: "hi")],
                                 modelId: "m", reasoningEffort: "none", maxOutputTokens: 100)
        let body = OpenAIResponsesProvider.requestBody(for: request)
        XCTAssertNil(body["reasoning"], "effort 'none' omits the reasoning field")
    }

    // MARK: - Configuration defaults (the Q4-resolved choice)

    func testConfiguration_defaults() {
        let c = AgentConfiguration()
        XCTAssertEqual(c.modelId, "gpt-5.6-terra")
        XCTAssertEqual(c.reasoningEffort, "low")
        // Build 10a: the default is `CoachSystemPrompt.version` ("coach-scope-1"), not the old "v1".
        // Assert against the CONSTANT, not a literal — a literal here is exactly what went stale and the
        // gate (not this build) caught. See docs/decisions.md 2026-08-23 (Build 10a).
        XCTAssertEqual(c.promptVersion, CoachSystemPrompt.version)
        XCTAssertEqual(c.endpoint.absoluteString, "https://api.openai.com/v1/responses")
    }
}
