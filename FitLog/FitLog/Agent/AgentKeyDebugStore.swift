#if DEBUG
import Foundation
import Security

/// DEBUG-ONLY writing of the agent API key into the Keychain (Phase 5.1 Build H). The whole file is
/// wrapped in `#if DEBUG`, so NONE of this can compile into a release build — the shipping key path is
/// a server proxy (App Attest), a later phase. It writes the SAME generic-password item that
/// `KeychainKeyProvider` reads (identifiers from `AgentKeychain`, the single source of truth), so a
/// saved key is exactly the key the agent reads.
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

/// The real Keychain-backed store. Writes/deletes the generic-password item `KeychainKeyProvider` reads.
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
#endif
