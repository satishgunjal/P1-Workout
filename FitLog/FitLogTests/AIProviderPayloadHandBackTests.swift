import XCTest
import SwiftData
@testable import FitLog

/// P11 — the loop hands a provider's own content back (feature "coach-claude-provider", slice 6, decision 14). A
/// round's `LLMEvent.assistantPayload` rides the FIRST function-call echo of THAT round on the next request, and only
/// that echo; the echoes and tool results are otherwise today's, in today's order; with no payload the messages are
/// exactly today's; nothing of the payload reaches the stored `AgentTurn` or the next turn's history window.
///
/// The loop is built directly over an in-memory store with this file's own recording stub provider — NO live network.
/// Consent is a granted `InMemoryAgentConsentStore`; the clock is fixed and there is no backoff wait.
@MainActor
final class AIProviderPayloadHandBackTests: XCTestCase {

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

    /// Answers every tool call with "R|name|args", so each result names the call it answers.
    private struct EchoExecutor: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "R|\(name)|\(argumentsJSON)" }
    }

    /// The conversation has never been cleared.
    private struct FixedCutoff: ConversationCutoffStore {
        func cutoff() -> Date? { nil }
        func setCutoff(_ date: Date) {}
    }

    // MARK: - Constants

    private static let payload =
        #"[{"type":"thinking","thinking":"","signature":"SIG-PAYLOAD-7f3a"},{"type":"text","text":"PAYLOAD-TEXT-91c2"},{"type":"tool_use","id":"call_1","name":"tool_a","input":{"range":"last_week"}},{"type":"tool_use","id":"call_2","name":"tool_b","input":{}}]"#
    private static let payload2 =
        #"[{"type":"thinking","thinking":"","signature":"SIG-ROUND2-4b8e"},{"type":"tool_use","id":"call_3","name":"tool_c","input":{}}]"#
    private static let markers = ["SIG-PAYLOAD-7f3a", "PAYLOAD-TEXT-91c2", "tool_use", "thinking", "signature"]

    private static let argsA = #"{"range":"last_week"}"#
    private static let usage = LLMEvent.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0)

    /// Round 1: two tool calls, then the payload.
    private static let withPayload: [LLMEvent] = [
        .toolCall(id: "call_1", name: "tool_a", argumentsJSON: argsA),
        .toolCall(id: "call_2", name: "tool_b", argumentsJSON: "{}"),
        .assistantPayload(payload),
        usage,
        .completed,
    ]
    /// Round 1 without the payload — today's events.
    private static let noPayload: [LLMEvent] = [
        .toolCall(id: "call_1", name: "tool_a", argumentsJSON: argsA),
        .toolCall(id: "call_2", name: "tool_b", argumentsJSON: "{}"),
        usage,
        .completed,
    ]
    /// The final round: text, no tool call.
    private static let finalRound: [LLMEvent] = [.textDelta("done"), usage, .completed]

    /// What request 2 adds to request 1 when round 1 carried the payload.
    private static let roundTwoAdditions: [String] = [
        #"call|call_1|tool_a|{"range":"last_week"}|payload="# + payload,
        #"call|call_2|tool_b|{}|payload=nil"#,
        #"result|call_1|R|tool_a|{"range":"last_week"}"#,
        #"result|call_2|R|tool_b|{}"#,
    ]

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

    private func grantedConsent() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore()
        c.setDecision(granted: true, scope: .workout)
        return c
    }

    private func makeLoop(provider: LLMProvider, context: ModelContext,
                          history: ConversationHistoryProviding? = nil) -> AgentLoop {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        return AgentLoop(
            provider: provider, toolExecutor: EchoExecutor(), context: context,
            tools: [LLMToolSchema(name: "tool_a", description: "d", parametersJSON: #"{"type":"object"}"#)],
            configuration: AgentConfiguration(), consent: grantedConsent(),
            history: history, now: { fixedNow }, backoff: { _ in })
    }

    private struct TurnDidNotRun: Error {}

    private func ranTurn(_ outcome: AgentRunOutcome, file: StaticString = #filePath, line: UInt = #line) throws -> AgentTurn {
        guard case .ran(let turn) = outcome else {
            XCTFail("the turn must run — got \(outcome)", file: file, line: line)
            throw TurnDidNotRun()
        }
        return turn
    }

    private func describe(_ message: LLMMessage) -> String {
        switch message.kind {
        case .text(let role, let content):
            return "text|\(role.rawValue)|\(content)"
        case .functionCall(let callID, let name, let args):
            return "call|\(callID)|\(name)|\(args)|payload=\(message.assistantPayload ?? "nil")"
        case .toolResult(let callID, let output):
            return "result|\(callID)|\(output)"
        }
    }

    private func payloads(_ messages: [LLMMessage]) -> [String] {
        messages.compactMap(\.assistantPayload)
    }

    /// The payload on the function-call echo with this call id (nil when it carries none), or a failure when no echo
    /// has that id.
    private func echoPayload(_ messages: [LLMMessage], callID: String,
                             file: StaticString = #filePath, line: UInt = #line) -> String? {
        for message in messages {
            if case .functionCall(let id, _, _) = message.kind, id == callID { return message.assistantPayload }
        }
        XCTFail("no function-call echo for \(callID)", file: file, line: line)
        return nil
    }

    private func assertNoMarker(_ text: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        for marker in Self.markers {
            XCTAssertFalse(text.contains(marker), "\(what) must hold no part of the payload (\(marker))",
                           file: file, line: line)
        }
    }

    // MARK: - 1. Round 2: the first echo carries the exact payload; the second none; the rest as today

    func testRoundTwo_firstEchoCarriesTheExactPayload_secondEchoNone_restAsToday() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([Self.withPayload, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx)

        let turn = try await ranTurn(loop.perform(userText: "how was last week?"))

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 2)
        let first = requests[0].messages
        let second = requests[1].messages
        XCTAssertEqual(second.map(describe), first.map(describe) + Self.roundTwoAdditions,
                       "request 2 = request 1 + the two echoes (payload on the first only) + the two results, in order")
        XCTAssertEqual(payloads(first), [], "request 1 carries no payload anywhere")
        XCTAssertEqual(payloads(second), [Self.payload], "exactly one message carries the payload, unchanged")
    }

    // MARK: - 2. No payload: the messages are exactly today's

    func testNoPayload_messagesAreExactlyTodays() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([Self.noPayload, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx)

        let turn = try await ranTurn(loop.perform(userText: "how was last week?"))

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 2)
        let first = requests[0].messages
        let second = requests[1].messages
        XCTAssertEqual(second.map(describe), first.map(describe) + [
            #"call|call_1|tool_a|{"range":"last_week"}|payload=nil"#,
            #"call|call_2|tool_b|{}|payload=nil"#,
            #"result|call_1|R|tool_a|{"range":"last_week"}"#,
            #"result|call_2|R|tool_b|{}"#,
        ])
        XCTAssertEqual(payloads(first), [])
        XCTAssertEqual(payloads(second), [], "with no payload event no message carries one")
    }

    // MARK: - 3. Round 1's payload is not attached to round 2's echoes

    func testPayloadOfRoundOne_isNotAttachedToRoundTwosEchoes() async throws {
        let ctx = try makeContext()
        let roundTwo: [LLMEvent] = [.toolCall(id: "call_3", name: "tool_c", argumentsJSON: "{}"), Self.usage, .completed]
        let provider = ScriptedProvider([Self.withPayload, roundTwo, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx)

        let turn = try await ranTurn(loop.perform(userText: "how was last week?"))

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 3)
        let third = requests[2].messages
        XCTAssertEqual(echoPayload(third, callID: "call_1"), Self.payload, "round 1's payload stays on its own first echo")
        XCTAssertNil(echoPayload(third, callID: "call_2"))
        XCTAssertNil(echoPayload(third, callID: "call_3"), "round 1's payload never rides a later round's echo")
        XCTAssertEqual(payloads(third), [Self.payload], "exactly one message carries a payload")
    }

    // MARK: - 4. Each round's own payload rides its own first echo

    func testEachRoundsOwnPayload_ridesItsOwnFirstEcho() async throws {
        let ctx = try makeContext()
        let roundTwo: [LLMEvent] = [.toolCall(id: "call_3", name: "tool_c", argumentsJSON: "{}"),
                                    .assistantPayload(Self.payload2), Self.usage, .completed]
        let provider = ScriptedProvider([Self.withPayload, roundTwo, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx)

        let turn = try await ranTurn(loop.perform(userText: "how was last week?"))

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 3)
        let third = requests[2].messages
        XCTAssertEqual(echoPayload(third, callID: "call_1"), Self.payload)
        XCTAssertNil(echoPayload(third, callID: "call_2"))
        XCTAssertEqual(echoPayload(third, callID: "call_3"), Self.payload2)
        XCTAssertEqual(payloads(third), [Self.payload, Self.payload2])
    }

    // MARK: - 5. The payload before the tool calls, or with no tool call

    func testPayloadBeforeTheToolCalls_orWithNoToolCall_changesNothingElse() async throws {
        // (a) The payload event arrives before the tool calls: the same round-2 list as test 1.
        let ctx = try makeContext()
        let payloadFirst: [LLMEvent] = [
            .assistantPayload(Self.payload),
            .toolCall(id: "call_1", name: "tool_a", argumentsJSON: Self.argsA),
            .toolCall(id: "call_2", name: "tool_b", argumentsJSON: "{}"),
            Self.usage,
            .completed,
        ]
        let provider = ScriptedProvider([payloadFirst, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx)

        let turn = try await ranTurn(loop.perform(userText: "how was last week?"))

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[1].messages.map(describe), requests[0].messages.map(describe) + Self.roundTwoAdditions)

        // (b) A payload in a round with no tool call: one request, a completed turn, the text as streamed.
        let ctxB = try makeContext()
        let single: [LLMEvent] = [.assistantPayload(Self.payload), .textDelta("hi"), Self.usage, .completed]
        let providerB = ScriptedProvider([single])
        let loopB = makeLoop(provider: providerB, context: ctxB)

        let turnB = try await ranTurn(loopB.perform(userText: "hello"))

        let requestsB = providerB.receivedRequests
        XCTAssertEqual(requestsB.count, 1, "a payload is not output and starts no further round")
        XCTAssertEqual(turnB.statusKind, .completed)
        XCTAssertEqual(turnB.responseText, "hi")
        assertNoMarker(turnB.responseText + turnB.toolCallsJSON + (turnB.errorMessage ?? ""), "the stored turn")
    }

    // MARK: - 6. Through the streaming tap

    func testThroughTheStreamingTap_thePayloadStillArrives() async throws {
        let ctx = try makeContext()
        let stub = ScriptedProvider([Self.withPayload, Self.finalRound])
        let loop = makeLoop(provider: StreamingTapProvider(stub, onDelta: { _ in }), context: ctx)

        let turn = try await ranTurn(loop.perform(userText: "how was last week?"))

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = stub.receivedRequests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(echoPayload(requests[1].messages, callID: "call_1"), Self.payload,
                       "the tap forwards the payload event as it is")
        XCTAssertEqual(payloads(requests[1].messages), [Self.payload])
    }

    // MARK: - 7. The stored turn holds no part of the payload

    func testStoredTurn_holdsNoPartOfThePayload() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([Self.withPayload, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx)
        let question = "how was last week?"

        let returned = try await ranTurn(loop.perform(userText: question))

        let stored = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(stored.count, 1, "exactly one AgentTurn")
        let fetched = try XCTUnwrap(stored.first)
        for turn in [returned, fetched] {
            XCTAssertEqual(turn.statusKind, .completed)
            XCTAssertEqual(turn.userText, question)
            XCTAssertEqual(turn.responseText, "done")
            XCTAssertNil(turn.errorMessage)
            let calls = try JSONDecoder().decode([[String: String]].self, from: Data(turn.toolCallsJSON.utf8))
            XCTAssertEqual(calls, [["name": "tool_a", "arguments": Self.argsA],
                                   ["name": "tool_b", "arguments": "{}"]])
            assertNoMarker(turn.userText, "userText")
            assertNoMarker(turn.responseText, "responseText")
            assertNoMarker(turn.toolCallsJSON, "toolCallsJSON")
            assertNoMarker(turn.errorMessage ?? "", "errorMessage")
        }
    }

    // MARK: - 8. The next turn's history window holds no part of the payload

    func testNextTurnsHistoryWindow_holdsNoPartOfThePayload() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([Self.withPayload, Self.finalRound])
        let loop = makeLoop(provider: provider, context: ctx,
                            history: StoreConversationHistory(context: ctx, cutoffStore: FixedCutoff()))

        let first = try await ranTurn(loop.perform(userText: "q1"))
        XCTAssertEqual(first.statusKind, .completed)
        let afterFirst = provider.receivedRequests
        XCTAssertEqual(afterFirst.count, 2)
        XCTAssertEqual(payloads(afterFirst[1].messages), [Self.payload], "turn 1 did hand the payload back")

        let window = StoreConversationHistory(context: ctx, cutoffStore: FixedCutoff()).priorExchanges(limit: 10)
        XCTAssertEqual(window.map(describe), ["text|user|q1", "text|assistant|done"])

        let second = try await ranTurn(loop.perform(userText: "q2"))
        XCTAssertEqual(second.statusKind, .completed)
        let requests = provider.receivedRequests
        XCTAssertEqual(requests.count, 3)
        let messages = requests[2].messages
        let kinds = messages.map { message -> String in
            switch message.kind {
            case .text(let role, _): return role.rawValue
            case .functionCall: return "call"
            case .toolResult: return "result"
            }
        }
        XCTAssertEqual(kinds, ["system", "system", "user", "assistant", "user"],
                       "turn 2's first request: prompt, date anchor, turn 1 as text only, the new question")
        XCTAssertEqual(messages.suffix(3).map(describe), ["text|user|q1", "text|assistant|done", "text|user|q2"])
        XCTAssertFalse(kinds.contains("call"), "no function-call echo from turn 1")
        XCTAssertFalse(kinds.contains("result"), "no tool result from turn 1")
        XCTAssertEqual(payloads(messages), [], "no message of turn 2 carries a payload")
        assertNoMarker(messages.map(describe).joined(separator: "\n"), "turn 2's first request")
    }
}
