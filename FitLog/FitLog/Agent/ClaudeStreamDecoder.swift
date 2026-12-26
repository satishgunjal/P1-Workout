import Foundation

/// What one server-sent-event line of a Claude stream gives: the events to emit now, and a failure that ends the
/// stream. Both can come from ONE line — `refusal` and `model_context_window_exceeded` give the usage AND a failure.
struct ClaudeStreamStep {
    var events: [LLMEvent] = []
    var failure: AgentFailure? = nil
}

/// The Claude adapter's answer side: decodes Anthropic's Messages-API stream, line by line, into `LLMEvent`s
/// (decisions 20 and 21 of the feature "coach-claude-provider"; `docs/features/agent-layer.md` "Provider"). Pure and
/// synchronous per line, so it is unit-tested against RECORDED lines with no network. It never throws.
///
/// * **Lines.** A line not prefixed `data:`, an empty payload, or a payload that is not a JSON object gives an empty
///   step; so do `ping`, `content_block_stop` and every unknown event type.
/// * **Blocks.** Each content block is kept by its `index`: text, thinking (with its signature), redacted thinking
///   (the whole block object) and tool use (id, name, and the argument pieces joined). A text delta is ALSO emitted
///   at once, by its own line; nothing else is emitted before `message_stop`.
/// * **Usage.** Each token field is replaced, field by field, when an event's `usage` carries it as an integer; an
///   absent field keeps its value. Emitted at `message_stop`: input = input + cache write + cache read; reasoning =
///   the thinking tokens; output = the output tokens less the thinking tokens, never below zero.
/// * **Endings, by `stop_reason`, at `message_stop`.** `tool_use` → one `toolCall` per tool block in block order,
///   one `assistantPayload` (every block in block order, sorted keys — handed back to Claude on the next request),
///   `usage`, `completed`. `refusal` → `usage`, then an `unknown` failure. `model_context_window_exceeded` → `usage`,
///   then `conversationTooLong`. `max_tokens` → `usage`, `outputLimitReached`, `completed` (decisions 16 and 17 of
///   "coach-claude-default"). Any other or missing reason (`end_turn`, `stop_sequence`, `pause_turn`, …) → `usage`,
///   `completed`. Neither of these two gives a tool call or a payload, so a cut-off tool call is never emitted.
/// * **An `error` event** → the failure from `ClaudeFailureClassifier.classify(streamEventPayload:)`.
/// After `message_stop` or a failure, every later line gives an empty step.
struct ClaudeStreamDecoder {

    private enum Block {
        case text(String)
        case thinking(text: String, signature: String)
        case redactedThinking([String: Any])
        case toolUse(id: String, name: String, arguments: String)
    }

    private var blocks: [Int: Block] = [:]
    private var stopReason: String?
    private var inputTokens = 0
    private var cacheCreationInputTokens = 0
    private var cacheReadInputTokens = 0
    private var outputTokens = 0
    private var thinkingTokens = 0
    private var finished = false

    init() {}

    /// Decode ONE raw SSE line.
    mutating func decode(sseLine line: String) -> ClaudeStreamStep {
        guard !finished, line.hasPrefix("data:") else { return ClaudeStreamStep() }
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty,
              let event = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else {
            return ClaudeStreamStep()
        }
        switch event["type"] as? String {
        case "message_start"?:
            mergeUsage((event["message"] as? [String: Any])?["usage"])
            return ClaudeStreamStep()
        case "content_block_start"?:
            startBlock(event)
            return ClaudeStreamStep()
        case "content_block_delta"?:
            return applyDelta(event)
        case "message_delta"?:
            if let reason = (event["delta"] as? [String: Any])?["stop_reason"] as? String {
                stopReason = reason
            }
            mergeUsage(event["usage"])
            return ClaudeStreamStep()
        case "message_stop"?:
            finished = true
            return ending()
        case "error"?:
            finished = true
            return ClaudeStreamStep(failure: ClaudeFailureClassifier.classify(streamEventPayload: payload))
        default:
            return ClaudeStreamStep()
        }
    }

    // MARK: - Blocks

    private mutating func startBlock(_ event: [String: Any]) {
        guard let index = event["index"] as? Int, let block = event["content_block"] as? [String: Any] else { return }
        switch block["type"] as? String {
        case "text"?:
            blocks[index] = .text(block["text"] as? String ?? "")
        case "thinking"?:
            blocks[index] = .thinking(text: block["thinking"] as? String ?? "",
                                      signature: block["signature"] as? String ?? "")
        case "redacted_thinking"?:
            blocks[index] = .redactedThinking(block)
        case "tool_use"?:
            guard let id = block["id"] as? String, let name = block["name"] as? String else { return }
            blocks[index] = .toolUse(id: id, name: name, arguments: "")
        default:
            return
        }
    }

    private mutating func applyDelta(_ event: [String: Any]) -> ClaudeStreamStep {
        guard let index = event["index"] as? Int, let delta = event["delta"] as? [String: Any] else {
            return ClaudeStreamStep()
        }
        switch (delta["type"] as? String, blocks[index]) {
        case ("text_delta"?, let block):
            guard let piece = delta["text"] as? String else { return ClaudeStreamStep() }
            if case .text(let soFar)? = block {
                blocks[index] = .text(soFar + piece)
            }
            return ClaudeStreamStep(events: [.textDelta(piece)])
        case ("input_json_delta"?, .toolUse(let id, let name, let arguments)?):
            if let piece = delta["partial_json"] as? String {
                blocks[index] = .toolUse(id: id, name: name, arguments: arguments + piece)
            }
        case ("thinking_delta"?, .thinking(let text, let signature)?):
            if let piece = delta["thinking"] as? String {
                blocks[index] = .thinking(text: text + piece, signature: signature)
            }
        case ("signature_delta"?, .thinking(let text, let signature)?):
            if let piece = delta["signature"] as? String {
                blocks[index] = .thinking(text: text, signature: signature + piece)
            }
        default:
            break
        }
        return ClaudeStreamStep()
    }

    // MARK: - Usage

    private mutating func mergeUsage(_ value: Any?) {
        guard let usage = value as? [String: Any] else { return }
        if let tokens = usage["input_tokens"] as? Int { inputTokens = tokens }
        if let tokens = usage["cache_creation_input_tokens"] as? Int { cacheCreationInputTokens = tokens }
        if let tokens = usage["cache_read_input_tokens"] as? Int { cacheReadInputTokens = tokens }
        if let tokens = usage["output_tokens"] as? Int { outputTokens = tokens }
        if let tokens = (usage["output_tokens_details"] as? [String: Any])?["thinking_tokens"] as? Int {
            thinkingTokens = tokens
        }
    }

    private var usageEvent: LLMEvent {
        .usage(inputTokens: inputTokens + cacheCreationInputTokens + cacheReadInputTokens,
               outputTokens: max(0, outputTokens - thinkingTokens),
               reasoningTokens: thinkingTokens)
    }

    // MARK: - Endings

    private func ending() -> ClaudeStreamStep {
        switch stopReason {
        case "tool_use"?:
            return toolUseEnding()
        case "refusal"?:
            return ClaudeStreamStep(events: [usageEvent],
                                    failure: AgentFailure(.unknown, detail: "Claude stop_reason: refusal"))
        case "model_context_window_exceeded"?:
            return ClaudeStreamStep(events: [usageEvent],
                                    failure: AgentFailure(.conversationTooLong,
                                                          detail: "Claude stop_reason: model_context_window_exceeded"))
        case "max_tokens"?:
            // The reply was cut at the request's output limit: the text deltas were already emitted by their own
            // lines; no tool call and no payload (a cut-off tool call is never emitted).
            return ClaudeStreamStep(events: [usageEvent, .outputLimitReached, .completed])
        default:
            return ClaudeStreamStep(events: [usageEvent, .completed])
        }
    }

    /// The tool calls in block order, then the payload of every block in block order, then usage and completed. Any
    /// tool block whose arguments are not a JSON object fails the whole response, with no events.
    private func toolUseEnding() -> ClaudeStreamStep {
        var calls: [LLMEvent] = []
        var content: [[String: Any]] = []
        for index in blocks.keys.sorted() {
            guard let block = blocks[index] else { continue }
            switch block {
            case .text(let text):
                if !text.isEmpty {
                    content.append(["type": "text", "text": text])
                }
            case .thinking(let text, let signature):
                content.append(["type": "thinking", "thinking": text, "signature": signature])
            case .redactedThinking(let object):
                content.append(object)
            case .toolUse(let id, let name, let arguments):
                let joined = arguments.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{}" : arguments
                guard let input = (try? JSONSerialization.jsonObject(with: Data(joined.utf8))) as? [String: Any] else {
                    return ClaudeStreamStep(failure: AgentFailure(
                        .unknown, detail: "Claude tool_use arguments are not a JSON object"))
                }
                calls.append(.toolCall(id: id, name: name, argumentsJSON: joined))
                content.append(["type": "tool_use", "id": id, "name": name, "input": input])
            }
        }
        guard JSONSerialization.isValidJSONObject(content),
              let data = try? JSONSerialization.data(withJSONObject: content, options: [.sortedKeys]),
              let payload = String(data: data, encoding: .utf8) else {
            return ClaudeStreamStep(failure: AgentFailure(.unknown, detail: "Claude content could not be encoded"))
        }
        return ClaudeStreamStep(events: calls + [.assistantPayload(payload), usageEvent, .completed])
    }
}
