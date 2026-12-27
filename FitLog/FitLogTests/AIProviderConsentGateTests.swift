import XCTest
import SwiftData
@testable import FitLog

/// P9 — the consent gate per provider (feature "coach-claude-provider", slice 5, decision 12). The gate (A10) is
/// unchanged; it reads the consent store, and the UserDefaults store reads the record of the provider chosen at that
/// moment. So with one provider chosen, the OTHER provider's grant never opens the gate: no request, no `AgentTurn`.
/// With nothing chosen the record read is Anthropic's, the app's default (feature "coach-claude-default", slice 7,
/// P12), so a test about OpenAI chooses it explicitly.
///
/// The loop is built directly, as `AgentConsentGateTests.makeLoop` does, over an in-memory store, with this file's own
/// counting provider — NO live network. The consent store is over this test's own
/// `UserDefaults(suiteName: "AIProviderConsentGateTests.<UUID>")`, removed at teardown — never `.standard` — with an
/// in-memory choice and a fixed clock.
@MainActor
final class AIProviderConsentGateTests: XCTestCase {

    /// Counts how many times it was asked to send; answers "hi" and completes.
    @MainActor private final class CountingProvider: LLMProvider {
        private(set) var sendCount = 0
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            sendCount += 1
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("hi"))
                continuation.yield(.usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    private struct StubToolExecutor: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "{}" }
    }

    private let openAIKey = "fitlog.agent.consent.workout"
    private let anthropicKey = "fitlog.agent.consent.workout.anthropic"
    private let question = "how did last week go?"
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)

    private var suite: UserDefaults!
    private var choice: InMemoryAIProviderChoiceStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AIProviderConsentGateTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        choice = InMemoryAIProviderChoiceStore()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeConsent() -> UserDefaultsAgentConsentStore {
        let fixed = self.fixed
        return UserDefaultsAgentConsentStore(defaults: suite, choice: choice, now: { fixed })
    }

    private func makeLoop(context: ModelContext, consent: AgentConsentStore) -> (AgentLoop, CountingProvider) {
        let provider = CountingProvider()
        let loop = AgentLoop(
            provider: provider, toolExecutor: StubToolExecutor(), context: context,
            tools: [LLMToolSchema(name: "t", description: "d", parametersJSON: "{}")],
            configuration: AgentConfiguration(), consent: consent,
            maxOutputTokens: 1000, backoff: { _ in })
        return (loop, provider)
    }

    /// Grants `provider`'s record, leaving the choice as it was.
    private func grant(_ provider: AIProvider, in consent: UserDefaultsAgentConsentStore) {
        let chosen = choice.provider
        choice.setProvider(provider)
        consent.setDecision(granted: true, scope: .workout)
        choice.setProvider(chosen)
    }

    private func turnCount(_ ctx: ModelContext) throws -> Int {
        try ctx.fetch(FetchDescriptor<AgentTurn>()).count
    }

    func testAnthropicChosen_onlyOpenAIGranted_consentRequired_noRequest_noTurn_thenAnthropicGrantRuns() async throws {
        let ctx = try makeContext()
        let consent = makeConsent()
        grant(.openAI, in: consent)
        choice.setProvider(.anthropic)
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let blocked = await loop.perform(userText: question)
        guard case .consentRequired(let scope) = blocked else {
            return XCTFail("OpenAI's grant must not open the gate for Anthropic — got \(blocked)")
        }
        XCTAssertEqual(scope, "workout")
        let blockedCount = provider.sendCount
        XCTAssertEqual(blockedCount, 0, "no request while Anthropic is not allowed")
        XCTAssertEqual(try turnCount(ctx), 0, "a consent-blocked turn writes no AgentTurn")

        consent.setDecision(granted: true, scope: .workout)   // Anthropic, the chosen provider
        let ran = await loop.perform(userText: question)
        guard case .ran(let turn) = ran else {
            return XCTFail("after Anthropic's grant the same question runs — got \(ran)")
        }
        XCTAssertEqual(turn.statusKind, .completed)
        let ranCount = provider.sendCount
        XCTAssertEqual(ranCount, 1)
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1)
        XCTAssertEqual(turns.first?.userText, question)
    }

    func testOpenAIChosen_onlyAnthropicGranted_consentRequired() async throws {
        let ctx = try makeContext()
        let consent = makeConsent()
        choice.setProvider(.openAI)   // chosen explicitly: nothing chosen reads the app's default, Anthropic
        grant(.anthropic, in: consent)
        XCTAssertEqual(choice.provider, .openAI)
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: question)
        guard case .consentRequired(let scope) = outcome else {
            return XCTFail("Anthropic's grant must not open the gate for OpenAI — got \(outcome)")
        }
        XCTAssertEqual(scope, "workout")
        let count = provider.sendCount
        XCTAssertEqual(count, 0)
        XCTAssertEqual(try turnCount(ctx), 0)
        XCTAssertNil(suite.object(forKey: openAIKey), "nothing is stored under OpenAI's key")
        XCTAssertNotNil(suite.object(forKey: anthropicKey))
    }

    /// P12 (feature "coach-claude-default", slice 7): a granted record only under OpenAI's (old) key, and a choice
    /// store in which NOTHING was chosen — the gate reads Anthropic's record, so the turn is `.consentRequired`, no
    /// request is sent and no `AgentTurn` exists. The record is seeded directly, so the choice is never touched.
    func testNothingChosen_onlyOpenAIGranted_consentRequired_noRequest_noTurn() async throws {
        let ctx = try makeContext()
        let record = AgentConsentRecord(scope: "workout", granted: true, decidedAt: fixed, version: 1)
        suite.set(try JSONEncoder().encode(record), forKey: openAIKey)
        let freshChoice = InMemoryAIProviderChoiceStore()
        let clock = fixed
        let consent = UserDefaultsAgentConsentStore(defaults: suite, choice: freshChoice, now: { clock })
        XCTAssertNil(freshChoice.stored().providerWord, "nothing was chosen")
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: question)
        guard case .consentRequired(let scope) = outcome else {
            return XCTFail("OpenAI's grant must not open the gate with nothing chosen — got \(outcome)")
        }
        XCTAssertEqual(scope, "workout")
        let count = provider.sendCount
        XCTAssertEqual(count, 0, "the provider received no request")
        XCTAssertEqual(try turnCount(ctx), 0, "no AgentTurn exists")
        XCTAssertNil(suite.object(forKey: anthropicKey), "nothing is stored under Anthropic's key")
    }

    func testSwitchingBackToAnAllowedProvider_doesNotAskAgain() async throws {
        let ctx = try makeContext()
        let consent = makeConsent()
        grant(.openAI, in: consent)
        grant(.anthropic, in: consent)
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        choice.setProvider(.anthropic)
        let first = await loop.perform(userText: question)
        guard case .ran = first else { return XCTFail("Anthropic is allowed — got \(first)") }

        choice.setProvider(.openAI)
        let second = await loop.perform(userText: question)
        guard case .ran = second else { return XCTFail("back to OpenAI, still allowed — got \(second)") }

        let count = provider.sendCount
        XCTAssertEqual(count, 2)
        XCTAssertEqual(try turnCount(ctx), 2)
    }
}
