import XCTest
@testable import FitLog

/// P2 — the stored provider choice (feature "coach-claude-provider", slice 1, decisions 3 and 5): one remembered
/// model per provider, the choice kept across two stores over the same suite, only the three keys written, raw values
/// read through the rules, and which store the app uses in which build and test run. Every store here is over its own
/// `UserDefaults(suiteName: "AIProviderChoiceStoreTests.<UUID>")`, removed at teardown — never `.standard`. The live
/// source is only read, never changed.
@MainActor
final class AIProviderChoiceStoreTests: XCTestCase {

    private let claudeEndpoint = "https://api.anthropic.com/v1/messages"
    private let openAIEndpoint = "https://api.openai.com/v1/responses"

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    /// A fresh suite of this test's own; its persistent domain is removed at teardown.
    private func makeSuite() -> (name: String, defaults: UserDefaults) {
        let name = "AIProviderChoiceStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return (name, defaults)
    }

    private func assertReads(_ store: AIProviderChoiceStore, provider: AIProvider, openAI: String, anthropic: String,
                             _ step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(store.provider, provider, "\(step): provider", file: file, line: line)
        XCTAssertEqual(store.modelId(for: .openAI), openAI, "\(step): OpenAI's model", file: file, line: line)
        XCTAssertEqual(store.modelId(for: .anthropic), anthropic, "\(step): Anthropic's model", file: file, line: line)
    }

    /// Anthropic, then opus, then OpenAI, then Anthropic again — asserting every step. A fresh store reads the app's
    /// default, Anthropic (feature "coach-claude-default", slice 7).
    private func runTheSequence(on store: AIProviderChoiceStore,
                                file: StaticString = #filePath, line: UInt = #line) {
        assertReads(store, provider: .anthropic, openAI: "gpt-5.6-terra", anthropic: "claude-sonnet-5-6",
                    "fresh", file: file, line: line)
        XCTAssertNil(store.stored().providerWord, "fresh: no provider word stored", file: file, line: line)
        store.setProvider(.anthropic)
        assertReads(store, provider: .anthropic, openAI: "gpt-5.6-terra", anthropic: "claude-sonnet-5-6",
                    "Anthropic chosen", file: file, line: line)
        store.setModelId("claude-opus-5-6", for: .anthropic)
        assertReads(store, provider: .anthropic, openAI: "gpt-5.6-terra", anthropic: "claude-opus-5-6",
                    "opus chosen", file: file, line: line)
        store.setProvider(.openAI)
        assertReads(store, provider: .openAI, openAI: "gpt-5.6-terra", anthropic: "claude-opus-5-6",
                    "OpenAI chosen", file: file, line: line)
        store.setProvider(.anthropic)
        assertReads(store, provider: .anthropic, openAI: "gpt-5.6-terra", anthropic: "claude-opus-5-6",
                    "Anthropic chosen again", file: file, line: line)
    }

    func testChoosingAnthropicOpusOpenAIAnthropic_remembersOneModelPerProvider() {
        let store = UserDefaultsAIProviderChoiceStore(defaults: makeSuite().defaults)
        runTheSequence(on: store)
        let c = AIProviderResolver.configuration(stored: store.stored(), honourStoredChoice: true)
        XCTAssertEqual(c.provider, .anthropic)
        XCTAssertEqual(c.modelId, "claude-opus-5-6")
        XCTAssertEqual(c.endpoint.absoluteString, claudeEndpoint)
    }

    func testSecondStoreOverTheSameSuite_readsTheSameChoice() {
        let suite = makeSuite()
        let a = UserDefaultsAIProviderChoiceStore(defaults: suite.defaults)
        runTheSequence(on: a)
        guard let second = UserDefaults(suiteName: suite.name) else { return XCTFail("could not reopen the suite") }
        let b = UserDefaultsAIProviderChoiceStore(defaults: second)
        assertReads(b, provider: .anthropic, openAI: "gpt-5.6-terra", anthropic: "claude-opus-5-6", "store B")
        XCTAssertEqual(b.stored(), a.stored())
    }

    func testOnlyTheThreeKeysAreWritten() {
        XCTAssertEqual(UserDefaultsKeys.agentProvider, "agentProvider")
        XCTAssertEqual(UserDefaultsKeys.agentModelOpenAI, "agentModelOpenAI")
        XCTAssertEqual(UserDefaultsKeys.agentModelAnthropic, "agentModelAnthropic")

        let suite = makeSuite()
        let store = UserDefaultsAIProviderChoiceStore(defaults: suite.defaults)
        _ = store.provider
        _ = store.modelId(for: .openAI)
        _ = store.modelId(for: .anthropic)
        _ = store.stored()
        XCTAssertTrue(suite.defaults.persistentDomain(forName: suite.name)?.isEmpty ?? true,
                      "a read writes nothing")
        XCTAssertEqual(store.provider, .anthropic, "a fresh store reads Anthropic")
        XCTAssertEqual(store.modelId(for: .anthropic), "claude-sonnet-5-6", "a fresh store reads claude-sonnet-5-6")

        runTheSequence(on: store)
        store.setModelId("gpt-5.6-terra", for: .openAI)
        let domain = suite.defaults.persistentDomain(forName: suite.name) ?? [:]
        XCTAssertEqual(Set(domain.keys), ["agentProvider", "agentModelOpenAI", "agentModelAnthropic"])
        XCTAssertEqual(domain["agentProvider"] as? String, "anthropic")
        XCTAssertEqual(domain["agentModelOpenAI"] as? String, "gpt-5.6-terra")
        XCTAssertEqual(domain["agentModelAnthropic"] as? String, "claude-opus-5-6")
    }

    func testRawStoredValues_readThroughTheRules() {
        let unknown = makeSuite().defaults
        unknown.set("gemini", forKey: "agentProvider")
        XCTAssertEqual(UserDefaultsAIProviderChoiceStore(defaults: unknown).provider, .anthropic,
                       "an unknown word reads as the app's default, Anthropic")

        let openAI = makeSuite().defaults
        openAI.set("openai", forKey: "agentProvider")
        XCTAssertEqual(UserDefaultsAIProviderChoiceStore(defaults: openAI).provider, .openAI)

        let wrongModel = makeSuite().defaults
        wrongModel.set("anthropic", forKey: "agentProvider")
        wrongModel.set("gpt-5.6-terra", forKey: "agentModelAnthropic")
        let store = UserDefaultsAIProviderChoiceStore(defaults: wrongModel)
        XCTAssertEqual(store.provider, .anthropic)
        XCTAssertEqual(store.modelId(for: .anthropic), "claude-sonnet-5-6")

        let claudeInOpenAI = makeSuite().defaults
        claudeInOpenAI.set("claude-opus-5-6", forKey: "agentModelOpenAI")
        XCTAssertEqual(UserDefaultsAIProviderChoiceStore(defaults: claudeInOpenAI).modelId(for: .openAI),
                       "gpt-5.6-terra")
    }

    func testSourceMode_byBuildAndTestRun() {
        for uiTest in [false, true] {
            for unitHost in [false, true] {
                XCTAssertEqual(AIProviderChoiceSource.mode(isDebugBuild: false, isUITestLaunch: uiTest,
                                                           isUnitTestHost: unitHost),
                               .defaultOnly, "Release, UI test \(uiTest), unit host \(unitHost)")
            }
        }
        XCTAssertEqual(AIProviderChoiceSource.mode(isDebugBuild: true, isUITestLaunch: true, isUnitTestHost: false),
                       .launchMemory)
        XCTAssertEqual(AIProviderChoiceSource.mode(isDebugBuild: true, isUITestLaunch: true, isUnitTestHost: true),
                       .launchMemory)
        XCTAssertEqual(AIProviderChoiceSource.mode(isDebugBuild: true, isUITestLaunch: false, isUnitTestHost: true),
                       .defaultOnly)
        XCTAssertEqual(AIProviderChoiceSource.mode(isDebugBuild: true, isUITestLaunch: false, isUnitTestHost: false),
                       .stored)
    }

    func testInTheUnitTestHost_theLiveSourceIsNotTheRealDefaults() {
        XCTAssertFalse(AIProviderChoiceSource.live is UserDefaultsAIProviderChoiceStore,
                       "a unit-test host never reads the real UserDefaults choice")
        let c = AIProviderChoiceSource.currentConfiguration()
        XCTAssertEqual(c.provider, .anthropic)
        XCTAssertEqual(c.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(c.endpoint.absoluteString, claudeEndpoint)
    }

    /// P11 (feature "coach-claude-default", slice 7): a fresh in-memory store reads Anthropic and
    /// `claude-sonnet-5-6`, with no provider word stored.
    func testFreshInMemoryStore_readsAnthropicAndSonnet56() {
        let store = InMemoryAIProviderChoiceStore()
        XCTAssertEqual(store.provider, .anthropic)
        XCTAssertEqual(store.modelId(for: .anthropic), "claude-sonnet-5-6")
        XCTAssertNil(store.stored().providerWord)
    }
}
