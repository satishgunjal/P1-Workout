import XCTest
import SwiftData
@testable import FitLog

/// P25 — until sending follows the choice, no workout data leaves under a consent for a provider that does not send
/// (feature "coach-claude-provider", slice 5 fix round). `AIProviderSending` is the one factory the production wiring
/// uses: OpenAI chosen gives the OpenAI provider; Anthropic chosen gives a provider that holds no session and no key and
/// fails as `.keyProblem`. A factory that gives the OpenAI provider while Anthropic is chosen turns these RED.
///
/// NO live network: no test here calls the OpenAI provider's `send`. The consent store is over this test's own
/// `UserDefaults(suiteName: "AIProviderSendingTests.<UUID>")`, removed at teardown — never `.standard`.
@MainActor
final class AIProviderSendingTests: XCTestCase {

    private struct StubToolExecutor: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "{}" }
    }

    private let question = "how did last week go?"
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)

    private var suite: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AIProviderSendingTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func minimalRequest() -> LLMRequest {
        LLMRequest(messages: [LLMMessage(role: .user, content: "hi")], modelId: "claude-sonnet-5-5",
                   reasoningEffort: "low", maxOutputTokens: 16)
    }

    func testOpenAIChosen_factoryGivesTheOpenAIProvider() {
        let provider = AIProviderSending.makeProvider(chosen: .openAI)
        XCTAssertTrue(provider is OpenAIResponsesProvider, "OpenAI chosen sends through the OpenAI provider")
    }

    func testAnthropicChosen_factoryNeverGivesTheOpenAIProvider_andFailsAsKeyProblem() async {
        let provider = AIProviderSending.makeProvider(chosen: .anthropic)
        XCTAssertFalse(provider is OpenAIResponsesProvider, "Anthropic chosen must never send through OpenAI")
        guard let notWired = provider as? ProviderNotWiredYet else {
            return XCTFail("Anthropic chosen gives the not-wired provider — got \(type(of: provider))")
        }
        XCTAssertEqual(notWired.provider, .anthropic)
        // No way to reach the network: the provider holds no session and no key.
        for child in Mirror(reflecting: notWired).children {
            XCTAssertFalse(child.value is URLSession, "the not-wired provider holds no session")
            XCTAssertFalse(child.value is KeyProvider, "the not-wired provider holds no key")
        }

        do {
            _ = try await provider.send(minimalRequest())
            XCTFail("send must fail")
        } catch let LLMError.failure(failure) {
            XCTAssertEqual(failure.category, .keyProblem)
            XCTAssertEqual(failure.detail, "provider not wired: anthropic")
        } catch {
            XCTFail("expected LLMError.failure(.keyProblem) — got \(error)")
        }
    }

    func testAnthropicChosenAndGranted_turnFailsAsKeyProblem_nothingSent() async throws {
        let ctx = try makeContext()
        let choice = InMemoryAIProviderChoiceStore()
        choice.setProvider(.anthropic)
        let fixed = self.fixed
        let consent = UserDefaultsAgentConsentStore(defaults: suite, choice: choice, now: { fixed })
        consent.setDecision(granted: true, scope: .workout)   // Anthropic's consent
        XCTAssertTrue(consent.isGranted(.workout))

        let loop = AgentLoop(
            provider: AIProviderSending.makeProvider(chosen: choice.provider),
            toolExecutor: StubToolExecutor(), context: ctx,
            tools: [LLMToolSchema(name: "t", description: "d", parametersJSON: "{}")],
            configuration: AgentConfiguration(), consent: consent,
            maxOutputTokens: 1000, backoff: { _ in })

        let outcome = await loop.perform(userText: question)
        guard case .ran(let turn) = outcome else {
            return XCTFail("the consented turn runs and fails — got \(outcome)")
        }
        XCTAssertEqual(turn.statusKind, .failed)
        XCTAssertEqual(loop.lastFailure?.category, .keyProblem)
        XCTAssertEqual(turn.errorMessage, "keyProblem: provider not wired: anthropic")
        XCTAssertEqual(turn.responseText, "", "nothing came back, because nothing was sent")
    }

    func testCurrentChoice_inTheUnitTestHost_givesTheOpenAIProvider() {
        XCTAssertEqual(AIProviderChoiceSource.live.provider, .openAI, "a unit-test host reads the default")
        XCTAssertTrue(AIProviderSending.makeProviderForCurrentChoice() is OpenAIResponsesProvider)
    }
}
