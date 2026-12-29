import XCTest
import SwiftData
@testable import FitLog

/// P3–P5 of feature "coach-stops-ghost-screen-corrections" (slice 2) — when the loop stops, and why.
///
/// P3. A FINISHED ANSWER (a round with no tool call and no `outputLimitReached`) ends the turn `completed` whatever
///     the turn's token total, with its text and usage stored and no stop cause.
/// P4. THE BUDGET STOPS A ROUND THAT ASKS FOR TOOLS: a total over the effective budget at the end of such a round
///     ends the turn `degraded` — the tool is not executed, no further request is sent, the text so far is kept, and
///     the cause is BUDGET (also for a clamped budget, and for reasoning tokens alone).
/// P5. THE CAUSE OF EACH STOP (`AgentLoop.lastStopCause`): REPLY LENGTH over BUDGET over STEPS; nil for a completed,
///     failed or cancelled turn, and cleared by the next turn of the same loop.
/// P7. THE BUDGET IS 300,000: after a round that asks for a tool, a total of exactly 300,000 lets the second round be
///     sent; 300,001 ends the turn `degraded` after one request.
///
/// NO live network and NO real key: every turn runs on a recording scripted provider built into a loop directly.
/// Budgets are written from `AgentLoop.tokenBudgetPerTurn` and steps from `AgentLoop.maxIterations`, never literals —
/// except the P7 tests, which pin the budget's own figure and so write their numbers as literals.
@MainActor
final class AgentLoopStopTests: XCTestCase {

    // MARK: - Stubs

    /// Replays one scripted step per `send` and repeats the last when exhausted (so a wrongly sent extra round shows
    /// in the request count); records every request.
    @MainActor private final class ScriptedProvider: LLMProvider {
        enum Step {
            case events([LLMEvent])                  // a clean stream
            case sendError(LLMError)                 // thrown from send()
            case streamError([LLMEvent], LLMError)   // yield the events, then finish throwing
        }
        private let steps: [Step]
        private let caps: LLMProviderCapabilities
        private var index = 0
        private(set) var receivedRequests: [LLMRequest] = []

        init(_ steps: [Step], capabilities: LLMProviderCapabilities? = nil) {
            self.steps = steps
            self.caps = capabilities ?? .assumed
        }

        convenience init(events: [[LLMEvent]], capabilities: LLMProviderCapabilities? = nil) {
            self.init(events.map { Step.events($0) }, capabilities: capabilities)
        }

        nonisolated var capabilities: LLMProviderCapabilities { caps }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            receivedRequests.append(request)
            let step = steps[Swift.min(index, steps.count - 1)]
            index += 1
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

    /// Wraps another provider and counts the requests that reach it.
    @MainActor private final class RecordingWrapper: LLMProvider {
        private let inner: LLMProvider
        private(set) var requestCount = 0

        init(_ inner: LLMProvider) { self.inner = inner }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requestCount += 1
            return try await inner.send(request)
        }
    }

    /// Counts `execute` calls, so "the tool is not executed" is a count of 0.
    @MainActor private final class CountingToolExecutor: ToolExecutor {
        private(set) var executeCount = 0

        func execute(name: String, argumentsJSON: String) async throws -> String {
            executeCount += 1
            return #"{"result":"ok"}"#
        }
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

    private func makeLoop(_ provider: LLMProvider, _ executor: CountingToolExecutor, context: ModelContext) -> AgentLoop {
        let schema = LLMToolSchema(name: "get_training_summary", description: "d",
                                   parametersJSON: #"{"type":"object"}"#)
        return AgentLoop(provider: provider, toolExecutor: executor, context: context,
                         tools: [schema], configuration: AgentConfiguration(), consent: granted(),
                         backoff: { _ in })
    }

    /// Runs one turn and returns the written turn, or nil (with a failure) when the turn did not run.
    private func runTurn(_ loop: AgentLoop, file: StaticString = #filePath, line: UInt = #line) async -> AgentTurn? {
        let outcome = await loop.perform(userText: question)
        guard case .ran(let turn) = outcome else {
            XCTFail("the granted turn runs — got \(outcome)", file: file, line: line)
            return nil
        }
        return turn
    }

    private func toolCall(_ id: String = "call_1") -> LLMEvent {
        .toolCall(id: id, name: "get_training_summary", argumentsJSON: #"{"range":"last_month"}"#)
    }

    /// One token over the configured budget.
    private var overTheBudget: Int { AgentLoop.tokenBudgetPerTurn + 1 }

    /// A usage event whose total is `overTheBudget`, split over input, output and reasoning.
    private var overBudgetUsage: LLMEvent {
        let input = overTheBudget / 2
        let output = overTheBudget / 4
        return .usage(inputTokens: input, outputTokens: output, reasoningTokens: overTheBudget - input - output)
    }

    private let smallUsage = LLMEvent.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0)

    // MARK: - P3. A finished answer over the budget is completed

    func testFinishedAnswer_overTheBudget_isCompleted_withTextAndUsage_oneRequest_noCause() async throws {
        let ctx = try makeContext()
        let input = overTheBudget / 2
        let output = overTheBudget / 4
        let reasoning = overTheBudget - input - output
        let provider = ScriptedProvider(events: [[
            .textDelta("Your squat "), .textDelta("is up 8%."),
            .usage(inputTokens: input, outputTokens: output, reasoningTokens: reasoning),
            .completed,
        ]])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .completed,
                       "a finished answer ends completed whatever the token total — the budget stops further work only")
        XCTAssertGreaterThan(input + output + reasoning, AgentLoop.tokenBudgetPerTurn, "precondition: over the budget")
        XCTAssertEqual(turn.responseText, "Your squat is up 8%.", "the whole text is stored")
        XCTAssertEqual(turn.inputTokens, input)
        XCTAssertEqual(turn.outputTokens, output)
        XCTAssertEqual(turn.reasoningTokens, reasoning)
        XCTAssertNil(turn.errorMessage)
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(executor.executeCount, 0)
        XCTAssertNil(loop.lastStopCause, "a completed turn has no stop cause")
    }

    func testFinishedAnswer_textAfterAnOverBudgetUsage_isReadToTheEnd() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [[
            .textDelta("First part, "), overBudgetUsage, .textDelta("and the rest."), .completed,
        ]])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "First part, and the rest.",
                       "the stream is read to its end: text after an over-budget usage is kept")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(executor.executeCount, 0)
        XCTAssertNil(loop.lastStopCause)
    }

    func testFinalTextRound_takingTheTotalOverTheBudget_isCompleted() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [toolCall(), smallUsage, .completed],
            [.textDelta("Done."), .usage(inputTokens: AgentLoop.tokenBudgetPerTurn, outputTokens: 1, reasoningTokens: 0),
             .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .completed, "the final text round finishes the answer, over the budget or not")
        XCTAssertGreaterThan(turn.inputTokens + turn.outputTokens + turn.reasoningTokens, AgentLoop.tokenBudgetPerTurn,
                             "precondition: the turn's total is over the budget")
        XCTAssertEqual(turn.responseText, "Done.")
        XCTAssertEqual(provider.receivedRequests.count, 2)
        XCTAssertEqual(executor.executeCount, 1, "the first round's tool ran: its total was under the budget")
        XCTAssertNil(loop.lastStopCause)
    }

    // MARK: - P4. The budget stops a round that asks for tools

    func testToolRound_overTheBudget_isDegraded_toolNotRun_oneRequest_textKept_causeBudget() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [.textDelta("Let me look."), toolCall(), overBudgetUsage, .completed],
            [.textDelta("should never be sent"), smallUsage, .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded)
        XCTAssertEqual(turn.responseText, "Let me look.", "the text so far is kept")
        XCTAssertEqual(provider.receivedRequests.count, 1, "no further round is sent")
        XCTAssertEqual(executor.executeCount, 0, "the stopped round's tool is not executed")
        XCTAssertEqual(loop.lastStopCause, .budget)
        XCTAssertNil(turn.errorMessage, "a degraded turn carries no error message")
    }

    func testToolRound_overAClampedBudget_isDegraded_causeBudget() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(
            events: [
                [.textDelta("Checking."), toolCall(),
                 .usage(inputTokens: 900, outputTokens: 200, reasoningTokens: 100), .completed],   // 1,200
                [.textDelta("should never be sent"), smallUsage, .completed],
            ],
            capabilities: LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: 1_000))
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "the declared window clamps the budget to 1,000")
        XCTAssertLessThan(1_200, AgentLoop.tokenBudgetPerTurn, "precondition: under the configured budget")
        XCTAssertEqual(turn.responseText, "Checking.")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(executor.executeCount, 0)
        XCTAssertEqual(loop.lastStopCause, .budget)
    }

    func testToolRound_reasoningAloneOverTheBudget_isDegraded_causeBudget() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [.textDelta("Thinking."), toolCall(),
             .usage(inputTokens: 0, outputTokens: 0, reasoningTokens: overTheBudget), .completed],
            [.textDelta("should never be sent"), smallUsage, .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "reasoning tokens count toward the budget")
        XCTAssertEqual(turn.responseText, "Thinking.")
        XCTAssertEqual(turn.reasoningTokens, overTheBudget)
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(executor.executeCount, 0)
        XCTAssertEqual(loop.lastStopCause, .budget)
    }

    // MARK: - P5. The cause of each stop

    func testCutReply_causeIsReplyLength() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [[.textDelta("Half an ans"), smallUsage, .outputLimitReached, .completed]])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded)
        XCTAssertEqual(turn.responseText, "Half an ans")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(loop.lastStopCause, .replyLength)
    }

    func testCutReply_overTheBudget_causeIsReplyLength() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [[.textDelta("Half an ans"), overBudgetUsage, .outputLimitReached,
                                                  .completed]])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "a cut reply ends degraded, also over the budget")
        XCTAssertEqual(turn.responseText, "Half an ans")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(loop.lastStopCause, .replyLength, "reply length takes precedence over the budget")
    }

    func testCutReplyWithAToolCall_overTheBudget_causeIsReplyLength_toolNotRun() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [toolCall(), .textDelta("Half a pl"), overBudgetUsage, .outputLimitReached, .completed],
            [.textDelta("should never be sent"), smallUsage, .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded)
        XCTAssertEqual(turn.responseText, "Half a pl")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(executor.executeCount, 0, "a cut round's tool is not executed")
        XCTAssertEqual(loop.lastStopCause, .replyLength, "reply length takes precedence over the budget and the tool")
    }

    func testEveryRoundAsksForATool_causeIsSteps() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [[toolCall(), smallUsage, .completed]])   // repeated every round
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded)
        XCTAssertEqual(turn.responseText, "")
        XCTAssertEqual(provider.receivedRequests.count, AgentLoop.maxIterations)
        XCTAssertEqual(executor.executeCount, AgentLoop.maxIterations, "the last round's tool still runs, as before")
        XCTAssertEqual(loop.lastStopCause, .steps)
    }

    func testCompletedTurn_hasNoCause() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [[.textDelta("All good."), smallUsage, .completed]])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .completed)
        XCTAssertEqual(turn.responseText, "All good.")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertNil(loop.lastStopCause)
    }

    func testFailedTurn_hasNoCause() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([.sendError(.failure(AgentFailure(.unknown, detail: "boom")))])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(turn.responseText, "")
        XCTAssertEqual(provider.receivedRequests.count, 1, "an unknown failure is not retried")
        XCTAssertNil(loop.lastStopCause)
    }

    func testCancelledTurn_hasNoCause() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([.streamError([.textDelta("Hal")], .cancelled)])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .cancelled)
        XCTAssertEqual(turn.responseText, "Hal")
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertNil(loop.lastStopCause)
    }

    func testCauseIsCleared_whenTheSameLoopRunsACompletedTurnAfterADegradedOne() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [.textDelta("Half an ans"), smallUsage, .outputLimitReached, .completed],
            [.textDelta("A whole answer."), smallUsage, .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)

        guard let first = await runTurn(loop) else { return }
        XCTAssertEqual(first.statusKind, .degraded)
        XCTAssertEqual(first.responseText, "Half an ans")
        XCTAssertEqual(loop.lastStopCause, .replyLength)

        guard let second = await runTurn(loop) else { return }
        XCTAssertEqual(second.statusKind, .completed)
        XCTAssertEqual(second.responseText, "A whole answer.")
        XCTAssertEqual(provider.receivedRequests.count, 2)
        XCTAssertNil(loop.lastStopCause, "the next turn of the same loop clears the cause")
    }

    func testScriptedDegradedProvider_endsDegraded_causeReplyLength() async throws {
        let ctx = try makeContext()
        let provider = RecordingWrapper(ScriptedAgentProvider(.degraded("Partial answer")))
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "the UI-test degraded script still ends its turn degraded")
        XCTAssertEqual(turn.responseText, "Partial answer")
        XCTAssertEqual(provider.requestCount, 1)
        XCTAssertEqual(executor.executeCount, 0)
        XCTAssertEqual(loop.lastStopCause, .replyLength)
    }

    // MARK: - P7. The budget is 300,000 (literals)

    func testToolRound_atExactly300000_sendsTheSecondRound() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [.textDelta("Let me look."), toolCall(),
             .usage(inputTokens: 200_000, outputTokens: 90_000, reasoningTokens: 10_000), .completed],   // 300,000
            [.textDelta("Done."), .usage(inputTokens: 0, outputTokens: 0, reasoningTokens: 0), .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .completed, "a total of exactly 300,000 is not over the budget")
        XCTAssertEqual(provider.receivedRequests.count, 2, "the second round is sent")
        XCTAssertEqual(executor.executeCount, 1, "the first round's tool ran")
        XCTAssertEqual(turn.inputTokens + turn.outputTokens + turn.reasoningTokens, 300_000)
        XCTAssertNil(loop.lastStopCause)
    }

    func testToolRound_at300001_isDegraded_afterOneRequest() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider(events: [
            [.textDelta("Let me look."), toolCall(),
             .usage(inputTokens: 200_000, outputTokens: 90_000, reasoningTokens: 10_001), .completed],   // 300,001
            [.textDelta("should never be sent"), smallUsage, .completed],
        ])
        let executor = CountingToolExecutor()
        let loop = makeLoop(provider, executor, context: ctx)
        guard let turn = await runTurn(loop) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "a total of 300,001 is over the budget")
        XCTAssertEqual(provider.receivedRequests.count, 1, "no further round is sent")
        XCTAssertEqual(executor.executeCount, 0, "the stopped round's tool is not executed")
        XCTAssertEqual(turn.responseText, "Let me look.")
        XCTAssertEqual(turn.inputTokens + turn.outputTokens + turn.reasoningTokens, 300_001)
        XCTAssertEqual(loop.lastStopCause, .budget)
    }
}
