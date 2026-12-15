import XCTest
import SwiftData
@testable import FitLog

/// P9 and P10 — the Health data card in Coach, through the model (feature "coach-health-readiness", decisions 6, 19
/// and 20; coach.md "The Health data card").
///
/// P9: a turn whose `request_health_access` call recorded an ask settles with a pending Health card on its exchange;
/// a turn that asked for nothing gets none; an ask-only turn with no text still joins the thread.
/// P10: Allow records the Health consent for the chosen provider BEFORE anything starts, shows the allowed state, and
/// starts exactly one continuation whose signal is the approved text and whose request offers the figure tools — only
/// from the latest exchange with no turn running; a second tap starts nothing.
///
/// Every turn runs through the real `CoachModel` → `AgentLoop.live` path, with an in-memory store, a scripted
/// recording provider, a fake readiness source (connected) and an unlimited spend gate. No network, no real Health
/// data, no real consent record (the UserDefaults case uses its own suite, removed when the test ends).
@MainActor
final class CoachHealthCardTests: XCTestCase {

    // MARK: - Stubs

    /// One scripted round per `send`, in order, recording every request. A `held` round streams nothing until
    /// `release()`; a request past the script answers "ok" so an unexpected round completes rather than hangs.
    @MainActor private final class ScriptedRecordingProvider: LLMProvider {
        enum Round {
            case events([LLMEvent])
            case held([LLMEvent])
        }
        private var rounds: [Round]
        private(set) var requests: [LLMRequest] = []
        private var holding = false

        init(_ rounds: [Round]) { self.rounds = rounds }

        func release() { holding = false }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let round: Round = rounds.isEmpty ? .events([.textDelta("ok"), .completed]) : rounds.removeFirst()
            let events: [LLMEvent]
            let hold: Bool
            switch round {
            case .events(let e): events = e; hold = false
            case .held(let e): events = e; hold = true
            }
            if hold { holding = true }
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task { @MainActor in
                    while hold && self.holding && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 20_000_000)
                    }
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

    /// No clear-conversation cutoff, without reading the real one.
    private struct NoCutoff: ConversationCutoffStore {
        func cutoff() -> Date? { nil }
        func setCutoff(_ date: Date) {}
    }

    /// An in-memory consent store that notes the model's phase at the moment the Health grant is written. Every call
    /// comes on the main actor (the model's), so the work runs inside `MainActor.assumeIsolated`.
    private final class SpyConsentStore: AgentConsentStore, @unchecked Sendable {
        let inner: InMemoryAgentConsentStore
        weak var model: CoachModel?
        private(set) var phaseAtHealthGrant: CoachModel.Phase?
        private(set) var healthGrants = 0

        @MainActor init() { inner = InMemoryAgentConsentStore() }

        func record(for scope: AgentConsentScope) -> AgentConsentRecord? {
            MainActor.assumeIsolated { inner.record(for: scope) }
        }

        func setDecision(granted: Bool, scope: AgentConsentScope, version: Int) {
            MainActor.assumeIsolated {
                if scope == .health, granted {
                    healthGrants += 1
                    phaseAtHealthGrant = model?.phase
                }
                inner.setDecision(granted: granted, scope: scope, version: version)
            }
        }
    }

    // MARK: - Harness

    private let question = "Am I ready to train today?"
    private let askAnswer = "From your training log, a normal session today looks fine."
    private let continuationAnswer = "Going by your readiness too, train as planned."
    /// Decision 20's signal, character for character — a literal, never the constant.
    private let approvedSignal = "CONTINUATION — there is no new user message. The user just tapped Allow on the Health data card, so you may now read their readiness and Apple Health figures with the Health tools. Answer the user's last question now."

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

    private func model(_ ctx: ModelContext, provider: LLMProvider, consent: AgentConsentStore) -> CoachModel {
        CoachModel(context: ctx, consent: consent, makeProvider: { provider }, cutoffStore: NoCutoff(),
                   spendGate: UnlimitedAgentSpendGate(), healthReadiness: FakeReadiness())
    }

    /// Round 1 calls `request_health_access`; round 2 answers `answer` (nil = completes with no text).
    private func askRounds(answer: String?) -> [ScriptedRecordingProvider.Round] {
        let call: [LLMEvent] = [.toolCall(id: "call_ask_1", name: "request_health_access", argumentsJSON: "{}"),
                                .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]
        var reply: [LLMEvent] = [.completed]
        if let answer { reply = [.textDelta(answer), .completed] }
        return [.events(call), .events(reply)]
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

    /// Types `text`, sends it, and waits until the provider has `requests` requests and the turn has settled.
    private func send(_ text: String, on m: CoachModel, _ provider: ScriptedRecordingProvider,
                      untilRequests requests: Int, file: StaticString = #filePath, line: UInt = #line) async {
        m.input = text
        m.sendTapped()
        await wait { provider.requests.count == requests && m.phase != .running }
        XCTAssertEqual(provider.requests.count, requests, "the turn's requests reached the provider", file: file, line: line)
        XCTAssertNotEqual(m.phase, .running, "the turn settled", file: file, line: line)
    }

    private func systemTexts(_ request: LLMRequest) -> [String] {
        request.messages.compactMap {
            if case .text(let role, let content) = $0.kind, role == .system { return content }
            return nil
        }
    }

    private func carriesSignal(_ request: LLMRequest) -> Bool {
        systemTexts(request).contains(approvedSignal)
    }

    /// A model whose first typed turn asked for Health access and settled with the card; returns the exchange id.
    private func modelWithACard(_ ctx: ModelContext, extraRounds: [ScriptedRecordingProvider.Round] = [],
                                consent: AgentConsentStore) async throws
        -> (CoachModel, ScriptedRecordingProvider, UUID) {
        let provider = ScriptedRecordingProvider(askRounds(answer: askAnswer) + extraRounds)
        let m = model(ctx, provider: provider, consent: consent)
        await send(question, on: m, provider, untilRequests: 2)
        let exchange = try XCTUnwrap(m.thread.last, "the asked turn joined the thread")
        XCTAssertEqual(exchange.healthCard, .pending, "the card is pending")
        return (m, provider, exchange.id)
    }

    // MARK: - P9

    /// P9: a typed turn that calls `request_health_access` then answers settles with that answer and a pending card;
    /// a typed turn that only answers gets no card. The first request carried the ask tool — Coach passes a seam.
    func testAskedTurn_settlesWithAPendingHealthCard_aTurnWithNoToolHasNone() async throws {
        let ctx = try makeContext()
        let plain = "Your last session was a solid one."
        let (m, provider, exchangeID) = try await modelWithACard(
            ctx, extraRounds: [.events([.textDelta(plain), .completed])], consent: workoutGranted())

        XCTAssertTrue(provider.requests[0].tools.map(\.name).contains("request_health_access"),
                      "Coach's typed turn carries a Health seam")
        XCTAssertEqual(m.thread.count, 1)
        XCTAssertEqual(m.thread.last?.userText, question)
        XCTAssertEqual(m.thread.last?.answer, askAnswer, "the exchange shows the answer")
        XCTAssertEqual(m.healthCard(of: exchangeID), .pending)

        await send("How did my last session go?", on: m, provider, untilRequests: 3)
        XCTAssertEqual(m.thread.count, 2)
        XCTAssertEqual(m.thread.last?.answer, plain)
        XCTAssertNil(m.thread.last?.healthCard, "a turn that asked for nothing has no card")
        XCTAssertEqual(m.healthCard(of: exchangeID), .pending, "the earlier card is untouched")
    }

    /// P9: round 1 the ask, round 2 completes with no text — the thread still gains one exchange, with the card.
    func testAskOnlyTurnWithNoText_stillJoinsTheThread() async throws {
        let ctx = try makeContext()
        let provider = ScriptedRecordingProvider(askRounds(answer: nil))
        let m = model(ctx, provider: provider, consent: workoutGranted())

        await send(question, on: m, provider, untilRequests: 2)

        XCTAssertEqual(m.thread.count, 1, "the ask-only turn joined the thread")
        XCTAssertEqual(m.thread.last?.userText, question)
        XCTAssertEqual(m.thread.last?.answer, "")
        XCTAssertTrue(m.thread.last?.proposals.isEmpty ?? false, "no write card")
        XCTAssertEqual(m.thread.last?.healthCard, .pending)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "one turn recorded")
    }

    // MARK: - P10

    /// P10: Allow records the grant, the card becomes the allowed line, and exactly one continuation runs with the
    /// approved signal and the figure tools; its answer joins the thread with no question.
    func testAllow_recordsTheGrant_showsTheLine_runsOneContinuationWithTheApprovedSignal() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let (m, provider, exchangeID) = try await modelWithACard(
            ctx, extraRounds: [.events([.textDelta(continuationAnswer), .completed])], consent: consent)
        XCTAssertFalse(consent.isGranted(.health), "not granted before the tap")

        m.allowHealthTapped(exchangeID)

        XCTAssertTrue(consent.isGranted(.health), "Allow records the Health consent")
        XCTAssertEqual(m.healthCard(of: exchangeID), .allowed, "the allowed line, no pending card")
        await wait { provider.requests.count == 3 && m.phase != .running }
        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 3, "exactly one more request — one continuation")

        let continuation = provider.requests[2]
        XCTAssertTrue(carriesSignal(continuation), "a system message equals decision 20's signal exactly")
        let names = continuation.tools.map(\.name)
        XCTAssertTrue(names.contains("get_readiness"))
        XCTAssertTrue(names.contains("get_readiness_history"))
        XCTAssertFalse(names.contains("request_health_access"), "the ask tool is gone once allowed")

        XCTAssertEqual(m.thread.count, 2, "the continuation's answer joined the thread")
        XCTAssertEqual(m.thread.last?.userText, "", "a continuation has no question")
        XCTAssertEqual(m.thread.last?.answer, continuationAnswer)
        XCTAssertNil(m.thread.last?.healthCard)
        XCTAssertEqual(m.continuationDepth, 1)
    }

    /// P10: the Health grant is written while the model is not yet running — the consent comes first.
    func testAllow_recordsTheConsentBeforeTheContinuationStarts() async throws {
        let ctx = try makeContext()
        let spy = SpyConsentStore()
        spy.inner.setDecision(granted: true, scope: .workout)
        let (m, provider, exchangeID) = try await modelWithACard(ctx, consent: spy)
        spy.model = m

        m.allowHealthTapped(exchangeID)

        XCTAssertEqual(spy.healthGrants, 1, "one Health grant")
        XCTAssertNotNil(spy.phaseAtHealthGrant)
        XCTAssertNotEqual(spy.phaseAtHealthGrant, .running, "no turn had started when the consent was written")
        XCTAssertEqual(m.phase, .running, "the continuation started after it")
        await wait { provider.requests.count == 3 && m.phase != .running }
        XCTAssertEqual(provider.requests.count, 3)
    }

    /// P10: a second tap starts nothing — one continuation request only.
    func testAllow_aSecondTapStartsNothing() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let (m, provider, exchangeID) = try await modelWithACard(ctx, consent: consent)

        m.allowHealthTapped(exchangeID)
        m.allowHealthTapped(exchangeID)
        await wait { provider.requests.count >= 3 && m.phase != .running }
        m.allowHealthTapped(exchangeID)
        await settleQuiet()

        XCTAssertEqual(provider.requests.count, 3, "one continuation request only")
        XCTAssertEqual(provider.requests.filter(carriesSignal).count, 1)
        XCTAssertEqual(m.healthCard(of: exchangeID), .allowed)
    }

    /// P10: Allow while a typed turn runs records the consent and shows the line, and starts no continuation.
    func testAllow_whileATurnRuns_recordsAndShowsTheLine_startsNoContinuation() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let (m, provider, exchangeID) = try await modelWithACard(
            ctx, extraRounds: [.held([.textDelta("Your last session was a solid one."), .completed])],
            consent: consent)

        m.input = "How did my last session go?"
        m.sendTapped()
        await wait { provider.requests.count == 3 }
        XCTAssertEqual(m.phase, .running, "the typed turn is running")

        m.allowHealthTapped(exchangeID)
        XCTAssertTrue(consent.isGranted(.health), "the consent is recorded")
        XCTAssertEqual(m.healthCard(of: exchangeID), .allowed, "the line shows")

        provider.release()
        await wait { m.phase != .running }
        await settleQuiet()
        XCTAssertNotEqual(m.phase, .running)
        XCTAssertEqual(provider.requests.count, 3, "no continuation request was sent")
        XCTAssertFalse(provider.requests.contains(where: carriesSignal), "no request carries the Allow signal")
        XCTAssertEqual(m.thread.count, 2, "only the typed turn joined")
    }

    /// P10: Allow on an earlier exchange, with a later exchange in the thread, records and shows the line only.
    func testAllow_withALaterExchange_recordsAndShowsTheLine_startsNoContinuation() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let (m, provider, exchangeID) = try await modelWithACard(
            ctx, extraRounds: [.events([.textDelta("Your last session was a solid one."), .completed])],
            consent: consent)
        await send("How did my last session go?", on: m, provider, untilRequests: 3)
        XCTAssertEqual(m.thread.count, 2)

        m.allowHealthTapped(exchangeID)
        await settleQuiet()

        XCTAssertTrue(consent.isGranted(.health))
        XCTAssertEqual(m.healthCard(of: exchangeID), .allowed)
        XCTAssertEqual(provider.requests.count, 3, "no request")
        XCTAssertNotEqual(m.phase, .running)
        XCTAssertEqual(m.thread.count, 2)
    }

    /// P10 (review fix R3-1:F2): two exchanges, each with a pending card. Allow on the newer answers both — the consent
    /// they ask for is given — and starts one continuation only; a later Not now on the older does nothing.
    func testAllow_resolvesEveryOtherPendingHealthCard() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let (m, provider, olderID) = try await modelWithACard(
            ctx, extraRounds: askRounds(answer: "From your log, a rest day tomorrow suits you.")
                + [.events([.textDelta(continuationAnswer), .completed])],
            consent: consent)
        await send("Should I rest tomorrow?", on: m, provider, untilRequests: 4)
        let newerID = try XCTUnwrap(m.thread.last?.id)
        XCTAssertNotEqual(newerID, olderID)
        XCTAssertEqual(m.healthCard(of: olderID), .pending)
        XCTAssertEqual(m.healthCard(of: newerID), .pending, "two cards are pending")

        m.allowHealthTapped(newerID)

        XCTAssertTrue(consent.isGranted(.health))
        XCTAssertEqual(m.healthCard(of: newerID), .allowed)
        XCTAssertEqual(m.healthCard(of: olderID), .allowed, "the older card no longer asks — the consent is given")
        await wait { provider.requests.count == 5 && m.phase != .running }
        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 5, "one continuation only")
        XCTAssertEqual(provider.requests.filter(carriesSignal).count, 1)

        m.declineHealthTapped(olderID)
        await settleQuiet()
        XCTAssertEqual(m.healthCard(of: olderID), .allowed, "its card is no longer pending, so Not now does nothing")
        XCTAssertTrue(consent.isGranted(.health), "the Health consent stays granted")
        XCTAssertEqual(provider.requests.count, 5)
    }

    /// P10: on the UserDefaults store with Anthropic chosen, Allow writes Anthropic's Health record only.
    func testAllow_recordsForTheChosenProvider_onTheUserDefaultsStore() async throws {
        let name = "fitlog.tests.coachHealthCard.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }   // the suite goes
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let choice = InMemoryAIProviderChoiceStore()
        choice.setProvider(.anthropic)
        let store = UserDefaultsAgentConsentStore(defaults: defaults, choice: choice)
        store.setDecision(granted: true, scope: .workout)
        let ctx = try makeContext()
        let (m, provider, exchangeID) = try await modelWithACard(ctx, consent: store)

        m.allowHealthTapped(exchangeID)
        await wait { provider.requests.count == 3 && m.phase != .running }

        let data = try XCTUnwrap(defaults.data(forKey: "fitlog.agent.consent.health.anthropic"),
                                 "Anthropic's Health record is written")
        let record = try JSONDecoder().decode(AgentConsentRecord.self, from: data)
        XCTAssertTrue(record.granted)
        XCTAssertEqual(record.scope, "health")
        XCTAssertEqual(record.version, AgentConsentScope.health.currentVersion)
        XCTAssertNil(defaults.object(forKey: "fitlog.agent.consent.health"), "OpenAI's Health record is untouched")
    }

    /// P10 (review fix R3-1:F2): the ask turn completed with no answer text, so it is not in the conversation history
    /// and a continuation's request would lack the question its signal points to. Allow records the consent, shows the
    /// line, and starts no continuation.
    func testAllow_onAnAskTurnWithNoAnswerText_recordsAndShowsTheLine_startsNoContinuation() async throws {
        let ctx = try makeContext()
        let consent = workoutGranted()
        let provider = ScriptedRecordingProvider(askRounds(answer: nil))
        let m = model(ctx, provider: provider, consent: consent)
        await send(question, on: m, provider, untilRequests: 2)
        let exchange = try XCTUnwrap(m.thread.last, "the ask-only turn joined the thread")
        XCTAssertEqual(exchange.answer, "", "the turn has no answer text")
        XCTAssertEqual(exchange.healthCard, .pending)

        m.allowHealthTapped(exchange.id)

        XCTAssertTrue(consent.isGranted(.health), "Allow records the Health consent")
        XCTAssertEqual(m.healthCard(of: exchange.id), .allowed, "the allowed line shows")
        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 2, "the provider received no further request")
        XCTAssertFalse(provider.requests.contains(where: carriesSignal), "no request carries the Allow signal")
        XCTAssertNotEqual(m.phase, .running)
        XCTAssertEqual(m.thread.count, 1, "no continuation answer joined")
        XCTAssertEqual(m.continuationDepth, 0, "no continuation was counted")
    }

    /// P10: the signal constant is the approved text.
    func testHealthAllowedSignal_isTheApprovedText() {
        XCTAssertEqual(CoachModel.healthAllowedSignal, approvedSignal)
    }
}
