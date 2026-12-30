import XCTest
import SwiftData
@testable import FitLog

/// P17 — what the Permissions switches on Settings → Coach store (feature "coach-health-readiness", decisions 32 to
/// 35; docs/features/settings-export.md "The Coach screen"; agent-layer A49).
///
/// Through `SettingsCoachPermissionsModel` — the same methods the switches and the alert buttons call — with an
/// injected cutoff store and a fixed clock: on an in-memory consent store, Allow on the Health alert grants Health and
/// nothing for workout; Workout Data off declines workout and leaves the Health record as it was; Turn Off declines
/// Health AND sets the cutoff to the clock's now; Cancel on any alert changes neither store; and after Turn Off a loop
/// built for the next turn offers `request_health_access`, not `get_readiness`. On the UserDefaults consent store (an
/// injected suite, an injected provider choice) the switches read the chosen provider's records. The footnote and the
/// alerts' words follow the chosen provider. Every expected sentence is a literal, never the app's constant.
@MainActor
final class CoachHealthPermissionsTests: XCTestCase {

    /// The cutoff in memory only.
    private final class MemoryCutoff: ConversationCutoffStore {
        var stored: Date?
        func cutoff() -> Date? { stored }
        func setCutoff(_ date: Date) { stored = date }
    }

    /// Records every request; answers with text and completes, so a turn is one request.
    @MainActor private final class CountingProvider: LLMProvider {
        private(set) var requests: [LLMRequest] = []

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("An answer."))
                continuation.yield(.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    /// Apple Health connected; never expected to be read here.
    @MainActor private final class FakeReadiness: AgentHealthReadinessSource {
        var accessState: ReadinessAccessState = .connected
        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strain: ReadinessStrain = .none
        var trends: ReadinessTrends = .none
        var lastRefreshed: Date?
        var isRefreshing = false
        func refresh() async {}
    }

    private let fixedNow = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // The approved words, character for character.
    private let openAIFootnote = "What Coach may send to the OpenAI API to answer your questions. Turning Health Data off also clears your Coach conversation."
    private let anthropicFootnote = "What Coach may send to Anthropic's Claude API to answer your questions. Turning Health Data off also clears your Coach conversation."
    private let openAIWorkout = "To answer, Coach sends your logged sets, notes, dates, and body weight to the OpenAI API. Nothing is sent until you allow it."
    private let anthropicWorkout = "To answer, Coach sends your logged sets, notes, dates, and body weight to Anthropic's Claude API. Nothing is sent until you allow it."
    private let openAIHealth = "To answer, Coach sends your readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps — to the OpenAI API. Nothing is sent until you allow it."
    private let anthropicHealth = "To answer, Coach sends your readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps — to Anthropic's Claude API. Nothing is sent until you allow it."
    private let turnOffMessage = "Coach stops reading your Health data. Your Coach conversation is cleared too, because earlier answers may hold Health figures — nothing is deleted, and this can't be undone here."

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeModel(_ consent: AgentConsentStore, _ cutoff: MemoryCutoff,
                           choice: AIProviderChoiceStore? = nil) -> SettingsCoachPermissionsModel {
        SettingsCoachPermissionsModel(consent: consent, cutoffStore: cutoff,
                                      choice: choice ?? InMemoryAIProviderChoiceStore(), now: { self.fixedNow })
    }

    // MARK: - P17: the in-memory consent store

    /// Health on → the Health allow alert, the switch still off, nothing recorded; Allow → a granted Health record and
    /// nothing for workout; no cutoff.
    func testHealthOn_raisesItsAlert_andAllowGrantsHealthOnly() {
        let consent = InMemoryAgentConsentStore()
        let cutoff = MemoryCutoff()
        let model = makeModel(consent, cutoff)

        model.healthSwitchChanged(to: true)
        XCTAssertEqual(model.pendingAlert, .allowHealth, "turning Health on raises its alert")
        XCTAssertFalse(model.isHealthOn, "the switch stays off until the alert is answered")
        XCTAssertNil(consent.record(for: .health), "turning the switch on grants nothing by itself")

        model.allowTapped()
        XCTAssertNil(model.pendingAlert)
        XCTAssertEqual(consent.record(for: .health)?.granted, true, "Allow records a granted Health consent")
        XCTAssertEqual(consent.record(for: .health)?.version, AgentConsentScope.health.currentVersion)
        XCTAssertNil(consent.record(for: .workout), "and nothing for workout")
        XCTAssertTrue(model.isHealthOn, "the switch reads on")
        XCTAssertFalse(model.isWorkoutOn)
        XCTAssertNil(cutoff.stored, "a grant sets no cutoff")
    }

    /// Workout on → the workout allow alert, still off; Allow → a granted workout record, nothing for Health.
    func testWorkoutOn_raisesItsAlert_andAllowGrantsWorkoutOnly() {
        let consent = InMemoryAgentConsentStore()
        let cutoff = MemoryCutoff()
        let model = makeModel(consent, cutoff)

        model.workoutSwitchChanged(to: true)
        XCTAssertEqual(model.pendingAlert, .allowWorkout)
        XCTAssertFalse(model.isWorkoutOn, "the switch stays off until the alert is answered")
        XCTAssertNil(consent.record(for: .workout))

        model.allowTapped()
        XCTAssertNil(model.pendingAlert)
        XCTAssertEqual(consent.record(for: .workout)?.granted, true, "Allow records a granted workout consent")
        XCTAssertNil(consent.record(for: .health), "and nothing for Health")
        XCTAssertTrue(model.isWorkoutOn)
        XCTAssertNil(cutoff.stored)
    }

    /// Both granted; Workout off → a declined workout record at once, no alert, the Health record the same value.
    func testWorkoutOff_declinesWorkoutAtOnce_noAlert_healthRecordUnchanged() {
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let healthBefore = consent.record(for: .health)
        let cutoff = MemoryCutoff()
        let model = makeModel(consent, cutoff)
        XCTAssertTrue(model.isWorkoutOn)

        model.workoutSwitchChanged(to: false)

        XCTAssertNil(model.pendingAlert, "Workout Data off raises no alert")
        XCTAssertEqual(consent.record(for: .workout)?.granted, false, "a declined workout record")
        XCTAssertEqual(consent.record(for: .health), healthBefore, "the Health record is exactly as it was")
        XCTAssertFalse(model.isWorkoutOn)
        XCTAssertTrue(model.isHealthOn)
        XCTAssertNil(cutoff.stored, "Workout Data off sets no cutoff")
    }

    /// Both granted; Health off → the turn-off alert, Health still on, nothing recorded; Turn Off → a declined Health
    /// record, the cutoff at the clock's now, the workout record unchanged.
    func testHealthOff_turnOff_declinesHealth_setsTheCutoffToNow_workoutUnchanged() {
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let workoutBefore = consent.record(for: .workout)
        let healthBefore = consent.record(for: .health)
        let cutoff = MemoryCutoff()
        let model = makeModel(consent, cutoff)

        model.healthSwitchChanged(to: false)
        XCTAssertEqual(model.pendingAlert, .turnOffHealth, "Health Data off asks first")
        XCTAssertTrue(model.isHealthOn, "the switch stays on until the alert is answered")
        XCTAssertEqual(consent.record(for: .health), healthBefore, "nothing recorded yet")
        XCTAssertNil(cutoff.stored, "no cutoff yet")

        model.turnOffTapped()
        XCTAssertNil(model.pendingAlert)
        XCTAssertEqual(consent.record(for: .health)?.granted, false, "a declined Health record")
        XCTAssertEqual(cutoff.stored, fixedNow, "the conversation cutoff is the clock's now")
        XCTAssertEqual(consent.record(for: .workout), workoutBefore, "the workout consent is not taken back")
        XCTAssertFalse(model.isHealthOn)
        XCTAssertTrue(model.isWorkoutOn)
    }

    /// Cancel on each of the three alerts → the consent records and the cutoff exactly as they were.
    func testCancel_onEachAlert_changesNeitherStore() {
        // The two allow alerts, from nothing granted.
        for scope in [AgentConsentScope.workout, .health] {
            let consent = InMemoryAgentConsentStore()
            let cutoff = MemoryCutoff()
            let model = makeModel(consent, cutoff)
            if scope == .workout { model.workoutSwitchChanged(to: true) } else { model.healthSwitchChanged(to: true) }
            XCTAssertNotNil(model.pendingAlert, "\(scope): the alert is up")

            model.cancelTapped()

            XCTAssertNil(model.pendingAlert, "\(scope): Cancel closes the alert")
            XCTAssertNil(consent.record(for: .workout), "\(scope): Cancel records nothing for workout")
            XCTAssertNil(consent.record(for: .health), "\(scope): Cancel records nothing for Health")
            XCTAssertNil(cutoff.stored, "\(scope): the cutoff stays unset")
            XCTAssertFalse(model.isWorkoutOn)
            XCTAssertFalse(model.isHealthOn)
        }

        // The turn-off alert, from both granted.
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let workoutBefore = consent.record(for: .workout)
        let healthBefore = consent.record(for: .health)
        let cutoff = MemoryCutoff()
        let model = makeModel(consent, cutoff)
        model.healthSwitchChanged(to: false)
        XCTAssertEqual(model.pendingAlert, .turnOffHealth)

        model.cancelTapped()

        XCTAssertNil(model.pendingAlert)
        XCTAssertEqual(consent.record(for: .health), healthBefore, "Cancel leaves the Health record as it was")
        XCTAssertEqual(consent.record(for: .workout), workoutBefore)
        XCTAssertNil(cutoff.stored, "Cancel sets no cutoff")
        XCTAssertTrue(model.isHealthOn, "the switch still reads on")
    }

    /// After Turn Off, the next turn's loop — the same consent store, workout granted — offers `request_health_access`
    /// and not `get_readiness`; before it, with Health granted, it offered `get_readiness`.
    func testAfterTurnOff_theNextLoopOffersTheAskTool_notTheFigureTools() async throws {
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let model = makeModel(consent, MemoryCutoff())

        let before = try await firstRequestToolNames(consent: consent)
        XCTAssertTrue(before.contains("get_readiness"), "with Health granted the request offers get_readiness")

        model.healthSwitchChanged(to: false)
        model.turnOffTapped()

        let after = try await firstRequestToolNames(consent: consent)
        XCTAssertTrue(after.contains("request_health_access"), "after Turn Off the request offers the ask tool")
        XCTAssertFalse(after.contains("get_readiness"), "and not get_readiness")
        XCTAssertFalse(after.contains("get_readiness_history"), "and not get_readiness_history")
    }

    // MARK: - P17: the UserDefaults consent store, by provider

    /// OpenAI chosen, Health and workout allowed through the model → on; Anthropic chosen → Health off AND Workout off;
    /// back to OpenAI → on again. No extra call between the choice and the read.
    func testUserDefaultsStore_theSwitchesReadTheChosenProvidersRecords() {
        let defaults = makeTestDefaults()
        let choice = InMemoryAIProviderChoiceStore()
        let consent = UserDefaultsAgentConsentStore(defaults: defaults, choice: choice)
        let model = makeModel(consent, MemoryCutoff(), choice: choice)
        choice.setProvider(.openAI)   // explicit: nothing chosen reads the app's default, Anthropic
        XCTAssertEqual(choice.provider, .openAI)

        model.healthSwitchChanged(to: true)
        model.allowTapped()
        model.workoutSwitchChanged(to: true)
        model.allowTapped()
        XCTAssertTrue(model.isHealthOn, "OpenAI: Health reads on")
        XCTAssertTrue(model.isWorkoutOn, "OpenAI: Workout reads on")

        choice.setProvider(.anthropic)
        XCTAssertFalse(model.isHealthOn, "Anthropic: Health reads off — OpenAI's grant is not Anthropic's")
        XCTAssertFalse(model.isWorkoutOn, "Anthropic: Workout reads off")

        choice.setProvider(.openAI)
        XCTAssertTrue(model.isHealthOn, "back on OpenAI: Health reads on again")
        XCTAssertTrue(model.isWorkoutOn, "back on OpenAI: Workout reads on again")
    }

    /// The footnote and the three alerts' words follow the chosen provider, exactly: with nothing chosen, the app's
    /// default, Anthropic (feature "coach-claude-default", slice 7); after OpenAI is chosen, OpenAI's.
    func testFootnoteAndAlertWords_followTheChosenProvider() {
        let choice = InMemoryAIProviderChoiceStore()
        let model = makeModel(InMemoryAgentConsentStore(), MemoryCutoff(), choice: choice)

        XCTAssertEqual(model.footnote, anthropicFootnote)
        model.healthSwitchChanged(to: true)
        XCTAssertEqual(model.alertTitle, "Send Health data to AI?")
        XCTAssertEqual(model.message(of: .allowHealth), anthropicHealth)
        model.cancelTapped()
        model.workoutSwitchChanged(to: true)
        XCTAssertEqual(model.alertTitle, "Send workout data to AI?")
        XCTAssertEqual(model.message(of: .allowWorkout), anthropicWorkout)
        model.cancelTapped()
        XCTAssertEqual(SettingsCoachPermissionsModel.title(of: .turnOffHealth), "Turn Off Health Data?")
        XCTAssertEqual(model.message(of: .turnOffHealth), turnOffMessage)

        choice.setProvider(.openAI)
        XCTAssertEqual(model.footnote, openAIFootnote)
        XCTAssertEqual(model.message(of: .allowHealth), openAIHealth)
        XCTAssertEqual(model.message(of: .allowWorkout), openAIWorkout)
        XCTAssertEqual(model.message(of: .turnOffHealth), turnOffMessage)
    }

    // MARK: - Helpers

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// The tool names of the first request of one turn, through `AgentLoop.live` with a counting provider, a write
    /// sink and a Health seam (Apple Health connected) on `consent`.
    private func firstRequestToolNames(consent: AgentConsentStore) async throws -> [String] {
        let provider = CountingProvider()
        let loop = AgentLoop.live(context: try makeContext(), provider: provider, consent: consent,
                                  spendGate: UnlimitedAgentSpendGate(), writeSink: WriteProposalSink(),
                                  health: AgentHealthSeam(readiness: FakeReadiness()),
                                  choice: InMemoryAIProviderChoiceStore())
        let outcome = await loop.perform(userText: "Am I ready to train today?")
        guard case .ran = outcome else {
            XCTFail("the workout-consented turn runs — got \(outcome)")
            return []
        }
        return try XCTUnwrap(provider.requests.first, "one request was made").tools.map(\.name)
    }
}
