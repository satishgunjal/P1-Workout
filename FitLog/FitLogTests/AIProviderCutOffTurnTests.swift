import XCTest
import SwiftData
@testable import FitLog

/// P8 — the loop ends a cut-off turn as degraded (feature "coach-claude-default", slice 5, decision 18). A round whose
/// stream carries `outputLimitReached` (a reply cut at the request's output limit) ends the turn `degraded`: ONE
/// `AgentTurn` that keeps the text and the usage that arrived, with no error message and no further round. The same
/// stream without the event ends `completed`, as before.
///
/// NO live network and NO real key: every turn runs on a recording scripted provider built into a loop directly.
@MainActor
final class AIProviderCutOffTurnTests: XCTestCase {

    // MARK: - Stubs

    /// Replays one scripted event sequence per `send` and repeats the last when exhausted (so a wrongly sent extra
    /// round shows in the request count); records every request.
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

    private func makeLoop(_ provider: ScriptedProvider, context: ModelContext) -> AgentLoop {
        let schema = LLMToolSchema(name: "get_training_summary", description: "d",
                                   parametersJSON: #"{"type":"object"}"#)
        return AgentLoop(provider: provider, toolExecutor: EchoExecutor(), context: context,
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

    private func storedTurns(_ context: ModelContext) throws -> [AgentTurn] {
        try context.fetch(FetchDescriptor<AgentTurn>())
    }

    private let cutOffStream: [LLMEvent] = [
        .textDelta("Half an ans"),
        .usage(inputTokens: 120, outputTokens: 16000, reasoningTokens: 30),
        .outputLimitReached,
        .completed,
    ]

    // MARK: - a. Cut off on the first round

    func testCutOff_firstRound_isOneDegradedTurn_keepingTheTextAndTheUsage() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([cutOffStream])
        guard let turn = await runTurn(makeLoop(provider, context: ctx)) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "a reply cut at the output limit ends the turn degraded")
        XCTAssertEqual(turn.responseText, "Half an ans", "the text that arrived is kept")
        XCTAssertEqual(turn.inputTokens, 120)
        XCTAssertEqual(turn.outputTokens, 16000)
        XCTAssertEqual(turn.reasoningTokens, 30)
        XCTAssertNil(turn.errorMessage, "a degraded turn carries no error message")
        XCTAssertEqual(provider.receivedRequests.count, 1, "no further round is sent after a cut-off reply")
        let stored = try storedTurns(ctx)
        XCTAssertEqual(stored.count, 1, "exactly one AgentTurn is written")
        XCTAssertEqual(stored.first?.statusKind, .degraded, "the stored turn is degraded")
    }

    // MARK: - b. Cut off on the round after a tool call

    func testCutOff_afterAToolRound_isDegraded_withTheText_twoRequests() async throws {
        let ctx = try makeContext()
        let usage = LLMEvent.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0)
        let provider = ScriptedProvider([
            [.toolCall(id: "c1", name: "get_training_summary", argumentsJSON: #"{"range":"all"}"#), usage, .completed],
            [.textDelta("Partial plan"), usage, .outputLimitReached, .completed],
        ])
        guard let turn = await runTurn(makeLoop(provider, context: ctx)) else { return }

        XCTAssertEqual(turn.statusKind, .degraded, "the second round's cut-off reply ends the turn degraded")
        XCTAssertEqual(turn.responseText, "Partial plan")
        XCTAssertNil(turn.errorMessage)
        XCTAssertEqual(provider.receivedRequests.count, 2, "the tool round and the cut-off round, nothing more")
        let stored = try storedTurns(ctx)
        XCTAssertEqual(stored.count, 1, "exactly one AgentTurn is written")
        XCTAssertEqual(stored.first?.statusKind, .degraded)
    }

    // MARK: - c. The same stream without the event

    func testSameStreamWithoutTheEvent_isCompleted() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([cutOffStream.filter { $0 != .outputLimitReached }])
        guard let turn = await runTurn(makeLoop(provider, context: ctx)) else { return }

        XCTAssertEqual(turn.statusKind, .completed, "without outputLimitReached the turn completes, as before")
        XCTAssertEqual(turn.responseText, "Half an ans")
        XCTAssertNil(turn.errorMessage)
        XCTAssertEqual(provider.receivedRequests.count, 1)
        XCTAssertEqual(try storedTurns(ctx).count, 1, "exactly one AgentTurn is written")
    }
}
