#if DEBUG
import Foundation
import Security

/// DEBUG-ONLY writing of the agent API keys into the Keychain (Phase 5.1 Build H). The whole file is
/// wrapped in `#if DEBUG`, so NONE of this can compile into a release build — the shipping key path is
/// a server proxy (App Attest), a later phase. For each provider it writes the SAME generic-password
/// item that `KeychainKeyProvider` reads for that provider (identifiers from `AgentKeychain`, the single
/// source of truth: one service, one account per provider), so a saved key is exactly the key the agent
/// reads, and one provider's key never lands in the other's item.
///
/// The key value NEVER appears in a status line, a log, a print, or an error: errors carry only the
/// OSStatus code, presence is a Bool, and the stored value is never read back into the UI.

/// The writable seam behind the debug key section — a protocol so tests inject a spy and never touch
/// the real Keychain.
protocol AgentKeyStore {
    /// Whether a non-empty key is currently stored. Presence only — never returns the value.
    func hasKey() -> Bool
    /// Save (replacing any existing key). Accessibility: after first unlock, THIS DEVICE ONLY.
    func save(_ key: String) throws
    /// Remove the stored key (a no-op if none is stored).
    func clear() throws
}

/// A Keychain error that carries ONLY the OSStatus — never the key material.
enum AgentKeyStoreError: Error { case keychain(OSStatus) }

/// The real Keychain-backed store. Writes/deletes the generic-password item `KeychainKeyProvider` reads for the
/// same provider (the no-argument init: OpenAI's).
/// `nonisolated`: a pure value type (Keychain wrapper; only two String fields), so its init is callable
/// from the nonisolated default-argument context of the `@MainActor` `AgentKeyDebugModel` without a
/// warning. The `AgentKeyStore` protocol is left as-is so the tests' `@MainActor` spy still conforms.
nonisolated struct KeychainAgentKeyStore: AgentKeyStore {
    let service: String
    let account: String

    init(service: String = AgentKeychain.service, account: String = AgentKeychain.account) {
        self.service = service
        self.account = account
    }

    /// The writer of `provider`'s own Keychain item (the one service, that provider's account).
    init(provider: AIProvider) {
        self.init(account: AgentKeychain.account(for: provider))
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func hasKey() -> Bool {
        var query = baseQuery
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        // No kSecReturnData — we only check existence, never pull the value.
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    func save(_ key: String) throws {
        // Replace: delete any existing item first, then add fresh (so a re-save never fails on a dup).
        SecItemDelete(baseQuery as CFDictionary)
        var add = baseQuery
        add[kSecValueData as String] = Data(key.utf8)
        // After first unlock + THIS DEVICE ONLY → not synced to iCloud, never leaves the device.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw AgentKeyStoreError.keychain(status) }
    }

    func clear() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AgentKeyStoreError.keychain(status)
        }
    }
}

/// One provider's key block in Developer Tools' API Key group: its label, its field's placeholder, its accessibility
/// identifiers and its Keychain store. A pure value; `all` is the order on screen (OpenAI, then Anthropic).
/// `nonisolated`: pure constants, so any context may read it; only `clearAllStoredKeys` touches a store, on the
/// main actor.
nonisolated struct AgentKeyBlock: Equatable {
    let provider: AIProvider

    /// The blocks in their order on screen.
    static let all: [AgentKeyBlock] = [AgentKeyBlock(provider: .openAI), AgentKeyBlock(provider: .anthropic)]

    /// The small label above the block: the provider's name.
    var label: String { provider.displayName }

    /// The key field's placeholder.
    var placeholder: String {
        switch provider {
        case .openAI: return "Paste OpenAI API key"
        case .anthropic: return "Paste Anthropic API key"
        }
    }

    /// The identifiers' prefix: OpenAI keeps the block's original identifiers (`agentKey…`).
    private var idPrefix: String {
        switch provider {
        case .openAI: return "agentKey"
        case .anthropic: return "anthropicKey"
        }
    }

    var statusID: String { idPrefix + "Status" }
    var fieldID: String { idPrefix + "Field" }
    var saveID: String { idPrefix + "Save" }
    var clearID: String { idPrefix + "Clear" }
    var labelID: String { idPrefix + "Label" }

    /// The real Keychain store of this block's own provider.
    var keychainStore: KeychainAgentKeyStore { KeychainAgentKeyStore(provider: provider) }

    /// Clears every block's stored key, each once, in `all`'s order (`-uitestClearAgentKey`). A failure is ignored,
    /// as the launch handler always did: it only readies a test's empty start.
    @MainActor
    static func clearAllStoredKeys(storeFor: (AgentKeyBlock) -> AgentKeyStore = { $0.keychainStore }) {
        for block in all {
            try? storeFor(block).clear()
        }
    }
}

import SwiftUI
import Combine

/// The view-model for the debug key section. Holds only a presence flag — never the key. Save/clear
/// route through the injected `AgentKeyStore`; failures surface as a generic toast (never the value).
@MainActor
final class AgentKeyDebugModel: ObservableObject {
    @Published private(set) var isPresent: Bool
    private let store: AgentKeyStore

    init(store: AgentKeyStore = KeychainAgentKeyStore()) {
        self.store = store
        self.isPresent = store.hasKey()
    }

    /// A presence-only status line. NEVER contains the key.
    var statusText: String { isPresent ? "API key stored on this device" : "No API key stored" }

    /// Trim, ignore empty, save (replacing), refresh presence. Errors → generic toast, no value leaked.
    func save(_ raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try store.save(key)
        } catch {
            // No interpolation of `key` or the raw error detail beyond a generic message.
            print("[FitLog] ⚠️ Agent key save failed (Keychain status withheld)")
            ErrorReporter.shared.report("Couldn't save the key — please try again")
        }
        isPresent = store.hasKey()
    }

    /// Remove the stored key, refresh presence.
    func clear() {
        do {
            try store.clear()
        } catch {
            print("[FitLog] ⚠️ Agent key clear failed (Keychain status withheld)")
            ErrorReporter.shared.report("Couldn't clear the key — please try again")
        }
        isPresent = store.hasKey()
    }

    /// Re-read presence (e.g. on section appear).
    func refresh() { isPresent = store.hasKey() }
}

/// The API Key group's models: one `AgentKeyDebugModel` per key block, each over its own provider's store, so a save
/// or clear in one block never reaches the other's Keychain item. Tests inject spy stores through `storeFor`.
@MainActor
final class AgentKeyGroupModel: ObservableObject {
    private let openAIModel: AgentKeyDebugModel
    private let anthropicModel: AgentKeyDebugModel

    init(storeFor: (AgentKeyBlock) -> AgentKeyStore = { $0.keychainStore }) {
        openAIModel = AgentKeyDebugModel(store: storeFor(AgentKeyBlock(provider: .openAI)))
        anthropicModel = AgentKeyDebugModel(store: storeFor(AgentKeyBlock(provider: .anthropic)))
    }

    /// The model of `provider`'s block.
    func model(for provider: AIProvider) -> AgentKeyDebugModel {
        switch provider {
        case .openAI: return openAIModel
        case .anthropic: return anthropicModel
        }
    }
}
#endif
