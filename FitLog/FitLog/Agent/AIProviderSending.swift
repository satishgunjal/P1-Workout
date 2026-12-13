import Foundation

/// The provider that SENDS Coach's request: the one factory the production wiring uses (`CoachComposition`,
/// `GoldenSetComposition` and the `AgentLoop.live` default), and the one the Mac golden harness
/// (`GoldenHarnessTests`) builds its provider with. Feature "coach-claude-provider", decisions 23, 24 and 30, P23.
///
/// Sending follows the choice. The configuration names the provider, and the factory builds that provider's adapter
/// with a key reader for that provider's own Keychain account only:
/// - OpenAI → `OpenAIResponsesProvider` with `KeychainKeyProvider(provider: .openAI)`;
/// - Anthropic → `ClaudeMessagesProvider` with `KeychainKeyProvider(provider: .anthropic)`.
/// The other provider's key is never read. With no key for the chosen provider the adapter's `send` throws
/// `missingKey` before any request is built, so the turn fails as `.keyProblem` and nothing is sent.
enum AIProviderSending {
    /// The sending provider for `configuration`, by its provider. Each adapter gets `configuration` as it is, so the
    /// model and endpoint sent are the configuration's. `keyProvider` nil = the Keychain reader of that provider's own
    /// account, resolved in the body; the Mac golden harness passes its environment reader instead.
    static func makeProvider(for configuration: AgentConfiguration, keyProvider: KeyProvider? = nil) -> LLMProvider {
        let reader: KeyProvider = keyProvider ?? KeychainKeyProvider(provider: configuration.provider)
        switch configuration.provider {
        case .openAI:
            return OpenAIResponsesProvider(configuration: configuration, keyProvider: reader)
        case .anthropic:
            return ClaudeMessagesProvider(configuration: configuration, keyProvider: reader)
        }
    }

    /// The sending provider for the choice in `choice` (nil = the app's store), read when this is called — so a
    /// caller that calls it per turn follows a choice changed in between.
    static func makeProviderForCurrentChoice(choice: AIProviderChoiceStore? = nil) -> LLMProvider {
        makeProvider(for: AIProviderChoiceSource.configuration(for: choice))
    }
}
