import Foundation

/// The Claude adapter: an `LLMProvider` for Anthropic's **Messages API** with streaming (decisions 15–19 of the
/// feature "coach-claude-provider"; `docs/features/agent-layer.md` "Provider"). This is its REQUEST side: the body
/// comes from the pure `ClaudeRequestBody`, and `makeURLRequest` is pure too, so both are unit-tested with NO network.
///
/// **Not built yet: its answer side.** `send` reads the key and builds the request, then ends with an unknown
/// failure and makes no network call; the stream decoder and the failure map come next. Nothing in the app builds
/// this adapter yet (`AIProviderSending` still gives `ProviderNotWiredYet` with Anthropic chosen).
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
        _ = try Self.makeURLRequest(request, endpoint: configuration.endpoint, key: key)
        // The answer side is not built: no network call is made, and the stream ends at once with a failure.
        let failure = LLMError.failure(AgentFailure(.unknown, detail: "Claude stream decoding is not built yet"))
        return AsyncThrowingStream { continuation in
            continuation.finish(throwing: failure)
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
}
