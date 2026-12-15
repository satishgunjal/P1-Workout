import XCTest
import SwiftData
@testable import FitLog

/// P12 — no Health answer goes to a provider without the Health consent (feature "coach-health-readiness", agent-layer
/// A49; the fix of review finding R3-2:F1; coach.md "The Health data card").
///
/// The Health consent is kept per provider, so after a switch of provider in Developer Tools the newly chosen
/// provider's Health consent is not granted while the conversation can still hold earlier answers that read Health.
/// When the store holds a VISIBLE answered turn whose stored tool calls name `get_readiness` (or
/// `get_readiness_history`) and the chosen provider's Health consent is NOT granted, a typed send sets the conversation
/// cutoff to now BEFORE the provider receives that turn's first request. With the Health consent granted, with no
/// visible turn that read Health, or with the Health turn already hidden by an earlier cutoff, no new cutoff is set.
///
/// Every turn runs through the real `CoachModel` → `AgentLoop.live` path, with an in-memory store, an in-memory
/// consent store (workout granted), a recording in-memory cutoff store, a scripted recording provider that notes the
/// cutoff at each request, a fake readiness source and an unlimited spend gate. Never the real UserDefaults, keychain
/// or store; never a real provider call.
@MainActor
final class CoachHealthProviderSwitchTests: XCTestCase {

    // MARK: - Stubs

    /// An in-memory clear-conversation cutoff that records what is set — never the real one. It keeps the Health-answer
    /// marker too, in memory, as the production store keeps it beside the cutoff.
    private final class RecordingCutoff: ConversationCutoffStore, @unchecked Sendable {
        private(set) var date: Date?
        private(set) var healthMarker: Date?
        init(_ date: Date?) { self.date = date }
        func cutoff() -> Date? { date }
        func setCutoff(_ date: Date) { self.date = date }
        func healthAnswerMarker() -> Date? { healthMarker }
        func setHealthAnswerMarker(_ date: Date) { healthMarker = date }
    }

    /// One scripted round per `send`, in order, recording every request. A request past the script answers "ok".
    @MainActor private final class ScriptedRecordingProvider: LLMProvider {
        private var rounds: [[LLMEvent]]
        private(set) var requests: [LLMRequest] = []

        init(_ rounds: [[LLMEvent]]) { self.rounds = rounds }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events: [LLMEvent] = rounds.isEmpty ? [.textDelta("ok"), .completed] : rounds.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task {
                    for event in events { continuation.yield(event) }
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// Answers every request with plain text, and notes the cutoff store's date at the moment each request arrives.
    @MainActor private final class CutoffNotingProvider: LLMProvider {
        private let cutoff: RecordingCutoff
        private(set) var requests: [LLMRequest] = []
        /// The cutoff's date when each request arrived, in order (nil = no cutoff set then).
        private(set) var cutoffAtRequest: [Date?] = []

        init(cutoff: RecordingCutoff) { self.cutoff = cutoff }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            cutoffAtRequest.append(cutoff.date)
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task {
                    continuation.yield(.textDelta("Your last session looked solid."))
                    continuation.yield(.completed)
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// Apple Health connected, with nothing to read: these tests never call a Health tool.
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

    // MARK: - Harness

    /// The JSON shape the loop stores in `AgentTurn.toolCallsJSON`: an array of `{name, arguments}`.
    private let readinessCallsJSON = #"[{"name":"get_readiness","arguments":"{}"}]"#
    private let noHealthCallsJSON = #"[{"name":"get_recent_sessions","arguments":"{}"}]"#

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Workout consent granted; Health consent granted only when asked (never decided otherwise, as after a switch).
    private func consent(healthGranted: Bool) -> InMemoryAgentConsentStore {
        let store = InMemoryAgentConsentStore()
        store.setDecision(granted: true, scope: .workout)
        if healthGranted { store.setDecision(granted: true, scope: .health) }
        return store
    }

    /// An earlier answered turn, created at `createdAt`, whose stored tool calls are `toolCallsJSON`.
    private func insertEarlierTurn(_ ctx: ModelContext, toolCallsJSON: String, createdAt: Date) throws {
        ctx.insert(AgentTurn(createdAt: createdAt, userText: "Am I ready to train today?",
                             responseText: "Your readiness today is Ready to train.", status: "completed",
                             modelId: "test-model", reasoningEffort: "low", promptVersion: "test",
                             toolCallsJSON: toolCallsJSON))
        try ctx.save()
    }

    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// Builds the model over `ctx`, `consent` and `cutoff`, types a question, sends it and waits for it to settle.
    private func send(_ ctx: ModelContext, consent: AgentConsentStore, cutoff: RecordingCutoff,
                      file: StaticString = #filePath, line: UInt = #line) async -> CutoffNotingProvider {
        let provider = CutoffNotingProvider(cutoff: cutoff)
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { provider }, cutoffStore: cutoff,
                           spendGate: UnlimitedAgentSpendGate(), healthReadiness: FakeReadiness())
        m.input = "How did my last session go?"
        m.sendTapped()
        await wait { !provider.requests.isEmpty && m.phase != .running }
        XCTAssertFalse(provider.requests.isEmpty, "the turn ran: the provider received its request", file: file, line: line)
        XCTAssertEqual(m.phase, .completed, "the turn settled", file: file, line: line)
        return provider
    }

    // MARK: - P12

    func testTypedSend_withAVisibleHealthAnswer_andHealthNotGranted_setsTheCutoffBeforeTheRequest() async throws {
        let ctx = try makeContext()
        try insertEarlierTurn(ctx, toolCallsJSON: readinessCallsJSON, createdAt: Date().addingTimeInterval(-3600))
        let cutoff = RecordingCutoff(nil)
        let beforeSend = Date()

        let provider = await send(ctx, consent: consent(healthGranted: false), cutoff: cutoff)

        let atFirstRequest = try XCTUnwrap(provider.cutoffAtRequest.first ?? nil,
                                           "the cutoff was already set when the first request reached the provider")
        XCTAssertGreaterThanOrEqual(atFirstRequest, beforeSend,
                                    "the cutoff is now — it hides the earlier Health answer from this request")
        XCTAssertNotNil(cutoff.date, "the cutoff stays set after the turn")
    }

    func testTypedSend_withHealthGranted_setsNoCutoff() async throws {
        let ctx = try makeContext()
        try insertEarlierTurn(ctx, toolCallsJSON: readinessCallsJSON, createdAt: Date().addingTimeInterval(-3600))
        let cutoff = RecordingCutoff(nil)

        let provider = await send(ctx, consent: consent(healthGranted: true), cutoff: cutoff)

        XCTAssertEqual(provider.cutoffAtRequest.first ?? nil, nil,
                       "with the chosen provider's Health consent granted, no cutoff is set before the request")
        XCTAssertNil(cutoff.date, "with the Health consent granted, the conversation is left as it is")
    }

    func testTypedSend_withNoVisibleHealthAnswer_setsNoCutoff() async throws {
        let ctx = try makeContext()
        try insertEarlierTurn(ctx, toolCallsJSON: noHealthCallsJSON, createdAt: Date().addingTimeInterval(-3600))
        let cutoff = RecordingCutoff(nil)

        _ = await send(ctx, consent: consent(healthGranted: false), cutoff: cutoff)

        XCTAssertNil(cutoff.date, "an earlier answer that read no Health figure sets no cutoff, even without the consent")
    }

    func testTypedSend_withAHealthAnswerAlreadyHidden_leavesTheOldCutoff() async throws {
        let ctx = try makeContext()
        let oldCutoff = Date().addingTimeInterval(-60)
        try insertEarlierTurn(ctx, toolCallsJSON: readinessCallsJSON, createdAt: Date().addingTimeInterval(-3600))
        let cutoff = RecordingCutoff(oldCutoff)

        _ = await send(ctx, consent: consent(healthGranted: false), cutoff: cutoff)

        XCTAssertEqual(cutoff.date, oldCutoff,
                       "a Health answer already behind the cutoff is not visible, so no new cutoff is set")
    }

    // MARK: - P12 after the retention trim (review R3-1:F1)

    /// One typed Coach turn through the model: round 1 calls `tool`, round 2 answers. The user then rates it thumbs-up
    /// and the real retention pass runs, trimming its stored tool calls to "[]" (LOCKED #4's short trace).
    private func settleRateAndTrim(callingTool tool: String, _ ctx: ModelContext, consent: AgentConsentStore,
                                   cutoff: RecordingCutoff, file: StaticString = #filePath,
                                   line: UInt = #line) async throws {
        let provider = ScriptedRecordingProvider([
            [.toolCall(id: "call_1", name: tool, argumentsJSON: "{}"),
             .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed],
            [.textDelta("Going by what I read, a normal session today looks fine."), .completed],
        ])
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { provider }, cutoffStore: cutoff,
                           spendGate: UnlimitedAgentSpendGate(), healthReadiness: FakeReadiness())
        m.input = "Am I ready to train today?"
        m.sendTapped()
        await wait { provider.requests.count == 2 && m.phase != .running }
        XCTAssertEqual(m.phase, .completed, "the turn settled", file: file, line: line)
        let turn = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentTurn>()).first, file: file, line: line)
        XCTAssertEqual(FeedbackExport.toolCallNames(turn.toolCallsJSON), [tool], "the turn stored its tool call",
                       file: file, line: line)

        m.rate(turn.id, 1)
        XCTAssertEqual(turn.rating, 1, "the user rated the answer thumbs-up", file: file, line: line)
        let result = try AgentRetentionPruner(context: ctx).prune()
        XCTAssertEqual(result.trimmed, 1, "the retention pass trimmed the thumbs-up turn", file: file, line: line)
        XCTAssertEqual(turn.toolCallsJSON, "[]", "its stored tool calls are gone", file: file, line: line)
        XCTAssertNil(cutoff.date, "no cutoff yet", file: file, line: line)
    }

    func testTypedSend_afterAThumbsUpHealthAnswerWasTrimmed_andHealthNotGranted_setsTheCutoffBeforeTheRequest()
        async throws {
        let ctx = try makeContext()
        let consentStore = consent(healthGranted: true)
        let cutoff = RecordingCutoff(nil)
        try await settleRateAndTrim(callingTool: "get_readiness", ctx, consent: consentStore, cutoff: cutoff)
        XCTAssertNotNil(cutoff.healthMarker, "the Health answer was marked when it settled")
        consentStore.setDecision(granted: false, scope: .health)   // as after a switch to a provider without it
        let beforeSend = Date()

        let provider = await send(ctx, consent: consentStore, cutoff: cutoff)

        let atFirstRequest = try XCTUnwrap(provider.cutoffAtRequest.first ?? nil,
                                           "the cutoff was already set when the first request reached the provider")
        XCTAssertGreaterThanOrEqual(atFirstRequest, beforeSend,
                                    "the cutoff is now — it hides the trimmed Health answer from this request")
    }

    func testTypedSend_afterAThumbsUpAnswerThatReadNoHealthWasTrimmed_setsNoCutoff() async throws {
        let ctx = try makeContext()
        let consentStore = consent(healthGranted: false)
        let cutoff = RecordingCutoff(nil)
        try await settleRateAndTrim(callingTool: "list_exercises", ctx, consent: consentStore, cutoff: cutoff)
        XCTAssertNil(cutoff.healthMarker, "an answer that read no Health figure is not marked")

        let provider = await send(ctx, consent: consentStore, cutoff: cutoff)

        XCTAssertEqual(provider.cutoffAtRequest.first ?? nil, nil, "no cutoff before the request")
        XCTAssertNil(cutoff.date, "a trimmed turn that read no Health figure sets no cutoff, even without the consent")
    }

    /// The production store keeps the Health-answer marker beside the cutoff, under its own key, and reads an absent
    /// key as nil. On its own suite, removed when the test ends — never the real defaults.
    func testUserDefaultsCutoffStore_keepsTheHealthAnswerMarker() throws {
        let name = "fitlog.tests.coachHealthMarker.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let store = UserDefaultsConversationCutoff(defaults: defaults)
        XCTAssertNil(store.healthAnswerMarker(), "never marked reads as nil")

        let marked = Date(timeIntervalSinceReferenceDate: 800_000_000)
        store.setHealthAnswerMarker(marked)

        XCTAssertEqual(store.healthAnswerMarker(), marked)
        XCTAssertNil(store.cutoff(), "the marker is not the cutoff")
    }
}
