import XCTest
@testable import FitLog

/// P5 and P6 — the Anthropic key slot (feature "coach-claude-provider", slice 3, decisions 8, 9 and 10).
///
/// P5: one Keychain service, one account per provider (`AgentKeychain.account(for:)`), the reader and the DEBUG writer
/// built for a provider both naming that provider's account, and `-uitestClearAgentKey`'s `clearAllStoredKeys` clearing
/// every block's store once. P6: the API Key group's two blocks — their order, labels, placeholders and identifiers —
/// and that a save or clear in one block reaches only that block's store, with the trimmed value, while no status line
/// ever holds the value.
///
/// NEVER touches the real Keychain: every store that is saved to, cleared or asked for presence is a spy; real
/// structs are only built to read their `service` and `account`.
@MainActor
final class AIProviderKeyTests: XCTestCase {

    private let anthropicFake = "fake-anthropic-unit-key-DO-NOT-USE"
    private let openAIFake = "fake-openai-unit-key-DO-NOT-USE"
    private let service = "com.satish.FitLog.agent"
    private let storedText = "API key stored on this device"
    private let emptyText = "No API key stored"

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    /// A spy store — records calls, never touches the Keychain.
    private final class SpyStore: AgentKeyStore {
        private(set) var saved: [String] = []
        private(set) var clears = 0
        var present = false

        func hasKey() -> Bool { present }
        func save(_ key: String) throws {
            saved.append(key)
            present = true
        }
        func clear() throws { clears += 1; present = false }
    }

    /// One spy per provider, each starting `present`.
    private func makeSpies(present: Bool) -> [AIProvider: SpyStore] {
        var spies: [AIProvider: SpyStore] = [:]
        for provider in AIProvider.allCases {
            let spy = SpyStore()
            spy.present = present
            spies[provider] = spy
        }
        return spies
    }

    /// A group model over `spies`; fails the test if a block asks for a provider with no spy.
    private func makeGroup(_ spies: [AIProvider: SpyStore]) -> AgentKeyGroupModel {
        AgentKeyGroupModel(storeFor: { block in
            guard let spy = spies[block.provider] else {
                XCTFail("no spy for \(block.provider)")
                return SpyStore()
            }
            return spy
        })
    }

    // MARK: - P5: the accounts

    func testAccountMapping_oneAccountPerProvider_underTheOneService() {
        XCTAssertEqual(AgentKeychain.account(for: .openAI), "openai-api-key")
        XCTAssertEqual(AgentKeychain.account(for: .anthropic), "anthropic-api-key")
        XCTAssertEqual(AgentKeychain.service, "com.satish.FitLog.agent")
        XCTAssertEqual(AgentKeychain.account, AgentKeychain.account(for: .openAI),
                       "the no-argument default is OpenAI's account")
    }

    func testAccountMapping_everyProviderHasItsOwnAccount() {
        let accounts = Set(AIProvider.allCases.map { AgentKeychain.account(for: $0) })
        XCTAssertEqual(accounts.count, AIProvider.allCases.count, "no two providers share an account — got \(accounts)")
    }

    func testReaderAndWriterForAnthropic_bothCarryTheAnthropicAccount() {
        let reader = KeychainKeyProvider(provider: .anthropic)
        let writer = KeychainAgentKeyStore(provider: .anthropic)
        XCTAssertEqual(reader.account, "anthropic-api-key")
        XCTAssertEqual(writer.account, "anthropic-api-key")
        XCTAssertEqual(reader.service, service)
        XCTAssertEqual(writer.service, service)
        XCTAssertEqual(reader.account, writer.account, "a saved Anthropic key is the key the reader reads")
    }

    func testReaderAndWriterForOpenAI_matchTheNoArgumentDefaults() {
        let reader = KeychainKeyProvider(provider: .openAI)
        let writer = KeychainAgentKeyStore(provider: .openAI)
        let defaultReader = KeychainKeyProvider()
        let defaultWriter = KeychainAgentKeyStore()
        XCTAssertEqual(reader.account, "openai-api-key")
        XCTAssertEqual(writer.account, "openai-api-key")
        XCTAssertEqual(reader.account, defaultReader.account)
        XCTAssertEqual(reader.service, defaultReader.service)
        XCTAssertEqual(writer.account, defaultWriter.account)
        XCTAssertEqual(writer.service, defaultWriter.service)
        XCTAssertEqual(reader.service, service)
        XCTAssertEqual(writer.service, service)
    }

    func testClearAllStoredKeys_clearsEachBlocksStoreOnce() {
        let spies = makeSpies(present: true)
        var asked: [AIProvider] = []
        AgentKeyBlock.clearAllStoredKeys(storeFor: { block in
            asked.append(block.provider)
            guard let spy = spies[block.provider] else {
                XCTFail("no spy for \(block.provider)")
                return SpyStore()
            }
            return spy
        })
        for provider in AIProvider.allCases {
            XCTAssertEqual(spies[provider]?.clears, 1, "\(provider)'s store is cleared once")
            XCTAssertEqual(spies[provider]?.saved, [], "\(provider)'s store is never saved to")
        }
        XCTAssertEqual(asked, [.openAI, .anthropic], "each block's store is asked for once, in order")
    }

    func testBlockKeychainStores_areEachProvidersOwnAccount() {
        XCTAssertEqual(AgentKeyBlock.all.map { $0.keychainStore.account }, ["openai-api-key", "anthropic-api-key"])
        XCTAssertEqual(AgentKeyBlock.all.map { $0.keychainStore.service }, [service, service])
    }

    // MARK: - P6: the blocks

    func testBlocks_orderLabelsPlaceholdersAndIdentifiers() {
        let all = AgentKeyBlock.all
        XCTAssertEqual(all.map(\.provider), [.openAI, .anthropic])
        XCTAssertEqual(all.map(\.label), ["OpenAI", "Anthropic"])
        XCTAssertEqual(all.map(\.placeholder), ["Paste OpenAI API key", "Paste Anthropic API key"])
        XCTAssertEqual(all.map(\.statusID), ["agentKeyStatus", "anthropicKeyStatus"])
        XCTAssertEqual(all.map(\.fieldID), ["agentKeyField", "anthropicKeyField"])
        XCTAssertEqual(all.map(\.saveID), ["agentKeySave", "anthropicKeySave"])
        XCTAssertEqual(all.map(\.clearID), ["agentKeyClear", "anthropicKeyClear"])
        XCTAssertEqual(all.map(\.labelID), ["agentKeyLabel", "anthropicKeyLabel"])
    }

    func testSaveInAnthropicBlock_callsOnlyTheAnthropicStore_withTheTrimmedValue() {
        let spies = makeSpies(present: false)
        let group = makeGroup(spies)

        group.model(for: .anthropic).save("  \(anthropicFake) \n")

        XCTAssertEqual(spies[.anthropic]?.saved, [anthropicFake], "the Anthropic store gets the trimmed value")
        XCTAssertEqual(spies[.openAI]?.saved, [], "the OpenAI store is never saved to")
        XCTAssertEqual(spies[.openAI]?.clears, 0, "the OpenAI store is never cleared")
        XCTAssertEqual(group.model(for: .anthropic).statusText, storedText)
        XCTAssertEqual(group.model(for: .openAI).statusText, emptyText)
    }

    func testSaveInOpenAIBlock_callsOnlyTheOpenAIStore_withTheTrimmedValue() {
        let spies = makeSpies(present: false)
        let group = makeGroup(spies)

        group.model(for: .openAI).save("  \(openAIFake) \n")

        XCTAssertEqual(spies[.openAI]?.saved, [openAIFake], "the OpenAI store gets the trimmed value")
        XCTAssertEqual(spies[.anthropic]?.saved, [], "the Anthropic store is never saved to")
        XCTAssertEqual(spies[.anthropic]?.clears, 0, "the Anthropic store is never cleared")
        XCTAssertEqual(group.model(for: .openAI).statusText, storedText)
        XCTAssertEqual(group.model(for: .anthropic).statusText, emptyText)
    }

    func testClearInOneBlock_callsOnlyThatBlocksStore() {
        let spies = makeSpies(present: true)
        let group = makeGroup(spies)

        group.model(for: .anthropic).clear()
        XCTAssertEqual(spies[.anthropic]?.clears, 1, "the Anthropic store is cleared")
        XCTAssertEqual(spies[.openAI]?.clears, 0, "the OpenAI store is not cleared")
        XCTAssertEqual(group.model(for: .anthropic).statusText, emptyText)
        XCTAssertEqual(group.model(for: .openAI).statusText, storedText, "OpenAI's key is still stored")

        group.model(for: .openAI).clear()
        XCTAssertEqual(spies[.openAI]?.clears, 1, "the OpenAI store is cleared once")
        XCTAssertEqual(spies[.anthropic]?.clears, 1, "the Anthropic store's count stays 1")
        XCTAssertEqual(group.model(for: .openAI).statusText, emptyText)
        XCTAssertEqual(spies[.openAI]?.saved, [], "no clear saves anything")
        XCTAssertEqual(spies[.anthropic]?.saved, [], "no clear saves anything")
    }

    func testStatusLines_neverContainTheValue() {
        let spies = makeSpies(present: false)
        let group = makeGroup(spies)
        func check(_ moment: String, file: StaticString = #filePath, line: UInt = #line) {
            for provider in AIProvider.allCases {
                let status = group.model(for: provider).statusText
                for value in [anthropicFake, openAIFake] {
                    XCTAssertFalse(status.contains(value), "\(moment): \(provider)'s status holds no key",
                                   file: file, line: line)
                }
                XCTAssertTrue([storedText, emptyText].contains(status),
                              "\(moment): \(provider)'s status is a fixed text — got '\(status)'", file: file, line: line)
            }
        }

        check("empty")
        group.model(for: .anthropic).save(anthropicFake)
        group.model(for: .openAI).save(openAIFake)
        check("after save")
        XCTAssertEqual(group.model(for: .anthropic).statusText, storedText)
        XCTAssertEqual(group.model(for: .openAI).statusText, storedText)
        group.model(for: .anthropic).clear()
        group.model(for: .openAI).clear()
        check("after clear")
        XCTAssertEqual(group.model(for: .anthropic).statusText, emptyText)
        XCTAssertEqual(group.model(for: .openAI).statusText, emptyText)
    }
}
