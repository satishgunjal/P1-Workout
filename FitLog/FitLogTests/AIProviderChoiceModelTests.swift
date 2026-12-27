import XCTest
@testable import FitLog

/// P7 below the screen — the AI Provider group's model (feature "coach-claude-provider", slice 4, decision 7; Claude's
/// list per feature "coach-claude-default", slice 1; the default per its slice 7): a fresh model shows Anthropic and
/// its three models; picking Anthropic shows `claude-sonnet-5-6` and the three Claude ids in order
/// (`claude-sonnet-5-6`, `claude-opus-5-6`, `claude-haiku-5-5`), writing only the provider word; picking OpenAI shows
/// its one model; a model chosen for Anthropic is remembered across a switch to
/// OpenAI and back; the picks land in the injected store, so a second model over it starts where the first left off;
/// the footnote is exact. Every model here is built over an `InMemoryAIProviderChoiceStore` — never the live source,
/// never `.standard`. (The model is `#if DEBUG`; the test target builds Debug, so it is visible.)
@MainActor
final class AIProviderChoiceModelTests: XCTestCase {

    private let claudeIds = ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"]

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    /// P11 (feature "coach-claude-default", slice 7): with nothing chosen the model shows the app's default,
    /// Anthropic, with `claude-sonnet-5-6` and the three Claude ids in order; the Provider menu still lists OpenAI
    /// first.
    func testFreshModel_showsAnthropicAndItsThreeModels() {
        let model = AIProviderChoiceModel(store: InMemoryAIProviderChoiceStore())
        XCTAssertEqual(model.provider, .anthropic)
        XCTAssertEqual(model.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(model.providerOptions.map(\.displayName), ["OpenAI", "Anthropic"])
        XCTAssertEqual(model.modelOptions, ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"])
    }

    func testPickAnthropic_showsSonnet_andTheThreeClaudeIdsInOrder() {
        let store = InMemoryAIProviderChoiceStore()
        let model = AIProviderChoiceModel(store: store)
        model.pickProvider(.anthropic)
        XCTAssertEqual(model.provider, .anthropic)
        XCTAssertEqual(model.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(model.modelOptions, claudeIds)
        let stored = store.stored()
        XCTAssertEqual(stored.providerWord, "anthropic", "the provider word is stored")
        XCTAssertNil(stored.anthropicModel, "a provider pick writes no model to Anthropic's slot")
        XCTAssertNil(stored.openAIModel, "a provider pick writes no model to OpenAI's slot")
    }

    func testP7Sequence_opusIsRememberedAcrossProviders() {
        let store = InMemoryAIProviderChoiceStore()
        runTheSequence(on: store)
    }

    func testPicksWriteTheInjectedStore_aSecondModelReadsThem() {
        let store = InMemoryAIProviderChoiceStore()
        runTheSequence(on: store)
        let second = AIProviderChoiceModel(store: store)
        XCTAssertEqual(second.provider, .anthropic, "a second model over the same store starts at Anthropic")
        XCTAssertEqual(second.modelId, "claude-opus-5-6", "and at the remembered opus")
        XCTAssertEqual(second.modelOptions, claudeIds)

        let preset = InMemoryAIProviderChoiceStore()
        preset.setProvider(.anthropic)
        preset.setModelId("claude-haiku-5-5", for: .anthropic)
        let third = AIProviderChoiceModel(store: preset)
        XCTAssertEqual(third.provider, .anthropic)
        XCTAssertEqual(third.modelId, "claude-haiku-5-5", "a store set to (anthropic, haiku) starts at haiku")
    }

    func testFootnote_isExact() {
        XCTAssertEqual(AIProviderChoiceModel.footnote,
                       "Debug builds only. Coach uses this provider and model from your next question.")
    }

    // MARK: - Helpers

    /// Anthropic → opus → OpenAI → Anthropic, asserting every step.
    private func runTheSequence(on store: InMemoryAIProviderChoiceStore,
                                file: StaticString = #filePath, line: UInt = #line) {
        let model = AIProviderChoiceModel(store: store)

        model.pickProvider(.anthropic)
        XCTAssertEqual(model.modelId, "claude-sonnet-5-6", "Anthropic picked: sonnet", file: file, line: line)

        model.pickModel("claude-opus-5-6")
        XCTAssertEqual(model.modelId, "claude-opus-5-6", "opus picked", file: file, line: line)
        XCTAssertEqual(store.stored().anthropicModel, "claude-opus-5-6", "opus is stored for Anthropic",
                       file: file, line: line)

        model.pickProvider(.openAI)
        XCTAssertEqual(model.provider, .openAI, "OpenAI picked", file: file, line: line)
        XCTAssertEqual(model.modelId, "gpt-5.6-terra", "OpenAI picked: gpt-5.6-terra", file: file, line: line)
        XCTAssertEqual(model.modelOptions, ["gpt-5.6-terra"], "OpenAI's one option", file: file, line: line)
        XCTAssertEqual(store.stored().anthropicModel, "claude-opus-5-6", "the store still holds opus for Anthropic",
                       file: file, line: line)
        XCTAssertNil(store.stored().openAIModel, "nothing is written to OpenAI's slot", file: file, line: line)
        XCTAssertEqual(store.stored().providerWord, "openai", file: file, line: line)

        model.pickProvider(.anthropic)
        XCTAssertEqual(model.provider, .anthropic, "Anthropic picked again", file: file, line: line)
        XCTAssertEqual(model.modelId, "claude-opus-5-6", "Anthropic again: opus is remembered", file: file, line: line)
        XCTAssertEqual(model.modelOptions, claudeIds, "Anthropic again: the three options", file: file, line: line)
    }
}
