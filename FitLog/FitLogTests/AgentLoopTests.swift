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
    @MainActor private final class ScriptedProvider: LLMProvider {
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

    /// A consent store with the `workout` scope GRANTED at the current version — the default for the
    /// turn-execution tests, which are about loop behaviour, not the gate. The gate itself is proven in
    /// AgentConsentGateTests and in `testConsentBlocked_writesNoAgentTurn` below.
    private func grantedConsent() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore()
        c.setDecision(granted: true, scope: .workout)
        return c
    }

    private func makeLoop(_ steps: [ScriptedProvider.Step],
                          context: ModelContext,
                          executor: ToolExecutor? = nil,
                          consent: AgentConsentStore? = nil) -> (AgentLoop, ScriptedProvider) {
        // Construct the default stub INSIDE this @MainActor helper (not as a default argument): under Xcode 27
        // a default arg evaluates in a nonisolated context, which warns on the stub's MainActor init.
        let provider = ScriptedProvider(steps)
        let loop = AgentLoop(
            provider: provider, toolExecutor: executor ?? StubToolExecutor(), context: context,
            tools: [LLMToolSchema(name: "t", description: "d", parametersJSON: "{}")],
            configuration: AgentConfiguration(),
            consent: consent ?? grantedConsent(),
            maxOutputTokens: 1000,
            backoff: { _ in })   // no real sleeping in tests
        return (loop, provider)
    }

    /// The core is `private`; the only entry is the consent-gated `perform`. This drives a turn through
    /// the gate (consent granted by `makeLoop`) and returns the written `AgentTurn`, so the existing
    /// assertions on the turn are preserved exactly.
    private func runGated(_ loop: AgentLoop, _ userText: String,
                          file: StaticString = #filePath, line: UInt = #line) async throws -> AgentTurn {
        switch await loop.perform(userText: userText) {
        case .ran(let turn):
            return turn
        case .consentRequired(let scope):
            XCTFail("consent unexpectedly required for scope '\(scope)'", file: file, line: line)
            throw ConsentUnexpectedlyRequired()
        case .capReached(let message):
            // These loops are built with no spend gate, so the nil default is UNLIMITED — reaching the
            // cap here means the gate blocked a turn it should never have seen. Not a skip: a failure.
            XCTFail("spend cap unexpectedly blocked the turn: \(message)", file: file, line: line)
            throw ConsentUnexpectedlyRequired()
        }
    }
    private struct ConsentUnexpectedlyRequired: Error {}

    private func toolCall(_ id: String = "call_1") -> LLMEvent {
        .toolCall(id: id, name: "get_training_summary", argumentsJSON: #"{"range":"last_month"}"#)
    }

    // MARK: - 1. Single-turn text answer

    func testSingleTurn_textAnswer() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([.textDelta("Squat "), .textDelta("volume up 8%."), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed])
        ], context: ctx)

        let turn = try await runGated(loop, "how did last week go?")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "Squat volume up 8%.")
        XCTAssertEqual(turn.toolCallsJSON, "[]")
        XCTAssertEqual(turn.inputTokens, 10)
        XCTAssertEqual(turn.outputTokens, 5)
        XCTAssertEqual(turn.reasoningTokens, 0)
        let count = provider.sendCount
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

        let turn = try await runGated(loop, "summary?")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "Done.")
        XCTAssertEqual(turn.inputTokens, 18)
        XCTAssertEqual(turn.outputTokens, 9)
        XCTAssertTrue(turn.toolCallsJSON.contains("get_training_summary"))
        let count = provider.sendCount
        XCTAssertEqual(count, 2, "one tool round trip = two sends")
    }

    // MARK: - 3. Multi-tool turn (two tools in one response)

    func testMultiTool_turn() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .events([toolCall("call_a"), toolCall("call_b"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
            .events([.textDelta("Both done."), .usage(inputTokens: 6, outputTokens: 3, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "two things")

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

        let turn = try await runGated(loop, "loop forever")

        XCTAssertEqual(turn.statusKind, .degraded, "hitting the 6-iteration cap is degraded")
        let count = provider.sendCount
        XCTAssertEqual(count, AgentLoop.maxIterations, "exactly 6 provider rounds, then stop")
    }

    // MARK: - 5. Token budget exceeded → degraded, loop stops

    /// The budget stops a round that asks for tools (a finished answer over the budget completes instead — see
    /// AgentLoopStopTests), so this round carries a tool call.
    func testTokenBudget_exceeded_yieldsDegraded_andStops() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .events([.textDelta("partial"), toolCall(), .usage(inputTokens: 60_000, outputTokens: 40_000, reasoningTokens: 10_000), .completed]),
            .events([.textDelta("should never run"), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "big")

        XCTAssertEqual(turn.statusKind, .degraded)
        XCTAssertEqual(turn.responseText, "partial", "text received so far is preserved")
        XCTAssertEqual(turn.inputTokens, 60_000)
        XCTAssertEqual(turn.outputTokens, 40_000)
        XCTAssertEqual(turn.reasoningTokens, 10_000)
        let count = provider.sendCount
        XCTAssertEqual(count, 1, "loop stops immediately on exceeding budget")
    }

    // MARK: - 6. Reasoning tokens ALONE push over budget (#12)

    func testReasoningTokensAlone_exceedBudget() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .events([.textDelta("x"), toolCall(), .usage(inputTokens: 0, outputTokens: 0, reasoningTokens: 150_000), .completed])
        ], context: ctx)

        let turn = try await runGated(loop, "think hard")

        XCTAssertEqual(turn.statusKind, .degraded, "reasoning tokens count toward the cap")
        XCTAssertEqual(turn.reasoningTokens, 150_000)
    }

    // MARK: - 7. Retryable error retries then succeeds (and the retry's tokens count)

    /// Slice 1: "transient" is now a retryable CATEGORY (rateLimited here). Usage alone is not output, so the
    /// attempt is still retryable — this test's premise is unchanged.
    func testTransientError_retriesThenSucceeds_retryTokensCount() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            // First attempt streams some usage, then faults retryable → retried (not a new iteration).
            .streamError([.usage(inputTokens: 5, outputTokens: 0, reasoningTokens: 0)],
                         .failure(AgentFailure(.rateLimited, detail: "blip"))),
            .events([.textDelta("ok"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "retry me")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "ok")
        XCTAssertEqual(turn.inputTokens, 15, "the retried attempt's tokens (5) still count toward the budget")
        XCTAssertEqual(turn.outputTokens, 5)
        let count = provider.sendCount
        XCTAssertEqual(count, 2, "one transient retry = two sends")
    }

    // MARK: - 8. Non-retryable error is not retried → failed with errorMessage

    /// Slice 1: the old "permanent" is a non-retryable category (unknown here). The recorded message now leads
    /// with the category name and keeps the detail verbatim.
    func testPermanentError_notRetried_failedWithMessage() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .sendError(.failure(AgentFailure(.unknown, detail: "bad request"))),
            .events([.textDelta("never"), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "boom")

        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(turn.errorMessage, "unknown: bad request")
        let count = provider.sendCount
        XCTAssertEqual(count, 1, "non-retryable errors are never retried")
    }

    // MARK: - 8b. Retry by CATEGORY, never after output (Slice 1, E2) — PLANT-AND-CATCH TARGETS

    /// outOfCredit is NEVER retried, even though it arrives as HTTP 429 — the old mapping called every 429
    /// "transient" and retried an empty account twice. PLANT: make `outOfCredit` retryable → RED (3 sends).
    func testOutOfCredit_isNeverRetried() async throws {
        let ctx = try makeContext()
        let credit = OpenAIResponsesProvider.mapStatus(
            429, body: #"{"error":{"type":"insufficient_quota","code":"insufficient_quota","message":"x"}}"#)
        let (loop, provider) = makeLoop([.sendError(credit), .events([.textDelta("never"), .completed])],
                                        context: ctx)

        let turn = try await runGated(loop, "boom")

        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(provider.sendCount, 1, "an empty account is never retried")
        XCTAssertEqual(loop.lastFailure?.category, .outOfCredit)
        XCTAssertTrue(turn.errorMessage?.hasPrefix("outOfCredit: HTTP 429: ") ?? false, "got \(turn.errorMessage ?? "nil")")
    }

    /// rateLimited IS retried when it arrives BEFORE the stream (HTTP 429 with a rate-limit body). PLANT: make
    /// `rateLimited` non-retryable → RED (1 send, failed).
    func testRateLimited_beforeTheStream_isRetried() async throws {
        let ctx = try makeContext()
        let limited = OpenAIResponsesProvider.mapStatus(
            429, body: #"{"error":{"type":"requests","code":"rate_limit_exceeded","message":"slow down"}}"#)
        let (loop, provider) = makeLoop([.sendError(limited),
                                         .events([.textDelta("ok"), .completed])], context: ctx)

        let turn = try await runGated(loop, "retry me")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "ok")
        XCTAssertEqual(provider.sendCount, 2, "one retry, then success")
    }

    /// rateLimited IS retried when it arrives IN the stream (a FLAT error event) before any output — the old
    /// decoder made every in-stream error permanent, so this was never retried. PLANT: in the decoder, classify
    /// every stream error as `unknown` → RED.
    func testRateLimited_inTheStream_beforeOutput_isRetried() async throws {
        let ctx = try makeContext()
        let flat = #"data: {"type":"error","code":"rate_limit_exceeded","message":"slow down","param":null,"sequence_number":1}"#
        let streamError = try XCTUnwrap(decoderError(flat))
        let (loop, provider) = makeLoop([.streamError([], streamError),
                                         .events([.textDelta("ok"), .completed])], context: ctx)

        let turn = try await runGated(loop, "retry me")

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "ok")
        XCTAssertEqual(provider.sendCount, 2, "an in-stream rate limit before output is retried")
    }

    /// THE LATENT DUPLICATION, closed: a retryable error AFTER text has streamed is NOT retried — the round
    /// fails, and the streamed text appears ONCE. Before Slice 1 a transient error here retried without resetting
    /// `text`, so the partial text was stored (and shown) twice. PLANT: drop `!producedOutput` from the retry
    /// guard → RED (2 sends, "partial partial").
    func testRetryableError_afterTextStreamed_isNotRetried_andTextIsNotDuplicated() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .streamError([.textDelta("partial ")], .failure(AgentFailure(.serverProblem, detail: "HTTP 500"))),
            .streamError([.textDelta("partial ")], .failure(AgentFailure(.serverProblem, detail: "HTTP 500"))),
            .events([.textDelta("whole"), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "boom")

        XCTAssertEqual(provider.sendCount, 1, "a round that already produced output is never retried")
        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(turn.responseText, "partial ", "the streamed text appears exactly once")
        XCTAssertEqual(loop.lastFailure?.category, .serverProblem)
    }

    /// A TOOL CALL is output too: a retryable error after a tool call in the same round fails rather than retries
    /// (a retry would re-request — and could re-propose — the same call). PLANT: set `producedOutput` only on
    /// `.textDelta` → RED.
    func testRetryableError_afterToolCall_isNotRetried() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([
            .streamError([.toolCall(id: "c1", name: "t", argumentsJSON: "{}")],
                         .failure(AgentFailure(.timeout, detail: "URLError -1001"))),
            .events([.textDelta("never"), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "boom")

        XCTAssertEqual(provider.sendCount, 1, "a tool call counts as output")
        XCTAssertEqual(turn.statusKind, .failed)
    }

    /// Retries exhausted: a rateLimited failure that persists is retried twice, then fails, and the record says
    /// how many retries were spent.
    func testRateLimited_exhaustsTwoRetries_thenFails_andRecordsTheCount() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([.sendError(.failure(AgentFailure(.rateLimited, detail: "HTTP 429: (no body)")))],
                                        context: ctx)

        let turn = try await runGated(loop, "boom")

        XCTAssertEqual(provider.sendCount, 3, "the first send + two retries")
        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(turn.errorMessage, "rateLimited: HTTP 429: (no body) (after 2 retries)")
    }

    /// The missing-key error is classified as keyProblem and never retried.
    func testMissingKey_isKeyProblem_notRetried() async throws {
        let ctx = try makeContext()
        let (loop, provider) = makeLoop([.sendError(.missingKey)], context: ctx)

        let turn = try await runGated(loop, "boom")

        XCTAssertEqual(provider.sendCount, 1)
        XCTAssertEqual(loop.lastFailure?.category, .keyProblem)
        XCTAssertEqual(turn.errorMessage, "keyProblem: missing API key")
    }

    /// The error the REAL decoder throws for one SSE line, so a stream fault in these tests is the production
    /// classification rather than a hand-built value.
    private func decoderError(_ line: String) -> LLMError? {
        do { _ = try ResponsesStreamDecoder.events(forSSELine: line); return nil }
        catch { return error as? LLMError }
    }

    // MARK: - 9. Cancellation → cancelled, partial text preserved, record written

    func testCancellation_preservesPartialText_andRecords() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .streamError([.textDelta("partial ")], .cancelled)
        ], context: ctx)

        let turn = try await runGated(loop, "cancel me")

        XCTAssertEqual(turn.statusKind, .cancelled)
        XCTAssertEqual(turn.responseText, "partial ", "partial text is preserved")
        XCTAssertNil(turn.errorMessage, "cancellation is not a failure")
        // A turn that STARTS always writes exactly one AgentTurn and never discards it (even when
        // cancelled). The NARROWED half — a consent-blocked turn writes NONE — is asserted in
        // `testConsentBlocked_writesNoAgentTurn_theNarrowedInvariant` below.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "the record is never discarded")
    }

    // MARK: - 9b. NARROWED Build C invariant — a consent-blocked turn writes NO AgentTurn (real assertion)

    /// Build C established "the loop always writes exactly one AgentTurn"; Build F NARROWS it to "one
    /// per turn that actually STARTS." This is the real assertion for the narrowed half: with consent
    /// absent, `perform` blocks the turn, makes ZERO provider calls, and writes ZERO AgentTurns.
    func testConsentBlocked_writesNoAgentTurn_theNarrowedInvariant() async throws {
        let ctx = try makeContext()
        // A provider that would happily answer — the point is it is never reached.
        let (loop, provider) = makeLoop([
            .events([.textDelta("should never run"), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed])
        ], context: ctx, consent: InMemoryAgentConsentStore())   // NOT granted

        let outcome = await loop.perform(userText: "blocked")

        guard case .consentRequired = outcome else {
            return XCTFail("expected .consentRequired, got \(outcome)")
        }
        let count = provider.sendCount
        XCTAssertEqual(count, 0, "the provider is never called when consent is absent")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0,
                       "a consent-blocked turn writes NO AgentTurn")
    }

    // MARK: - 10. Cumulative token totals + full field stamping across iterations

    func testCumulativeTokenTotals_andFieldStamping() async throws {
        let ctx = try makeContext()
        let (loop, _) = makeLoop([
            .events([toolCall("c1"), .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 1), .completed]),
            .events([toolCall("c2"), .usage(inputTokens: 20, outputTokens: 6, reasoningTokens: 2), .completed]),
            .events([.textDelta("final"), .usage(inputTokens: 30, outputTokens: 7, reasoningTokens: 3), .completed]),
        ], context: ctx)

        let turn = try await runGated(loop, "three rounds")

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
        XCTAssertEqual(turn.promptVersion, CoachSystemPrompt.version)   // Build 10a: was "v1"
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

        _ = try await runGated(loop, "summary?")

        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 2, "one tool round trip = two requests")

        let body = OpenAIResponsesProvider.requestBody(for: requests[1])
        let input = try XCTUnwrap(body["input"] as? [[String: String]])
        // [0] system prompt (Build 10a), [1] the per-turn DATE ANCHOR (Item 2, also role "system"), [2] user,
        // [3] assistant function_call, [4] matching output. The anchor shifts the tail by one; the order
        // property (function_call precedes its output) is unchanged, just re-indexed.
        XCTAssertEqual(input.count, 5)
        XCTAssertEqual(input[0]["role"], "system")
        XCTAssertEqual(input[1]["role"], "system", "the per-turn date anchor is a second system item at index 1")
        XCTAssertEqual(input[2]["role"], "user")
        XCTAssertEqual(input[3]["type"], "function_call")
        XCTAssertEqual(input[3]["call_id"], "call_1")
        XCTAssertEqual(input[3]["name"], "get_training_summary")
        XCTAssertNotNil(input[3]["arguments"])
        XCTAssertEqual(input[4]["type"], "function_call_output")
        XCTAssertEqual(input[4]["call_id"], "call_1", "output matches the function_call's call id")
        // Order is fixed by the indices above: function_call (input[3]) precedes its output (input[4]).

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

        _ = try await runGated(loop, "two things")

        let requests = provider.receivedRequests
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

        _ = try await runGated(loop, "hello")

        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(OpenAIResponsesProvider.requestBody(for: requests[0])["store"] as? Bool, false)
    }
}
