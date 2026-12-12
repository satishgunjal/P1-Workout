import Foundation

/// The Claude adapter: an `LLMProvider` for Anthropic's **Messages API** with streaming (decisions 15–22 of the
/// feature "coach-claude-provider"; `docs/features/agent-layer.md` "Provider").
///
/// * **The request side.** The body comes from the pure `ClaudeRequestBody`, and `makeURLRequest` is pure too, so
///   both are unit-tested with NO network.
/// * **The answer side** (decisions 20–22). `send` reads the key first, then streams the response: a status other
///   than 200 has its body read (bounded) and classified by `ClaudeFailureClassifier` (`mapStatus`); a 200 is decoded
///   line by line by the pure `ClaudeStreamDecoder`, whose failure ends the stream; a network error goes through
///   `OpenAIResponsesProvider.mapURLError`, shared by both adapters.
///
/// Nothing in the app builds this adapter yet (`AIProviderSending` still gives `ProviderNotWiredYet` with Anthropic
/// chosen).
struct ClaudeMessagesProvider: LLMProvider {
    let configuration: AgentConfiguration
    let keyProvider: KeyProvider
    let session: URLSession

    /// `configuration` has no default: the Claude adapter is never built with `AgentConfiguration()`, which is
    /// OpenAI's. `session` defaults to `NoStoreNetworkSession.session`, as OpenAI's adapter's does, so Coach's traffic
    /// is never written to disk. Never default it to the shared session: its cache is on disk (the gate's
    /// `verify-fitlog` step 4f fails on it).
    init(configuration: AgentConfiguration,
         keyProvider: KeyProvider,
         session: URLSession = NoStoreNetworkSession.session) {
        self.configuration = configuration
        self.keyProvider = keyProvider
        self.session = session
    }

    /// Streaming, and no declared window — the same claims as `OpenAIResponsesProvider`, for the same reasons: the
    /// body sets `"stream": true` and asks for `text/event-stream`, and the window belongs to whichever model the
    /// configuration names, which this adapter does not know.
    var capabilities: LLMProviderCapabilities {
        LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: nil)
    }

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        // Pre-flight: a missing key throws FIRST, before anything else is built; then an un-encodable body throws.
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
                    var decoder = ClaudeStreamDecoder()   // one per stream: it holds the response's blocks
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        let step = decoder.decode(sseLine: line)
                        for event in step.events {
                            continuation.yield(event)
                        }
                        if let failure = step.failure {
                            continuation.finish(throwing: LLMError.failure(failure)); return
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: LLMError.cancelled)
                } catch let urlError as URLError {
                    continuation.finish(throwing: OpenAIResponsesProvider.mapURLError(urlError))
                } catch {
                    continuation.finish(throwing: LLMError.failure(
                        AgentFailure(.unknown, detail: String(describing: error))))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Request building (pure — unit-testable without network)

    /// The URL request for one Messages-API call. The key goes in `x-api-key` only — no `Authorization` header, and
    /// never in the URL or the body.
    static func makeURLRequest(_ request: LLMRequest, endpoint: URL, key: String) throws -> URLRequest {
        let data = try ClaudeRequestBody.data(for: request)
        var r = URLRequest(url: endpoint)
        // Never answered from a local cache (roadmap (db)). A request's policy governs READS only; what keeps the
        // response from being STORED is the session's `urlCache = nil` (NoStoreNetworkSession).
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue(AgentConfiguration.anthropicVersion, forHTTPHeaderField: "anthropic-version")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue("text/event-stream", forHTTPHeaderField: "accept")
        r.httpBody = data
        return r
    }

    // MARK: - Error mapping (no retry/backoff — that is the loop's job)

    /// An HTTP error status and its body → a failure classified by Claude's own map, `ClaudeFailureClassifier`.
    static func mapStatus(_ code: Int, body: String) -> LLMError {
        .failure(ClaudeFailureClassifier.classify(httpStatus: code, body: body))
    }
}
