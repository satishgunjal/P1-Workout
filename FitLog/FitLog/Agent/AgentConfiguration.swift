import Foundation

/// Central configuration for the agent provider (component #1). Model id, reasoning effort, prompt
/// version, and endpoint live HERE — never scattered through code — so a model/effort/endpoint swap
/// is a one-line change and every turn is stamped with a value read from one place (forward-compat:
/// safe model swaps). Defaults are the Q4-resolved choice (decisions 2026-08-15): `gpt-5.6-terra`
/// at reasoning effort `low`.
struct AgentConfiguration {
    /// Model id sent on every request. Default: the Q4-chosen model.
    var modelId: String
    /// Reasoning effort sent on every request ("none" omits it). Default: the Q4-chosen effort.
    var reasoningEffort: String
    /// The system-prompt + primer version in effect, stamped onto each turn record (a later build).
    var promptVersion: String
    /// The provider endpoint. In configuration (LOCKED #1: endpoint not hardcoded); defaults to the
    /// OpenAI Responses API. A future server proxy (release-readiness) just changes this URL.
    var endpoint: URL
    /// Whether the provider may retain requests/responses server-side (the request's `store` flag).
    /// Default `false`: the loop threads statelessly (echoing items, not `previous_response_id`), so
    /// server-side retention is unnecessary and we do not want personal training data retained.
    var storeServerSide: Bool

    init(
        modelId: String = "gpt-5.6-terra",
        reasoningEffort: String = "low",
        promptVersion: String = "v1",
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        storeServerSide: Bool = false
    ) {
        self.modelId = modelId
        self.reasoningEffort = reasoningEffort
        self.promptVersion = promptVersion
        self.endpoint = endpoint
        self.storeServerSide = storeServerSide
    }
}
