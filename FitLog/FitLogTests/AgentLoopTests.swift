import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.1 Build C — agent loop. NO live network (LOCKED #5): everything runs through a scripted
/// stub provider that replays event sequences (or faults), plus a stub tool executor.
@MainActor
final class AgentLoopTests: XCTestCase {

    // MARK: - Stubs

    /// Replays a scripted step per `send` call. An actor so it satisfies the async `LLMProvider`
    /// requirement cleanly and is Sendable. When the script is exhausted it repeats the last step
    /// (so "always returns a tool call" needs only one step).
    private actor ScriptedProvider: LLMProvider {
        enum Step {
            case events([LLMEvent])                       // a clean stream
            case sendError(LLMError)                      // throw from send() (pre-flight fault)
            case streamError([LLMEvent], LLMError)        // yield partial events, then fault mid-stream
        }
        private let steps: [Step]
        private var index = 0
        private(set) var sendCount = 0
        /// Every request the loop sent, in order — for asserting on threaded item echoing (Build D1).
        private(set) var receivedRequests: [LLMRequest] = []

        init(_ steps: [Step]) { self.steps = steps }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            receivedRequests.append(request)
            let step = steps[Swift.min(index, steps.count - 1)]
            index += 1
            sendCount += 1
            switch step {
            case .sendError(let error):
                throw error
            case .events(let events):
                return AsyncThrowingStream { continuation in
                    for event in events { continuation.yield(event) }
                    continuation.finish()
                }
            case .streamError(let events, let error):
                return AsyncThrowingStream { continuation in
                    for event in events { continuation.yield(event) }
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private struct StubToolExecutor: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String {
            "{\"tool\":\"\(name)\",\"result\":\"ok\"}"
        }
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeLoop(_ steps: [ScriptedProvider.Step],
                          context: ModelContext,
                          executor: ToolExecutor = StubToolExecutor()) -> (AgentLoop, ScriptedProvider) {
        let provider = ScriptedProvider(steps)
        let loop = AgentLoop(
            provider: provider, toolExecutor: executor, context: context,
            tools: [LLMToolSchema(name: "t", description: "d", parametersJSON: "{}")],
            configuration: AgentConfiguration(),
            maxOutputTokens: 1000,
            backoff: { _ in })   // no real sleeping in tests
        return (loop, provider)
    }

    private func toolCall(_ id: String = "call_1") -> LLMEvent {
        .toolCall(id: id, name: "get_training_summary", argumentsJSON: #"{"range":"last_month"}"#)
    }

    // MARK: - 1. Single-turn text answer

    func testSingleTurn_textAnswer() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([.textDelta("Squat "), .textDelta("volume up 8%."), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed])
        ], context: ctx)

        let turn = await loop.run(userText: "how did last week go?")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "Squat volume up 8%.")
        XCTAssertEqual(turn.toolCallsJSON, "[]")
        XCTAssertEqual(turn.inputTokens, 10)
        XCTAssertEqual(turn.outputTokens, 5)
        XCTAssertEqual(turn.reasoningTokens, 0)
        let count = await provider.sendCount
        XCTAssertEqual(count, 1)
        // Persisted.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1)
    }

    // MARK: - 2. One tool-call round trip

    func testOneToolCall_roundTrip() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([toolCall(), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
            .events([.textDelta("Done."), .usage(inputTokens: 8, outputTokens: 4, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = await loop.run(userText: "summary?")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "Done.")
        XCTAssertEqual(turn.inputTokens, 18)
        XCTAssertEqual(turn.outputTokens, 9)
        XCTAssertTrue(turn.toolCallsJSON.contains("get_training_summary"))
        let count = await provider.sendCount
        XCTAssertEqual(count, 2, "one tool round trip = two sends")
    }

    // MARK: - 3. Multi-tool turn (two tools in one response)

    func testMultiTool_turn() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .events([toolCall("call_a"), toolCall("call_b"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
            .events([.textDelta("Both done."), .usage(inputTokens: 6, outputTokens: 3, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = await loop.run(userText: "two things")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "Both done.")
        // Both tool calls recorded in order.
        let records = try JSONSerialization.jsonObject(with: Data(turn.toolCallsJSON.utf8)) as? [[String: String]]
        XCTAssertEqual(records?.count, 2)
    }

    // MARK: - 4. Iteration cap → degraded

    func testIterationCap_yieldsDegraded() async throws {
        let ctx = try makeContext()
        // Every send returns a tool call (script repeats the last step), so the model never "finishes".
        let (loop, provider) = makeLoop([
            .events([toolCall(), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed])
        ], context: ctx)

        let turn = await loop.run(userText: "loop forever")

        XCTAssertEqual(turn.statusKind, .degraded, "hitting the 6-iteration cap is degraded")
        let count = await provider.sendCount
        XCTAssertEqual(count, AgentLoop.maxIterations, "exactly 6 provider rounds, then stop")
    }

    // MARK: - 5. Token budget exceeded → degraded, loop stops

    func testTokenBudget_exceeded_yieldsDegraded_andStops() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([.textDelta("partial"), .usage(inputTokens: 60_000, outputTokens: 40_000, reasoningTokens: 10_000), .completed]),
            .events([.textDelta("should never run"), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = await loop.run(userText: "big")

        XCTAssertEqual(turn.statusKind, .degraded)
        XCTAssertEqual(turn.responseText, "partial", "text received so far is preserved")
        XCTAssertEqual(turn.inputTokens, 60_000)
        XCTAssertEqual(turn.outputTokens, 40_000)
        XCTAssertEqual(turn.reasoningTokens, 10_000)
        let count = await provider.sendCount
        XCTAssertEqual(count, 1, "loop stops immediately on exceeding budget")
    }

    // MARK: - 6. Reasoning tokens ALONE push over budget (#12)

    func testReasoningTokensAlone_exceedBudget() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .events([.textDelta("x"), .usage(inputTokens: 0, outputTokens: 0, reasoningTokens: 150_000), .completed])
        ], context: ctx)

        let turn = await loop.run(userText: "think hard")

        XCTAssertEqual(turn.statusKind, .degraded, "reasoning tokens count toward the cap")
        XCTAssertEqual(turn.reasoningTokens, 150_000)
    }

    // MARK: - 7. Transient error retries then succeeds (and the retry's tokens count)

    func testTransientError_retriesThenSucceeds_retryTokensCount() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            // First attempt streams some usage, then faults transient → retried (not a new iteration).
            .streamError([.usage(inputTokens: 5, outputTokens: 0, reasoningTokens: 0)], .transient("blip")),
            .events([.textDelta("ok"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = await loop.run(userText: "retry me")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "ok")
        XCTAssertEqual(turn.inputTokens, 15, "the retried attempt's tokens (5) still count toward the budget")
        XCTAssertEqual(turn.outputTokens, 5)
        let count = await provider.sendCount
        XCTAssertEqual(count, 2, "one transient retry = two sends")
    }

    // MARK: - 8. Permanent error is not retried → failed with errorMessage

    func testPermanentError_notRetried_failedWithMessage() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .sendError(.permanent("bad request")),
            .events([.textDelta("never"), .completed]),
        ], context: ctx)

        let turn = await loop.run(userText: "boom")

        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(turn.errorMessage, "bad request")
        let count = await provider.sendCount
        XCTAssertEqual(count, 1, "permanent errors are never retried")
    }

    // MARK: - 9. Cancellation → cancelled, partial text preserved, record written

    func testCancellation_preservesPartialText_andRecords() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .streamError([.textDelta("partial ")], .cancelled)
        ], context: ctx)

        let turn = await loop.run(userText: "cancel me")

        XCTAssertEqual(turn.statusKind, .cancelled)
        XCTAssertEqual(turn.responseText, "partial ", "partial text is preserved")
        XCTAssertNil(turn.errorMessage, "cancellation is not a failure")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "the record is never discarded")
    }

    // MARK: - 10. Cumulative token totals + full field stamping across iterations

    func testCumulativeTokenTotals_andFieldStamping() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .events([toolCall("c1"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 1), .completed]),
            .events([toolCall("c2"), .usage(inputTokens: 20, outputTokens: 6, reasoningTokens: 2), .completed]),
            .events([.textDelta("final"), .usage(inputTokens: 30, outputTokens: 7, reasoningTokens: 3), .completed]),
        ], context: ctx)

        let turn = await loop.run(userText: "three rounds")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "final")
        // Cumulative across all three iterations.
        XCTAssertEqual(turn.inputTokens, 60)
        XCTAssertEqual(turn.outputTokens, 18)
        XCTAssertEqual(turn.reasoningTokens, 6)
        // Two tool calls recorded across iterations.
        let records = try JSONSerialization.jsonObject(with: Data(turn.toolCallsJSON.utf8)) as? [[String: String]]
        XCTAssertEqual(records?.count, 2)
        // Stamps come from AgentConfiguration; rating stays nil; duration non-negative.
        XCTAssertEqual(turn.modelId, "gpt-5.6-terra")
        XCTAssertEqual(turn.reasoningEffort, "low")
        XCTAssertEqual(turn.promptVersion, "v1")
        XCTAssertNil(turn.rating)
        XCTAssertGreaterThanOrEqual(turn.durationMs, 0)
    }

    // MARK: - Build D1: stateless real-API tool-call threading

    /// The SECOND request of a one-tool turn echoes the assistant's function_call item AND its
    /// matching function_call_output (same call id), in the order the API expects (after the user
    /// message), and carries store:false.
    func testSecondRequest_echoesFunctionCall_thenMatchingOutput_inOrder() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([toolCall("call_1"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
            .events([.textDelta("done"), .usage(inputTokens: 8, outputTokens: 4, reasoningTokens: 0), .completed]),
        ], context: ctx)

        _ = await loop.run(userText: "summary?")

        let requests = await provider.receivedRequests
        XCTAssertEqual(requests.count, 2, "one tool round trip = two requests")

        let body = OpenAIResponsesProvider.requestBody(for: requests[1])
        let input = try XCTUnwrap(body["input"] as? [[String: String]])
        // [0] user, [1] assistant function_call, [2] matching function_call_output.
        XCTAssertEqual(input.count, 3)
        XCTAssertEqual(input[0]["role"], "user")
        XCTAssertEqual(input[1]["type"], "function_call")
        XCTAssertEqual(input[1]["call_id"], "call_1")
        XCTAssertEqual(input[1]["name"], "get_training_summary")
        XCTAssertNotNil(input[1]["arguments"])
        XCTAssertEqual(input[2]["type"], "function_call_output")
        XCTAssertEqual(input[2]["call_id"], "call_1", "output matches the function_call's call id")
        // Order is fixed by the indices above: function_call (input[1]) precedes its output (input[2]).

        // store:false is on the request body.
        XCTAssertEqual(body["store"] as? Bool, false)
    }

    /// A multi-tool iteration: the second request echoes a function_call for EVERY call, each matched
    /// by a function_call_output with the same id, and all function_calls precede all outputs.
    func testMultiTool_secondRequest_everyCallMatchedByOutput() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([toolCall("call_a"), toolCall("call_b"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
            .events([.textDelta("both done"), .usage(inputTokens: 6, outputTokens: 3, reasoningTokens: 0), .completed]),
        ], context: ctx)

        _ = await loop.run(userText: "two things")

        let requests = await provider.receivedRequests
        XCTAssertEqual(requests.count, 2)
        let input = try XCTUnwrap(OpenAIResponsesProvider.requestBody(for: requests[1])["input"] as? [[String: String]])

        let functionCallIdx = input.indices.filter { input[$0]["type"] == "function_call" }
        let outputIdx = input.indices.filter { input[$0]["type"] == "function_call_output" }
        XCTAssertEqual(functionCallIdx.count, 2, "one function_call echoed per tool call")
        XCTAssertEqual(outputIdx.count, 2, "one output per tool call")
        XCTAssertEqual(Set(functionCallIdx.map { input[$0]["call_id"] }), ["call_a", "call_b"])
        XCTAssertEqual(Set(outputIdx.map { input[$0]["call_id"] }), ["call_a", "call_b"],
                       "every call gets its own matching output")
        XCTAssertLessThan(functionCallIdx.max()!, outputIdx.min()!,
                          "all function_call items precede all outputs")
    }

    /// store:false appears on the FIRST request body too (default from AgentConfiguration).
    func testStoreFalse_onEveryRequest() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([.textDelta("hi"), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed])
        ], context: ctx)

        _ = await loop.run(userText: "hello")

        let requests = await provider.receivedRequests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(OpenAIResponsesProvider.requestBody(for: requests[0])["store"] as? Bool, false)
    }
}
