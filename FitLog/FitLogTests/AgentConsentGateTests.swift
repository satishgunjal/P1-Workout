import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.1 Build F — consent gate. The store (named scopes + version), and enforcement in the loop
/// via `perform(userText:)`. NO live network (LOCKED #5): a scripted stub provider that also counts
/// its calls, so "the provider was never called" is a hard assertion.
@MainActor
final class AgentConsentGateTests: XCTestCase {

    /// A provider that records how many times it was asked to send. If consent blocks the turn, this
    /// must stay at zero. An actor → Sendable, satisfies the async `LLMProvider` requirement.
    private actor CountingProvider: LLMProvider {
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

    // MARK: - Bypass closed: the only entry (`perform`) requires consent

    /// The bypass is closed by TWO things working together:
    /// - **Access control (compile-time, the strong half):** the turn-execution core is `private`, so
    ///   the consent-gated `perform` is the ONLY in-module way to reach the provider. There is no other
    ///   door for a caller to skip consent through — that is not expressible as a runtime assertion, so
    ///   it is proven by the language, not by this test.
    /// - **This test (runtime, the observable half):** the sole entry, with consent absent, makes ZERO
    ///   provider calls and writes ZERO AgentTurns.
    /// What this does NOT prove: that a FUTURE build won't add a new non-private entry — that is guarded
    /// by keeping the core private, and would surface as this file failing to compile against `perform`.
    func testConsentAbsent_returnsConsentRequired_noProviderCall_noAgentTurn() async throws {
        let ctx = try makeContext()
        let consent = InMemoryAgentConsentStore()   // nothing granted
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: "how did last week go?")

        guard case .consentRequired(let scope) = outcome else {
            return XCTFail("expected .consentRequired, got \(outcome)")
        }
        XCTAssertEqual(scope, "workout")
        let count = await provider.sendCount
        XCTAssertEqual(count, 0, "no provider call when consent is absent")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0,
                       "a consent-blocked turn writes NO AgentTurn")
    }

    // MARK: - Enforcement: consent granted

    func testConsentGranted_runsNormally_writesOneAgentTurn() async throws {
        let ctx = try makeContext()
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)   // current version
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: "how did last week go?")

        guard case .ran(let turn) = outcome else {
            return XCTFail("expected .ran, got \(outcome)")
        }
        XCTAssertEqual(turn.statusKind, .completed)
        let count = await provider.sendCount
        XCTAssertEqual(count, 1, "the turn runs normally with consent")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "one AgentTurn as before")
    }

    // MARK: - Enforcement: an explicit DECLINE is not consent

    func testConsentDeclined_returnsConsentRequired() async throws {
        let ctx = try makeContext()
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: false, scope: .workout)
        let (loop, provider) = makeLoop(context: ctx, consent: consent)

        let outcome = await loop.perform(userText: "hi")

        guard case .consentRequired = outcome else {
            return XCTFail("expected .consentRequired for a declined scope, got \(outcome)")
        }
        let count = await provider.sendCount
        XCTAssertEqual(count, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0)
    }

    // MARK: - Versioning: an older-version grant does NOT satisfy the current version

    func testOlderVersionConsent_doesNotSatisfyCurrentVersion() async throws {
        let ctx = try makeContext()
        let consent = InMemoryAgentConsentStore()
        // A grant made against an older consent version than the scope's current one.
        let older = AgentConsentScope.workout.currentVersion - 1
        consent.setDecision(granted: true, scope: .workout, version: older)
        XCTAssertFalse(consent.isGranted(.workout), "older-version grant must not pass the gate")

        let (loop, provider) = makeLoop(context: ctx, consent: consent)
        let outcome = await loop.perform(userText: "hi")
        guard case .consentRequired = outcome else {
            return XCTFail("expected .consentRequired for an out-of-date grant, got \(outcome)")
        }
        let count = await provider.sendCount
        XCTAssertEqual(count, 0)
    }

    // MARK: - Store: round-trips granted state, scope, date, and version (in-memory)

    func testStore_roundTripsAllFields() {
        let fixed = Date(timeIntervalSince1970: 1_800_000_000)
        let store = InMemoryAgentConsentStore(now: { fixed })

        XCTAssertNil(store.record(for: .workout), "no record before any decision")

        store.setDecision(granted: true, scope: .workout, version: 3)
        let r = store.record(for: .workout)
        XCTAssertEqual(r?.scope, "workout")
        XCTAssertEqual(r?.granted, true)
        XCTAssertEqual(r?.decidedAt, fixed)
        XCTAssertEqual(r?.version, 3)
    }

    // MARK: - No auto-grant: a fresh store grants nothing

    func testFreshStore_grantsNothing() {
        let store = InMemoryAgentConsentStore()
        XCTAssertFalse(store.isGranted(.workout), "consent is never assumed")
    }
}
