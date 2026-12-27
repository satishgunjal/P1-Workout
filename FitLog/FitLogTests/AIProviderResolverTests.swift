import XCTest
@testable import FitLog

/// P1 — the pure resolver of the stored provider choice, and the provider catalog in `AgentConfiguration`
/// (feature "coach-claude-provider", slice 1; Claude's list per feature "coach-claude-default", slice 1:
/// `claude-sonnet-5-6` (the default), `claude-opus-5-6`, `claude-haiku-5-5`). It also proves P4's effort per
/// provider (feature "coach-claude-default", slice 2): `medium` for every Claude model, `low` for OpenAI; and P10's
/// default (slice 7): nothing stored, an unknown word and an unhonoured choice give Anthropic. Every
/// expected value is a LITERAL here, never read back from the app's own lists, so a changed list, a mispaired
/// endpoint or a wrong effort turns a test RED. No UserDefaults, no network.
@MainActor
final class AIProviderResolverTests: XCTestCase {

    private let openAIEndpoint = "https://api.openai.com/v1/responses"
    private let claudeEndpoint = "https://api.anthropic.com/v1/messages"
    private let openAIModels = ["gpt-5.6-terra"]
    private let claudeModels = ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"]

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
        XCTAssertEqual(c.reasoningEffort, "medium", message, file: file, line: line)
        XCTAssertEqual(c.endpoint.absoluteString, claudeEndpoint, message, file: file, line: line)
    }

    /// P10 (feature "coach-claude-default", slice 7): nothing stored gives the Anthropic default — Anthropic,
    /// `claude-sonnet-5-6`, `medium`, the Claude endpoint; every other field is `AgentConfiguration()`'s.
    func testNothingStored_resolvesToTheAnthropicDefault() {
        let c = resolve(nil)
        assertClaude(c, model: "claude-sonnet-5-6", "nothing stored")
        let plain = AgentConfiguration()
        XCTAssertEqual(c.promptVersion, plain.promptVersion)
        XCTAssertEqual(c.storeServerSide, plain.storeServerSide)
        XCTAssertEqual(c.historyExchangeLimit, plain.historyExchangeLimit)
        XCTAssertEqual(c.historyCharacterBudget, plain.historyCharacterBudget)
        XCTAssertEqual(c.toolResultCharacterLimit, plain.toolResultCharacterLimit)
    }

    func testStoredAnthropic_withNoModel_resolvesToSonnetAtTheClaudeEndpoint() {
        assertClaude(resolve("anthropic"), model: "claude-sonnet-5-6", "anthropic, no model")
    }

    func testStoredAnthropic_withAListedModel_resolvesToThatModel() {
        assertClaude(resolve("anthropic", anthropic: "claude-haiku-5-5"), model: "claude-haiku-5-5", "haiku")
        assertClaude(resolve("anthropic", anthropic: "claude-opus-5-6"), model: "claude-opus-5-6", "opus")
    }

    /// P10: an unknown word — `gemini`, `claude`, the empty word — gives the Anthropic default; a Claude 5.5 id in
    /// the Anthropic slot (no longer listed) still reads `claude-sonnet-5-6`.
    func testUnknownProviderWord_resolvesToAnthropic() {
        for word in ["gemini", "claude", ""] {
            assertClaude(resolve(word, anthropic: "claude-opus-5-5"), model: "claude-sonnet-5-6",
                         "word \"\(word)\"")
        }
    }

    func testStoredModelNotInTheProvidersList_resolvesToThatProvidersDefault() {
        for model in ["gpt-5.6-terra", "claude-nope", "", "claude-sonnet-5-5", "claude-opus-5-5"] {
            assertClaude(resolve("anthropic", anthropic: model), model: "claude-sonnet-5-6",
                         "anthropic + \"\(model)\"")
        }
        for model in ["claude-opus-5-5", "gpt-4"] {
            assertOpenAIDefault(resolve("openai", openAI: model), "openai + \"\(model)\"")
        }
    }

    func testModelRememberedForTheOtherProvider_isNotRead() {
        assertClaude(resolve("anthropic", openAI: "claude-haiku-5-5", anthropic: nil), model: "claude-sonnet-5-6",
                     "haiku in the OpenAI slot is not Anthropic's")
        assertOpenAIDefault(resolve("openai", anthropic: "claude-opus-5-6"),
                            "opus in the Anthropic slot is not OpenAI's")
    }

    /// P10: with "honour the stored choice" set to no, the ANTHROPIC default is returned whatever is stored — the
    /// word `openai` with `gpt-5.6-terra` included. (The name is kept from before the default changed.)
    func testHonourStoredChoiceNo_returnsTheOpenAIDefault_whateverIsStored() {
        assertClaude(resolve("anthropic", anthropic: "claude-opus-5-6", honour: false), model: "claude-sonnet-5-6",
                     "anthropic + opus")
        assertClaude(resolve("anthropic", honour: false), model: "claude-sonnet-5-6", "anthropic, no model")
        assertClaude(resolve("gemini", openAI: "garbage", anthropic: "garbage", honour: false),
                     model: "claude-sonnet-5-6", "gemini + garbage")
        assertClaude(resolve("openai", openAI: "gpt-5.6-terra", honour: false), model: "claude-sonnet-5-6",
                     "openai + gpt-5.6-terra")
        let honoured = resolve("anthropic", anthropic: "claude-opus-5-6", honour: true)
        XCTAssertEqual(honoured.provider, .anthropic)
        XCTAssertEqual(honoured.modelId, "claude-opus-5-6")
        assertOpenAIDefault(resolve("openai", openAI: "gpt-5.6-terra", honour: true), "honoured openai")
    }

    func testProviderModelAndEndpointAlwaysBelongTogether() {
        let words: [String?] = [nil, "openai", "anthropic", "gemini"]
        let slots: [String?] = [nil, "gpt-5.6-terra", "claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5",
                                "claude-sonnet-5-5", "claude-opus-5-5", "x"]
        var checked = 0
        for word in words {
            for openAISlot in slots {
                for anthropicSlot in slots {
                    for honour in [true, false] {
                        let c = resolve(word, openAI: openAISlot, anthropic: anthropicSlot, honour: honour)
                        let label = "word \(word ?? "nil"), OpenAI slot \(openAISlot ?? "nil"), "
                            + "Anthropic slot \(anthropicSlot ?? "nil"), honour \(honour)"
                        switch c.provider {
                        case .openAI:
                            XCTAssertEqual(c.reasoningEffort, "low", label)
                            XCTAssertEqual(c.endpoint.absoluteString, openAIEndpoint, label)
                            XCTAssertTrue(openAIModels.contains(c.modelId), label)
                        case .anthropic:
                            XCTAssertEqual(c.reasoningEffort, "medium", label)
                            XCTAssertEqual(c.endpoint.absoluteString, claudeEndpoint, label)
                            XCTAssertTrue(claudeModels.contains(c.modelId), label)
                        }
                        // The exact expectation, from the literal lists above: honour false is always the
                        // Anthropic default; only an honoured `openai` gives OpenAI; nil, `anthropic` and an
                        // unknown word give Anthropic with the Anthropic slot's model if listed.
                        if !honour {
                            XCTAssertEqual(c.provider, .anthropic, label)
                            XCTAssertEqual(c.modelId, "claude-sonnet-5-6", label)
                        } else if word == "openai" {
                            XCTAssertEqual(c.provider, .openAI, label)
                            XCTAssertEqual(c.modelId, "gpt-5.6-terra", label)
                        } else {
                            let expected = anthropicSlot.flatMap { claudeModels.contains($0) ? $0 : nil }
                                ?? "claude-sonnet-5-6"
                            XCTAssertEqual(c.provider, .anthropic, label)
                            XCTAssertEqual(c.modelId, expected, label)
                        }
                        checked += 1
                    }
                }
            }
        }
        XCTAssertEqual(checked, 4 * 8 * 8 * 2)
    }

    func testCatalog_providersModelsDefaultsEndpointsAndVersion() {
        XCTAssertEqual(AIProvider.allCases, [.openAI, .anthropic])
        XCTAssertEqual(AIProvider.openAI.rawValue, "openai")
        XCTAssertEqual(AIProvider.anthropic.rawValue, "anthropic")
        XCTAssertEqual(AIProvider.openAI.displayName, "OpenAI")
        XCTAssertEqual(AIProvider.anthropic.displayName, "Anthropic")
        XCTAssertEqual(AIProvider.openAI.modelIds, ["gpt-5.6-terra"])
        XCTAssertEqual(AIProvider.anthropic.modelIds, ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"])
        XCTAssertEqual(AIProvider.openAI.defaultModelId, "gpt-5.6-terra")
        XCTAssertEqual(AIProvider.anthropic.defaultModelId, "claude-sonnet-5-6")
        XCTAssertEqual(AIProvider.openAI.endpoint.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(AIProvider.anthropic.endpoint.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(AgentConfiguration.anthropicVersion, "2026-10-21")
        XCTAssertEqual(AgentConfiguration().provider, .openAI)
    }

    /// P10: the app's default provider is Anthropic. The stored word is matched EXACTLY: only `openai` reads OpenAI
    /// (so "OpenAI" in capitals does not), only `anthropic` reads Anthropic, and every other word — nil, empty,
    /// `gemini`, `claude` — reads the default; a stored, honoured `openai` still resolves to OpenAI's configuration.
    func testAppDefault_isAnthropic_storedOpenAIStillReadsOpenAI() {
        XCTAssertEqual(AIProvider.appDefault, .anthropic)
        let anthropicWords: [String?] = [nil, "", "gemini", "claude", "OpenAI", "anthropic"]
        for word in anthropicWords {
            XCTAssertEqual(AIProviderResolver.provider(storedWord: word), .anthropic, "word \(word ?? "nil")")
        }
        XCTAssertEqual(AIProviderResolver.provider(storedWord: "openai"), .openAI)
        let c = resolve("openai", honour: true)
        XCTAssertEqual(c.provider, .openAI)
        XCTAssertEqual(c.modelId, "gpt-5.6-terra")
        XCTAssertEqual(c.reasoningEffort, "low")
        XCTAssertEqual(c.endpoint.absoluteString, "https://api.openai.com/v1/responses")
    }

    /// P1 (feature "coach-claude-default"): `standard(for: .anthropic, modelId:)` reads an unlisted or nil id —
    /// the two 5.5 models that left the menu, the other provider's id — as `claude-sonnet-5-6`, keeps each of the
    /// three listed ids, and pairs each with the Claude endpoint; a stored Anthropic slot holding a 5.5 id reads
    /// `claude-sonnet-5-6` through the pure resolver. Every expected value is a literal.
    func testStandardForAnthropic_unlistedIdsReadSonnet56_listedIdsAreKept() {
        let unlisted: [String?] = [nil, "claude-sonnet-5-5", "claude-opus-5-5", "gpt-5.6-terra"]
        for m in unlisted {
            let c = AgentConfiguration.standard(for: .anthropic, modelId: m)
            let label = "standard(for: .anthropic, modelId: \(m ?? "nil"))"
            XCTAssertEqual(c.provider, .anthropic, label)
            XCTAssertEqual(c.modelId, "claude-sonnet-5-6", label)
            XCTAssertEqual(c.endpoint.absoluteString, "https://api.anthropic.com/v1/messages", label)
        }
        for m in ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"] {
            let c = AgentConfiguration.standard(for: .anthropic, modelId: m)
            let label = "standard(for: .anthropic, modelId: \(m))"
            XCTAssertEqual(c.provider, .anthropic, label)
            XCTAssertEqual(c.modelId, m, label)
            XCTAssertEqual(c.endpoint.absoluteString, "https://api.anthropic.com/v1/messages", label)
        }
        for stored in ["claude-sonnet-5-5", "claude-opus-5-5"] {
            let c = AIProviderResolver.configuration(
                stored: AIProviderStoredChoice(providerWord: "anthropic", openAIModel: nil, anthropicModel: stored),
                honourStoredChoice: true)
            XCTAssertEqual(c.provider, .anthropic, "stored Anthropic slot \(stored)")
            XCTAssertEqual(c.modelId, "claude-sonnet-5-6", "stored Anthropic slot \(stored)")
            XCTAssertEqual(c.endpoint.absoluteString, "https://api.anthropic.com/v1/messages",
                           "stored Anthropic slot \(stored)")
        }
    }

    /// P4 (feature "coach-claude-default", slice 2): the effort is per provider — `medium` for Anthropic with each of
    /// its three listed models and with nil, `low` for OpenAI. Every expected value is a literal.
    func testStandard_effortIsMediumForEveryClaudeModel_lowForOpenAI() {
        XCTAssertEqual(AIProvider.anthropic.reasoningEffort, "medium")
        XCTAssertEqual(AIProvider.openAI.reasoningEffort, "low")
        let claude: [String?] = [nil, "claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"]
        for m in claude {
            XCTAssertEqual(AgentConfiguration.standard(for: .anthropic, modelId: m).reasoningEffort, "medium",
                           "standard(for: .anthropic, modelId: \(m ?? "nil"))")
        }
        let openAI: [String?] = [nil, "gpt-5.6-terra"]
        for m in openAI {
            XCTAssertEqual(AgentConfiguration.standard(for: .openAI, modelId: m).reasoningEffort, "low",
                           "standard(for: .openAI, modelId: \(m ?? "nil"))")
        }
    }
}
