import XCTest
import SwiftData
@testable import FitLog

/// P23 — the next question uses the choice (feature "coach-claude-provider", slice 9, decisions 23 and 24), with the
/// choice passed in. `AIProviderSending` is the one factory the production wiring uses: OpenAI gives
/// `OpenAIResponsesProvider` with a key reader for `openai-api-key`; Anthropic gives `ClaudeMessagesProvider` with the
/// Claude endpoint and a key reader for `anthropic-api-key`. A loop built by `AgentLoop.live` with no configuration
/// sends and stamps the chosen model at its provider's effort (`medium` for Anthropic, `low` for OpenAI — feature
/// "coach-claude-default", slice 2, P4); with NOTHING chosen it sends and stamps the app's default, Anthropic's
/// `claude-sonnet-5-6` at `medium`, and the current choice builds the Claude adapter (that feature's slice 7, P11);
/// a choice changed before a second turn moves that turn only; and
/// with Anthropic chosen and no Anthropic key, a turn through the real Claude adapter fails as `.keyProblem` with no
/// request made. A Claude model id sent through the OpenAI adapter, an adapter reading the other provider's key, or a
/// turn stamped with the default while Anthropic is chosen turns these RED.
///
/// NO live network and NO real key: `send` is never called on an adapter whose key reader is the real Keychain — the
/// turns run on a recording provider, or on the Claude adapter with a key reader that has no key and a counting
/// ephemeral session. The consent store in the key test is over this test's own
/// `UserDefaults(suiteName: "AIProviderSendingTests.<UUID>")`, removed at teardown — never `.standard`.
@MainActor
final class AIProviderSendingTests: XCTestCase {

    // MARK: - Fixtures

    /// Records each request's model and effort, then answers with text, usage and completed.
    @MainActor private final class RecordingProvider: LLMProvider {
        private(set) var modelIds: [String] = []
        private(set) var efforts: [String] = []

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            modelIds.append(request.modelId)
            efforts.append(request.reasoningEffort)
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("An answer."))
                continuation.yield(.usage(inputTokens: 100, outputTokens: 20, reasoningTokens: 5))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    /// A key reader with no key.
    private struct NoKey: KeyProvider {
        func apiKey() throws -> String { throw LLMError.missingKey }
    }

    private let question = "how did last week go?"
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)
    private let openAIEndpoint = "https://api.openai.com/v1/responses"
    private let claudeEndpoint = "https://api.anthropic.com/v1/messages"
    private let keychainService = "com.satish.FitLog.agent"

    private var suite: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AIProviderSendingTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    override func tearDownWithError() throws {
        suite = nil
        try super.tearDownWithError()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// Anthropic with `claude-haiku-5-5` chosen, in memory.
    private func anthropicHaiku() -> InMemoryAIProviderChoiceStore {
        let store = InMemoryAIProviderChoiceStore()
        store.setProvider(.anthropic)
        store.setModelId("claude-haiku-5-5", for: .anthropic)
        return store
    }

    private func account(of keyProvider: KeyProvider) -> String? {
        (keyProvider as? KeychainKeyProvider)?.account
    }

    private func service(of keyProvider: KeyProvider) -> String? {
        (keyProvider as? KeychainKeyProvider)?.service
    }

    /// The provider a loop holds, read through its stored property `provider`.
    private func provider(of loop: AgentLoop) -> Any? {
        Mirror(reflecting: loop).children.first { $0.label == "provider" }?.value
    }

    // MARK: - The factory

    func testOpenAIChosen_factoryGivesTheOpenAIProvider() {
        let provider = AIProviderSending.makeProvider(for: .standard(for: .openAI, modelId: nil))
        XCTAssertTrue(provider is OpenAIResponsesProvider, "OpenAI chosen sends through the OpenAI provider")
        XCTAssertFalse(provider is ClaudeMessagesProvider, "OpenAI chosen never sends through Claude")
        guard let openAI = provider as? OpenAIResponsesProvider else { return }
        XCTAssertEqual(openAI.configuration.provider, .openAI)
        XCTAssertEqual(openAI.configuration.modelId, "gpt-5.6-terra")
        XCTAssertEqual(openAI.configuration.endpoint.absoluteString, openAIEndpoint)
        XCTAssertEqual(account(of: openAI.keyProvider), "openai-api-key")
        XCTAssertEqual(service(of: openAI.keyProvider), keychainService)
        XCTAssertTrue(openAI.session === NoStoreNetworkSession.session, "the one no-store session")
    }

    func testAnthropicChosen_factoryGivesTheClaudeAdapter_neverTheOpenAIProvider() {
        let provider = AIProviderSending.makeProvider(for: .standard(for: .anthropic, modelId: "claude-haiku-5-5"))
        XCTAssertFalse(provider is OpenAIResponsesProvider, "Anthropic chosen must never send through OpenAI")
        guard let claude = provider as? ClaudeMessagesProvider else {
            return XCTFail("Anthropic chosen gives the Claude adapter — got \(type(of: provider))")
        }
        XCTAssertEqual(claude.configuration.provider, .anthropic)
        XCTAssertEqual(claude.configuration.modelId, "claude-haiku-5-5")
        XCTAssertEqual(claude.configuration.endpoint.absoluteString, claudeEndpoint)
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")
        XCTAssertNotEqual(account(of: claude.keyProvider), "openai-api-key", "never the other provider's key")
        XCTAssertEqual(service(of: claude.keyProvider), keychainService)
        XCTAssertTrue(claude.session === NoStoreNetworkSession.session, "the one no-store session")
    }

    func testEveryProviderAndModel_adapterEndpointAndKeyBelongTogether() {
        for chosen in AIProvider.allCases {
            for model in chosen.modelIds {
                let made = AIProviderSending.makeProvider(for: .standard(for: chosen, modelId: model))
                let configuration: AgentConfiguration
                let keyProvider: KeyProvider
                switch chosen {
                case .openAI:
                    guard let openAI = made as? OpenAIResponsesProvider else {
                        XCTFail("\(model): OpenAI gives the OpenAI provider — got \(type(of: made))"); continue
                    }
                    configuration = openAI.configuration
                    keyProvider = openAI.keyProvider
                case .anthropic:
                    guard let claude = made as? ClaudeMessagesProvider else {
                        XCTFail("\(model): Anthropic gives the Claude adapter — got \(type(of: made))"); continue
                    }
                    configuration = claude.configuration
                    keyProvider = claude.keyProvider
                }
                XCTAssertEqual(configuration.provider, chosen, model)
                XCTAssertEqual(configuration.modelId, model, "the adapter sends the chosen model")
                XCTAssertEqual(configuration.endpoint, chosen.endpoint, "\(model): its own provider's endpoint")
                XCTAssertEqual(account(of: keyProvider), AgentKeychain.account(for: chosen),
                               "\(model): its own provider's key")
                XCTAssertEqual(service(of: keyProvider), keychainService, model)
            }
        }
    }

    // MARK: - The live loop

    func testLive_noConfiguration_anthropicHaikuChosen_sendsAndStampsHaiku_atMediumEffort() async throws {
        let ctx = try makeContext()
        let recording = RecordingProvider()
        let loop = AgentLoop.live(context: ctx, provider: recording, consent: granted(),
                                  spendGate: UnlimitedAgentSpendGate(), choice: anthropicHaiku())

        let outcome = await loop.perform(userText: question)
        guard case .ran(let turn) = outcome else { return XCTFail("the granted turn runs — got \(outcome)") }

        XCTAssertEqual(recording.modelIds, ["claude-haiku-5-5"], "the chosen model is sent")
        XCTAssertEqual(recording.efforts, ["medium"])
        XCTAssertEqual(turn.modelId, "claude-haiku-5-5", "the turn is stamped with the chosen model")
        XCTAssertNotEqual(turn.modelId, "gpt-5.6-terra", "never the default while Anthropic is chosen")
        XCTAssertEqual(turn.reasoningEffort, "medium")
    }

    func testChoiceChangedToOpenAI_secondTurnSendsAndStampsTerra_firstStampUnchanged() async throws {
        let ctx = try makeContext()
        let store = anthropicHaiku()

        let first = RecordingProvider()
        let loop1 = AgentLoop.live(context: ctx, provider: first, consent: granted(),
                                   spendGate: UnlimitedAgentSpendGate(), choice: store)
        let outcome1 = await loop1.perform(userText: question)
        guard case .ran(let turn1) = outcome1 else { return XCTFail("turn 1 runs — got \(outcome1)") }
        XCTAssertEqual(first.modelIds, ["claude-haiku-5-5"])
        XCTAssertEqual(first.efforts, ["medium"])
        XCTAssertEqual(turn1.reasoningEffort, "medium")

        store.setProvider(.openAI)
        let second = RecordingProvider()
        let loop2 = AgentLoop.live(context: ctx, provider: second, consent: granted(),
                                   spendGate: UnlimitedAgentSpendGate(), choice: store)
        let outcome2 = await loop2.perform(userText: "and this week?")
        guard case .ran(let turn2) = outcome2 else { return XCTFail("turn 2 runs — got \(outcome2)") }

        XCTAssertEqual(second.modelIds, ["gpt-5.6-terra"], "the next question uses the new choice")
        XCTAssertEqual(second.efforts, ["low"])
        XCTAssertEqual(turn2.modelId, "gpt-5.6-terra")
        XCTAssertEqual(turn2.reasoningEffort, "low")
        XCTAssertEqual(turn1.modelId, "claude-haiku-5-5", "a stored turn's stamp is untouched")

        let stored = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(stored.count, 2)
        XCTAssertEqual(stored.map(\.modelId).sorted(), ["claude-haiku-5-5", "gpt-5.6-terra"])
        XCTAssertEqual(stored.first { $0.modelId == "claude-haiku-5-5" }?.reasoningEffort, "medium",
                       "the first turn's effort stamp is unchanged")
        XCTAssertEqual(stored.first { $0.modelId == "gpt-5.6-terra" }?.reasoningEffort, "low")
    }

    func testAnthropicChosen_noAnthropicKey_turnThroughTheClaudeAdapterFailsAsKeyProblem_noRequestMade() async throws {
        let ctx = try makeContext()
        let store = anthropicHaiku()
        let counter = SendingTestTaskCounter()
        let session = URLSession(configuration: .ephemeral, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let claude = ClaudeMessagesProvider(configuration: AIProviderChoiceSource.configuration(for: store),
                                            keyProvider: NoKey(), session: session)
        let fixed = self.fixed
        let consent = UserDefaultsAgentConsentStore(defaults: suite, choice: store, now: { fixed })
        consent.setDecision(granted: true, scope: .workout)   // Anthropic's consent
        XCTAssertTrue(consent.isGranted(.workout))

        let loop = AgentLoop.live(context: ctx, provider: claude, consent: consent,
                                  spendGate: UnlimitedAgentSpendGate(), choice: store)
        let outcome = await loop.perform(userText: question)
        guard case .ran(let turn) = outcome else {
            return XCTFail("the consented turn runs and fails — got \(outcome)")
        }

        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(loop.lastFailure?.category, .keyProblem)
        XCTAssertEqual(AgentFailureCopy.text(for: .keyProblem),
                       "Coach isn't set up — the AI key is missing or not working.")
        XCTAssertEqual(turn.errorMessage, "keyProblem: missing API key")
        XCTAssertEqual(turn.responseText, "", "nothing came back, because nothing was sent")
        XCTAssertEqual(turn.modelId, "claude-haiku-5-5")
        XCTAssertEqual(counter.count, 0, "no request was made")
    }

    // MARK: - The current choice

    /// P11 (feature "coach-claude-default", slice 7): the unit-test host reads the app's default, Anthropic, so the
    /// current choice builds the Claude adapter, reading the Anthropic key.
    func testCurrentChoice_inTheUnitTestHost_givesTheClaudeAdapter() {
        XCTAssertEqual(AIProviderChoiceSource.live.provider, .anthropic, "a unit-test host reads the default")
        let made = AIProviderSending.makeProviderForCurrentChoice()
        XCTAssertFalse(made is OpenAIResponsesProvider, "the default never sends through OpenAI")
        guard let claude = made as? ClaudeMessagesProvider else {
            return XCTFail("the default gives the Claude adapter — got \(type(of: made))")
        }
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")
    }

    func testCurrentChoice_withAStorePassedIn_followsItAtEachCall() {
        let store = anthropicHaiku()

        let first = AIProviderSending.makeProviderForCurrentChoice(choice: store)
        guard let claude = first as? ClaudeMessagesProvider else {
            return XCTFail("Anthropic chosen gives the Claude adapter — got \(type(of: first))")
        }
        XCTAssertEqual(claude.configuration.modelId, "claude-haiku-5-5")
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")

        store.setProvider(.openAI)
        let second = AIProviderSending.makeProviderForCurrentChoice(choice: store)
        guard let openAI = second as? OpenAIResponsesProvider else {
            return XCTFail("the choice changed to OpenAI gives the OpenAI provider — got \(type(of: second))")
        }
        XCTAssertEqual(openAI.configuration.modelId, "gpt-5.6-terra")
        XCTAssertEqual(account(of: openAI.keyProvider), "openai-api-key")
    }

    func testLive_noProviderGiven_buildsTheChosenProvidersAdapter() throws {
        let ctx = try makeContext()

        let anthropicLoop = AgentLoop.live(context: ctx, consent: granted(), spendGate: UnlimitedAgentSpendGate(),
                                           choice: anthropicHaiku())
        let built = provider(of: anthropicLoop)
        guard let claude = built as? ClaudeMessagesProvider else {
            return XCTFail("Anthropic chosen: live builds the Claude adapter — got \(String(describing: built))")
        }
        XCTAssertEqual(claude.configuration.endpoint.absoluteString, claudeEndpoint)
        XCTAssertEqual(claude.configuration.modelId, "claude-haiku-5-5")
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")

        let defaultLoop = AgentLoop.live(context: ctx, consent: granted(), spendGate: UnlimitedAgentSpendGate(),
                                         choice: InMemoryAIProviderChoiceStore())
        let builtDefault = provider(of: defaultLoop)
        guard let defaultClaude = builtDefault as? ClaudeMessagesProvider else {
            return XCTFail("nothing chosen: live builds the Claude adapter — got \(String(describing: builtDefault))")
        }
        XCTAssertEqual(defaultClaude.configuration.endpoint.absoluteString, claudeEndpoint)
        XCTAssertEqual(defaultClaude.configuration.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(account(of: defaultClaude.keyProvider), "anthropic-api-key")

        let openAIChoice = InMemoryAIProviderChoiceStore()
        openAIChoice.setProvider(.openAI)
        let openAILoop = AgentLoop.live(context: ctx, consent: granted(), spendGate: UnlimitedAgentSpendGate(),
                                        choice: openAIChoice)
        let builtOpenAI = provider(of: openAILoop)
        guard let openAI = builtOpenAI as? OpenAIResponsesProvider else {
            return XCTFail("OpenAI chosen: live builds the OpenAI provider — got \(String(describing: builtOpenAI))")
        }
        XCTAssertEqual(openAI.configuration.endpoint.absoluteString, openAIEndpoint)
        XCTAssertEqual(account(of: openAI.keyProvider), "openai-api-key")
    }

    /// P11: a loop built by `AgentLoop.live` with no configuration and NOTHING chosen sends `claude-sonnet-5-6` at
    /// `medium`, and the stored turn is stamped with both.
    func testLive_noConfiguration_nothingChosen_sendsAndStampsSonnet56_atMedium() async throws {
        let ctx = try makeContext()
        let recording = RecordingProvider()
        let loop = AgentLoop.live(context: ctx, provider: recording, consent: granted(),
                                  spendGate: UnlimitedAgentSpendGate(), choice: InMemoryAIProviderChoiceStore())

        let outcome = await loop.perform(userText: question)
        guard case .ran(let turn) = outcome else { return XCTFail("the granted turn runs — got \(outcome)") }

        XCTAssertEqual(recording.modelIds, ["claude-sonnet-5-6"], "the default model is sent")
        XCTAssertEqual(recording.efforts, ["medium"])
        XCTAssertEqual(turn.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(turn.reasoningEffort, "medium")

        let stored = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.modelId, "claude-sonnet-5-6", "the stored turn is stamped with the model")
        XCTAssertEqual(stored.first?.reasoningEffort, "medium", "the stored turn is stamped with the effort")
    }
}

// MARK: - File-level test doubles

/// An injected session's delegate that counts every task the session creates — one per request it is handed.
private final class SendingTestTaskCounter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        lock.lock(); defer { lock.unlock() }
        value += 1
    }
}
