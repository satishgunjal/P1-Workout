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

    // MARK: - Loop bounds (Phase 5.2 Build 1 — spec L10/L20)
    // These three are the ONLY place the bounds live; never a literal at a call site.

    /// How many prior exchanges the loop replays as context (L10a). One exchange = the user's message
    /// plus the agent's final answer. Default 10: with tool traffic excluded (L10b) an exchange costs
    /// ~150–300 tokens, so ten of them is roughly 3% of the per-turn token budget — cheap enough that
    /// the window size is not the cost lever, and long enough to hold one sitting together.
    var historyExchangeLimit: Int

    /// Hard CHARACTER ceiling on the assembled history window (L10d backstop). Exchanges are dropped
    /// oldest-first until the window fits; the newest is always kept. Characters, not tokens — see
    /// `ConversationWindow.fit` for why a fabricated tokens-per-character ratio is not used here.
    var historyCharacterBudget: Int

    /// Hard CHARACTER ceiling on a single tool result before it is threaded back to the model (L20).
    /// Over the limit, the result is REPLACED by a well-formed truncation object (never chopped —
    /// chopping JSON mid-value produces invalid JSON). Default 12,000: comfortably above a full
    /// 20-session `get_noted_sessions` payload, which is the largest realistic legitimate result, so
    /// this bound catches runaway output without truncating a valid call.
    var toolResultCharacterLimit: Int

    // MARK: - Cost (Phase 5.2 Build 4 — component #14)

    /// Per-million-token prices used to turn the token counts stored on each `AgentTurn` into money.
    /// **Cost is COMPUTED from these, never stored** (locked at Build A), so changing them reprices all
    /// history correctly rather than requiring a rewrite. The shipped values are PLACEHOLDERS, not
    /// quoted prices — see `AgentTokenPrices`. Prices live HERE for the same reason the model id does:
    /// one place, never a literal at a call site.
    var prices: AgentTokenPrices

    init(
        modelId: String = "gpt-5.6-terra",
        reasoningEffort: String = "low",
        // Names the SHIPPING Coach scope prompt (Build 10a, S8) — one source of truth in
        // `CoachSystemPrompt`. Was "v1", a default from a pre-Coach world; the loop now sends
        // `CoachSystemPrompt.text` and stamps this version, so the two align by construction.
        promptVersion: String = CoachSystemPrompt.version,
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        storeServerSide: Bool = false,
        historyExchangeLimit: Int = 10,
        historyCharacterBudget: Int = 24_000,
        toolResultCharacterLimit: Int = 12_000,
        prices: AgentTokenPrices = AgentTokenPrices()
    ) {
        self.modelId = modelId
        self.reasoningEffort = reasoningEffort
        self.promptVersion = promptVersion
        self.endpoint = endpoint
        self.storeServerSide = storeServerSide
        self.historyExchangeLimit = historyExchangeLimit
        self.historyCharacterBudget = historyCharacterBudget
        self.toolResultCharacterLimit = toolResultCharacterLimit
        self.prices = prices
    }
}
