import XCTest
@testable import FitLog

/// Phase 5.1 Build H — debug agent key entry. These cover the parts that do NOT need a real Keychain:
/// that save/clear route through the store, and that NO exposed string ever contains the key value.
/// (The whole feature is `#if DEBUG`; the test target builds Debug, so the symbols are visible.)
/// Real Keychain behaviour — that a key actually persists and survives a restart — is a device-tier
/// sign-off item, not something the simulator proves reliably; it is flagged in the handback, not
/// asserted here.
@MainActor
final class AgentKeyDebugStoreTests: XCTestCase {

    /// A spy store — records calls, never touches the Keychain.
    private final class SpyStore: AgentKeyStore {
        private(set) var saved: [String] = []
        private(set) var clears = 0
        var present = false
        var saveError: Error?

        func hasKey() -> Bool { present }
        func save(_ key: String) throws {
            saved.append(key)
            if let saveError { throw saveError }
            present = true
        }
        func clear() throws { clears += 1; present = false }
    }

    // MARK: - Save routes through the store

    func testSave_callsStore_andReflectsPresence() {
        let spy = SpyStore()
        let model = AgentKeyDebugModel(store: spy)
        XCTAssertFalse(model.isPresent)

        model.save("sk-TESTKEY-123")

        XCTAssertEqual(spy.saved, ["sk-TESTKEY-123"], "save routes the value through to the store")
        XCTAssertTrue(model.isPresent, "presence reflects the store after save")
    }

    func testSave_trimsWhitespace_andIgnoresEmpty() {
        let spy = SpyStore()
        let model = AgentKeyDebugModel(store: spy)

        model.save("   ")                      // whitespace-only → no-op
        XCTAssertEqual(spy.saved, [], "empty/whitespace is not saved")

        model.save("  sk-PADDED  ")            // trimmed before saving
        XCTAssertEqual(spy.saved, ["sk-PADDED"])
    }

    // MARK: - Clear routes through the store

    func testClear_callsStore_andReflectsPresence() {
        let spy = SpyStore()
        spy.present = true
        let model = AgentKeyDebugModel(store: spy)
        XCTAssertTrue(model.isPresent)

        model.clear()

        XCTAssertEqual(spy.clears, 1, "clear routes through to the store")
        XCTAssertFalse(model.isPresent)
    }

    // MARK: - A save failure does not crash and does not leak the key

    func testSaveError_doesNotCrash_andDoesNotExposeKey() {
        let spy = SpyStore()
        struct Boom: Error {}
        spy.saveError = Boom()
        let model = AgentKeyDebugModel(store: spy)

        model.save("sk-SECRET-XYZ")

        XCTAssertFalse(model.isPresent, "presence still reflects the store (save failed)")
        XCTAssertFalse(model.statusText.contains("sk-SECRET-XYZ"), "the key never appears in the status line")
    }

    // MARK: - No exposed string ever contains the key value

    func testStatusText_neverContainsKey_presentOrAbsent() {
        let spy = SpyStore()
        let model = AgentKeyDebugModel(store: spy)
        let secret = "sk-DO-NOT-RENDER-0000"

        XCTAssertFalse(model.statusText.contains(secret))   // absent
        model.save(secret)
        XCTAssertFalse(model.statusText.contains(secret), "present status shows no key material")
        // The only key-shaped surface the model exposes is a Bool + a fixed status string.
        XCTAssertEqual(model.statusText, "API key stored on this device")
    }

    // MARK: - The reader and the debug writer target the SAME Keychain item

    func testWriterAndReaderShareIdentifiers() {
        // If these ever diverge, a saved key would not be the key the agent reads.
        XCTAssertEqual(AgentKeychain.service, "com.satish.FitLog.agent")
        XCTAssertEqual(AgentKeychain.account, "openai-api-key")
        let reader = KeychainKeyProvider()
        XCTAssertEqual(reader.service, AgentKeychain.service)
        XCTAssertEqual(reader.account, AgentKeychain.account)
        let writer = KeychainAgentKeyStore()
        XCTAssertEqual(writer.service, AgentKeychain.service)
        XCTAssertEqual(writer.account, AgentKeychain.account)
    }
}
