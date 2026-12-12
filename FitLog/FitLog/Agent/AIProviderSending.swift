import Foundation

/// The provider that SENDS Coach's request, by the chosen provider — the one factory the production wiring uses
/// (`CoachComposition`, `GoldenSetComposition` and the `AgentLoop.live` default). Feature "coach-claude-provider", P25.
///
/// **The bridge until sending follows the choice (decision 6).** Consent and the prompt's sentence already follow the
/// chosen provider, but only OpenAI's adapter exists. So that no workout data leaves under a consent given for a
/// provider that does not send:
/// - OpenAI chosen → `OpenAIResponsesProvider` with the Keychain key, exactly the provider used before this factory;
/// - Anthropic chosen → `ProviderNotWiredYet`, which makes no network request, reads no key, and fails as
///   `.keyProblem` — Coach shows "Coach isn't set up — the AI key is missing or not working." and nothing is sent.
/// The slice that wires the Claude adapter replaces the Anthropic branch.
enum AIProviderSending {
    /// The sending provider for `chosen`. `configuration` nil = the shipped defaults, resolved in the body (a default
    /// argument building it would warn under the main-actor default isolation).
    static func makeProvider(chosen: AIProvider, configuration: AgentConfiguration? = nil) -> LLMProvider {
        switch chosen {
        case .openAI:
            return OpenAIResponsesProvider(configuration: configuration ?? AgentConfiguration(),
                                           keyProvider: KeychainKeyProvider())
        case .anthropic:
            return ProviderNotWiredYet(provider: .anthropic)
        }
    }

    /// The sending provider for the app's choice (`AIProviderChoiceSource.live`), read when this is called — so a
    /// caller that calls it per turn follows a choice changed in between.
    static func makeProviderForCurrentChoice(configuration: AgentConfiguration? = nil) -> LLMProvider {
        makeProvider(chosen: AIProviderChoiceSource.live.provider, configuration: configuration)
    }
}

/// A provider whose adapter is not wired yet. It holds no session and no key: `send` throws a `.keyProblem` failure
/// before anything is built, so no request is made. The detail is a fixed line with no data in it.
struct ProviderNotWiredYet: LLMProvider {
    let provider: AIProvider

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        throw LLMError.failure(AgentFailure(.keyProblem, detail: "provider not wired: \(provider.rawValue)"))
    }
}
