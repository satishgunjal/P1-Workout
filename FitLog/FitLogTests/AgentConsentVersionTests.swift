import XCTest
import SwiftData
@testable import FitLog

/// P25 — AN OLD CONSENT NO LONGER OPENS THE GATE (feature "coach-figures-from-the-app", slice 7). Body weight now
/// leaves the phone, so the workout consent's version is 2 (the Health consent stays at 1): a stored workout grant of
/// version 1 closes the gate — a send returns consent required, with no provider call and no turn recorded — and one of
/// version 2 runs the turn. The gate itself (agent-layer A10) is unchanged.
///
/// The versions are written as LITERALS on purpose, never `currentVersion - 1`: a current version left at 1 must turn
/// this file RED. NO live network: a counting stub provider and a stub tool executor, as in `AgentConsentGateTests`,
/// over an in-memory SwiftData store. The UserDefaults store is over this test's own
/// `UserDefaults(suiteName: "AgentConsentVersionTests.<UUID>")`, removed at teardown — never `.standard`.
@MainActor
final class AgentConsentVersionTests: XCTestCase {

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
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)
    private let question = "how did last week go?"

    private var suite: UserDefaults!
    private var choice: InMemoryAIProviderChoiceStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AgentConsentVersionTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        choice = InMemoryAIProviderChoiceStore()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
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

    private func makeStore() -> UserDefaultsAgentConsentStore {
        let clock = fixed
        return UserDefaultsAgentConsentStore(defaults: suite, choice: choice, now: { clock })
    }

    private func turnCount(_ ctx: ModelContext) throws -> Int {
        try ctx.fetch(FetchDescriptor<AgentTurn>()).count
    }

    // MARK: - The versions

    func testWorkoutVersionIsTwo_healthStaysOne() {
        XCTAssertEqual(AgentConsentScope.workout.currentVersion, 2, "body weight now leaves the phone: version 2")
        XCTAssertEqual(AgentConsentScope.health.currentVersion, 1, "the Health consent is unchanged")
    }

    // MARK: - The gate

    func testVersionOneWorkoutGrant_closesTheGate_noProviderCall_noTurn() async throws {
        let ctx = try makeContext()
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout, version: 1)
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: question)

        guard case .consentRequired(let scope) = outcome else {
            return XCTFail("a version-1 workout grant must not open the gate — got \(outcome)")
        }
        XCTAssertEqual(scope, "workout")
        let count = provider.sendCount
        XCTAssertEqual(count, 0, "no provider call")
        XCTAssertEqual(try turnCount(ctx), 0, "no AgentTurn recorded")
    }

    func testVersionTwoWorkoutGrant_runsTheTurn() async throws {
        let ctx = try makeContext()
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout, version: 2)
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: question)

        guard case .ran(let turn) = outcome else {
            return XCTFail("a version-2 workout grant runs the turn — got \(outcome)")
        }
        XCTAssertEqual(turn.statusKind, .completed)
        let count = provider.sendCount
        XCTAssertEqual(count, 1)
        XCTAssertEqual(try turnCount(ctx), 1)
    }

    // MARK: - The stored records, per provider

    func testStoredVersionOneRecord_forEitherProvider_doesNotCount_versionTwoDoes() throws {
        let store = makeStore()
        for (provider, key) in [(AIProvider.openAI, openAIKey), (AIProvider.anthropic, anthropicKey)] {
            choice.setProvider(provider)

            let old = AgentConsentRecord(scope: "workout", granted: true, decidedAt: fixed, version: 1)
            suite.set(try JSONEncoder().encode(old), forKey: key)
            XCTAssertEqual(store.record(for: .workout), old, "\(provider): the stored record is read")
            XCTAssertFalse(store.isGranted(.workout), "\(provider): a version-1 grant no longer counts")

            let current = AgentConsentRecord(scope: "workout", granted: true, decidedAt: fixed, version: 2)
            suite.set(try JSONEncoder().encode(current), forKey: key)
            XCTAssertTrue(store.isGranted(.workout), "\(provider): a version-2 grant counts")

            suite.removeObject(forKey: key)
            store.setDecision(granted: true, scope: .workout)
            XCTAssertEqual(store.record(for: .workout)?.version, 2, "\(provider): Allow stores version 2")
            XCTAssertTrue(store.isGranted(.workout))
        }
    }
}
