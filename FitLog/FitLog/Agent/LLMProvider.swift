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

    /// What this adapter can actually do (component #20, Phase 5.2 Build 6). The loop READS this
    /// instead of assuming, so a provider that lacks something degrades instead of failing at
    /// runtime. **Defaulted** (see the extension below) so every existing adapter and test stub
    /// keeps compiling and behaving exactly as before.
    var capabilities: LLMProviderCapabilities { get }
}

extension LLMProvider {
    /// THE DEFAULT IS TODAY'S ASSUMPTIONS, deliberately. Before #20 the loop assumed every provider
    /// streams and has a window at least as large as the configured budget; making that the default
    /// means adding the declaration changed nothing for anything already written, and only a provider
    /// that says otherwise gets different treatment. A default of "unknown/unsupported" would have
    /// silently degraded every existing stub instead.
    var capabilities: LLMProviderCapabilities { .assumed }
}

/// What an adapter supports (component #20). **Only two things are declared, and both are read by the
/// loop today** — a capability nothing acts on is dead weight that goes stale, so the list stays
/// exactly as long as the behaviour that consumes it. Build 7 will add to it by needing to.
///
/// **Why it exists:** it is one of the four things that make a model or provider swap safe (see
/// "Provider" in `docs/features/agent-layer.md`). The loop was written against the
/// OpenAI Responses API and hardcodes its shape; a second adapter, or the documented cost-fallback
/// model, may not match. Today a missing feature fails at runtime — with a declaration it degrades.
struct LLMProviderCapabilities: Equatable {
    /// Whether the adapter can emit incremental `textDelta` events.
    ///
    /// **The loop REFUSES to run a turn without it.** LOCKED #2 makes streaming a protocol-SHAPE
    /// decision: a multi-step turn takes 5–10 seconds and must show tokens as they arrive. A
    /// non-streaming provider would leave the user watching a spinner that never fills and then
    /// produce everything at once — so it is a KNOWN-UNSUPPORTED case that says so plainly (#13),
    /// not a silent dead surface.
    var supportsStreaming: Bool

    /// The largest context the adapter can accept, in tokens, or **nil = not declared**.
    ///
    /// **The loop CLAMPS its per-turn token budget to this.** `AgentConfiguration`'s 100,000-token
    /// budget (#12) is a cost bound chosen by us and has no relationship to what a given provider can
    /// physically accept; against a smaller-window model it would let a turn run until the provider
    /// rejected it. nil means "no declared limit — use the configured budget", which is the honest
    /// answer for an adapter whose window we do not actually know.
    var maxContextTokens: Int?

    /// The pre-#20 assumptions, unchanged: streams, no declared window limit.
    static let assumed = LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: nil)

    init(supportsStreaming: Bool = true, maxContextTokens: Int? = nil) {
        self.supportsStreaming = supportsStreaming
        self.maxContextTokens = maxContextTokens
    }
}

// MARK: - Deliberately NOT declared
//
// **Cost per token stays in `AgentConfiguration`** (where Build 4 put it), NOT here. It is arguably a
// provider fact — but the prices are equally an ACCOUNT fact (a negotiated rate, or a proxy's markup
// once the release-readiness server lands), and the same adapter can bill differently for two
// operators. Moving them would also mean reworking the spend meter, which is out of scope for a
// declaration build; doing half of it — a price on the capability that the meter ignores — would give
// two sources of truth for money, which is worse than the tension of leaving it. Recorded so the
// question is settled rather than rediscovered: docs/decisions.md 2026-08-22.
//
// **Structured output and parallel tool calls** are named as EXAMPLES by component #20, not
// requirements. The loop does neither today: it parses text and tool-call events, and it executes
// whatever calls arrive in whatever order. Declaring either would be a field nothing reads.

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
    /// Whether the provider may retain this request/response server-side. Default `false`: FitLog
    /// threads statelessly (it echoes items rather than using `previous_response_id`) so it does not
    /// depend on server-side state, and it does not want personal training data retained. Sourced
    /// from `AgentConfiguration.storeServerSide`.
    var store: Bool

    init(messages: [LLMMessage], tools: [LLMToolSchema] = [],
         modelId: String, reasoningEffort: String, maxOutputTokens: Int, store: Bool = false) {
        self.messages = messages
        self.tools = tools
        self.modelId = modelId
        self.reasoningEffort = reasoningEffort
        self.maxOutputTokens = maxOutputTokens
        self.store = store
    }
}

/// One conversation message. Three kinds, so a stateless multi-step tool round is faithful to the
/// Responses API (Build D1): a role+content text turn; the ASSISTANT's own `function_call` item
/// (echoed back — no `previous_response_id`); or a tool RESULT (`function_call_output`). After a
/// tool-calling iteration the loop appends the assistant's `.functionCall` items AND their matching
/// `.toolResult` items before the next request.
struct LLMMessage {
    enum Role: String { case system, developer, user, assistant }

    enum Kind {
        /// A normal message with a role and text content.
        case text(role: Role, content: String)
        /// The ASSISTANT's tool call, echoed back so stateless threading reconstructs the turn: the
        /// call id (matches the output), the tool name, and the arguments JSON. Serialized as a
        /// Responses-API `function_call` item.
        case functionCall(callID: String, name: String, argumentsJSON: String)
        /// A tool result to feed back: the id of the tool call it answers + the output JSON string.
        case toolResult(callID: String, output: String)
    }

    let kind: Kind

    /// The provider's own content of the response that made this tool call, as a JSON array string, handed
    /// back to that provider on the next request (decision 14 of "coach-claude-provider"). Only a
    /// `.functionCall` message may carry it — the loop puts it on the FIRST function-call echo of its round
    /// only — and it is nil on every other message. It is NEVER stored (not on `AgentTurn`, not in history).
    /// A stored property rather than a `Kind` case or an associated value, so every existing match on `kind`
    /// is unchanged; an adapter that does not use it (`OpenAIResponsesProvider`) simply never reads it.
    let assistantPayload: String?

    /// A normal role+content message (unchanged Build B call shape).
    init(role: Role, content: String) {
        self.kind = .text(role: role, content: content)
        self.assistantPayload = nil
    }

    /// The assistant's `function_call` item, echoed back for stateless threading (Build D1). `assistantPayload`
    /// defaults to nil, so the three-argument call is unchanged.
    init(functionCallID callID: String, name: String, argumentsJSON: String, assistantPayload: String? = nil) {
        self.kind = .functionCall(callID: callID, name: name, argumentsJSON: argumentsJSON)
        self.assistantPayload = assistantPayload
    }

    /// A tool result threaded back to the model as `function_call_output`.
    init(toolResultCallID callID: String, output: String) {
        self.kind = .toolResult(callID: callID, output: output)
        self.assistantPayload = nil
    }
}

/// A tool offered to the model: a name, a load-bearing description (how the model chooses), and the
/// argument JSON-schema as a STRING (data). The adapter parses `parametersJSON` into the request; it
/// never inspects or hardcodes a tool's meaning.
///
/// `nonisolated`: a pure `Sendable` value type that must NOT be main-actor-isolated (the module
/// defaults to MainActor isolation). This lets the registry's `nonisolated static let schemas`
/// construct its entries without a main-actor-isolated-init warning.
nonisolated struct LLMToolSchema {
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
    /// The assistant's content of this response as a JSON array string, for a provider that needs its own
    /// content handed back on the next request (decision 14 of "coach-claude-provider"). At most once per
    /// response, after its tool calls. The loop hands it back on the first function-call echo of the round
    /// (`LLMMessage.assistantPayload`); it is never stored and never shown. Not output: it does not count
    /// toward the retry rule.
    case assistantPayload(String)
    /// Token accounting for the response. Emitted once, at completion.
    case usage(inputTokens: Int, outputTokens: Int, reasoningTokens: Int)
    /// This response stopped because it reached the request's output limit (`LLMRequest.maxOutputTokens`), so its
    /// answer is cut off (decisions 16 and 17 of "coach-claude-default"). An adapter emits it at most once per
    /// response, after the usage and directly before `completed`. Not output: it does not count toward the retry
    /// rule. The loop ends the turn `degraded` on it (decision 18).
    case outputLimitReached
    /// The response finished cleanly.
    case completed
}

/// Provider error classes. Classification only — retry/backoff belongs to the loop (#2), NOT here.
///
/// Slice 1 (2026-10-04) replaced the `transient` / `permanent` / `unavailable` trio with ONE classified case:
/// whether to retry and what the user reads both come from the failure's CATEGORY (`AgentFailure.swift`), so
/// the two can no longer disagree (HTTP 429 was "transient" for an empty account too, and was retried).
enum LLMError: Error, Equatable {
    /// A provider/network failure, already sorted into a category by `AgentFailureClassifier`; `detail` keeps
    /// the raw technical text for the turn record.
    case failure(AgentFailure)
    /// The request was cancelled (task cancelled / stream dropped). Not a failure.
    case cancelled
    /// No API key available (Keychain empty). The caller degrades; it never crashes or logs the key. The loop
    /// classifies it as `keyProblem` (`AgentFailureClassifier.missingKey`).
    case missingKey
}
