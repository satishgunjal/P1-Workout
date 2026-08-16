import Foundation
import Security

/// Supplies the provider API key. One method. The key is NEVER logged, NEVER embedded in a literal,
/// and a missing key surfaces as `LLMError.missingKey` — never a crash (the app degrades: it stays
/// fully usable and says plainly why the agent is silent, component #13).
protocol KeyProvider {
    func apiKey() throws -> String
}

/// Reads the API key from the Keychain (a generic-password item).
///
/// Per component #1, populating this item is a DEBUG-only developer convenience; the shipping key
/// path is a server proxy (release-readiness, out of scope here). The READER is safe either way —
/// it only reads, returns `.missingKey` when absent, and never prints the value.
struct KeychainKeyProvider: KeyProvider {
    let service: String
    let account: String

    init(service: String = "com.satish.FitLog.agent", account: String = "openai-api-key") {
        self.service = service
        self.account = account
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
