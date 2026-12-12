import XCTest
@testable import FitLog

/// P1 — the pure resolver of the stored provider choice, and the provider catalog in `AgentConfiguration`
/// (feature "coach-claude-provider", slice 1). Every expected value is a LITERAL here, never read back from the
/// app's own lists, so a changed list or a mispaired endpoint turns a test RED. No UserDefaults, no network.
@MainActor
final class AIProviderResolverTests: XCTestCase {

    private let openAIEndpoint = "https://api.openai.com/v1/responses"
    private let claudeEndpoint = "https://api.anthropic.com/v1/messages"
    private let openAIModels = ["gpt-5.6-terra"]
    private let claudeModels = ["claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-5-5"]

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func resolve(_ word: String?, openAI: String? = nil, anthropic: String? = nil,
                         honour: Bool = true) -> AgentConfiguration {
        AIProviderResolver.configuration(
            stored: AIProviderStoredChoice(providerWord: word, openAIModel: openAI, anthropicModel: anthropic),
            honourStoredChoice: honour)
    }

    private func assertOpenAIDefault(_ c: AgentConfiguration, _ message: String,
                                     file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(c.provider, .openAI, message, file: file, line: line)
        XCTAssertEqual(c.modelId, "gpt-5.6-terra", message, file: file, line: line)
        XCTAssertEqual(c.reasoningEffort, "low", message, file: file, line: line)
        XCTAssertEqual(c.endpoint.absoluteString, openAIEndpoint, message, file: file, line: line)
    }

    private func assertClaude(_ c: AgentConfiguration, model: String, _ message: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(c.provider, .anthropic, message, file: file, line: line)
        XCTAssertEqual(c.modelId, model, message, file: file, line: line)
        XCTAssertEqual(c.reasoningEffort, "low", message, file: file, line: line)
        XCTAssertEqual(c.endpoint.absoluteString, claudeEndpoint, message, file: file, line: line)
    }

    func testNothingStored_resolvesToTheOpenAIDefault() {
        let c = resolve(nil)
        assertOpenAIDefault(c, "nothing stored")
        let plain = AgentConfiguration()
        XCTAssertEqual(c.promptVersion, plain.promptVersion)
        XCTAssertEqual(c.storeServerSide, plain.storeServerSide)
        XCTAssertEqual(c.historyExchangeLimit, plain.historyExchangeLimit)
        XCTAssertEqual(c.historyCharacterBudget, plain.historyCharacterBudget)
        XCTAssertEqual(c.toolResultCharacterLimit, plain.toolResultCharacterLimit)
    }

    func testStoredAnthropic_withNoModel_resolvesToSonnetAtTheClaudeEndpoint() {
        assertClaude(resolve("anthropic"), model: "claude-sonnet-5-5", "anthropic, no model")
    }

    func testStoredAnthropic_withAListedModel_resolvesToThatModel() {
        assertClaude(resolve("anthropic", anthropic: "claude-haiku-5-5"), model: "claude-haiku-5-5", "haiku")
        assertClaude(resolve("anthropic", anthropic: "claude-opus-5-5"), model: "claude-opus-5-5", "opus")
    }

    func testUnknownProviderWord_resolvesToOpenAI() {
        for word in ["gemini", "claude", ""] {
            assertOpenAIDefault(resolve(word, anthropic: "claude-opus-5-5"), "word \"\(word)\"")
        }
    }

    func testStoredModelNotInTheProvidersList_resolvesToThatProvidersDefault() {
        for model in ["gpt-5.6-terra", "claude-nope", ""] {
            assertClaude(resolve("anthropic", anthropic: model), model: "claude-sonnet-5-5",
                         "anthropic + \"\(model)\"")
        }
        for model in ["claude-opus-5-5", "gpt-4"] {
            assertOpenAIDefault(resolve("openai", openAI: model), "openai + \"\(model)\"")
        }
    }

    func testModelRememberedForTheOtherProvider_isNotRead() {
        assertClaude(resolve("anthropic", openAI: "claude-haiku-5-5", anthropic: nil), model: "claude-sonnet-5-5",
                     "haiku in the OpenAI slot is not Anthropic's")
        assertOpenAIDefault(resolve("openai", anthropic: "claude-opus-5-5"),
                            "opus in the Anthropic slot is not OpenAI's")
    }

    func testHonourStoredChoiceNo_returnsTheOpenAIDefault_whateverIsStored() {
        assertOpenAIDefault(resolve("anthropic", anthropic: "claude-opus-5-5", honour: false), "anthropic + opus")
        assertOpenAIDefault(resolve("anthropic", honour: false), "anthropic, no model")
        assertOpenAIDefault(resolve("gemini", openAI: "garbage", anthropic: "garbage", honour: false),
                            "gemini + garbage")
        let honoured = resolve("anthropic", anthropic: "claude-opus-5-5", honour: true)
        XCTAssertEqual(honoured.provider, .anthropic)
        XCTAssertEqual(honoured.modelId, "claude-opus-5-5")
    }

    func testProviderModelAndEndpointAlwaysBelongTogether() {
        let words: [String?] = [nil, "openai", "anthropic", "gemini"]
        let slots: [String?] = [nil, "gpt-5.6-terra", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-5-5", "x"]
        var checked = 0
        for word in words {
            for openAISlot in slots {
                for anthropicSlot in slots {
                    for honour in [true, false] {
                        let c = resolve(word, openAI: openAISlot, anthropic: anthropicSlot, honour: honour)
                        let label = "word \(word ?? "nil"), OpenAI slot \(openAISlot ?? "nil"), "
                            + "Anthropic slot \(anthropicSlot ?? "nil"), honour \(honour)"
                        XCTAssertEqual(c.reasoningEffort, "low", label)
                        switch c.provider {
                        case .openAI:
                            XCTAssertEqual(c.endpoint.absoluteString, openAIEndpoint, label)
                            XCTAssertTrue(openAIModels.contains(c.modelId), label)
                        case .anthropic:
                            XCTAssertEqual(c.endpoint.absoluteString, claudeEndpoint, label)
                            XCTAssertTrue(claudeModels.contains(c.modelId), label)
                        }
                        if !honour { XCTAssertEqual(c.provider, .openAI, label) }
                        // The exact expectation, from the literal lists above.
                        if honour && word == "anthropic" {
                            let expected = anthropicSlot.flatMap { claudeModels.contains($0) ? $0 : nil }
                                ?? "claude-sonnet-5-5"
                            XCTAssertEqual(c.provider, .anthropic, label)
                            XCTAssertEqual(c.modelId, expected, label)
                        } else {
                            XCTAssertEqual(c.provider, .openAI, label)
                            XCTAssertEqual(c.modelId, "gpt-5.6-terra", label)
                        }
                        checked += 1
                    }
                }
            }
        }
        XCTAssertEqual(checked, 4 * 6 * 6 * 2)
    }

    func testCatalog_providersModelsDefaultsEndpointsAndVersion() {
        XCTAssertEqual(AIProvider.allCases, [.openAI, .anthropic])
        XCTAssertEqual(AIProvider.openAI.rawValue, "openai")
        XCTAssertEqual(AIProvider.anthropic.rawValue, "anthropic")
        XCTAssertEqual(AIProvider.openAI.displayName, "OpenAI")
        XCTAssertEqual(AIProvider.anthropic.displayName, "Anthropic")
        XCTAssertEqual(AIProvider.openAI.modelIds, ["gpt-5.6-terra"])
        XCTAssertEqual(AIProvider.anthropic.modelIds, ["claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-5-5"])
        XCTAssertEqual(AIProvider.openAI.defaultModelId, "gpt-5.6-terra")
        XCTAssertEqual(AIProvider.anthropic.defaultModelId, "claude-sonnet-5-5")
        XCTAssertEqual(AIProvider.openAI.endpoint.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(AIProvider.anthropic.endpoint.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(AgentConfiguration.anthropicVersion, "2026-10-21")
        XCTAssertEqual(AgentConfiguration().provider, .openAI)
    }
}
