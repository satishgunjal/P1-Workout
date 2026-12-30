import XCTest
@testable import FitLog

/// P8 — consent records per provider (feature "coach-claude-provider", slice 5, decision 11), and P10's pure half —
/// the consent prompt's sentence by provider (decision 13).
///
/// `UserDefaultsAgentConsentStore` reads and writes the record of the provider chosen at that moment: OpenAI's under
/// `fitlog.agent.consent.workout` (the key used before there were two providers), Anthropic's under
/// `fitlog.agent.consent.workout.anthropic`. A grant or a decline for one never changes the other's record. With
/// nothing chosen the record is Anthropic's, the app's default (feature "coach-claude-default", slice 7, P12), so a
/// test about OpenAI chooses it explicitly. Every
/// store here is over its own `UserDefaults(suiteName: "AIProviderConsentStoreTests.<UUID>")`, removed at teardown —
/// never `.standard` — with an in-memory choice and a fixed clock. The keys are written as literals on purpose.
@MainActor
final class AIProviderConsentStoreTests: XCTestCase {

    private let openAIKey = "fitlog.agent.consent.workout"
    private let anthropicKey = "fitlog.agent.consent.workout.anthropic"
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)

    private var suiteName = ""
    private var suite: UserDefaults!
    private var choice: InMemoryAIProviderChoiceStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        let name = "AIProviderConsentStoreTests.\(UUID().uuidString)"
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

    // MARK: - P8: one record per provider

    func testOpenAIChosen_grantWritesOnlyTheOldKey() {
        let store = makeStore()
        choice.setProvider(.openAI)
        XCTAssertEqual(choice.provider, .openAI, "OpenAI is chosen explicitly")

        store.setDecision(granted: true, scope: .workout)

        XCTAssertEqual(keys(), [openAIKey], "only the old key is written")
        let record = raw(openAIKey)
        XCTAssertEqual(record?.granted, true)
        XCTAssertEqual(record?.scope, "workout")
        XCTAssertEqual(record?.version, 2)
        XCTAssertEqual(record?.decidedAt, fixed)
        XCTAssertNil(suite.object(forKey: anthropicKey), "nothing under the Anthropic key")
        XCTAssertTrue(store.isGranted(.workout))
    }

    func testAnthropicChosen_readsNotGranted_declineLeavesOpenAI_grantWritesOnlyAnthropic() {
        let store = makeStore()
        choice.setProvider(.openAI)
        store.setDecision(granted: true, scope: .workout)
        guard let openAIData = suite.data(forKey: openAIKey) else {
            return XCTFail("a grant under OpenAI writes the old key")
        }

        choice.setProvider(.anthropic)
        XCTAssertFalse(store.isGranted(.workout), "OpenAI's grant does not count for Anthropic")
        XCTAssertNil(store.record(for: .workout), "Anthropic has no record yet")

        store.setDecision(granted: false, scope: .workout)
        XCTAssertEqual(raw(anthropicKey)?.granted, false, "the decline is Anthropic's record")
        XCTAssertFalse(store.isGranted(.workout))
        XCTAssertEqual(suite.data(forKey: openAIKey), openAIData, "the decline leaves OpenAI's record byte for byte")
        XCTAssertEqual(raw(openAIKey)?.granted, true, "OpenAI's record is still granted")

        store.setDecision(granted: true, scope: .workout)
        XCTAssertEqual(raw(anthropicKey)?.granted, true, "the grant is Anthropic's record")
        XCTAssertEqual(raw(anthropicKey)?.decidedAt, fixed)
        XCTAssertTrue(store.isGranted(.workout))
        XCTAssertEqual(suite.data(forKey: openAIKey), openAIData, "the grant leaves OpenAI's record byte for byte")
        XCTAssertEqual(keys(), [openAIKey, anthropicKey], "exactly the two records")

        choice.setProvider(.openAI)
        XCTAssertTrue(store.isGranted(.workout), "back to OpenAI: its own grant")
    }

    func testDeclineForOpenAI_leavesAnthropicGranted() {
        let store = makeStore()
        choice.setProvider(.anthropic)
        store.setDecision(granted: true, scope: .workout)
        guard let anthropicData = suite.data(forKey: anthropicKey) else {
            return XCTFail("a grant under Anthropic writes the Anthropic key")
        }
        XCTAssertEqual(keys(), [anthropicKey], "only the Anthropic key is written")

        choice.setProvider(.openAI)
        XCTAssertFalse(store.isGranted(.workout), "Anthropic's grant does not count for OpenAI")
        store.setDecision(granted: false, scope: .workout)
        XCTAssertEqual(raw(openAIKey)?.granted, false, "the decline is OpenAI's record")
        XCTAssertFalse(store.isGranted(.workout))
        XCTAssertEqual(suite.data(forKey: anthropicKey), anthropicData,
                       "the decline leaves Anthropic's record byte for byte")
        XCTAssertEqual(keys(), [openAIKey, anthropicKey])

        choice.setProvider(.anthropic)
        XCTAssertTrue(store.isGranted(.workout), "Anthropic is still granted")
    }

    func testGrantStoredBeforeThisFeature_countsForOpenAIOnly() throws {
        // Of version 2: a stored workout grant of version 1 no longer counts for any provider (AgentConsentVersionTests).
        let earlier = AgentConsentRecord(scope: "workout", granted: true, decidedAt: fixed, version: 2)
        suite.set(try JSONEncoder().encode(earlier), forKey: openAIKey)
        let store = makeStore()

        XCTAssertNil(store.record(for: .workout), "nothing chosen: the earlier grant is not the default's")
        XCTAssertFalse(store.isGranted(.workout), "nothing chosen: the earlier grant does not count")

        choice.setProvider(.openAI)
        XCTAssertTrue(store.isGranted(.workout), "the earlier grant counts once OpenAI is chosen")
        XCTAssertEqual(store.record(for: .workout), earlier)

        choice.setProvider(.anthropic)
        XCTAssertNil(store.record(for: .workout), "the earlier grant is not Anthropic's")
        XCTAssertFalse(store.isGranted(.workout), "and does not count for Anthropic")

        XCTAssertEqual(keys(), [openAIKey], "reads write nothing")
        XCTAssertEqual(raw(openAIKey), earlier)
    }

    func testAnthropicGrantAlone_doesNotCountForOpenAI() {
        let store = makeStore()
        choice.setProvider(.anthropic)
        store.setDecision(granted: true, scope: .workout)
        XCTAssertTrue(store.isGranted(.workout))

        choice.setProvider(.openAI)
        XCTAssertNil(store.record(for: .workout), "OpenAI has no record")
        XCTAssertFalse(store.isGranted(.workout), "Anthropic's grant does not count for OpenAI")
        XCTAssertEqual(keys(), [anthropicKey], "nothing was copied to the old key")
    }

    func testNoChoiceGiven_inTheUnitTestHost_usesAnthropicsKey() {
        let store = UserDefaultsAgentConsentStore(defaults: suite)
        store.setDecision(granted: true, scope: .workout)
        XCTAssertEqual(keys(), [anthropicKey], "the app's choice in a unit-test host is Anthropic, the default")
        XCTAssertTrue(store.isGranted(.workout))
    }

    /// P12 (feature "coach-claude-default", slice 7): with NOTHING chosen, a workout grant writes only Anthropic's
    /// record; on a second clean suite, a grant existing only under OpenAI's (old) key does not count for a fresh
    /// choice, and counts once OpenAI is chosen on that same choice store.
    func testNothingChosen_workoutGrantWritesOnlyAnthropicsRecord_oldRecordCountsOnlyOnceOpenAIIsChosen() throws {
        let store = makeStore()
        store.setDecision(granted: true, scope: .workout)
        XCTAssertEqual(raw(anthropicKey)?.granted, true, "the grant is Anthropic's record")
        XCTAssertEqual(raw(anthropicKey)?.decidedAt, fixed)
        XCTAssertNil(suite.object(forKey: openAIKey), "nothing under OpenAI's key")
        XCTAssertEqual(keys(), [anthropicKey])

        let secondName = "AIProviderConsentStoreTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: secondName)?.removePersistentDomain(forName: secondName) }
        let second = try XCTUnwrap(UserDefaults(suiteName: secondName))
        let old = AgentConsentRecord(scope: "workout", granted: true, decidedAt: fixed, version: 2)
        second.set(try JSONEncoder().encode(old), forKey: openAIKey)
        let freshChoice = InMemoryAIProviderChoiceStore()
        let clock = self.fixed
        let secondStore = UserDefaultsAgentConsentStore(defaults: second, choice: freshChoice, now: { clock })

        XCTAssertFalse(secondStore.isGranted(.workout), "OpenAI's record alone does not count with nothing chosen")
        XCTAssertNil(secondStore.record(for: .workout))

        freshChoice.setProvider(.openAI)
        XCTAssertTrue(secondStore.isGranted(.workout), "it counts once OpenAI is chosen")
        XCTAssertEqual(Set((second.persistentDomain(forName: secondName) ?? [:]).keys), [openAIKey],
                       "reads write nothing")
    }

    // MARK: - P10: the prompt's sentence, exactly

    func testPromptSentence_openAI_exact() {
        XCTAssertEqual(AgentConsentPrompt.sentence(for: .openAI),
                       "To answer, Coach sends your logged sets, notes, dates, and body weight to the OpenAI API. Nothing is sent until you allow it.")
    }

    func testPromptSentence_anthropic_exact() {
        XCTAssertEqual(AgentConsentPrompt.sentence(for: .anthropic),
                       "To answer, Coach sends your logged sets, notes, dates, and body weight to Anthropic's Claude API. Nothing is sent until you allow it.")
    }

    /// P24 (feature "coach-figures-from-the-app"): the workout scope's data summary names body weight.
    func testWorkoutDataSummary_namesBodyWeight_exact() {
        XCTAssertEqual(AgentConsentScope.workout.dataSummary,
                       "your workouts — the sets, notes, dates, and body weight you have logged")
    }
}
