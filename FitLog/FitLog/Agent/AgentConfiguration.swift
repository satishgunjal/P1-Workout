import Foundation

/// Central configuration for the agent provider (component #1). The provider, model id, reasoning effort, prompt
/// version, endpoint, the Anthropic API version and the price table (`listPrices(forModelId:)`) live HERE —
/// never scattered through code (A8) — so a model/effort/endpoint swap is a one-line change and every turn
/// is stamped with a value read from one place
/// (forward-compat: safe model swaps). `AgentConfiguration()` with no arguments is the OpenAI configuration —
/// OpenAI's `gpt-5.6-terra` at reasoning effort `low`, the OpenAI endpoint — that tests and
/// `OpenAIResponsesProvider`'s default argument use. No production path takes its provider, model, effort or
/// endpoint: `AgentLoop.live`, `CoachComposition` and the golden-set composition take
/// `AIProviderChoiceSource.configuration(for:)`. The app's default provider is `AIProvider.appDefault`. The
/// `extension AIProvider` below lists each provider's models, its default model, its endpoint and its reasoning
/// effort; `standard(for:modelId:)` is the one place that pairs a provider with a model and an endpoint, and it
/// takes the effort from the provider.
struct AgentConfiguration {
    /// The AI provider the request is for. OpenAI is the no-argument init's value, not the app's default
    /// (that is `AIProvider.appDefault`).
    var provider: AIProvider
    /// Model id sent on every request. Default: the Q4-chosen model.
    var modelId: String
    /// Reasoning effort sent on every request ("none" omits it). Default: the Q4-chosen effort.
    var reasoningEffort: String
    /// The system-prompt + primer version in effect, stamped onto each turn record (a later build).
    var promptVersion: String
    /// The provider endpoint. In configuration (LOCKED #1: endpoint not hardcoded); defaults to the
    /// OpenAI Responses API. `standard(for:modelId:)` sets the chosen provider's own endpoint. A future
    /// server proxy (release-readiness) just changes this URL.
    var endpoint: URL
    /// Whether the provider may retain requests/responses server-side (the request's `store` flag).
    /// Default `false`: the loop threads statelessly (echoing items, not `previous_response_id`), so
    /// server-side retention is unnecessary and we do not want personal training data retained.
    var storeServerSide: Bool

    /// The Anthropic API version sent with every request to Anthropic's Messages API.
    static let anthropicVersion = "2026-10-21"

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

    /// A single per-million-token price set. Neither the spend meter nor the golden-set run estimate reads it —
    /// each turn is priced at its own model's list price, and the golden estimate at the chosen model's list price
    /// (both `listPrices(forModelId:)`); no production path reads this one.
    /// Default: the placeholder set, `AgentTokenPrices()` (1.25 / 10 / 10). **Cost is COMPUTED, never stored**
    /// (locked at Build A), so a price change reprices all history rather than requiring a rewrite.
    var prices: AgentTokenPrices

    init(
        provider: AIProvider = .openAI,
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
        self.provider = provider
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

    /// The configuration for `provider` with `modelId`: the one place that pairs a provider with its model and
    /// endpoint, so a request can never carry one provider's model with the other's endpoint. A nil model id, or
    /// one not in `provider.modelIds` (the other provider's id included), becomes `provider.defaultModelId`. The
    /// effort is `provider.reasoningEffort` (`medium` for Anthropic, every Claude model; `low` for OpenAI); the
    /// endpoint is `provider.endpoint`; everything else is `AgentConfiguration()`'s.
    static func standard(for provider: AIProvider, modelId: String?) -> AgentConfiguration {
        let model = modelId.flatMap { provider.modelIds.contains($0) ? $0 : nil } ?? provider.defaultModelId
        return AgentConfiguration(provider: provider, modelId: model, reasoningEffort: provider.reasoningEffort,
                                  endpoint: provider.endpoint)
    }

    /// THE price table (A8: every price literal lives in this file): the list price, in USD per million input,
    /// output and reasoning tokens, of the model whose EXACT id is `modelId` (no lowercasing, no prefix match).
    /// The table keeps the rows of models that have left the menu (`claude-sonnet-5-5`, `claude-opus-5-5`), so a
    /// turn made earlier with such a model is still priced by its own row. Any other id — a typo, an id this table
    /// doesn't know yet — gets the placeholder row `AgentTokenPrices()` (1.25 / 10 / 10). The spend meter prices
    /// each stored turn through this by the turn's own `modelId`. List prices: an ESTIMATE, not a bill (prompt
    /// caching and other discounts are not seen).
    static func listPrices(forModelId modelId: String) -> AgentTokenPrices {
        switch modelId {
        case "gpt-5.6-terra":
            return AgentTokenPrices(inputPerMillionUSD: 2.00, outputPerMillionUSD: 12.00, reasoningPerMillionUSD: 12.00)
        case "claude-sonnet-5-6":
            return AgentTokenPrices(inputPerMillionUSD: 2.00, outputPerMillionUSD: 10.00, reasoningPerMillionUSD: 10.00)
        case "claude-opus-5-6":
            return AgentTokenPrices(inputPerMillionUSD: 4.00, outputPerMillionUSD: 20.00, reasoningPerMillionUSD: 20.00)
        case "claude-sonnet-5-5":
            return AgentTokenPrices(inputPerMillionUSD: 2.00, outputPerMillionUSD: 10.00, reasoningPerMillionUSD: 10.00)
        case "claude-haiku-5-5":
            return AgentTokenPrices(inputPerMillionUSD: 0.10, outputPerMillionUSD: 0.50, reasoningPerMillionUSD: 0.50)
        case "claude-opus-5-5":
            return AgentTokenPrices(inputPerMillionUSD: 4.00, outputPerMillionUSD: 20.00, reasoningPerMillionUSD: 20.00)
        default:
            return AgentTokenPrices(inputPerMillionUSD: 1.25, outputPerMillionUSD: 10.00, reasoningPerMillionUSD: 10.00)
        }
    }
}

/// Each provider's models, default model, endpoint and reasoning effort (A8: these literals live in this file only).
extension AIProvider {
    /// The app's default provider: the ONE place app code names it. Read by `AIProviderResolver` — for nothing
    /// stored, an unknown stored word, and a build that does not honour the stored choice.
    nonisolated static let appDefault: AIProvider = .anthropic

    /// The provider's model ids, in menu order.
    nonisolated var modelIds: [String] {
        switch self {
        case .openAI: return ["gpt-5.6-terra"]
        case .anthropic: return ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"]
        }
    }

    /// The model used when none is chosen, or when the chosen one is not in `modelIds`.
    nonisolated var defaultModelId: String {
        switch self {
        case .openAI: return "gpt-5.6-terra"
        case .anthropic: return "claude-sonnet-5-6"
        }
    }

    /// The provider's API endpoint: OpenAI's Responses API, or Anthropic's Messages API.
    nonisolated var endpoint: URL {
        switch self {
        case .openAI:
            return URL(string: "https://api.openai.com/v1/responses")!
        case .anthropic:
            return URL(string: "https://api.anthropic.com/v1/messages")!
        }
    }

    /// The reasoning effort sent on every request for this provider, the same for each of its models: `low` for
    /// OpenAI, `medium` for Anthropic. Its only source (A8): `standard(for:modelId:)` reads it.
    nonisolated var reasoningEffort: String {
        switch self {
        case .openAI: return "low"
        case .anthropic: return "medium"
        }
    }
}
