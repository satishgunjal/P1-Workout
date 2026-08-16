import Foundation

/// The agent's cloud provider seam (component #1, Phase 5.1 Build B). ONE protocol, ONE method.
/// A concrete provider (e.g. `OpenAIResponsesProvider`) turns a request into a STREAM of events —
/// streaming is a protocol-SHAPE decision (LOCKED #2): a multi-step turn takes 5–10s and must emit
/// tokens as they arrive, not after. The stream is CANCELLABLE (LOCKED #1 / component #1): dropping
/// the returned stream (or cancelling the enclosing task) tears down the underlying request.
///
/// SCOPE: this is the adapter only. The agent loop (#2), tool registry (#3), consent gate (#7),
/// vocabulary primer (#5), and any UI are LATER builds. Nothing here writes to `AgentTurn`.
protocol LLMProvider {
    /// Send one request and stream its events. `async throws` so pre-flight failures that happen
    /// BEFORE any bytes stream (a missing key, an un-encodable body) surface as a thrown error
    /// rather than a stream that immediately faults; per-response faults arrive as the stream's
    /// terminal error.
    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error>
}

/// One request to a provider. Everything the adapter needs is HERE — the adapter hardcodes no tool,
/// no model, and no effort; those are data (config-sourced by the caller). See `AgentConfiguration`
/// for the shipped defaults.
struct LLMRequest {
    /// The conversation so far (system/developer/user/assistant turns), in order.
    var messages: [LLMMessage]
    /// Tool schemas offered to the model this turn. PASSED IN AS DATA — the adapter serializes them
    /// but never defines them (the tool registry, #3, owns tool definitions in a later build).
    var tools: [LLMToolSchema]
    /// Model id, e.g. "gpt-5.6-terra". From configuration, never hardcoded in the adapter.
    var modelId: String
    /// Reasoning effort, e.g. "low". "none" omits the reasoning field entirely (non-reasoning models).
    var reasoningEffort: String
    /// Hard ceiling on VISIBLE output tokens for this request (a request-level guard; the loop's
    /// token-budget manager #12, which must also count reasoning tokens, is a later build).
    var maxOutputTokens: Int

    init(messages: [LLMMessage], tools: [LLMToolSchema] = [],
         modelId: String, reasoningEffort: String, maxOutputTokens: Int) {
        self.messages = messages
        self.tools = tools
        self.modelId = modelId
        self.reasoningEffort = reasoningEffort
        self.maxOutputTokens = maxOutputTokens
    }
}

/// One conversation message.
struct LLMMessage {
    enum Role: String { case system, developer, user, assistant }
    var role: Role
    var content: String

    init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

/// A tool offered to the model: a name, a load-bearing description (how the model chooses), and the
/// argument JSON-schema as a STRING (data). The adapter parses `parametersJSON` into the request; it
/// never inspects or hardcodes a tool's meaning.
struct LLMToolSchema {
    var name: String
    var description: String
    /// The JSON-schema object for the tool's arguments, encoded as a JSON string, e.g.
    /// `#"{"type":"object","properties":{"range":{"type":"string"}},"required":["range"]}"#`.
    var parametersJSON: String

    init(name: String, description: String, parametersJSON: String) {
        self.name = name
        self.description = description
        self.parametersJSON = parametersJSON
    }
}

/// One streamed event from a provider. REASONING tokens are a SEPARATE field, never folded into
/// `outputTokens` — a turn can burn many invisible reasoning tokens on a short answer, and the token
/// budget (#12) must see them (decisions 2026-08-15, the Q4 finding).
enum LLMEvent: Equatable {
    /// A chunk of the visible answer text.
    case textDelta(String)
    /// The model asked to call a tool: its call id, the tool name, and the arguments JSON string.
    case toolCall(id: String, name: String, argumentsJSON: String)
    /// Token accounting for the response. Emitted once, at completion.
    case usage(inputTokens: Int, outputTokens: Int, reasoningTokens: Int)
    /// The response finished cleanly.
    case completed
}

/// Provider error classes. Classification only — retry/backoff belongs to the loop (#2), NOT here.
enum LLMError: Error, Equatable {
    /// Retryable by the loop: rate limit (429), server error (5xx), a timeout.
    case transient(String)
    /// Not retryable: a 4xx client/auth error, a bad request, or an explicit error event.
    case permanent(String)
    /// The request was cancelled (task cancelled / stream dropped).
    case cancelled
    /// No API key available (Keychain empty). The caller degrades; it never crashes or logs the key.
    case missingKey
    /// The provider could not be reached at all (offline / host unreachable).
    case unavailable
}
