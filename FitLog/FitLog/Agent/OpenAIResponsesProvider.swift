import Foundation

/// Concrete `LLMProvider` targeting the OpenAI **Responses API** with **streaming** (LOCKED #1/#2),
/// matching the shape proven by the Build 1 benchmark harness (`tools/agent-benchmark/`). The SSE
/// parsing is factored into `ResponsesStreamDecoder` so it is unit-testable against RECORDED streams
/// with NO live network (LOCKED #5). Cancellation is wired through the stream's termination.
struct OpenAIResponsesProvider: LLMProvider {
    let configuration: AgentConfiguration
    let keyProvider: KeyProvider
    let session: URLSession

    /// `session` defaults to `NoStoreNetworkSession.session` — Coach's traffic is never written to disk
    /// (roadmap (db), docs/security.md "Coach's network flow"). Never default it to the system's shared
    /// session: its cache is on disk (the gate's `verify-fitlog` step 4f fails on it).
    init(configuration: AgentConfiguration = AgentConfiguration(),
         keyProvider: KeyProvider,
         session: URLSession = NoStoreNetworkSession.session) {
        self.configuration = configuration
        self.keyProvider = keyProvider
        self.session = session
    }

    /// What this adapter ACTUALLY does (component #20, Phase 5.2 Build 6) — a declaration that
    /// disagrees with the code is worse than none, so both claims are checked against the source:
    ///
    /// * **`supportsStreaming: true`** — the request body sets `"stream": true` and the response is
    ///   consumed as SSE (`Accept: text/event-stream`), decoded into `textDelta` events by
    ///   `ResponsesStreamDecoder`. A unit test asserts the claim against the emitted body.
    /// * **`maxContextTokens: nil`** — deliberately NOT a number. nil means "no declared limit; use
    ///   the configured budget", which is the truthful answer here: the window belongs to whatever
    ///   `configuration.modelId` happens to be, and this adapter is model-agnostic by design (LOCKED
    ///   #1 — the model id is configuration, never hardcoded). Writing a figure for today's default
    ///   model would encode a fact this type does not know and cannot keep current, and it would go
    ///   stale silently on the next model swap. **Consequence, stated plainly:** the loop's clamp is
    ///   inert for this adapter — it exists for a second adapter or a fallback model that does know
    ///   its window, and only a stub exercises it today.
    ///
    /// NOT claimed, because the loop reads neither: structured output and parallel tool calls.
    var capabilities: LLMProviderCapabilities {
        LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: nil)
    }

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        // Pre-flight (before any bytes stream): a missing key or an un-encodable body throws HERE.
        let key = try keyProvider.apiKey()
        let urlRequest = try Self.makeURLRequest(request, endpoint: configuration.endpoint, key: key)
        let session = self.session

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else {
                        continuation.finish(throwing: LLMError.failure(
                            AgentFailure(.unknown, detail: "non-HTTP response"))); return
                    }
                    guard http.statusCode == 200 else {
                        var raw = ""
                        for try await line in bytes.lines {
                            raw += line + "\n"
                            if raw.count > 4000 { break }   // bound the error body we read
                        }
                        continuation.finish(throwing: Self.mapStatus(http.statusCode, body: raw)); return
                    }
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        for event in try ResponsesStreamDecoder.events(forSSELine: line) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: LLMError.cancelled)
                } catch let error as LLMError {
                    continuation.finish(throwing: error)
                } catch let urlError as URLError {
                    continuation.finish(throwing: Self.mapURLError(urlError))
                } catch {
                    continuation.finish(throwing: LLMError.failure(
                        AgentFailure(.unknown, detail: String(describing: error))))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Request building (pure — unit-testable without network)

    /// The JSON request body for a Responses-API call. Uses the request's model/effort/tools/limit;
    /// hardcodes no tool. `reasoningEffort == "none"` omits the reasoning field.
    static func requestBody(for request: LLMRequest) -> [String: Any] {
        var body: [String: Any] = [
            "model": request.modelId,
            "input": request.messages.map { message -> [String: String] in
                switch message.kind {
                case .text(let role, let content):
                    return ["role": role.rawValue, "content": content]
                case .functionCall(let callID, let name, let args):
                    // The assistant's tool call, echoed back for stateless threading (Build D1).
                    return ["type": "function_call", "call_id": callID, "name": name, "arguments": args]
                case .toolResult(let callID, let output):
                    // Responses-API tool-result item (see the Build 1 harness loop).
                    return ["type": "function_call_output", "call_id": callID, "output": output]
                }
            },
            "tools": request.tools.map { schema -> [String: Any] in
                var tool: [String: Any] = [
                    "type": "function",
                    "name": schema.name,
                    "description": schema.description,
                ]
                if let params = try? JSONSerialization.jsonObject(with: Data(schema.parametersJSON.utf8)) {
                    tool["parameters"] = params
                }
                return tool
            },
            "stream": true,
            "max_output_tokens": request.maxOutputTokens,
            // We thread statelessly (echoing items), so we do not need — or want — the provider to
            // retain this request/response. Default false; see AgentConfiguration.storeServerSide.
            "store": request.store,
        ]
        if request.reasoningEffort != "none" {
            body["reasoning"] = ["effort": request.reasoningEffort]
        }
        return body
    }

    static func makeURLRequest(_ request: LLMRequest, endpoint: URL, key: String) throws -> URLRequest {
        let body = requestBody(for: request)
        guard JSONSerialization.isValidJSONObject(body),
              let data = try? JSONSerialization.data(withJSONObject: body) else {
            throw LLMError.failure(AgentFailure(.unknown, detail: "could not encode request body"))
        }
        var r = URLRequest(url: endpoint)
        // Never answered from a local cache (roadmap (db)). A request's policy governs READS only; what keeps
        // the response from being STORED is the session's `urlCache = nil` (NoStoreNetworkSession).
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.httpMethod = "POST"
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        r.httpBody = data
        return r
    }

    // MARK: - Error mapping (no retry/backoff — that is the loop's job)

    /// An HTTP error status → a classified failure. The BODY is read (Slice 1): HTTP 429 is both a rate limit
    /// and an empty account, and only the body's `error.code`/`error.type` tells them apart.
    static func mapStatus(_ code: Int, body: String) -> LLMError {
        .failure(AgentFailureClassifier.classify(httpStatus: code, body: body))
    }

    static func mapURLError(_ error: URLError) -> LLMError {
        if error.code == .cancelled { return .cancelled }
        return .failure(AgentFailureClassifier.classify(urlError: error))
    }
}

/// Parses OpenAI Responses-API server-sent-event lines into `LLMEvent`s. Pure + synchronous per line
/// so it can be driven from recorded fixtures in tests (LOCKED #5: the gate never hits the network).
enum ResponsesStreamDecoder {

    private struct StreamEvent: Decodable {
        let type: String
        let delta: String?
        let item: OutputItem?
        let response: ResponseObject?
    }
    private struct OutputItem: Decodable {
        let type: String?
        let id: String?
        let call_id: String?
        let name: String?
        let arguments: String?
    }
    private struct ResponseObject: Decodable {
        let id: String?
        let usage: Usage?
    }
    private struct Usage: Decodable {
        let input_tokens: Int?
        let output_tokens: Int?
        let output_tokens_details: OutputTokensDetails?
    }
    private struct OutputTokensDetails: Decodable {
        let reasoning_tokens: Int?
    }

    /// Decode ONE raw SSE line into zero-or-more events.
    /// - Non-`data:` lines (`event:` prefixes, blanks, comments) and `[DONE]` → `[]`.
    /// - Undecodable `data:` payloads (junk) are SKIPPED (`[]`) — robust, never crashes.
    /// - An explicit `response.failed` / `error` event THROWS `LLMError.failure`, classified from the payload
    ///   in EITHER shape (flat or nested) by `AgentFailureClassifier.classify(streamEventPayload:)`.
    static func events(forSSELine line: String) throws -> [LLMEvent] {
        guard line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]" else { return [] }
        guard let data = payload.data(using: .utf8),
              let event = try? JSONDecoder().decode(StreamEvent.self, from: data) else {
            return []   // junk line — skip, do not crash
        }

        switch event.type {
        case "response.output_text.delta":
            if let delta = event.delta { return [.textDelta(delta)] }
            return []

        case "response.output_item.done":
            if let item = event.item, item.type == "function_call",
               let name = item.name, let callID = item.call_id {
                return [.toolCall(id: callID, name: name, argumentsJSON: item.arguments ?? "{}")]
            }
            return []

        case "response.completed", "response.incomplete":
            var events: [LLMEvent] = []
            if let usage = event.response?.usage {
                events.append(.usage(
                    inputTokens: usage.input_tokens ?? 0,
                    outputTokens: usage.output_tokens ?? 0,
                    reasoningTokens: usage.output_tokens_details?.reasoning_tokens ?? 0))
            }
            events.append(.completed)
            return events

        case "response.failed", "error":
            throw LLMError.failure(AgentFailureClassifier.classify(streamEventPayload: payload))

        default:
            return []
        }
    }
}
