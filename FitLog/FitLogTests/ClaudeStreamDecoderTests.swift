import XCTest
@testable import FitLog

/// P19–P21 — the Claude adapter's stream decoder (feature "coach-claude-provider", slice 8, decisions 20 and 21):
/// text deltas as their lines arrive, the usage arithmetic, a tool call with its payload handed back, and the other
/// endings. P7 — the cut-off ending (feature "coach-claude-default", slice 5, decisions 16 and 17): `stop_reason`
/// `max_tokens` gives `usage`, `outputLimitReached`, `completed`, and no other ending gives `outputLimitReached`.
/// NO network: every stream here is a list of RECORDED lines, fed one by one to the pure `ClaudeStreamDecoder`.
@MainActor
final class ClaudeStreamDecoderTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Recorded streams

    /// A text answer in three deltas, with a ping, blank lines and `event:` lines between. 16 lines: the deltas are
    /// lines 7, 8 and 9; `message_stop` is line 15.
    private var textLines: [String] { [
        #"event: message_start"#,
        #"data: {"type":"message_start","message":{"id":"msg_rec_text","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":100,"cache_creation_input_tokens":2000,"cache_read_input_tokens":300,"output_tokens":1}}}"#,
        #""#,
        #"event: content_block_start"#,
        #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
        #"event: ping"#,
        #"data: {"type":"ping"}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Squat "}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"volume "}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"is up 8%."}}"#,
        #"data: {"type":"content_block_stop","index":0}"#,
        #"event: message_delta"#,
        #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":50,"output_tokens_details":{"thinking_tokens":20}}}"#,
        #""#,
        #"event: message_stop"#,
        #"data: {"type":"message_stop"}"#,
    ] }

    /// A thinking block (its signature by `signature_delta`), a text block, a `tool_use` block whose arguments arrive
    /// in three pieces, a second `tool_use` block with no piece, and `stop_reason` `tool_use`. The text delta is
    /// line 6; `message_stop` is the last line.
    private var toolLines: [String] { [
        #"data: {"type":"message_start","message":{"id":"msg_rec_tool","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":500,"cache_creation_input_tokens":0,"cache_read_input_tokens":1500,"output_tokens":2}}}"#,
        #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Check the summary."}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"SIG-recorded-9f3a"}}"#,
        #"data: {"type":"content_block_stop","index":0}"#,
        #"data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
        #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Let me check."}}"#,
        #"data: {"type":"content_block_stop","index":1}"#,
        #"data: {"type":"content_block_start","index":2,"content_block":{"type":"tool_use","id":"toolu_rec_A","name":"get_training_summary","input":{}}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"{\"ran"}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"ge\":\"last"}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"_month\"}"}}"#,
        #"data: {"type":"content_block_stop","index":2}"#,
        #"data: {"type":"content_block_start","index":3,"content_block":{"type":"tool_use","id":"toolu_rec_B","name":"list_sessions","input":{}}}"#,
        #"data: {"type":"content_block_stop","index":3}"#,
        #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use","stop_sequence":null},"usage":{"output_tokens":90,"output_tokens_details":{"thinking_tokens":40}}}"#,
        #"data: {"type":"message_stop"}"#,
    ] }

    /// A short stream with `stop_reason` `reason`: input 80, output 3, no thinking, no content.
    private func endingLines(_ reason: String) -> [String] {
        [
            #"data: {"type":"message_start","message":{"id":"msg_rec_end","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":80,"output_tokens":1}}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"\#(reason)","stop_sequence":null},"usage":{"output_tokens":3}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
    }

    // MARK: - Harness

    private struct Run {
        var perLine: [[LLMEvent]]
        var events: [LLMEvent]
        var failure: AgentFailure?
        var failingLines: Int
    }

    /// Feeds the lines to ONE decoder: the events of each line, all events in order, and the first failure.
    private func run(_ lines: [String]) -> Run {
        var decoder = ClaudeStreamDecoder()
        var perLine: [[LLMEvent]] = []
        var failure: AgentFailure?
        var failingLines = 0
        for line in lines {
            let step = decoder.decode(sseLine: line)
            perLine.append(step.events)
            if let stepFailure = step.failure {
                failingLines += 1
                if failure == nil { failure = stepFailure }
            }
        }
        return Run(perLine: perLine, events: perLine.flatMap { $0 }, failure: failure, failingLines: failingLines)
    }

    private func payloads(_ events: [LLMEvent]) -> [String] {
        events.compactMap { event -> String? in
            if case .assistantPayload(let json) = event { return json }
            return nil
        }
    }

    /// The ONE `assistantPayload`, parsed as an array of objects.
    private func payload(_ events: [LLMEvent], file: StaticString = #filePath,
                         line: UInt = #line) throws -> [[String: Any]] {
        let all = payloads(events)
        XCTAssertEqual(all.count, 1, "exactly one payload", file: file, line: line)
        let json = try XCTUnwrap(all.first, "no payload", file: file, line: line)
        let parsed = try JSONSerialization.jsonObject(with: Data(json.utf8))
        return try XCTUnwrap(parsed as? [[String: Any]], "the payload is an array of objects", file: file, line: line)
    }

    private func toolCalls(_ events: [LLMEvent]) -> [(id: String, name: String, arguments: String)] {
        events.compactMap { event -> (id: String, name: String, arguments: String)? in
            if case .toolCall(let id, let name, let arguments) = event { return (id, name, arguments) }
            return nil
        }
    }

    private func usage(_ events: [LLMEvent]) -> (input: Int, output: Int, reasoning: Int)? {
        for event in events {
            if case .usage(let input, let output, let reasoning) = event { return (input, output, reasoning) }
        }
        return nil
    }

    private func hasTextDelta(_ events: [LLMEvent]) -> Bool {
        events.contains { event in
            if case .textDelta = event { return true }
            return false
        }
    }

    // MARK: - P19 — text and usage

    func testText_eachDeltaIsEmittedByItsOwnLine() {
        let result = run(textLines)

        XCTAssertEqual(result.perLine[7], [.textDelta("Squat ")], "the first delta is emitted by its own line")
        XCTAssertEqual(result.perLine[8], [.textDelta("volume ")])
        XCTAssertEqual(result.perLine[9], [.textDelta("is up 8%.")])
        XCTAssertFalse(hasTextDelta(result.perLine[15]), "no text is held back until message_stop")
    }

    func testUsage_inputAddsTheCacheWriteAndCacheReadTokens() {
        let result = run(textLines)

        XCTAssertEqual(usage(result.events)?.input, 2400, "input = 100 + cache write 2000 + cache read 300")
    }

    func testUsage_thinkingTokensAreReasoning_andAreTakenOutOfOutput() {
        let result = run(textLines)

        XCTAssertEqual(usage(result.events)?.output, 30, "output = 50 − 20 thinking tokens")
        XCTAssertEqual(usage(result.events)?.reasoning, 20, "the thinking tokens are the reasoning tokens")
    }

    func testText_theWholeStream_isThreeDeltasThenUsageThenCompleted() {
        let result = run(textLines)

        XCTAssertEqual(result.events, [.textDelta("Squat "), .textDelta("volume "), .textDelta("is up 8%."),
                                       .usage(inputTokens: 2400, outputTokens: 30, reasoningTokens: 20),
                                       .completed])
        XCTAssertNil(result.failure)
        for index in [2, 5, 6, 13] {
            XCTAssertEqual(result.perLine[index], [], "ping and blank lines give empty steps (line \(index))")
        }
        XCTAssertEqual(result.perLine[15], [.usage(inputTokens: 2400, outputTokens: 30, reasoningTokens: 20),
                                            .completed])
    }

    func testUnknownEventType_andALineThatIsNotJSON_areSkipped() {
        var lines = textLines
        lines.insert(#"data: {not json at all"#, at: 10)
        lines.insert(#"data: {"type":"content_block_future","index":0,"delta":{"text":"X"}}"#, at: 10)
        let result = run(lines)

        XCTAssertEqual(result.perLine[10], [], "an unknown event type is skipped")
        XCTAssertEqual(result.perLine[11], [], "a line that is not JSON is skipped")
        XCTAssertEqual(result.events, [.textDelta("Squat "), .textDelta("volume "), .textDelta("is up 8%."),
                                       .usage(inputTokens: 2400, outputTokens: 30, reasoningTokens: 20),
                                       .completed])
        XCTAssertNil(result.failure)
    }

    func testUsage_aFieldInALaterEventReplacesTheEarlierOne_andAnAbsentFieldIsKept() {
        var lines = textLines
        lines[12] = #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"input_tokens":120,"output_tokens":50,"output_tokens_details":{"thinking_tokens":20}}}"#
        let result = run(lines)

        XCTAssertEqual(usage(result.events)?.input, 2420, "120 replaces 100; the absent cache fields keep 2000 and 300")
        XCTAssertEqual(usage(result.events)?.output, 30)
        XCTAssertEqual(usage(result.events)?.reasoning, 20)
    }

    func testUsage_outputIsNeverBelowZero() {
        var lines = textLines
        lines[12] = #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":10,"output_tokens_details":{"thinking_tokens":25}}}"#
        let result = run(lines)

        XCTAssertEqual(usage(result.events)?.output, 0, "10 − 25 is clamped to 0")
        XCTAssertEqual(usage(result.events)?.reasoning, 25)
    }

    // MARK: - P20 — a tool call

    func testToolCall_argumentsAreJoinedFromAllThreePieces() {
        let calls = toolCalls(run(toolLines).events)

        XCTAssertEqual(calls.first?.arguments, #"{"range":"last_month"}"#, "the three pieces, joined")
        XCTAssertEqual(calls.first?.id, "toolu_rec_A")
        XCTAssertEqual(calls.first?.name, "get_training_summary")
    }

    func testToolCall_twoCallsInBlockOrder_theSecondWithEmptyObjectArguments() {
        let calls = toolCalls(run(toolLines).events)

        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.map { $0.id }, ["toolu_rec_A", "toolu_rec_B"], "block order")
        XCTAssertEqual(calls.map { $0.name }, ["get_training_summary", "list_sessions"])
        XCTAssertEqual(calls.last?.arguments, "{}", "a tool block with no piece has empty-object arguments")
    }

    func testPayload_keepsTheThinkingBlocksSignature() throws {
        let blocks = try payload(run(toolLines).events)

        XCTAssertEqual(blocks.first?["signature"] as? String, "SIG-recorded-9f3a")
        XCTAssertEqual(blocks.first?["type"] as? String, "thinking")
        XCTAssertEqual(blocks.first?["thinking"] as? String, "Check the summary.")
    }

    func testPayload_blocksAreInBlockOrder() throws {
        let blocks = try payload(run(toolLines).events)

        XCTAssertEqual(blocks.map { $0["type"] as? String }, ["thinking", "text", "tool_use", "tool_use"])
        XCTAssertEqual(blocks.compactMap { $0["id"] as? String }, ["toolu_rec_A", "toolu_rec_B"])
    }

    func testPayload_holdsEveryBlockWithItsParsedInput() throws {
        let blocks = try payload(run(toolLines).events)
        let expected: [[String: Any]] = [
            ["type": "thinking", "thinking": "Check the summary.", "signature": "SIG-recorded-9f3a"],
            ["type": "text", "text": "Let me check."],
            ["type": "tool_use", "id": "toolu_rec_A", "name": "get_training_summary",
             "input": ["range": "last_month"]],
            ["type": "tool_use", "id": "toolu_rec_B", "name": "list_sessions", "input": [String: Any]()],
        ]

        XCTAssertEqual(blocks as NSArray, expected as NSArray)
    }

    func testToolUseStop_emitsEverythingAtMessageStop_inOrder() {
        let result = run(toolLines)
        let last = toolLines.count - 1

        for index in 0..<last {
            let expected: [LLMEvent] = index == 6 ? [.textDelta("Let me check.")] : []
            XCTAssertEqual(result.perLine[index], expected, "line \(index) emits nothing before message_stop")
        }
        let stopEvents = result.perLine[last]
        XCTAssertEqual(stopEvents.count, 5)
        XCTAssertEqual(stopEvents.first, .toolCall(id: "toolu_rec_A", name: "get_training_summary",
                                                   argumentsJSON: #"{"range":"last_month"}"#))
        if stopEvents.count == 5 {
            XCTAssertEqual(stopEvents[1], .toolCall(id: "toolu_rec_B", name: "list_sessions", argumentsJSON: "{}"))
            XCTAssertEqual(payloads([stopEvents[2]]).count, 1, "the payload follows the tool calls")
            XCTAssertEqual(stopEvents[3], .usage(inputTokens: 2000, outputTokens: 50, reasoningTokens: 40))
            XCTAssertEqual(stopEvents[4], .completed)
        }
        XCTAssertEqual(payloads(result.events).count, 1, "exactly one payload")
        XCTAssertNil(result.failure)
    }

    func testPayload_leavesOutATextBlockThatReceivedNoText() throws {
        let lines = toolLines.filter { line in !line.contains("Let me check.") }
        let blocks = try payload(run(lines).events)

        XCTAssertEqual(blocks.map { $0["type"] as? String }, ["thinking", "tool_use", "tool_use"])
    }

    func testToolUseStop_argumentsThatAreNotAJSONObject_failAsUnknown() {
        let lines = [
            #"data: {"type":"message_start","message":{"id":"msg_rec_bad","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":50,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"toolu_rec_X","name":"list_sessions","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"[1,2]"}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use","stop_sequence":null},"usage":{"output_tokens":7}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        let result = run(lines)

        XCTAssertEqual(result.failure?.category, .unknown)
        XCTAssertEqual(result.failure?.detail, "Claude tool_use arguments are not a JSON object")
        XCTAssertEqual(result.events, [], "no tool call, no payload, no usage, no completed")
    }

    func testRedactedThinkingBlock_isKeptWholeInThePayload() throws {
        let lines = [
            #"data: {"type":"message_start","message":{"id":"msg_rec_red","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":60,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"redacted_thinking","data":"REDACTED-rec-77"}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_rec_R","name":"list_sessions","input":{}}}"#,
            #"data: {"type":"content_block_stop","index":1}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use","stop_sequence":null},"usage":{"output_tokens":12}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        let blocks = try payload(run(lines).events)

        XCTAssertEqual(blocks.first.map { $0 as NSDictionary },
                       ["type": "redacted_thinking", "data": "REDACTED-rec-77"] as NSDictionary)
        XCTAssertEqual(blocks.map { $0["type"] as? String }, ["redacted_thinking", "tool_use"])
    }

    // MARK: - P21 — the other endings

    func testMaxTokens_afterAToolUseBlockBegan_emitsNoToolCallAndNoPayload() {
        let lines = [
            #"data: {"type":"message_start","message":{"id":"msg_rec_max","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":100,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Checking"}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_rec_C","name":"get_training_summary","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"ran"}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens","stop_sequence":null},"usage":{"output_tokens":4096}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        let result = run(lines)

        XCTAssertTrue(toolCalls(result.events).isEmpty, "a cut-off tool call is never emitted")
        XCTAssertTrue(payloads(result.events).isEmpty, "no payload")
        XCTAssertEqual(result.events, [.textDelta("Checking"),
                                       .usage(inputTokens: 100, outputTokens: 4096, reasoningTokens: 0),
                                       .outputLimitReached,
                                       .completed])
        XCTAssertNil(result.failure)
    }

    // MARK: - P7 — the cut-off ending (coach-claude-default, slice 5)

    func testMaxTokens_textInTwoDeltas_givesTheDeltasAsTheyArrive_thenUsageOutputLimitReachedCompleted() {
        let lines = [
            #"data: {"type":"message_start","message":{"id":"msg_rec_cut","type":"message","role":"assistant","content":[],"stop_reason":null,"usage":{"input_tokens":120,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Half an "}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"ans"}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens","stop_sequence":null},"usage":{"output_tokens":16000}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        let result = run(lines)
        let usage = LLMEvent.usage(inputTokens: 120, outputTokens: 16000, reasoningTokens: 0)

        XCTAssertEqual(result.perLine[2], [.textDelta("Half an ")], "the first delta is emitted by its own line")
        XCTAssertEqual(result.perLine[3], [.textDelta("ans")], "the second delta is emitted by its own line")
        for index in [0, 1, 4, 5] {
            XCTAssertEqual(result.perLine[index], [], "line \(index) emits nothing")
        }
        XCTAssertEqual(result.perLine[6], [usage, .outputLimitReached, .completed],
                       "message_stop gives usage, then outputLimitReached, then completed")
        XCTAssertEqual(result.events, [.textDelta("Half an "), .textDelta("ans"), usage, .outputLimitReached, .completed])
        XCTAssertEqual(result.events.filter { $0 == .outputLimitReached }.count, 1, "outputLimitReached exactly once")
        XCTAssertTrue(toolCalls(result.events).isEmpty)
        XCTAssertTrue(payloads(result.events).isEmpty)
        XCTAssertNil(result.failure)
    }

    func testEndTurnAndToolUse_emitNoOutputLimitReached() {
        let text = run(textLines)
        let tool = run(toolLines)

        XCTAssertFalse(text.events.contains(.outputLimitReached), "end_turn gives no outputLimitReached")
        XCTAssertFalse(tool.events.contains(.outputLimitReached), "tool_use gives no outputLimitReached")
        XCTAssertEqual(text.events, [.textDelta("Squat "), .textDelta("volume "), .textDelta("is up 8%."),
                                     .usage(inputTokens: 2400, outputTokens: 30, reasoningTokens: 20),
                                     .completed])
        let toolPayloads = payloads(tool.events)
        XCTAssertEqual(toolPayloads.count, 1, "exactly one payload")
        XCTAssertEqual(tool.events, [.textDelta("Let me check."),
                                     .toolCall(id: "toolu_rec_A", name: "get_training_summary",
                                               argumentsJSON: #"{"range":"last_month"}"#),
                                     .toolCall(id: "toolu_rec_B", name: "list_sessions", argumentsJSON: "{}"),
                                     .assistantPayload(toolPayloads.first ?? ""),
                                     .usage(inputTokens: 2000, outputTokens: 50, reasoningTokens: 40),
                                     .completed])
        XCTAssertEqual(run(endingLines("end_turn")).events,
                       [.usage(inputTokens: 80, outputTokens: 3, reasoningTokens: 0), .completed])
        XCTAssertNil(text.failure)
        XCTAssertNil(tool.failure)
    }

    func testRefusal_isUsageThenAnUnknownFailure_neverACompletedTurn() {
        let result = run(endingLines("refusal"))

        XCTAssertFalse(result.events.contains(.completed), "a refusal never ends as a completed turn")
        XCTAssertEqual(result.failure?.category, .unknown)
        XCTAssertEqual(result.failure?.detail, "Claude stop_reason: refusal")
        XCTAssertEqual(result.events, [.usage(inputTokens: 80, outputTokens: 3, reasoningTokens: 0)])
        XCTAssertEqual(AgentFailureCopy.text(for: .unknown), "Coach couldn't answer. Try again.")
    }

    func testContextWindowExceeded_isUsageThenConversationTooLong() {
        let result = run(endingLines("model_context_window_exceeded"))

        XCTAssertEqual(result.failure?.category, .conversationTooLong)
        XCTAssertEqual(result.failure?.detail, "Claude stop_reason: model_context_window_exceeded")
        XCTAssertEqual(result.events, [.usage(inputTokens: 80, outputTokens: 3, reasoningTokens: 0)])
        XCTAssertFalse(result.events.contains(.completed))
    }

    func testErrorEvent_overloaded_failsAsServerProblem() {
        let lines = Array(textLines[0...7]) + [
            #"event: error"#,
            #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#,
        ] + Array(textLines[8...])
        let result = run(lines)

        XCTAssertEqual(result.failure?.category, .serverProblem)
        XCTAssertTrue(result.failure?.detail.hasPrefix("stream error event: ") ?? false,
                      "detail: \(result.failure?.detail ?? "nil")")
        XCTAssertEqual(result.events, [.textDelta("Squat ")], "nothing after the error event")
        XCTAssertEqual(result.failingLines, 1, "one failure, and every later line is empty")
    }

    func testStopSequenceAndPauseTurn_areUsageThenCompleted() {
        for reason in ["stop_sequence", "pause_turn"] {
            let result = run(endingLines(reason))

            XCTAssertEqual(result.events, [.usage(inputTokens: 80, outputTokens: 3, reasoningTokens: 0), .completed],
                           reason)
            XCTAssertNil(result.failure, reason)
        }
    }
}
