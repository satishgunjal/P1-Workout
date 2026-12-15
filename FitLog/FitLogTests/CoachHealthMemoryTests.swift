import XCTest
import SwiftData
@testable import FitLog

/// A49 / decision 30 — an answer of a turn that read Health never offers a memory (feature "coach-health-readiness",
/// review fix R3-1:F1; agent-layer "Memory", coach.md "The memory card").
///
/// A settled turn whose stored tool calls (`AgentTurn.toolCallsJSON`) name `get_readiness` or `get_readiness_history`
/// gets no Remember card — `proposedMemory` is nil whatever the answer holds — and the `⟦REMEMBER: …⟧` marker is still
/// stripped from the shown answer; nothing reaches `AgentMemory`. A turn that called only another tool, or only
/// `request_health_access` (which reads nothing), proposes exactly as before. Memory is in FitLog's backup and iCloud,
/// where Health data must not go.
///
/// Every turn runs through the real `CoachModel` → `AgentLoop.live` path, with an in-memory store, an in-memory
/// consent store, a recording scripted provider, a fake readiness source (connected, read earlier today, so
/// `get_readiness` answers at once) and an unlimited spend gate. No network, no real Health data.
@MainActor
final class CoachHealthMemoryTests: XCTestCase {

    // MARK: - Stubs

    /// One scripted round per `send`, in order, recording every request. A request past the script answers "ok".
    @MainActor private final class ScriptedRecordingProvider: LLMProvider {
        private var rounds: [[LLMEvent]]
        private(set) var requests: [LLMRequest] = []

        init(_ rounds: [[LLMEvent]]) { self.rounds = rounds }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events: [LLMEvent] = rounds.isEmpty ? [.textDelta("ok"), .completed] : rounds.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task {
                    for event in events { continuation.yield(event) }
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// Apple Health connected and read earlier today, so `get_readiness` uses the values in memory at once.
    @MainActor private final class FakeReadiness: AgentHealthReadinessSource {
        var accessState: ReadinessAccessState = .connected
        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strain: ReadinessStrain = .none
        var trends: ReadinessTrends = .none
        var lastRefreshed: Date? = max(Calendar.current.startOfDay(for: Date()), Date().addingTimeInterval(-60))
        var isRefreshing = false
        func refresh() async {}
    }

    /// No clear-conversation cutoff, without reading the real one.
    private struct NoCutoff: ConversationCutoffStore {
        func cutoff() -> Date? { nil }
        func setCutoff(_ date: Date) {}
    }

    // MARK: - Harness

    private let fact = "Squats feel better after a rest day."
    private var markedAnswer: String { "Noted — rest days seem to help your squats.\n\n⟦REMEMBER: \(fact)⟧" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Workout consent granted; Health consent as asked.
    private func consent(healthGranted: Bool) -> InMemoryAgentConsentStore {
        let store = InMemoryAgentConsentStore()
        store.setDecision(granted: true, scope: .workout)
        if healthGranted { store.setDecision(granted: true, scope: .health) }
        return store
    }

    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// One typed turn: round 1 calls `tool` with `argumentsJSON`, round 2 answers with the marked answer. Returns the
    /// settled exchange.
    private func settledExchange(callingTool tool: String, argumentsJSON: String = "{}", healthGranted: Bool,
                                 _ ctx: ModelContext, file: StaticString = #filePath,
                                 line: UInt = #line) async throws -> CoachModel.Exchange {
        let provider = ScriptedRecordingProvider([
            [.toolCall(id: "call_1", name: tool, argumentsJSON: argumentsJSON),
             .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed],
            [.textDelta(markedAnswer), .completed],
        ])
        let m = CoachModel(context: ctx, consent: consent(healthGranted: healthGranted), makeProvider: { provider },
                           cutoffStore: NoCutoff(), spendGate: UnlimitedAgentSpendGate(),
                           healthReadiness: FakeReadiness())
        m.input = "Do rest days help my squats?"
        m.sendTapped()
        await wait { provider.requests.count == 2 && m.phase != .running }
        XCTAssertEqual(provider.requests.count, 2, "the tool round and the answer round", file: file, line: line)
        XCTAssertEqual(m.phase, .completed, "the turn settled", file: file, line: line)
        let turn = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentTurn>()).first, file: file, line: line)
        XCTAssertEqual(FeedbackExport.toolCallNames(turn.toolCallsJSON), [tool], "the turn stored the tool call",
                       file: file, line: line)
        return try XCTUnwrap(m.thread.last, "the turn joined the thread", file: file, line: line)
    }

    /// The marker never shows, whatever the turn read.
    private func assertMarkerHidden(_ exchange: CoachModel.Exchange, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(exchange.answer.contains("⟦"), "no marker bracket in the shown answer", file: file, line: line)
        XCTAssertFalse(exchange.answer.contains("REMEMBER"), "no marker keyword in the shown answer",
                       file: file, line: line)
        XCTAssertTrue(exchange.answer.contains("rest days seem to help"), "the answer itself shows",
                      file: file, line: line)
    }

    // MARK: - A turn that read Health

    func testTurnThatReadGetReadiness_offersNoMemory_andHidesTheMarker() async throws {
        let ctx = try makeContext()
        let exchange = try await settledExchange(callingTool: "get_readiness", healthGranted: true, ctx)

        XCTAssertNil(exchange.proposedMemory, "a turn that read Health offers no memory")
        assertMarkerHidden(exchange)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentMemory>()).count, 0, "nothing was remembered")
    }

    func testTurnThatReadGetReadinessHistory_offersNoMemory_andHidesTheMarker() async throws {
        let ctx = try makeContext()
        let exchange = try await settledExchange(callingTool: "get_readiness_history", argumentsJSON: #"{"days":7}"#,
                                                 healthGranted: true, ctx)

        XCTAssertNil(exchange.proposedMemory, "a turn that read Health offers no memory")
        assertMarkerHidden(exchange)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentMemory>()).count, 0, "nothing was remembered")
    }

    // MARK: - A turn that read no Health figure

    func testTurnThatCalledListExercisesOnly_offersTheMemoryAsToday() async throws {
        let ctx = try makeContext()
        let exchange = try await settledExchange(callingTool: "list_exercises", healthGranted: true, ctx)

        XCTAssertEqual(exchange.proposedMemory, fact, "the offer is made as before")
        assertMarkerHidden(exchange)
    }

    func testTurnThatCalledRequestHealthAccessOnly_offersTheMemoryAsToday() async throws {
        let ctx = try makeContext()
        let exchange = try await settledExchange(callingTool: "request_health_access", healthGranted: false, ctx)

        XCTAssertEqual(exchange.proposedMemory, fact, "asking for the consent reads nothing, so the offer is made")
        assertMarkerHidden(exchange)
        XCTAssertEqual(exchange.healthCard, .pending, "the ask was recorded")
    }
}
