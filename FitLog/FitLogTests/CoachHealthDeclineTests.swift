import XCTest
import SwiftData
@testable import FitLog

/// P11 — Not now on the Health data card, through the model (feature "coach-health-readiness", decision 21; coach.md
/// "The Health data card").
///
/// Not now records a declined Health consent for the chosen provider, shows the declined line, sends nothing, adds no
/// turn and no exchange, and leaves the Health consent not granted even over an earlier grant — and then, having turned
/// a granted consent off, sets the conversation cutoff (A49), which a plain Not now never does; the next typed turn's
/// request offers `request_health_access` again and no figure tool. A decline that starts a turn, or one that leaves
/// the consent granted, turns a test RED.
///
/// Every turn runs through the real `CoachModel` → `AgentLoop.live` path, with an in-memory store, an in-memory
/// consent store, a counting scripted provider, a fake readiness source (connected) and an unlimited spend gate.
@MainActor
final class CoachHealthDeclineTests: XCTestCase {

    // MARK: - Stubs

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

    /// Apple Health connected, with nothing to read: these tests never reach a figure.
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

    /// An in-memory clear-conversation cutoff, nil at the start, that records what is set — never the real one.
    private final class RecordingCutoff: ConversationCutoffStore, @unchecked Sendable {
        private(set) var date: Date?
        func cutoff() -> Date? { date }
        func setCutoff(_ date: Date) { self.date = date }
    }

    // MARK: - Harness

    private let question = "Am I ready to train today?"
    private let askAnswer = "From your training log, a normal session today looks fine."
    private let declinedLine = "Coach can't read your Health data. You can allow it any time."

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func workoutGranted() -> InMemoryAgentConsentStore {
        let store = InMemoryAgentConsentStore()
        store.setDecision(granted: true, scope: .workout)
        return store
    }

    /// Round 1 calls `request_health_access`; round 2 answers.
    private func askRounds() -> [[LLMEvent]] {
        [[.toolCall(id: "call_ask_1", name: "request_health_access", argumentsJSON: "{}"),
          .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed],
         [.textDelta(askAnswer), .completed]]
    }

    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// A real pause, so "nothing more happened" is not a check made too early.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    private func send(_ text: String, on m: CoachModel, _ provider: ScriptedRecordingProvider,
                      untilRequests requests: Int, file: StaticString = #filePath, line: UInt = #line) async {
        m.input = text
        m.sendTapped()
        await wait { provider.requests.count == requests && m.phase != .running }
        XCTAssertEqual(provider.requests.count, requests, "the turn's requests reached the provider", file: file, line: line)
        XCTAssertNotEqual(m.phase, .running, "the turn settled", file: file, line: line)
    }

    /// A model whose first typed turn asked for Health access and settled with the card; returns the exchange id.
    private func modelWithACard(_ ctx: ModelContext, consent: AgentConsentStore,
                                extraRounds: [[LLMEvent]] = [],
                                cutoff: ConversationCutoffStore? = nil) async throws
        -> (CoachModel, ScriptedRecordingProvider, UUID) {
        let provider = ScriptedRecordingProvider(askRounds() + extraRounds)
        // nil = a fresh in-memory cutoff, built here rather than as a default argument (no main-actor default warning).
        let cutoffStore = cutoff ?? RecordingCutoff()
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { provider }, cutoffStore: cutoffStore,
                           spendGate: UnlimitedAgentSpendGate(), healthReadiness: FakeReadiness())
        await send(question, on: m, provider, untilRequests: 2)
        let exchange = try XCTUnwrap(m.thread.last, "the asked turn joined the thread")
        XCTAssertEqual(exchange.healthCard, .pending, "the card is pending")
        return (m, provider, exchange.id)
    }

    // MARK: - P11

    /// P11: Not now records a decline, shows the declined line, sends nothing and adds no turn or exchange.
    func testNotNow_recordsADecline_showsTheLine_sendsNothing_addsNoTurn() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let cutoff = RecordingCutoff()
        let (m, provider, exchangeID) = try await modelWithACard(ctx, consent: consent, cutoff: cutoff)
        let turnsBefore = try ctx.fetch(FetchDescriptor<AgentTurn>()).count
        let threadBefore = m.thread.count

        m.declineHealthTapped(exchangeID)

        let record = try XCTUnwrap(consent.record(for: .health), "a Health decision is recorded")
        XCTAssertFalse(record.granted, "it is a decline")
        XCTAssertEqual(record.version, AgentConsentScope.health.currentVersion)
        XCTAssertFalse(consent.isGranted(.health))
        XCTAssertEqual(m.healthCard(of: exchangeID), .declined, "the declined line shows")
        XCTAssertEqual(CoachModel.healthDeclinedLine, declinedLine, "the approved line, exactly")

        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 2, "the provider received no further request")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, turnsBefore, "no turn was added")
        XCTAssertEqual(m.thread.count, threadBefore, "no exchange was added")
        XCTAssertNotEqual(m.phase, .running)
        XCTAssertNil(cutoff.date, "a plain Not now (the consent was not granted) sets no conversation cutoff")

        // The card is gone: Allow on the same exchange now does nothing.
        m.allowHealthTapped(exchangeID)
        await settleQuiet()
        XCTAssertFalse(consent.isGranted(.health), "a tap on a card that is gone grants nothing")
        XCTAssertEqual(provider.requests.count, 2)
        XCTAssertEqual(m.healthCard(of: exchangeID), .declined)
    }

    /// P11: Health granted on the store after the card appeared, then Not now → not granted, and — because it turned
    /// a granted Health consent off — the conversation cutoff is set to now (A49).
    func testNotNow_overAnEarlierGrant_leavesHealthNotGranted() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let cutoff = RecordingCutoff()
        let (m, provider, exchangeID) = try await modelWithACard(ctx, consent: consent, cutoff: cutoff)
        consent.setDecision(granted: true, scope: .health)
        XCTAssertTrue(consent.isGranted(.health), "granted before the tap")
        XCTAssertNil(cutoff.date, "no cutoff before the tap")
        let beforeTap = Date()

        m.declineHealthTapped(exchangeID)

        XCTAssertFalse(consent.isGranted(.health), "Not now leaves the Health consent not granted")
        XCTAssertEqual(consent.record(for: .health)?.granted, false)
        let recorded = try XCTUnwrap(cutoff.date, "turning a granted Health consent off sets the conversation cutoff")
        XCTAssertGreaterThanOrEqual(recorded, beforeTap, "the cutoff is now, not earlier than the moment before the tap")
        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 2, "nothing was sent")
    }

    /// P11: after Not now, the next typed turn offers `request_health_access` again and neither figure tool.
    func testNotNow_thenTheNextTypedTurn_offersRequestHealthAccessAgain() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let (m, provider, exchangeID) = try await modelWithACard(
            ctx, consent: consent, extraRounds: [[.textDelta("Your last session was a solid one."), .completed]])

        m.declineHealthTapped(exchangeID)
        await send("How did my last session go?", on: m, provider, untilRequests: 3)

        let names = provider.requests[2].tools.map(\.name)
        XCTAssertTrue(names.contains("request_health_access"), "the ask tool is offered again")
        XCTAssertFalse(names.contains("get_readiness"))
        XCTAssertFalse(names.contains("get_readiness_history"))
        XCTAssertNil(m.thread.last?.healthCard, "that turn asked for nothing, so it has no card")
        XCTAssertEqual(m.healthCard(of: exchangeID), .declined, "the earlier line stays")
    }
}
