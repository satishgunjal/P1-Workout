import Foundation

/// The stored choice of AI provider and model (decision 5 of the feature "coach-claude-provider").
///
/// - **A device preference**, in UserDefaults under three keys — `UserDefaultsKeys.agentProvider`,
///   `agentModelOpenAI`, `agentModelAnthropic`. Not schema, not in the backup.
/// - **One remembered model per provider**: each provider reads only its own slot, so choosing the other provider
///   and back again finds the model chosen before.
/// - **Read through the rules** (`AIProviderResolver`, pure): a missing or unknown provider word reads as the app's
///   default provider, `AIProvider.appDefault` (Anthropic); a missing or unlisted model reads as that provider's
///   default.
/// - **Only a DEBUG build honours it** (`AIProviderChoiceSource`): a UI-test launch holds it in memory from the
///   default, and a unit-test host does not read it.

/// The choice exactly as read from storage — raw, not yet validated.
struct AIProviderStoredChoice: Equatable {
    var providerWord: String?
    var openAIModel: String?
    var anthropicModel: String?
}

/// The rules that turn a stored choice into a provider, a model and a configuration. PURE: no UserDefaults, no
/// globals — every input is a parameter.
enum AIProviderResolver {
    /// Exactly "openai" gives OpenAI and exactly "anthropic" gives Anthropic; anything else — nil, the empty word,
    /// any other word — gives the app's default provider, `AIProvider.appDefault`.
    static func provider(storedWord: String?) -> AIProvider {
        switch storedWord {
        case AIProvider.openAI.rawValue: return .openAI
        case AIProvider.anthropic.rawValue: return .anthropic
        default: return AIProvider.appDefault
        }
    }

    /// The model for `provider`, read ONLY from that provider's own slot. A missing or unlisted id — the other
    /// provider's id included — gives the provider's default.
    static func modelId(for provider: AIProvider, stored: AIProviderStoredChoice) -> String {
        let slot: String?
        switch provider {
        case .openAI: slot = stored.openAIModel
        case .anthropic: slot = stored.anthropicModel
        }
        guard let slot, provider.modelIds.contains(slot) else { return provider.defaultModelId }
        return slot
    }

    /// The configuration for a stored choice. `honourStoredChoice` false gives the app's default provider
    /// (`AIProvider.appDefault`) with its default model, whatever is stored; true builds the stored provider and its
    /// model. Both go through `AgentConfiguration.standard`, the one place that pairs a provider with its model and
    /// endpoint.
    static func configuration(stored: AIProviderStoredChoice, honourStoredChoice: Bool) -> AgentConfiguration {
        guard honourStoredChoice else { return AgentConfiguration.standard(for: .appDefault, modelId: nil) }
        let chosen = provider(storedWord: stored.providerWord)
        return AgentConfiguration.standard(for: chosen, modelId: modelId(for: chosen, stored: stored))
    }
}

/// Where the choice is kept. Reads are validated through `AIProviderResolver`; writes store what they are given.
protocol AIProviderChoiceStore {
    /// The chosen provider, validated.
    var provider: AIProvider { get }
    /// The model remembered for `provider`, validated.
    func modelId(for provider: AIProvider) -> String
    func setProvider(_ provider: AIProvider)
    func setModelId(_ modelId: String, for provider: AIProvider)
    /// The choice as stored, raw.
    func stored() -> AIProviderStoredChoice
}

extension AIProviderChoiceStore {
    var provider: AIProvider { AIProviderResolver.provider(storedWord: stored().providerWord) }

    func modelId(for provider: AIProvider) -> String {
        AIProviderResolver.modelId(for: provider, stored: stored())
    }
}

/// The choice in UserDefaults, under the three keys only. A read never writes.
struct UserDefaultsAIProviderChoiceStore: AIProviderChoiceStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func setProvider(_ provider: AIProvider) {
        defaults.set(provider.rawValue, forKey: UserDefaultsKeys.agentProvider)
    }

    func setModelId(_ modelId: String, for provider: AIProvider) {
        defaults.set(modelId, forKey: Self.modelKey(for: provider))
    }

    func stored() -> AIProviderStoredChoice {
        AIProviderStoredChoice(
            providerWord: defaults.string(forKey: UserDefaultsKeys.agentProvider),
            openAIModel: defaults.string(forKey: UserDefaultsKeys.agentModelOpenAI),
            anthropicModel: defaults.string(forKey: UserDefaultsKeys.agentModelAnthropic))
    }

    private static func modelKey(for provider: AIProvider) -> String {
        switch provider {
        case .openAI: return UserDefaultsKeys.agentModelOpenAI
        case .anthropic: return UserDefaultsKeys.agentModelAnthropic
        }
    }
}

/// The choice held in memory only: starts at the default (nothing stored) and is lost when the process ends.
final class InMemoryAIProviderChoiceStore: AIProviderChoiceStore {
    private var choice = AIProviderStoredChoice(providerWord: nil, openAIModel: nil, anthropicModel: nil)

    init() {}

    func setProvider(_ provider: AIProvider) {
        choice.providerWord = provider.rawValue
    }

    func setModelId(_ modelId: String, for provider: AIProvider) {
        switch provider {
        case .openAI: choice.openAIModel = modelId
        case .anthropic: choice.anthropicModel = modelId
        }
    }

    func stored() -> AIProviderStoredChoice { choice }
}

/// Which store the app uses, decided once per process.
enum AIProviderChoiceSource {
    enum Mode: Equatable {
        /// The real UserDefaults store.
        case stored
        /// An in-memory store, starting at the default, for the length of a UI-test launch.
        case launchMemory
        /// An in-memory store at the default: the stored choice is not read.
        case defaultOnly
    }

    /// PURE: not a DEBUG build → `defaultOnly`; a UI-test launch → `launchMemory`; a unit-test host →
    /// `defaultOnly`; otherwise `stored`.
    static func mode(isDebugBuild: Bool, isUITestLaunch: Bool, isUnitTestHost: Bool) -> Mode {
        guard isDebugBuild else { return .defaultOnly }
        if isUITestLaunch { return .launchMemory }
        if isUnitTestHost { return .defaultOnly }
        return .stored
    }

    /// The app's store: the real UserDefaults store only in `stored` mode, else an in-memory one.
    static let live: AIProviderChoiceStore = {
        switch mode(isDebugBuild: isDebugBuild, isUITestLaunch: isUITestLaunch, isUnitTestHost: isUnitTestHost) {
        case .stored:
            #if DEBUG
            return UserDefaultsAIProviderChoiceStore(defaults: .standard)
            #else
            return InMemoryAIProviderChoiceStore()
            #endif
        case .launchMemory, .defaultOnly:
            return InMemoryAIProviderChoiceStore()
        }
    }()

    /// The configuration for the choice in `store` (nil = the app's store, `live`), read when this is called:
    /// honoured in a DEBUG build, the app's default provider (`AIProvider.appDefault`) with its default model
    /// otherwise — even for a store passed in.
    static func configuration(for store: AIProviderChoiceStore?) -> AgentConfiguration {
        AIProviderResolver.configuration(stored: (store ?? live).stored(), honourStoredChoice: isDebugBuild)
    }

    /// The configuration for the app's current choice: `configuration(for: nil)`.
    static func currentConfiguration() -> AgentConfiguration {
        configuration(for: nil)
    }

    #if DEBUG
    private static let isDebugBuild = true
    #else
    private static let isDebugBuild = false
    #endif

    #if DEBUG && targetEnvironment(simulator)
    /// A UI-test launch is any `-uitest…` argument (the same rule as `UITestSeed`). A unit-test host is detected by
    /// the XCTest runtime being loaded into the app process (the same check as `LiveWorkoutNotifier`).
    private static var isUITestLaunch: Bool { UITestSeed.isUITestLaunch(ProcessInfo.processInfo.arguments) }
    private static var isUnitTestHost: Bool { NSClassFromString("XCTestCase") != nil }
    #else
    private static let isUITestLaunch = false
    private static let isUnitTestHost = false
    #endif
}
