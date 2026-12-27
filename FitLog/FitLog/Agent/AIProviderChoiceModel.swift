#if DEBUG
import Foundation
import Combine

/// The AI Provider group on Settings → Developer Tools (decision 7 of the feature "coach-claude-provider";
/// docs/features/settings-export.md, "The Settings screen"). The WHOLE file is `#if DEBUG`: the group does not exist
/// in a Release build.
///
/// It shows and stores the choice of provider and model through an `AIProviderChoiceStore` — the app's store
/// (`AIProviderChoiceSource.live`) by default, an injected one in a test. One model is remembered per provider: a
/// provider pick writes ONLY the provider word and then reads that provider's own slot, so the first pick of a
/// provider shows its default model, and a model chosen before comes back.
///
/// Coach sends through the chosen provider and model from the next question; with nothing picked the screen starts
/// on Anthropic and `claude-sonnet-5-6`.
@MainActor
final class AIProviderChoiceModel: ObservableObject {
    /// The group's footnote, character for character.
    static let footnote = "Debug builds only. Coach uses this provider and model from your next question."

    @Published private(set) var provider: AIProvider
    @Published private(set) var modelId: String

    private let store: AIProviderChoiceStore

    /// `store` nil means the app's store, `AIProviderChoiceSource.live` — resolved here, on the main actor, not in a
    /// default argument (which is evaluated outside the main actor).
    init(store: AIProviderChoiceStore? = nil) {
        let store = store ?? AIProviderChoiceSource.live
        self.store = store
        let chosen = store.provider
        self.provider = chosen
        self.modelId = store.modelId(for: chosen)
    }

    /// The Provider menu's options, in order: OpenAI, then Anthropic.
    var providerOptions: [AIProvider] { AIProvider.allCases }

    /// The Model menu's options: the chosen provider's model ids, in order.
    var modelOptions: [String] { provider.modelIds }

    /// Stores `provider` — the provider word only, no model — then shows that provider's remembered model (its default
    /// when none is remembered).
    func pickProvider(_ provider: AIProvider) {
        store.setProvider(provider)
        self.provider = provider
        modelId = store.modelId(for: provider)
    }

    /// Stores `id` as the chosen provider's model, then shows the model as read back through the rules.
    func pickModel(_ id: String) {
        store.setModelId(id, for: provider)
        modelId = store.modelId(for: provider)
    }
}
#endif
