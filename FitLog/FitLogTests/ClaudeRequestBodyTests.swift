import XCTest
@testable import FitLog

/// P13–P17 — the Claude adapter's request body (feature "coach-claude-provider", slice 7, decisions 15–18): its
/// fields, the system blocks and the cache marker, the message mapping, and the marker line (A11). NO network: only
/// the pure `ClaudeRequestBody` and, for the OpenAI side of P15, the pure `OpenAIResponsesProvider.requestBody(for:)`.
/// The marker is written here as a LITERAL, never read from the app's constant, so a one-character change to it
/// turns a test RED.
@MainActor
final class ClaudeRequestBodyTests: XCTestCase {

    // MARK: - Constants

    private static let marker = "(FitLog: no new message from the user. The app's note follows.)"
    private static let markerFragment = "FitLog: no new message"

    private static let summaryParameters =
        #"{"type":"object","properties":{"range":{"type":"string"}},"required":["range"]}"#
    private static let sessionsParameters = #"{"type":"object","properties":{}}"#

    private static let copyStatusNote = "COPY STATUS — a copy of the Mon · Dec 7 workout is in progress: 2 of 5 source sets logged. The next source set is set 3 of 5: exerciseId=dip, variationKey=dip|grip=neutral, setKind=working, reps=7, loadKg=0 (bodyweight), rir=none (no RIR recorded). RULES for this message: Do NOT propose a source set that is already logged. If the user asks to continue the copy, propose EXACTLY the next source set named above — nothing else. The user can also tap \"Continue copy\" to resume."

    private static let confirmedSignal = "CONTINUATION — there is no new user message. You just carried out one step of the user's request on their behalf and the user confirmed it, so it has been APPLIED:\nLogged: Dip: BW × 7 · warmup"
    private static let continueCopySignal = "CONTINUATION — there is no new user message. The copy was paused, and the user tapped \"Continue copy\" to resume it; nothing new was applied since the last step.\nCOPYING A WORKOUT — log the NEXT source set now by calling log_set with these EXACT values."
    private static let skipSetSignal = "CONTINUATION — there is no new user message. Source set 2 could not be copied, and the user tapped \"Skip this set\": it was SKIPPED and NOT logged — do not log it and do not say it was logged.\nCOPYING A WORKOUT — log the NEXT source set now by calling log_set with these EXACT values."

    private static let payload =
        #"[{"type":"thinking","thinking":"","signature":"SIG-7f3a/Qx+9=="},{"type":"text","text":"Let me look."},{"type":"tool_use","id":"toolu_1","name":"get_training_summary","input":{"range":"last_week"}},{"type":"tool_use","id":"toolu_2","name":"list_sessions","input":{}}]"#

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    /// The three leading system messages a live turn sends: prompt + memory, the active-session block, the date.
    private var lead: [LLMMessage] {
        [system("PROMPT+MEMORY"), system("ACTIVE SESSION BLOCK"), system("Today is 2026-12-12 (Saturday).")]
    }

    private func system(_ text: String) -> LLMMessage { LLMMessage(role: .system, content: text) }
    private func user(_ text: String) -> LLMMessage { LLMMessage(role: .user, content: text) }
    private func assistant(_ text: String) -> LLMMessage { LLMMessage(role: .assistant, content: text) }

    private var twoTools: [LLMToolSchema] {
        [LLMToolSchema(name: "get_training_summary", description: "Summary", parametersJSON: Self.summaryParameters),
         LLMToolSchema(name: "list_sessions", description: "Sessions", parametersJSON: Self.sessionsParameters)]
    }

    private func request(_ messages: [LLMMessage], tools: [LLMToolSchema] = [],
                         effort: String = "low") -> LLMRequest {
        LLMRequest(messages: messages, tools: tools, modelId: "claude-sonnet-5-5", reasoningEffort: effort,
                   maxOutputTokens: 4096)
    }

    /// A value as JSON text with sorted keys — how arrays and objects are compared here.
    private func json(_ value: Any?, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        let unwrapped = try XCTUnwrap(value, "no value to encode", file: file, line: line)
        let data = try JSONSerialization.data(withJSONObject: unwrapped, options: [.sortedKeys, .fragmentsAllowed])
        return try XCTUnwrap(String(data: data, encoding: .utf8), file: file, line: line)
    }

    /// A JSON literal parsed, then encoded the same way as `json(_:)`.
    private func canonical(_ literal: String) throws -> String {
        try json(try JSONSerialization.jsonObject(with: Data(literal.utf8)))
    }

    /// The encoded request body as text.
    private func encoded(_ request: LLMRequest) throws -> String {
        try XCTUnwrap(String(data: try ClaudeRequestBody.data(for: request), encoding: .utf8))
    }

    private func messages(_ request: LLMRequest, file: StaticString = #filePath,
                          line: UInt = #line) throws -> [[String: Any]] {
        try XCTUnwrap(ClaudeRequestBody.body(for: request)["messages"] as? [[String: Any]],
                      "messages is always an array of objects", file: file, line: line)
    }

    private func systemTexts(_ request: LLMRequest) -> [String] {
        let blocks = ClaudeRequestBody.body(for: request)["system"] as? [[String: Any]] ?? []
        return blocks.compactMap { $0["text"] as? String }
    }

    private func roles(_ messages: [[String: Any]]) -> [String] {
        messages.map { $0["role"] as? String ?? "?" }
    }

    private func occurrences(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    // MARK: - P13. The fields

    func testBody_fields_forThreeSystemMessagesAUserMessageAndTwoTools() throws {
        let req = request(lead + [user("Q")], tools: twoTools)
        let body = ClaudeRequestBody.body(for: req)

        XCTAssertEqual(Set(body.keys),
                       ["model", "max_tokens", "stream", "output_config", "tools", "system", "messages"])
        XCTAssertEqual(body["model"] as? String, "claude-sonnet-5-5")
        XCTAssertEqual(body["max_tokens"] as? Int, 4096)
        XCTAssertEqual(body["stream"] as? Bool, true)
        let text = try encoded(req)
        XCTAssertTrue(text.contains(#""stream":true"#), "stream is the JSON boolean true")
        XCTAssertTrue(text.contains(#""max_tokens":4096"#), "max_tokens is the number 4096")
        XCTAssertEqual(try json(body["output_config"]), #"{"effort":"low"}"#)

        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 2)
        let expected = [("get_training_summary", "Summary", Self.summaryParameters),
                        ("list_sessions", "Sessions", Self.sessionsParameters)]
        for (tool, (name, description, parameters)) in zip(tools, expected) {
            XCTAssertEqual(Set(tool.keys), ["name", "description", "input_schema"], "no type key: \(name)")
            XCTAssertEqual(tool["name"] as? String, name)
            XCTAssertEqual(tool["description"] as? String, description)
            XCTAssertEqual(try json(tool["input_schema"]), try canonical(parameters), "the parsed parameters: \(name)")
        }

        for absent in ["thinking", "temperature", "top_p", "top_k", "tool_choice", "store"] {
            XCTAssertNil(body[absent], "\(absent) is never sent")
            XCTAssertFalse(text.contains("\"\(absent)\""), "\(absent) is nowhere in the encoded body")
        }
    }

    func testBody_system_threeTextBlocksInOrder_cacheControlOnTheFirstOnly() throws {
        let req = request(lead + [user("Q")], tools: twoTools)
        let body = ClaudeRequestBody.body(for: req)

        // P6 (decision 15): the first block's marker carries the one-hour lifetime, written here as a LITERAL.
        let expected: [[String: Any]] = [
            ["type": "text", "text": "PROMPT+MEMORY", "cache_control": ["type": "ephemeral", "ttl": "1h"]],
            ["type": "text", "text": "ACTIVE SESSION BLOCK"],
            ["type": "text", "text": "Today is 2026-12-12 (Saturday)."],
        ]
        XCTAssertEqual(try json(body["system"]), try json(expected))
        let blocks = try XCTUnwrap(body["system"] as? [[String: Any]])
        XCTAssertEqual(blocks.count, 3)
        XCTAssertEqual(try json(blocks[0]["cache_control"]), try canonical(#"{"type":"ephemeral","ttl":"1h"}"#),
                       "the first block's marker is exactly the one-hour one")
        XCTAssertEqual(Set(blocks[1].keys), ["type", "text"], "no cache marker on the active-session block")
        XCTAssertEqual(Set(blocks[2].keys), ["type", "text"], "no cache marker on the date")

        let bodyMessages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertFalse(bodyMessages.isEmpty)
        for (index, message) in bodyMessages.enumerated() {
            XCTAssertNil(message["cache_control"], "no cache marker on message \(index)")
        }
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 2)
        for tool in tools {
            XCTAssertNil(tool["cache_control"], "no cache marker on the tool \(tool["name"] as? String ?? "?")")
        }
        XCTAssertNil(body["cache_control"], "no cache marker at the body's top level")

        let text = try encoded(req)
        XCTAssertEqual(occurrences(of: "cache_control", in: text), 1, "the request's only cache marker")
        XCTAssertEqual(occurrences(of: "\"ttl\"", in: text), 1, "one lifetime, on the one marker")
        XCTAssertEqual(try ClaudeRequestBody.data(for: req), try ClaudeRequestBody.data(for: req),
                       "two builds of the same request give the same bytes")
    }

    func testBody_effortNone_hasNoOutputConfig() throws {
        let req = request(lead + [user("Q")], tools: twoTools, effort: "none")
        XCTAssertNil(ClaudeRequestBody.body(for: req)["output_config"])
        XCTAssertFalse(try encoded(req).contains("output_config"))
    }

    func testBody_noTools_hasNoToolsKey() throws {
        let req = request(lead + [user("Q")])
        XCTAssertNil(ClaudeRequestBody.body(for: req)["tools"])
        XCTAssertFalse(try encoded(req).contains("\"tools\""))
    }

    func testBody_noLeadingSystemMessage_hasNoSystemKey() throws {
        let req = request([user("Q")], tools: twoTools)
        let body = ClaudeRequestBody.body(for: req)
        XCTAssertNil(body["system"])
        XCTAssertEqual(try json(body["messages"]), try json([["role": "user", "content": "Q"]]))
    }

    func testBody_twoBuildsOfTheSameRequest_giveTheSameBytes() throws {
        let messages = lead + [user("Q"),
                               LLMMessage(functionCallID: "toolu_1", name: "get_training_summary",
                                          argumentsJSON: #"{"range":"last_week"}"#),
                               LLMMessage(toolResultCallID: "toolu_1", output: #"{"sessions":3}"#),
                               system("NOTE")]
        let req = request(messages, tools: twoTools)
        let first = try ClaudeRequestBody.data(for: req)
        let second = try ClaudeRequestBody.data(for: req)
        XCTAssertEqual(first, second, "two builds of the same request give the same bytes")

        let rebuilt = request(messages, tools: twoTools)
        XCTAssertEqual(try ClaudeRequestBody.data(for: rebuilt), first, "an equal request gives the same bytes")
    }

    // MARK: - P14. A user turn with the copy status note

    func testUserTurn_withTheCopyStatusNote_isUserThenSystem_andNoMarker() throws {
        let req = request(lead + [user("continue please"), system(Self.copyStatusNote)], tools: twoTools)
        let output = try messages(req)

        let expected: [[String: Any]] = [
            ["role": "user", "content": "continue please"],
            ["role": "system", "content": Self.copyStatusNote],
        ]
        XCTAssertEqual(try json(output), try json(expected))
        XCTAssertFalse(systemTexts(req).contains(Self.copyStatusNote), "the note is not moved to the top")
        XCTAssertEqual(systemTexts(req).count, 3)
        XCTAssertFalse(try encoded(req).contains(Self.markerFragment), "no marker after a real user message")
        XCTAssertEqual(roles(output).filter { $0 == "user" }.count, 1, "exactly one user message")
    }

    // MARK: - P15. A continuation

    func testContinuation_confirmedCard_markerThenTheSignalAsSystem() throws {
        try checkContinuation(signal: Self.confirmedSignal)
    }

    func testContinuation_continueCopy_markerThenTheSignalAsSystem() throws {
        try checkContinuation(signal: Self.continueCopySignal)
    }

    func testContinuation_skipThisSet_markerThenTheSignalAsSystem() throws {
        try checkContinuation(signal: Self.skipSetSignal)
    }

    private func checkContinuation(signal: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let list = lead + [user("Q"), assistant("A"), system(signal)]
        let req = request(list, tools: twoTools)

        // Claude: the marker in the user role, then the signal, unchanged, as a system message.
        let expected: [[String: Any]] = [
            ["role": "user", "content": "Q"],
            ["role": "assistant", "content": "A"],
            ["role": "user", "content": "(FitLog: no new message from the user. The app's note follows.)"],
            ["role": "system", "content": signal],
        ]
        XCTAssertEqual(try json(try messages(req, file: file, line: line)), try json(expected),
                       file: file, line: line)
        XCTAssertFalse(systemTexts(req).contains(signal), "the signal is not moved to the top", file: file, line: line)

        // OpenAI: the same list — no marker anywhere, and the signal is still the last item, as a system item.
        let openAI = OpenAIResponsesProvider.requestBody(for: req)
        let openAIText = try json(openAI)
        XCTAssertFalse(openAIText.contains(Self.markerFragment), "OpenAI's request never holds the marker",
                       file: file, line: line)
        XCTAssertFalse(openAIText.contains("no new message from the user"), file: file, line: line)
        let input = try XCTUnwrap(openAI["input"] as? [[String: String]], file: file, line: line)
        XCTAssertEqual(input.count, 6, file: file, line: line)
        XCTAssertEqual(input.last, ["role": "system", "content": signal], file: file, line: line)
    }

    // MARK: - P16. The edges of the window

    func testWindowStartingWithAnAssistantAnswer_startsWithTheMarker() throws {
        let output = try messages(request(lead + [assistant("A0"), user("Q")]))
        let expected: [[String: Any]] = [
            ["role": "user", "content": Self.marker],
            ["role": "assistant", "content": "A0"],
            ["role": "user", "content": "Q"],
        ]
        XCTAssertEqual(try json(output), try json(expected))
    }

    func testTwoAssistantAnswersInARow_becomeOneJoinedByABlankLine() throws {
        let output = try messages(request(lead + [user("Q1"), assistant("A1"), assistant("A2"), user("Q2")]))
        let expected: [[String: Any]] = [
            ["role": "user", "content": "Q1"],
            ["role": "assistant", "content": "A1\n\nA2"],
            ["role": "user", "content": "Q2"],
        ]
        XCTAssertEqual(try json(output), try json(expected))
    }

    func testSystemMessagesOnly_messagesIsTheMarkerAlone() throws {
        let req = request(lead)
        XCTAssertEqual(try json(try messages(req)), try json([["role": "user", "content": Self.marker]]))
        XCTAssertEqual(systemTexts(req).count, 3, "the leading run still goes to the top-level system")
    }

    func testTwoSystemMessagesInARowInTheMiddle_becomeOneSystemMessage() throws {
        let afterQuestion = try messages(request(lead + [user("Q"), system("N1"), system("N2")]))
        let expected: [[String: Any]] = [
            ["role": "user", "content": "Q"],
            ["role": "system", "content": "N1\n\nN2"],
        ]
        XCTAssertEqual(try json(afterQuestion), try json(expected))

        let req = request(lead + [user("Q"), assistant("A"), system("N1"), system("N2")])
        let afterAnswer = try messages(req)
        let expectedAfterAnswer: [[String: Any]] = [
            ["role": "user", "content": "Q"],
            ["role": "assistant", "content": "A"],
            ["role": "user", "content": Self.marker],
            ["role": "system", "content": "N1\n\nN2"],
        ]
        XCTAssertEqual(try json(afterAnswer), try json(expectedAfterAnswer))
        XCTAssertEqual(occurrences(of: Self.markerFragment, in: try encoded(req)), 1, "one marker only")
    }

    func testMessages_areNeverEmpty_andNeverStartWithAnAssistantOrSystemMessage() throws {
        let lists: [(String, [LLMMessage])] = [
            ("empty", []),
            ("lead only", lead),
            ("lead + assistant", lead + [assistant("A")]),
            ("lead + assistant + system", lead + [assistant("A"), system("S")]),
            ("assistant only", [assistant("A")]),
        ]
        for (name, list) in lists {
            let output = try messages(request(list))
            XCTAssertFalse(output.isEmpty, "messages is never empty: \(name)")
            XCTAssertEqual(output.first?["role"] as? String, "user", "messages starts with a user message: \(name)")
        }

        let output = try messages(request(lead + [assistant("A"), system("S")]))
        let expected: [[String: Any]] = [
            ["role": "user", "content": Self.marker],
            ["role": "assistant", "content": "A"],
            ["role": "user", "content": Self.marker],
            ["role": "system", "content": "S"],
        ]
        XCTAssertEqual(try json(output), try json(expected))
    }

    // MARK: - P17. A tool round

    private func toolRound(payload: String?, secondArguments: String = "{}") -> [LLMMessage] {
        [LLMMessage(functionCallID: "toolu_1", name: "get_training_summary",
                    argumentsJSON: #"{"range":"last_week"}"#, assistantPayload: payload),
         LLMMessage(functionCallID: "toolu_2", name: "list_sessions", argumentsJSON: secondArguments),
         LLMMessage(toolResultCallID: "toolu_1", output: #"{"sessions":3}"#),
         LLMMessage(toolResultCallID: "toolu_2", output: "[]")]
    }

    private var expectedResults: [String: Any] {
        ["role": "user", "content": [
            ["type": "tool_result", "tool_use_id": "toolu_1", "content": #"{"sessions":3}"#],
            ["type": "tool_result", "tool_use_id": "toolu_2", "content": "[]"],
        ]]
    }

    func testToolRound_withPayload_oneAssistantMessageEqualToThePayload_andOneUserMessageOfResults() throws {
        let output = try messages(request(lead + [user("Q")] + toolRound(payload: Self.payload), tools: twoTools))

        XCTAssertEqual(output.count, 3)
        XCTAssertEqual(try json(output[0]), try json(["role": "user", "content": "Q"]))
        XCTAssertEqual(output[1]["role"] as? String, "assistant")
        XCTAssertEqual(try json(output[1]["content"]), try canonical(Self.payload),
                       "the payload's array, block for block and field for field")
        let blocks = try XCTUnwrap(output[1]["content"] as? [[String: Any]])
        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks[0]["type"] as? String, "thinking")
        XCTAssertEqual(blocks[0]["signature"] as? String, "SIG-7f3a/Qx+9==", "the signature is kept")
        XCTAssertEqual(blocks.filter { $0["type"] as? String == "tool_use" }.count, 2, "no tool_use block added")
        XCTAssertEqual(try json(output[2]), try json(expectedResults), "one user message of two results, in order")
        XCTAssertEqual(roles(output).filter { $0 == "assistant" }.count, 1)
        XCTAssertEqual(roles(output).filter { $0 == "user" }.count, 2)
    }

    func testToolRound_withTheStatusNote_theNoteSitsBetweenTheQuestionAndTheAssistantMessage() throws {
        let list = lead + [user("Q"), system(Self.copyStatusNote)] + toolRound(payload: Self.payload)
        let req = request(list, tools: twoTools)
        let output = try messages(req)

        XCTAssertEqual(roles(output), ["user", "system", "assistant", "user"])
        XCTAssertEqual(output[1]["content"] as? String, Self.copyStatusNote)
        XCTAssertEqual(try json(output[2]["content"]), try canonical(Self.payload))
        XCTAssertFalse(try encoded(req).contains(Self.markerFragment), "no marker")
    }

    func testToolRound_withNoPayload_oneToolUseBlockPerEcho_inputParsed_emptyArgumentsAreAnEmptyObject() throws {
        let req = request(lead + [user("Q")] + toolRound(payload: nil, secondArguments: ""), tools: twoTools)
        let output = try messages(req)

        XCTAssertEqual(output.count, 3)
        let expected = #"[{"type":"tool_use","id":"toolu_1","name":"get_training_summary","input":{"range":"last_week"}},{"type":"tool_use","id":"toolu_2","name":"list_sessions","input":{}}]"#
        XCTAssertEqual(output[1]["role"] as? String, "assistant")
        XCTAssertEqual(try json(output[1]["content"]), try canonical(expected))
        XCTAssertEqual(try json(output[2]), try json(expectedResults))
        XCTAssertTrue(try encoded(req).contains(#""input":{}"#), "empty arguments are an empty object")
    }
}
