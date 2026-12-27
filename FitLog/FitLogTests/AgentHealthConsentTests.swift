import XCTest
@testable import FitLog

/// P1 — Health consent records (feature "coach-health-readiness", decisions 1 and 3; agent-layer A49).
///
/// The `health` scope is a record of its own, kept per provider by the same key function as the workout consent:
/// OpenAI's under `fitlog.agent.consent.health`, Anthropic's under `fitlog.agent.consent.health.anthropic`. A workout
/// grant never satisfies the Health gate and the reverse; an older-version Health grant does not count. With nothing
/// chosen the record is Anthropic's, the app's default (feature "coach-claude-default", slice 7, P12), so a test
/// about OpenAI chooses it explicitly. Every store
/// here is over its own `UserDefaults(suiteName: "AgentHealthConsentTests.<UUID>")`, removed at teardown — never
/// `.standard` — with an in-memory choice and a fixed clock. The keys are written as literals on purpose.
@MainActor
final class AgentHealthConsentTests: XCTestCase {

    private let openAIHealthKey = "fitlog.agent.consent.health"
    private let anthropicHealthKey = "fitlog.agent.consent.health.anthropic"
    private let openAIWorkoutKey = "fitlog.agent.consent.workout"
    private let anthropicWorkoutKey = "fitlog.agent.consent.workout.anthropic"
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)

    private var suiteName = ""
    private var suite: UserDefaults!
    private var choice: InMemoryAIProviderChoiceStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AgentHealthConsentTests.\(UUID().uuidString)"
        suiteName = name
        suite = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        choice = InMemoryAIProviderChoiceStore()
    }

    private func makeStore() -> UserDefaultsAgentConsentStore {
        let fixed = self.fixed
        return UserDefaultsAgentConsentStore(defaults: suite, choice: choice, now: { fixed })
    }

    /// The record stored under `key`, decoded, or nil when nothing (or nothing readable) is there.
    private func raw(_ key: String) -> AgentConsentRecord? {
        guard let data = suite.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(AgentConsentRecord.self, from: data)
    }

    /// The suite's persistent-domain keys.
    private func keys() -> Set<String> {
        Set((suite.persistentDomain(forName: suiteName) ?? [:]).keys)
    }

    // MARK: - P1: the scope

    /// P1: the scope's word, version and summary, exactly.
    func testHealthScope_rawValueVersionAndSummary() {
        XCTAssertEqual(AgentConsentScope.health.rawValue, "health")
        XCTAssertEqual(AgentConsentScope.health.currentVersion, 1)
        XCTAssertEqual(AgentConsentScope.health.dataSummary,
                       "your readiness and Apple Health figures — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps")
    }

    // MARK: - P1: one Health record per provider

    /// P1: with OpenAI chosen, a Health grant writes only OpenAI's Health record — nothing under either workout key or
    /// Anthropic's Health key.
    func testOpenAIChosen_healthGrantWritesOnlyOpenAIsHealthKey() {
        let store = makeStore()
        choice.setProvider(.openAI)
        XCTAssertEqual(choice.provider, .openAI, "OpenAI is chosen explicitly")

        store.setDecision(granted: true, scope: .health)

        XCTAssertEqual(keys(), [openAIHealthKey], "only OpenAI's Health key is written")
        let record = raw(openAIHealthKey)
        XCTAssertEqual(record?.scope, "health")
        XCTAssertEqual(record?.granted, true)
        XCTAssertEqual(record?.version, 1)
        XCTAssertEqual(record?.decidedAt, fixed)
        XCTAssertNil(suite.object(forKey: openAIWorkoutKey), "nothing under OpenAI's workout key")
        XCTAssertNil(suite.object(forKey: anthropicHealthKey), "nothing under Anthropic's Health key")
        XCTAssertNil(suite.object(forKey: anthropicWorkoutKey), "nothing under Anthropic's workout key")
        XCTAssertTrue(store.isGranted(.health))
    }

    /// P1: OpenAI's Health grant does not count for Anthropic, and Anthropic's grant writes only its own key, leaving
    /// OpenAI's record byte for byte.
    func testAnthropicChosen_readsHealthNotGranted_grantWritesOnlyAnthropicsHealthKey() {
        let store = makeStore()
        choice.setProvider(.openAI)
        store.setDecision(granted: true, scope: .health)
        guard let openAIData = suite.data(forKey: openAIHealthKey) else {
            return XCTFail("a Health grant under OpenAI writes OpenAI's Health key")
        }

        choice.setProvider(.anthropic)
        XCTAssertFalse(store.isGranted(.health), "OpenAI's Health grant does not count for Anthropic")
        XCTAssertNil(store.record(for: .health), "Anthropic has no Health record yet")

        store.setDecision(granted: true, scope: .health)
        XCTAssertEqual(keys(), [openAIHealthKey, anthropicHealthKey], "exactly the two Health records")
        XCTAssertEqual(raw(anthropicHealthKey)?.scope, "health")
        XCTAssertEqual(raw(anthropicHealthKey)?.granted, true)
        XCTAssertEqual(raw(anthropicHealthKey)?.version, 1)
        XCTAssertTrue(store.isGranted(.health))
        XCTAssertEqual(suite.data(forKey: openAIHealthKey), openAIData,
                       "Anthropic's grant leaves OpenAI's Health record byte for byte")
        XCTAssertNil(suite.object(forKey: openAIWorkoutKey))
        XCTAssertNil(suite.object(forKey: anthropicWorkoutKey))
    }

    // MARK: - P1: the scopes never stand in for each other

    /// P1: a granted workout record alone reads Health not granted (OpenAI chosen explicitly).
    func testWorkoutGrantAlone_readsHealthNotGranted() {
        let store = makeStore()
        choice.setProvider(.openAI)
        store.setDecision(granted: true, scope: .workout)

        XCTAssertTrue(store.isGranted(.workout))
        XCTAssertFalse(store.isGranted(.health), "the workout record never satisfies the Health gate")
        XCTAssertNil(store.record(for: .health))
        XCTAssertEqual(keys(), [openAIWorkoutKey])
    }

    /// P1: a granted Health record alone reads workout not granted.
    func testHealthGrantAlone_readsWorkoutNotGranted() {
        let store = makeStore()
        store.setDecision(granted: true, scope: .health)

        XCTAssertTrue(store.isGranted(.health))
        XCTAssertFalse(store.isGranted(.workout), "the Health record never satisfies the workout gate")
        XCTAssertNil(store.record(for: .workout))
    }

    /// P1: a granted Health record of version 0 does not count (seeded under OpenAI's Health key, OpenAI chosen
    /// explicitly).
    func testHealthRecordOfVersionZero_readsNotGranted() throws {
        let older = AgentConsentRecord(scope: "health", granted: true, decidedAt: fixed, version: 0)
        suite.set(try JSONEncoder().encode(older), forKey: openAIHealthKey)
        choice.setProvider(.openAI)
        let store = makeStore()

        XCTAssertEqual(store.record(for: .health), older, "the record is read")
        XCTAssertFalse(store.isGranted(.health), "an older-version Health grant is not accepted")
    }

    // MARK: - P12 (feature "coach-claude-default", slice 7): nothing chosen is Anthropic

    /// P12: with NOTHING chosen, a Health grant writes only Anthropic's Health record; on a second clean suite, a
    /// Health grant existing only under OpenAI's (old) key does not count for a fresh choice, and counts once OpenAI is
    /// chosen on that same choice store.
    func testNothingChosen_healthGrantWritesOnlyAnthropicsRecord_oldRecordCountsOnlyOnceOpenAIIsChosen() throws {
        let store = makeStore()
        store.setDecision(granted: true, scope: .health)
        XCTAssertEqual(raw(anthropicHealthKey)?.scope, "health")
        XCTAssertEqual(raw(anthropicHealthKey)?.granted, true, "the grant is Anthropic's Health record")
        XCTAssertNil(suite.object(forKey: openAIHealthKey), "nothing under OpenAI's Health key")
        XCTAssertEqual(keys(), [anthropicHealthKey])

        let secondName = "AgentHealthConsentTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: secondName)?.removePersistentDomain(forName: secondName) }
        let second = try XCTUnwrap(UserDefaults(suiteName: secondName))
        let old = AgentConsentRecord(scope: "health", granted: true, decidedAt: fixed, version: 1)
        second.set(try JSONEncoder().encode(old), forKey: openAIHealthKey)
        let freshChoice = InMemoryAIProviderChoiceStore()
        let clock = fixed
        let secondStore = UserDefaultsAgentConsentStore(defaults: second, choice: freshChoice, now: { clock })

        XCTAssertFalse(secondStore.isGranted(.health), "OpenAI's Health record alone does not count with nothing chosen")
        XCTAssertNil(secondStore.record(for: .health))

        freshChoice.setProvider(.openAI)
        XCTAssertTrue(secondStore.isGranted(.health), "it counts once OpenAI is chosen")
        XCTAssertEqual(Set((second.persistentDomain(forName: secondName) ?? [:]).keys), [openAIHealthKey],
                       "reads write nothing")
    }

    // MARK: - The one consent source

    /// The consent source's pure mode: a UI-test launch holds one in-memory store; anything else the UserDefaults one.
    func testConsentSourceMode() {
        XCTAssertEqual(AgentHealthConsentSource.mode(isUITestLaunch: true), .launchMemory)
        XCTAssertEqual(AgentHealthConsentSource.mode(isUITestLaunch: false), .stored)
    }
}
