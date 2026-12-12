import Foundation
import Security

/// Supplies the provider API key. One method. The key is NEVER logged, NEVER embedded in a literal,
/// and a missing key surfaces as `LLMError.missingKey` — never a crash (the app degrades: it stays
/// fully usable and says plainly why the agent is silent, component #13).
protocol KeyProvider {
    func apiKey() throws -> String
}

/// The ONE source of truth for the agent Keychain items' identifiers. Both the READER
/// (`KeychainKeyProvider`) and the DEBUG WRITER (`KeychainAgentKeyStore`) key off these, so a saved
/// key and the key the agent reads can never point at different items. Generic-password items: ONE
/// service for every provider, and ONE account per provider (`account(for:)`, the only mapping).
/// `nonisolated`: pure immutable constants, so the nonisolated `KeychainAgentKeyStore` init can default
/// off them without a warning (module-wide MainActor isolation would otherwise make these statics
/// main-actor-isolated).
nonisolated enum AgentKeychain {
    static let service = "com.satish.FitLog.agent"

    /// The Keychain account that holds `provider`'s API key. Each name is written once, here.
    static func account(for provider: AIProvider) -> String {
        switch provider {
        case .openAI: return "openai-api-key"
        case .anthropic: return "anthropic-api-key"
        }
    }

    /// The OpenAI account — the default the no-argument initialisers use.
    static let account = AgentKeychain.account(for: .openAI)
}

/// Reads an API key from the Keychain (a generic-password item). `init(provider:)` reads that provider's own
/// account; the no-argument init reads the OpenAI account.
///
/// Per component #1, populating this item is a DEBUG-only developer convenience; the shipping key
/// path is a server proxy (release-readiness, out of scope here). The READER is safe either way —
/// it only reads, returns `.missingKey` when absent, and never prints the value.
struct KeychainKeyProvider: KeyProvider {
    let service: String
    let account: String

    init(service: String = AgentKeychain.service, account: String = AgentKeychain.account) {
        self.service = service
        self.account = account
    }

    /// The reader of `provider`'s own Keychain item (the one service, that provider's account).
    init(provider: AIProvider) {
        self.init(account: AgentKeychain.account(for: provider))
    }

    func apiKey() throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else {
            // Any miss (not found, empty, unreadable) is a clean missingKey — never a crash, never a log.
            throw LLMError.missingKey
        }
        return key
    }
}
