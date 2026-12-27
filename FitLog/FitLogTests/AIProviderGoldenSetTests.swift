#if DEBUG
import XCTest
import SwiftData
@testable import FitLog

/// P24 — the in-app golden set follows the choice (feature "coach-claude-provider", slice 10, decision 29; Anthropic's
/// default model per feature "coach-claude-default", slice 1). With Anthropic / `claude-sonnet-5-6` chosen, the
/// provider the Golden Set screen's composition builds is the Claude adapter with a key reader for
/// `anthropic-api-key`, and the screen's estimate is `GoldenTokenEstimate.estimatedUSD` for the
/// case count at `claude-sonnet-5-6`'s table prices; with OpenAI chosen, `OpenAIResponsesProvider` and
/// `gpt-5.6-terra`'s prices (OpenAI is always chosen explicitly: a store with nothing chosen reads the app's default,
/// Anthropic — feature "coach-claude-default", slice 7). With NOTHING chosen the composition builds the Claude adapter
/// and a scripted run records `claude-sonnet-5-6` at `medium` on each result; with Anthropic chosen and no Anthropic
/// consent stored, the run stops with "consent not granted" and the provider gets no request. A golden run built with
/// the OpenAI adapter while Anthropic is chosen or nothing is, or an estimate at the placeholder prices, turns these
/// RED.
///
/// The screen's run itself is proved by `testAnthropicSonnetChosen_screensRunner_buildsTheClaudeAdapter_withTheAnthropicKeyReader`
/// and `testOpenAIChosen_screensRunner_buildsTheOpenAIProvider_withTheOpenAIKeyReader`: each takes the provider closure
/// `GoldenSetComposition.makeRunner(context:choice:)` hands to `GoldenRunner` (its stored `makeProvider`) and calls it
/// once, so a runner wired to the other provider's adapter, or to the other provider's key, fails.
///
/// NO live network and NO real key: the adapters the composition builds are constructed only, never sent through; the
/// runs go through this file's counting provider. Only `testScriptedRun_anthropicChosen_recordsSonnetOnEachResult`
/// may write the unit host's in-memory `AIProviderChoiceSource.live` (because `GoldenRunner` passes no choice): it
/// runs with nothing chosen, never sets OpenAI on it, and a teardown block registered before the run sets Anthropic,
/// so `live` always ends on Anthropic. The consent store is over this test's own
/// `UserDefaults(suiteName: "AIProviderGoldenSetTests.<UUID>")`, removed at teardown — never `.standard`.
@MainActor
final class AIProviderGoldenSetTests: XCTestCase {

    // MARK: - Fixtures

    /// Counts its sends and records each request's model, then answers with text, usage and completed.
    @MainActor private final class CountingProvider: LLMProvider {
        private(set) var sendCount = 0
        private(set) var modelIds: [String] = []

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            sendCount += 1
            modelIds.append(request.modelId)
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("A golden answer."))
                continuation.yield(.usage(inputTokens: 100, outputTokens: 20, reasoningTokens: 5))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    private let claudeEndpoint = "https://api.anthropic.com/v1/messages"
    private let openAIEndpoint = "https://api.openai.com/v1/responses"
    private let keychainService = "com.satish.FitLog.agent"
    private let anthropicConsentKey = "fitlog.agent.consent.workout.anthropic"
    private let openAIConsentKey = "fitlog.agent.consent.workout"
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)
    private let twoCases = [
        GoldenCase(id: "c1", question: "q1", knownGood: "k1", source: "s"),
        GoldenCase(id: "c2", question: "q2", knownGood: "k2", source: "s"),
    ]

    private var suite: UserDefaults!
    private var runDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AIProviderGoldenSetTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("golden-\(UUID().uuidString)", isDirectory: true)
        runDirectory = directory
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
    }

    override func tearDownWithError() throws {
        suite = nil
        runDirectory = nil
        try super.tearDownWithError()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func tempStore() -> GoldenRunStore {
        GoldenRunStore(directory: runDirectory)
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func wait(_ seconds: Double = 10, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// Anthropic chosen, in memory, with no model stored — so its default, `claude-sonnet-5-6`.
    private func anthropicChosen() -> InMemoryAIProviderChoiceStore {
        let store = InMemoryAIProviderChoiceStore()
        store.setProvider(.anthropic)
        return store
    }

    /// OpenAI chosen explicitly, in memory — a store with nothing chosen reads the app's default, Anthropic.
    private func openAIChosen() -> InMemoryAIProviderChoiceStore {
        let store = InMemoryAIProviderChoiceStore()
        store.setProvider(.openAI)
        return store
    }

    private func account(of keyProvider: KeyProvider) -> String? {
        (keyProvider as? KeychainKeyProvider)?.account
    }

    private func service(of keyProvider: KeyProvider) -> String? {
        (keyProvider as? KeychainKeyProvider)?.service
    }

    /// The estimate for every golden case at `modelId`'s table prices.
    private func estimate(atModel modelId: String) -> Double {
        GoldenTokenEstimate.estimatedUSD(cases: GoldenSetCatalog.cases.count,
                                         prices: AgentConfiguration.listPrices(forModelId: modelId))
    }

    /// The estimate for every golden case at the placeholder prices, `AgentConfiguration().prices`.
    private var placeholderEstimate: Double {
        GoldenTokenEstimate.estimatedUSD(cases: GoldenSetCatalog.cases.count, prices: AgentConfiguration().prices)
    }

    // MARK: - The composition's provider

    func testAnthropicSonnetChosen_compositionBuildsTheClaudeAdapter_withTheAnthropicKeyReader() {
        let made = GoldenSetComposition.makeProvider(choice: anthropicChosen())
        XCTAssertFalse(made is OpenAIResponsesProvider, "Anthropic chosen: a golden run never goes through OpenAI")
        guard let claude = made as? ClaudeMessagesProvider else {
            return XCTFail("Anthropic chosen gives the Claude adapter — got \(type(of: made))")
        }
        XCTAssertEqual(claude.configuration.provider, .anthropic)
        XCTAssertEqual(claude.configuration.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(claude.configuration.endpoint.absoluteString, claudeEndpoint)
        XCTAssertTrue(claude.keyProvider is KeychainKeyProvider, "the Keychain reader")
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")
        XCTAssertNotEqual(account(of: claude.keyProvider), "openai-api-key", "never the other provider's key")
        XCTAssertEqual(service(of: claude.keyProvider), keychainService)
    }

    /// P11 (feature "coach-claude-default", slice 7): with NOTHING chosen the composition builds the Claude adapter
    /// at the app's default, `claude-sonnet-5-6`, reading the Anthropic key.
    func testNothingChosen_compositionBuildsTheClaudeAdapter_withTheAnthropicKeyReader() {
        let made = GoldenSetComposition.makeProvider(choice: InMemoryAIProviderChoiceStore())
        XCTAssertFalse(made is OpenAIResponsesProvider, "nothing chosen: a golden run never goes through OpenAI")
        guard let claude = made as? ClaudeMessagesProvider else {
            return XCTFail("nothing chosen gives the Claude adapter — got \(type(of: made))")
        }
        XCTAssertEqual(claude.configuration.provider, .anthropic)
        XCTAssertEqual(claude.configuration.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(claude.configuration.endpoint.absoluteString, claudeEndpoint)
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")
        XCTAssertEqual(service(of: claude.keyProvider), keychainService)
    }

    func testOpenAIChosen_compositionBuildsTheOpenAIProvider_withTheOpenAIKeyReader() {
        let made = GoldenSetComposition.makeProvider(choice: openAIChosen())
        XCTAssertFalse(made is ClaudeMessagesProvider, "OpenAI chosen: a golden run never goes through Claude")
        guard let openAI = made as? OpenAIResponsesProvider else {
            return XCTFail("OpenAI chosen gives the OpenAI provider — got \(type(of: made))")
        }
        XCTAssertEqual(openAI.configuration.provider, .openAI)
        XCTAssertEqual(openAI.configuration.modelId, "gpt-5.6-terra")
        XCTAssertEqual(openAI.configuration.endpoint.absoluteString, openAIEndpoint)
        XCTAssertEqual(account(of: openAI.keyProvider), "openai-api-key")
        XCTAssertEqual(service(of: openAI.keyProvider), keychainService)
    }

    // MARK: - The screen's runner

    /// The provider-making closure a `GoldenRunner` holds — the one its run calls once per case. Read through its
    /// stored property `makeProvider` (`() -> LLMProvider`); a renamed or retyped property fails here, never silently.
    private func providerMaker(of runner: GoldenRunner,
                               file: StaticString = #filePath, line: UInt = #line) throws -> () -> LLMProvider {
        let value = Mirror(reflecting: runner).children.first { $0.label == "makeProvider" }?.value
        return try XCTUnwrap(value as? () -> LLMProvider,
                             "GoldenRunner's stored property `makeProvider` (`() -> LLMProvider`) — got "
                             + "\(value.map { String(describing: type(of: $0)) } ?? "no such property")",
                             file: file, line: line)
    }

    func testAnthropicSonnetChosen_screensRunner_buildsTheClaudeAdapter_withTheAnthropicKeyReader() throws {
        let runner = GoldenSetComposition.makeRunner(context: try makeContext(), choice: anthropicChosen())
        let made = try providerMaker(of: runner)()   // constructed once; `send` is never called
        XCTAssertFalse(made is OpenAIResponsesProvider, "Anthropic chosen: the screen's run never goes through OpenAI")
        guard let claude = made as? ClaudeMessagesProvider else {
            return XCTFail("Anthropic chosen: the screen's runner builds the Claude adapter — got \(type(of: made))")
        }
        XCTAssertEqual(claude.configuration.provider, .anthropic)
        XCTAssertEqual(claude.configuration.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(claude.configuration.endpoint.absoluteString, claudeEndpoint)
        XCTAssertTrue(claude.keyProvider is KeychainKeyProvider, "the Keychain reader")
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")
        XCTAssertNotEqual(account(of: claude.keyProvider), "openai-api-key", "never the other provider's key")
        XCTAssertEqual(service(of: claude.keyProvider), keychainService)
    }

    func testOpenAIChosen_screensRunner_buildsTheOpenAIProvider_withTheOpenAIKeyReader() throws {
        let runner = GoldenSetComposition.makeRunner(context: try makeContext(), choice: openAIChosen())
        let made = try providerMaker(of: runner)()   // constructed once; `send` is never called
        XCTAssertFalse(made is ClaudeMessagesProvider, "OpenAI chosen: the screen's run never goes through Claude")
        guard let openAI = made as? OpenAIResponsesProvider else {
            return XCTFail("OpenAI chosen: the screen's runner builds the OpenAI provider — got \(type(of: made))")
        }
        XCTAssertEqual(openAI.configuration.provider, .openAI)
        XCTAssertEqual(openAI.configuration.modelId, "gpt-5.6-terra")
        XCTAssertEqual(openAI.configuration.endpoint.absoluteString, openAIEndpoint)
        XCTAssertTrue(openAI.keyProvider is KeychainKeyProvider, "the Keychain reader")
        XCTAssertEqual(account(of: openAI.keyProvider), "openai-api-key")
        XCTAssertNotEqual(account(of: openAI.keyProvider), "anthropic-api-key", "never the other provider's key")
        XCTAssertEqual(service(of: openAI.keyProvider), keychainService)
    }

    // MARK: - The estimate

    func testEstimate_anthropicSonnetChosen_isAtSonnetsTablePrices_notThePlaceholder() {
        let n = GoldenSetCatalog.cases.count
        XCTAssertEqual(n, 18, "the golden set holds 18 cases")

        let figure = GoldenSetComposition.estimateUSD(choice: anthropicChosen())
        XCTAssertEqual(figure, estimate(atModel: "claude-sonnet-5-6"), accuracy: 1e-9,
                       "the estimate is at claude-sonnet-5-6's list price")
        XCTAssertNotEqual(figure, placeholderEstimate, "never the placeholder prices")
        XCTAssertNotEqual(figure, estimate(atModel: "gpt-5.6-terra"), "never terra's price while Anthropic is chosen")
        XCTAssertEqual(AgentSpendSummary.money(figure), "$1.44")
        XCTAssertNotEqual(AgentSpendSummary.money(figure), AgentSpendSummary.money(placeholderEstimate))
    }

    func testEstimate_openAIChosen_isAtTerrasTablePrices_notThePlaceholder() {
        let figure = GoldenSetComposition.estimateUSD(choice: openAIChosen())
        XCTAssertEqual(figure, estimate(atModel: "gpt-5.6-terra"), accuracy: 1e-9,
                       "the estimate is at gpt-5.6-terra's list price")
        XCTAssertNotEqual(figure, placeholderEstimate, "never the placeholder prices")
        XCTAssertEqual(AgentSpendSummary.money(figure), "$1.62")
        XCTAssertNotEqual(AgentSpendSummary.money(figure), AgentSpendSummary.money(placeholderEstimate))

        // No choice passed: the app's store, which in the unit-test host reads the default, Anthropic's
        // `claude-sonnet-5-6`.
        let unchosen = GoldenSetComposition.estimateUSD()
        XCTAssertEqual(unchosen, estimate(atModel: "claude-sonnet-5-6"), accuracy: 1e-9)
        XCTAssertEqual(AgentSpendSummary.money(unchosen), "$1.44")
    }

    // MARK: - A run with nothing chosen (the default, Anthropic)

    /// The ONE test that may write the unit host's in-memory `AIProviderChoiceSource.live`: `GoldenRunner` passes no
    /// choice, so its loops read the app's store. The run itself is made with NOTHING chosen — the app's default,
    /// Anthropic's `claude-sonnet-5-6` (feature "coach-claude-default", slice 7, P11). A teardown block, registered
    /// before the run, sets Anthropic; OpenAI is never set on `live`.
    func testScriptedRun_anthropicChosen_recordsSonnetOnEachResult() async throws {
        let live = AIProviderChoiceSource.live
        guard live.provider == .anthropic, !(live is UserDefaultsAIProviderChoiceStore) else {
            return XCTFail("the unit host's choice store is not the in-memory default — left unchanged")
        }
        addTeardownBlock { @MainActor in AIProviderChoiceSource.live.setProvider(.anthropic) }

        let ctx = try makeContext()
        let counting = CountingProvider()
        let runner = GoldenRunner(context: ctx, makeProvider: { counting },
                                  cases: twoCases, store: tempStore(),
                                  consent: granted(), spendGate: UnlimitedAgentSpendGate())
        runner.start()
        await wait { runner.phase == .finished }

        XCTAssertEqual(runner.phase, .finished, "the run finished")
        let rec = try XCTUnwrap(runner.record)
        XCTAssertFalse(rec.partial)
        XCTAssertEqual(rec.results.map(\.caseId), ["c1", "c2"])
        XCTAssertEqual(rec.results.map(\.modelId), ["claude-sonnet-5-6", "claude-sonnet-5-6"],
                       "each result carries the default model")
        XCTAssertFalse(rec.results.contains { $0.modelId == "gpt-5.6-terra" }, "never OpenAI's model with nothing chosen")
        XCTAssertEqual(rec.results.map(\.reasoningEffort), ["medium", "medium"])
        let sends = counting.sendCount
        XCTAssertEqual(sends, 2, "one request per case")
        XCTAssertEqual(counting.modelIds, ["claude-sonnet-5-6", "claude-sonnet-5-6"], "the default model is sent")
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<AgentTurn>()).isEmpty, "no AgentTurn is left")

        // While the app's store reads the default: the screen's provider and estimate, with no choice passed.
        let made = GoldenSetComposition.makeProvider()
        guard let claude = made as? ClaudeMessagesProvider else {
            return XCTFail("the app's store at the default gives the Claude adapter — got \(type(of: made))")
        }
        XCTAssertEqual(account(of: claude.keyProvider), "anthropic-api-key")
        XCTAssertEqual(claude.configuration.modelId, "claude-sonnet-5-6")
        XCTAssertEqual(GoldenSetComposition.estimateUSD(), estimate(atModel: "claude-sonnet-5-6"), accuracy: 1e-9)

        XCTAssertEqual(AIProviderChoiceSource.live.provider, .anthropic, "the app's store ends on Anthropic")
    }

    // MARK: - Consent is the chosen provider's

    func testAnthropicChosen_noAnthropicConsent_runStopsConsentNotGranted_noRequest() async throws {
        let fixed = self.fixed
        // OpenAI's grant, written through a store whose choice is OpenAI, chosen explicitly.
        let openAIConsent = UserDefaultsAgentConsentStore(defaults: suite, choice: openAIChosen(), now: { fixed })
        openAIConsent.setDecision(granted: true, scope: .workout)
        XCTAssertTrue(openAIConsent.isGranted(.workout))

        let consent = UserDefaultsAgentConsentStore(defaults: suite, choice: anthropicChosen(), now: { fixed })
        XCTAssertFalse(consent.isGranted(.workout), "OpenAI's grant never counts for Anthropic")
        XCTAssertNil(suite.object(forKey: anthropicConsentKey), "no Anthropic consent is stored")
        XCTAssertNotNil(suite.object(forKey: openAIConsentKey))

        let ctx = try makeContext()
        let counting = CountingProvider()
        let runner = GoldenRunner(context: ctx, makeProvider: { counting },
                                  cases: twoCases, store: tempStore(),
                                  consent: consent, spendGate: UnlimitedAgentSpendGate())
        runner.start()
        await wait { runner.phase == .finished }

        XCTAssertEqual(runner.phase, .finished, "the run finished")
        let rec = try XCTUnwrap(runner.record)
        XCTAssertTrue(rec.partial, "a consent-blocked run is partial")
        XCTAssertEqual(rec.stopReason, "consent not granted")
        XCTAssertTrue(rec.results.isEmpty)
        let sends = counting.sendCount
        XCTAssertEqual(sends, 0, "the provider received no request")
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<AgentTurn>()).isEmpty, "no AgentTurn")
    }
}
#endif
