import Foundation

/// The AI provider Coach can answer through. Anthropic is the app's default (`AIProvider.appDefault`, in
/// AgentConfiguration.swift); OpenAI is a second choice in debug builds. The raw value is the word stored
/// under `UserDefaultsKeys.agentProvider` (see `AIProviderChoice.swift`).
///
/// A8: every model id, the reasoning effort, both endpoints and the Anthropic API version live ONLY in
/// `AgentConfiguration.swift` — its `extension AIProvider` gives each provider its model list, default model and
/// endpoint. This file holds none of them.
///
/// `nonisolated`: a pure value with no state, so any context may read it.
nonisolated enum AIProvider: String, CaseIterable, Equatable, Sendable {
    case openAI = "openai"
    case anthropic = "anthropic"

    /// The provider's name as shown to the user.
    var displayName: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic"
        }
    }
}
