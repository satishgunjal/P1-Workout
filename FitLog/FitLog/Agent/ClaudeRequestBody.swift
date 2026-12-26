import Foundation

/// The request body of the Claude adapter (`ClaudeMessagesProvider`) for Anthropic's Messages API — pure, so it is
/// unit-tested with NO network (decisions 15–18 of the feature "coach-claude-provider"; `docs/features/agent-layer.md`
/// "Provider" and "Messages sent each turn").
///
/// * **Fields.** `model`, `max_tokens`, `stream` (true), `output_config` (`{"effort": …}`, omitted when the effort is
///   "none"), `tools` (omitted when there are none), `system` (omitted when there is no leading system run) and
///   `messages` (always present, never empty). Nothing else: no thinking, temperature, top_p, top_k, tool_choice or
///   store.
/// * **System.** The run of system or developer text messages at the START of the list becomes the top-level
///   `system`, one text block each, in order. Only the FIRST block — the system prompt with the user's memory, the
///   stable start of every request — carries the cache marker, with the one-hour lifetime, so per-turn content is
///   never cached.
/// * **Messages.** The rest, in order: two assistant answers in a row join with a blank line; two system notes in a
///   row join with a blank line; a run of function-call echoes is ONE assistant message (the first echo's own
///   payload handed back verbatim, or one `tool_use` block per echo); a run of tool results is ONE user message of
///   `tool_result` blocks.
/// * **The marker line (A11).** The Claude API takes an instruction only directly after a user message, and a
///   conversation only when it starts with one. Where a system note would not follow a user message, or the list
///   would not start with one, the body puts `noUserMessageMarker` in the user role. It says the user typed nothing;
///   it is never saved and never shown, and OpenAI's request never holds it.
enum ClaudeRequestBody {

    /// The fixed marker line (A11). The only place in app code that writes it.
    static let noUserMessageMarker = "(FitLog: no new message from the user. The app's note follows.)"

    /// The body as a JSON object.
    static func body(for request: LLMRequest) -> [String: Any] {
        let (systemTexts, rest) = splitLeadingSystemRun(request.messages)
        var body: [String: Any] = [
            "model": request.modelId,
            "max_tokens": request.maxOutputTokens,
            "stream": true,
            "messages": messages(from: rest),
        ]
        if request.reasoningEffort != "none" {
            body["output_config"] = ["effort": request.reasoningEffort]
        }
        if !request.tools.isEmpty {
            body["tools"] = request.tools.map { tool(for: $0) }
        }
        if !systemTexts.isEmpty {
            body["system"] = systemBlocks(systemTexts)
        }
        return body
    }

    /// The body encoded with sorted keys, so two builds of the same request give the same bytes.
    static func data(for request: LLMRequest) throws -> Data {
        let body = body(for: request)
        guard JSONSerialization.isValidJSONObject(body),
              let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]) else {
            throw LLMError.failure(AgentFailure(.unknown, detail: "could not encode request body"))
        }
        return data
    }

    // MARK: - Fields

    /// One tool: name, description and the parsed parameters as `input_schema` (omitted if they do not parse).
    private static func tool(for schema: LLMToolSchema) -> [String: Any] {
        var tool: [String: Any] = ["name": schema.name, "description": schema.description]
        if let parameters = try? JSONSerialization.jsonObject(with: Data(schema.parametersJSON.utf8)) {
            tool["input_schema"] = parameters
        }
        return tool
    }

    /// The leading system run's texts, and the messages after it.
    private static func splitLeadingSystemRun(_ messages: [LLMMessage]) -> ([String], ArraySlice<LLMMessage>) {
        var texts: [String] = []
        var index = messages.startIndex
        while index < messages.endIndex, let text = systemText(of: messages[index]) {
            texts.append(text)
            index += 1
        }
        return (texts, messages[index...])
    }

    /// One text block per leading system message, in order; the cache marker, with the one-hour lifetime, on the
    /// first only.
    private static func systemBlocks(_ texts: [String]) -> [[String: Any]] {
        texts.enumerated().map { offset, text -> [String: Any] in
            var block: [String: Any] = ["type": "text", "text": text]
            if offset == 0 {
                block["cache_control"] = ["type": "ephemeral", "ttl": "1h"]
            }
            return block
        }
    }

    // MARK: - Messages

    /// The `messages` array for the messages after the leading system run. Never empty, and never starting with an
    /// assistant or system message.
    private static func messages(from rest: ArraySlice<LLMMessage>) -> [[String: Any]] {
        var output: [[String: Any]] = []
        var index = rest.startIndex
        while index < rest.endIndex {
            let message = rest[index]
            switch message.kind {
            case .text(let role, let text):
                switch role {
                case .user:
                    output.append(["role": "user", "content": text])
                case .assistant:
                    appendAssistantText(text, to: &output)
                case .system, .developer:
                    appendNote(text, to: &output)
                }
                index += 1
            case .functionCall:
                var run: [LLMMessage] = []
                while index < rest.endIndex, isFunctionCall(rest[index]) {
                    run.append(rest[index])
                    index += 1
                }
                output.append(["role": "assistant", "content": assistantContent(for: run)])
            case .toolResult:
                var blocks: [[String: Any]] = []
                while index < rest.endIndex, case .toolResult(let callID, let result) = rest[index].kind {
                    blocks.append(["type": "tool_result", "tool_use_id": callID, "content": result])
                    index += 1
                }
                output.append(["role": "user", "content": blocks])
            }
        }
        if output.isEmpty {
            output.append(markerMessage())
        } else if role(of: output[0]) == "assistant" {
            output.insert(markerMessage(), at: 0)
        }
        return output
    }

    /// An assistant answer: joined by a blank line onto an assistant message of string content, else appended.
    private static func appendAssistantText(_ text: String, to output: inout [[String: Any]]) {
        if let last = output.last, role(of: last) == "assistant", let previous = last["content"] as? String {
            output[output.count - 1]["content"] = previous + "\n\n" + text
        } else {
            output.append(["role": "assistant", "content": text])
        }
    }

    /// A system or developer note after the leading run: joined by a blank line onto a system message; otherwise
    /// sent as a system message right after a user message — the marker line first when there is none (A11).
    private static func appendNote(_ text: String, to output: inout [[String: Any]]) {
        if let last = output.last, role(of: last) == "system", let previous = last["content"] as? String {
            output[output.count - 1]["content"] = previous + "\n\n" + text
            return
        }
        if output.last.flatMap({ role(of: $0) }) != "user" {
            output.append(markerMessage())
        }
        output.append(["role": "system", "content": text])
    }

    /// The content of the ONE assistant message for a run of function-call echoes: the first echo's payload, block
    /// for block, when it parses to a JSON array; otherwise one `tool_use` block per echo.
    private static func assistantContent(for run: [LLMMessage]) -> [Any] {
        if let payload = run.first?.assistantPayload,
           let blocks = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [Any] {
            return blocks
        }
        return run.compactMap { message -> [String: Any]? in
            guard case .functionCall(let callID, let name, let argumentsJSON) = message.kind else { return nil }
            let parsed = try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))
            let input = parsed as? [String: Any] ?? [:]
            return ["type": "tool_use", "id": callID, "name": name, "input": input]
        }
    }

    // MARK: - Helpers

    private static func markerMessage() -> [String: Any] {
        ["role": "user", "content": noUserMessageMarker]
    }

    private static func role(of message: [String: Any]) -> String? {
        message["role"] as? String
    }

    private static func isFunctionCall(_ message: LLMMessage) -> Bool {
        if case .functionCall = message.kind { return true }
        return false
    }

    /// The text of a system or developer text message; nil for any other message.
    private static func systemText(of message: LLMMessage) -> String? {
        guard case .text(let role, let text) = message.kind, role == .system || role == .developer else { return nil }
        return text
    }
}
