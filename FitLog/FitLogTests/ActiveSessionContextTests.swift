import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent session-context #11 (Slice 3a) — the ambient active-session block.
/// NO API, NO network, in the normal suite. Covers the pure formatter, the pure initial-message
/// assembly (block at index 1, index 0 unchanged), the provider mapping (two leading system messages
/// both survive), and non-persistence (the block reaches the request but never the turn log).
@MainActor
final class ActiveSessionContextTests: XCTestCase {

    private func text(_ m: LLMMessage) -> String {
        if case .text(_, let content) = m.kind { return content }
        return ""
    }
    private func role(_ m: LLMMessage) -> String {
        if case .text(let r, _) = m.kind { return r.rawValue }
        return "non-text"
    }

    // MARK: - 1 & 2. The pure formatter

    /// Active: exact multi-line block, right counts, first-appearance order preserved.
    func testFormatter_activeSession_exactBlock() {
        let ctx = ActiveSessionContext(
            sessionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Bench Press", setCount: 3),
                      .init(variation: "Squat", setCount: 2)])
        let expected = """
        ACTIVE WORKOUT SESSION
        Session id: 11111111-1111-1111-1111-111111111111
        Started: 1970-01-01T00:00:00Z
        Logged so far: Bench Press (3 sets), Squat (2 sets)
        """
        XCTAssertEqual(ActiveSessionContext.block(for: ctx), expected)
    }

    /// Active but nothing logged yet → the "nothing logged yet" tail (deterministic empty case).
    func testFormatter_activeSession_empty_saysNothingLoggedYet() {
        let ctx = ActiveSessionContext(
            sessionID: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [])
        XCTAssertTrue(ActiveSessionContext.block(for: ctx).hasSuffix("Logged so far: nothing logged yet"),
                      "empty session renders 'nothing logged yet'")
    }

    /// None: the exact single line.
    func testFormatter_noSession_exactLine() {
        XCTAssertEqual(ActiveSessionContext.block(for: nil), "No active workout session.")
    }

    // MARK: - 3 & 4. The pure initial-message assembly

    /// Active: the block is a SECOND system message at index 1; index 0 is the system content unchanged;
    /// history follows; the user message is last.
    func testAssembly_activeSession_blockAtIndex1_index0Unchanged_historyFollows() {
        let session = ActiveSessionContext(
            sessionID: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Deadlift", setCount: 1)])
        let block = ActiveSessionContext.block(for: session)
        let history = [LLMMessage(role: .user, content: "prev q"),
                       LLMMessage(role: .assistant, content: "prev a")]

        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: block, history: history, userText: "log it")

        XCTAssertEqual(messages.count, 5, "system, block, 2 history, user")
        XCTAssertEqual(role(messages[0]), "system")
        XCTAssertEqual(text(messages[0]), "SYSTEM", "index 0 is the system content, unchanged")
        XCTAssertEqual(role(messages[1]), "system")
        XCTAssertEqual(text(messages[1]), block, "index 1 is the active-session block, a second system message")
        XCTAssertEqual(messages.map(text)[2...3], ["prev q", "prev a"], "history follows the block")
        XCTAssertEqual(text(messages.last!), "log it", "the current message is last")
    }

    /// None: with no active session the index-1 block is the "no session" line (still injected).
    func testAssembly_noSession_index1IsTheNoSessionLine() {
        let block = ActiveSessionContext.block(for: nil)
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: block, history: [], userText: "hi")

        XCTAssertEqual(messages.count, 3, "system, block, user")
        XCTAssertEqual(text(messages[0]), "SYSTEM")
        XCTAssertEqual(role(messages[1]), "system")
        XCTAssertEqual(text(messages[1]), "No active workout session.")
        XCTAssertEqual(text(messages[2]), "hi")
    }

    /// A nil block (provider not wired) inserts NOTHING — the existing non-live message array is preserved.
    func testAssembly_notWired_noBlockInserted() {
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: nil, history: [], userText: "hi")
        XCTAssertEqual(messages.map(text), ["SYSTEM", "hi"], "no active-session block when not wired")
    }

    // MARK: - 5. Provider mapping — both leading system messages survive

    /// A request with two leading system messages maps to a body whose `input` carries BOTH, in order.
    /// Fails if the second system message is dropped.
    func testProvider_mapsBothLeadingSystemMessages() throws {
        let request = LLMRequest(
            messages: [LLMMessage(role: .system, content: "SYS"),
                       LLMMessage(role: .system, content: "BLOCK"),
                       LLMMessage(role: .user, content: "U")],
            tools: [], modelId: "m", reasoningEffort: "none", maxOutputTokens: 10)

        let body = OpenAIResponsesProvider.requestBody(for: request)
        let input = try XCTUnwrap(body["input"] as? [[String: Any]])
        let systemContents = input.compactMap { item -> String? in
            (item["role"] as? String) == "system" ? item["content"] as? String : nil
        }
        XCTAssertEqual(systemContents, ["SYS", "BLOCK"],
                       "both system messages are in the request body, in order — the second is not dropped")
    }

    // MARK: - 6. Non-persistence — the block reaches the request, never the turn log

    /// A live-style turn: the sent request carries the active-session block at index 1, but the persisted
    /// `AgentTurn` and the conversation history contain NO block text — it lives only in the per-turn array.
    func testBlock_isSentButNeverPersisted() async throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))

        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        let provider = RecordingProvider(text: "Logged.")
        let active = FakeActiveSession(ActiveSessionContext(
            sessionID: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Bench Press", setCount: 1)]))

        let loop = AgentLoop(
            provider: provider, toolExecutor: NoTools(), context: ctx,
            tools: [], configuration: AgentConfiguration(),
            consent: consent, history: EmptyConversationHistory(),
            activeSession: active, maxOutputTokens: 1000, backoff: { _ in })

        _ = await loop.perform(userText: "log a set")

        // Sent: the block is index 1 of the request.
        let requests = await provider.requests
        let sent = try XCTUnwrap(requests.first).messages
        XCTAssertTrue(text(sent[1]).hasPrefix("ACTIVE WORKOUT SESSION"),
                      "the active-session block is sent at index 1")

        // Persisted: the turn log carries the user text and answer — but NOT the block.
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1)
        let turn = try XCTUnwrap(turns.first)
        XCTAssertEqual(turn.userText, "log a set")
        XCTAssertFalse(turn.userText.contains("ACTIVE WORKOUT SESSION"))
        XCTAssertFalse(turn.responseText.contains("ACTIVE WORKOUT SESSION"))
        XCTAssertFalse(turn.toolCallsJSON.contains("ACTIVE WORKOUT SESSION"))

        // And the conversation history the NEXT turn would read carries no block either.
        let historyTexts = StoreConversationHistory(context: ctx).priorExchanges(limit: 10).map(text)
        XCTAssertFalse(historyTexts.contains { $0.contains("ACTIVE WORKOUT SESSION") },
                       "the block is per-turn only — it never enters the history the model reads next")
    }

    // MARK: - Fakes

    private struct FakeActiveSession: ActiveSessionContextProviding {
        let value: ActiveSessionContext?
        init(_ value: ActiveSessionContext?) { self.value = value }
        func current() -> ActiveSessionContext? { value }
    }

    private struct NoTools: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "{}" }
    }

    /// Records each request and streams a fixed text answer, so the loop completes in one round.
    private actor RecordingProvider: LLMProvider {
        private let answer: String
        private(set) var requests: [LLMRequest] = []
        init(text: String) { self.answer = text }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let answer = self.answer
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                continuation.yield(.textDelta(answer))
                continuation.yield(.usage(inputTokens: 5, outputTokens: 2, reasoningTokens: 0))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }
}
