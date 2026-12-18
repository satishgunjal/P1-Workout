import XCTest
import SwiftData
@testable import FitLog

#if DEBUG && targetEnvironment(simulator)
/// P12, P13 and P14 — what Coach does at the moment a Health answer settles (feature "coach-health-readiness",
/// decisions 16 and 24–29; coach.md "The thread", agent-layer "Health tools" and "Continuations and copy machinery").
///
/// P12: a typed turn whose `get_readiness` used today's reading from memory settles at once; the exchange shows
/// "Checking Apple Health again…" while ONE refresh runs, then "Checked again at {time} — nothing changed" when the
/// re-read says the same — no request, no turn.
/// P13: a re-read that changed today's readiness removes the line and starts exactly ONE continuation with decision
/// 27's signal — never a second, never a second refresh; and none when any one of the five conditions fails.
/// P14: no re-read where none is due — a reading that had to be refreshed, a continuation, `get_readiness_history`.
///
/// Every turn runs through the real `CoachModel` → `AgentLoop.live` path, with an in-memory store, an in-memory consent
/// store, a recording scripted provider, a fake readiness source that counts its refreshes, can be HELD and applies the
/// next values when one completes, a no-cutoff store and an unlimited spend gate. The values are the readiness fixture's
/// (`UITestSeed.readinessFixture`: `.green` → Ready to train, `.orange` → Take it easier). No network, no real Health
/// data. Times are read in `Calendar.current` and the simulator's en_US locale, as the model's Health seam reads them.
@MainActor
final class CoachHealthRecheckTests: XCTestCase {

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

    /// Apple Health connected. `refresh()` counts every call, stays running while `holds` until `release()`, and on
    /// completion applies the next change in `onRefresh` (none left → the values stay as they are).
    @MainActor private final class RecheckReadiness: AgentHealthReadinessSource {
        var accessState: ReadinessAccessState = .connected
        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strain: ReadinessStrain = .none
        var trends: ReadinessTrends = .none
        var lastRefreshed: Date?
        private(set) var isRefreshing = false
        private(set) var refreshCount = 0
        var holds = false
        var onRefresh: [@MainActor (RecheckReadiness) -> Void] = []

        func refresh() async {
            refreshCount += 1
            isRefreshing = true
            while holds && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            if !onRefresh.isEmpty { onRefresh.removeFirst()(self) }
            isRefreshing = false
        }

        func release() { holds = false }

        /// The fixture variant's values for `day`'s sleep day, read at `at`.
        func apply(_ variant: UITestSeed.ReadinessFixtureVariant, on day: Date, at: Date) {
            let fixture = UITestSeed.readinessFixture(asOf: day, calendar: .current, variant: variant)
            signals = fixture.signals
            deviations = fixture.deviations
            strain = fixture.strain
            trends = fixture.trends
            lastRefreshed = at
        }
    }

    /// No clear-conversation cutoff, without reading the real one.
    private struct NoCutoff: ConversationCutoffStore {
        func cutoff() -> Date? { nil }
        func setCutoff(_ date: Date) {}
    }

    // MARK: - Harness

    private let question = "Am I ready to train today?"
    private let answer = "Going by today's readiness, keep the session you planned."
    private let followUpAnswer = "Your readiness dropped since my answer, so go lighter today."
    /// The two approved lines and decision 27's signal, character for character — literals, never the constants.
    private let checkingLine = "Checking Apple Health again…"
    private let nothingChanged731 = "Checked again at 7:31\u{202F}AM — nothing changed"
    private let recheckSignal = "CONTINUATION — there is no new user message. Priority One Workout read Apple Health again and today's readiness differs from what your last answer used. Call get_readiness, then tell the user in two or three sentences what changed and whether it changes your answer. Do not repeat what stayed the same."

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Workout consent granted; Health consent as asked.
    private func consent(healthGranted: Bool = true) -> InMemoryAgentConsentStore {
        let store = InMemoryAgentConsentStore()
        store.setDecision(granted: true, scope: .workout)
        if healthGranted { store.setDecision(granted: true, scope: .health) }
        return store
    }

    private func model(_ ctx: ModelContext, _ provider: LLMProvider, _ consent: AgentConsentStore,
                       _ source: RecheckReadiness) -> CoachModel {
        CoachModel(context: ctx, consent: consent, makeProvider: { provider }, cutoffStore: NoCutoff(),
                   spendGate: UnlimitedAgentSpendGate(), healthReadiness: source)
    }

    /// `hour`:`minute` today, in the calendar the model's Health seam uses.
    private func today(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    /// A source read earlier today (07:00) with the green fixture — Ready to train.
    private func readEarlierToday() -> RecheckReadiness {
        let source = RecheckReadiness()
        source.apply(.green, on: Date(), at: today(7, 0))
        return source
    }

    /// The change a completed refresh applies: `variant`'s values for today, read at 07:31.
    private func refreshTo(_ variant: UITestSeed.ReadinessFixtureVariant) -> @MainActor (RecheckReadiness) -> Void {
        let at = today(7, 31)
        return { source in source.apply(variant, on: Date(), at: at) }
    }

    private func call(_ name: String, _ arguments: String = "{}", id: String = "call_1") -> [LLMEvent] {
        [.toolCall(id: id, name: name, argumentsJSON: arguments),
         .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed]
    }

    private func text(_ s: String) -> [LLMEvent] { [.textDelta(s), .completed] }

    /// Round 1 calls `get_readiness`, round 2 answers.
    private var readinessTurn: [ScriptedRecordingProvider.Round] {
        [.events(call("get_readiness")), .events(text(answer))]
    }

    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// A real pause, so "nothing more happened" is not a check made too early.
    private func settleQuiet() async { try? await Task.sleep(nanoseconds: 400_000_000) }

    /// Types `text`, sends it, and waits until the provider has `requests` requests and the turn has settled.
    private func send(_ text: String, on m: CoachModel, _ provider: ScriptedRecordingProvider,
                      untilRequests requests: Int, file: StaticString = #filePath, line: UInt = #line) async {
        m.input = text
        m.sendTapped()
        await wait { provider.requests.count == requests && m.phase != .running }
        XCTAssertEqual(provider.requests.count, requests, "the turn's requests reached the provider", file: file, line: line)
        XCTAssertNotEqual(m.phase, .running, "the turn settled", file: file, line: line)
    }

    /// Sends the question as a typed turn that reads today's readiness from memory, with the source's refresh HELD;
    /// returns once the answer has settled and the re-read's refresh is running, the line reading "Checking…".
    private func settledWithTheRereadHeld(_ m: CoachModel, _ provider: ScriptedRecordingProvider,
                                          _ source: RecheckReadiness, requests: Int = 2,
                                          file: StaticString = #filePath, line: UInt = #line) async throws -> UUID {
        source.holds = true
        await send(question, on: m, provider, untilRequests: requests, file: file, line: line)
        await wait { source.refreshCount == 1 }
        XCTAssertEqual(source.refreshCount, 1, "the re-read started one refresh", file: file, line: line)
        XCTAssertTrue(source.isRefreshing, "the refresh is held", file: file, line: line)
        let exchange = try XCTUnwrap(m.thread.first, "the typed turn joined the thread", file: file, line: line)
        XCTAssertEqual(exchange.healthRecheck?.line, checkingLine, "the line reads exactly", file: file, line: line)
        return exchange.id
    }

    private func line(of exchangeID: UUID, in m: CoachModel) -> String? {
        m.thread.first { $0.id == exchangeID }?.healthRecheck?.line
    }

    private func noLineAnywhere(_ m: CoachModel) -> Bool {
        m.thread.allSatisfy { $0.healthRecheck == nil }
    }

    private func systemTexts(_ request: LLMRequest) -> [String] {
        request.messages.compactMap {
            if case .text(let role, let content) = $0.kind, role == .system { return content }
            return nil
        }
    }

    private func carriesRecheckSignal(_ request: LLMRequest) -> Bool {
        systemTexts(request).contains(recheckSignal)
    }

    private func turnCount(_ ctx: ModelContext) throws -> Int {
        try ctx.fetch(FetchDescriptor<AgentTurn>()).count
    }

    // MARK: - P12: the re-read that changes nothing

    /// P12: the answer settles while the refresh is held, the line reads "Checking Apple Health again…"; once the
    /// refresh ends with the same readiness at 07:31 it reads "Checked again at 7:31 AM — nothing changed". The
    /// provider received only the turn's two requests and one turn is stored.
    func testRereadThatChangesNothing_showsCheckingThenNothingChanged_andSendsNothing() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.green)]
        let provider = ScriptedRecordingProvider(readinessTurn)
        let m = model(ctx, provider, consent(), source)

        let exchangeID = try await settledWithTheRereadHeld(m, provider, source)
        XCTAssertEqual(m.phase, .completed, "the answer settled without waiting for the refresh")
        XCTAssertEqual(m.thread.count, 1)
        XCTAssertEqual(m.thread.first?.answer, answer, "the exchange with its answer is in the thread")
        XCTAssertEqual(m.thread.first?.userText, question)

        source.release()
        await wait { self.line(of: exchangeID, in: m) != self.checkingLine }
        XCTAssertEqual(line(of: exchangeID, in: m), nothingChanged731, "the line reads exactly")

        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 2, "only the turn's own requests")
        XCTAssertFalse(provider.requests.contains(where: carriesRecheckSignal), "no follow-up was sent")
        XCTAssertEqual(try turnCount(ctx), 1, "no turn was added")
        XCTAssertEqual(source.refreshCount, 1, "one refresh")
        XCTAssertEqual(m.thread.count, 1)
        XCTAssertNotEqual(m.phase, .running)
        XCTAssertEqual(line(of: exchangeID, in: m), nothingChanged731, "the line stays")
    }

    // MARK: - P13: the re-read that changes the readiness

    /// P13: green before, orange after → the line goes and exactly one continuation runs, its request carrying decision
    /// 27's signal and offering `get_readiness`. Its own `get_readiness` (the source set to change again) starts no
    /// refresh, and no second continuation follows.
    func testRereadThatChangesTheReadiness_startsExactlyOneContinuation_andNoSecondRefresh() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange), refreshTo(.red)]
        let provider = ScriptedRecordingProvider(readinessTurn + [
            .events(call("get_readiness", id: "call_2")), .events(text(followUpAnswer))
        ])
        let m = model(ctx, provider, consent(), source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source)
        XCTAssertEqual(provider.requests.count, 2)

        source.release()
        await wait { provider.requests.count == 4 && m.phase != .running }
        await settleQuiet()

        XCTAssertEqual(provider.requests.count, 4, "the turn's two requests, then the one continuation's two")
        let followUp = provider.requests[2]
        XCTAssertTrue(carriesRecheckSignal(followUp), "a system message equals decision 27's signal exactly")
        XCTAssertTrue(followUp.tools.map(\.name).contains("get_readiness"), "the continuation offers get_readiness")
        // Exactly ONE follow-up: the loop sends a continuation's signal in every request of that turn, so the one
        // two-round continuation carries it in requests 2 and 3, the typed turn's requests carry none, and exactly one
        // stored turn is a continuation (empty user text). A second continuation would add a request and a turn.
        XCTAssertEqual(provider.requests.map(carriesRecheckSignal), [false, false, true, true],
                       "only the one continuation's two requests carry the signal")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).filter { $0.userText.isEmpty }.count, 1,
                       "exactly one continuation turn was stored")
        XCTAssertNil(line(of: exchangeID, in: m), "the line is gone")
        XCTAssertTrue(noLineAnywhere(m), "the follow-up's answer has no line either")
        XCTAssertEqual(m.thread.count, 2, "the follow-up's answer joined the thread")
        XCTAssertEqual(m.thread.last?.userText, "", "a continuation has no question")
        XCTAssertEqual(m.thread.last?.answer, followUpAnswer)
        XCTAssertEqual(m.continuationDepth, 1, "counted against the depth, which no human action reset")
        XCTAssertEqual(source.refreshCount, 1, "the follow-up's own get_readiness started no refresh")
        XCTAssertEqual(try turnCount(ctx), 2)

        await settleQuiet()
        XCTAssertEqual(provider.requests.count, 4, "no further request")
        XCTAssertEqual(source.refreshCount, 1, "no further refresh")
    }

    /// P13 / decision 29: a re-read whose source turned `accessOff` (an `unavailable` result) counts as different.
    func testRereadThatFindsHealthAccessOff_startsExactlyOneContinuation() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [{ $0.accessState = .accessOff }]
        let provider = ScriptedRecordingProvider(readinessTurn + [.events(text(followUpAnswer))])
        let m = model(ctx, provider, consent(), source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source)

        source.release()
        await wait { provider.requests.count == 3 && m.phase != .running }
        await settleQuiet()

        XCTAssertEqual(provider.requests.count, 3, "exactly one continuation request")
        XCTAssertTrue(carriesRecheckSignal(provider.requests[2]))
        XCTAssertNil(line(of: exchangeID, in: m), "the line is gone")
        XCTAssertEqual(source.refreshCount, 1)
    }

    /// P13 (a): the Health consent declined while the refresh was held → no line, nothing sent.
    func testRereadThatChanged_afterTheHealthConsentWasDeclined_sendsNothing() async throws {
        let ctx = try makeContext()
        let store = consent()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange)]
        let provider = ScriptedRecordingProvider(readinessTurn)
        let m = model(ctx, provider, store, source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source)

        store.setDecision(granted: false, scope: .health)
        source.release()
        await wait { self.line(of: exchangeID, in: m) == nil }
        await settleQuiet()

        XCTAssertNil(line(of: exchangeID, in: m), "the line is removed")
        XCTAssertEqual(provider.requests.count, 2, "no request beyond the turn's own")
        XCTAssertNotEqual(m.phase, .running)
        XCTAssertEqual(m.continuationDepth, 0, "no continuation was counted")
    }

    /// P13 (b): a newer typed message sent and settled while the refresh was held → no line, no follow-up over it.
    func testRereadThatChanged_afterANewerMessageSettled_sendsNothing() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange)]
        let provider = ScriptedRecordingProvider(readinessTurn + [.events(text("Your last session was a solid one."))])
        let m = model(ctx, provider, consent(), source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source)

        await send("How did my last session go?", on: m, provider, untilRequests: 3)
        XCTAssertEqual(m.thread.count, 2, "the newer message joined the thread")
        source.release()
        await wait { self.line(of: exchangeID, in: m) == nil }
        await settleQuiet()

        XCTAssertTrue(noLineAnywhere(m), "the line is removed")
        XCTAssertEqual(provider.requests.count, 3, "no request beyond the turns' own")
        XCTAssertFalse(provider.requests.contains(where: carriesRecheckSignal))
        XCTAssertEqual(m.thread.count, 2)
    }

    /// P13 (b): a newer typed message that left NO exchange (its turn answered nothing) still counts as sent, so the
    /// re-read's exchange is still the latest and yet no follow-up starts.
    func testRereadThatChanged_afterANewerMessageThatLeftNoExchange_sendsNothing() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange)]
        let provider = ScriptedRecordingProvider(readinessTurn + [.events([.completed])])
        let m = model(ctx, provider, consent(), source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source)

        await send("How did my last session go?", on: m, provider, untilRequests: 3)
        XCTAssertEqual(m.thread.count, 1, "the newer message left no exchange")
        XCTAssertEqual(m.thread.last?.id, exchangeID, "the re-read's exchange is still the latest")
        source.release()
        await wait { self.line(of: exchangeID, in: m) == nil }
        await settleQuiet()

        XCTAssertNil(line(of: exchangeID, in: m), "the line is removed")
        XCTAssertEqual(provider.requests.count, 3, "no request beyond the turns' own")
        XCTAssertFalse(provider.requests.contains(where: carriesRecheckSignal))
    }

    /// P13 (d): the typed turn also proposed a write, whose card is pending in the latest exchange → no line, nothing
    /// sent.
    func testRereadThatChanged_withAWriteCardPending_sendsNothing() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange)]
        let provider = ScriptedRecordingProvider([
            .events(call("get_readiness")),
            .events(call("log_bodyweight", #"{"weight":80}"#, id: "call_bw")),
            .events(text(answer)),
        ])
        let m = model(ctx, provider, consent(), source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source, requests: 3)
        XCTAssertTrue(m.hasPendingCardInLatestExchange, "the weigh-in card is pending")

        source.release()
        await wait { self.line(of: exchangeID, in: m) == nil }
        await settleQuiet()

        XCTAssertNil(line(of: exchangeID, in: m), "the line is removed")
        XCTAssertEqual(provider.requests.count, 3, "no request beyond the turn's own")
        XCTAssertTrue(m.hasPendingCardInLatestExchange, "the card still waits")
        XCTAssertEqual(m.continuationDepth, 0)
    }

    /// P13 (c): a turn is running when the re-read ends — the weigh-in card was confirmed during the hold, and its
    /// continuation is held too. The card is no longer pending, the exchange is still the latest, nothing was typed and
    /// the depth is 1: only the running turn stops the follow-up. Once that continuation settles, nothing more is sent.
    func testRereadThatChanged_whileATurnRuns_sendsNothing() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange)]
        let provider = ScriptedRecordingProvider([
            .events(call("get_readiness")),
            .events(call("log_bodyweight", #"{"weight":80}"#, id: "call_bw")),
            .events(text(answer)),
            .held(text("Logged your weigh-in.")),
        ])
        let m = model(ctx, provider, consent(), source)
        let exchangeID = try await settledWithTheRereadHeld(m, provider, source, requests: 3)
        let card = try XCTUnwrap(m.thread.last?.proposals.first, "the weigh-in card")

        m.confirmWrite(exchangeID, card.id)
        await wait { provider.requests.count == 4 }
        XCTAssertEqual(m.phase, .running, "the confirm's continuation is running")
        XCTAssertFalse(m.hasPendingCardInLatestExchange, "no card is pending")
        XCTAssertEqual(m.thread.last?.id, exchangeID, "the re-read's exchange is still the latest")
        XCTAssertEqual(m.continuationDepth, 1, "under the maximum")

        source.release()
        await wait { self.line(of: exchangeID, in: m) == nil }
        XCTAssertNil(line(of: exchangeID, in: m), "the line is removed")
        provider.release()
        await wait { m.phase != .running }
        await settleQuiet()

        XCTAssertNotEqual(m.phase, .running)
        XCTAssertEqual(provider.requests.count, 4, "only the confirm's continuation was sent")
        XCTAssertFalse(provider.requests.contains(where: carriesRecheckSignal), "no re-read follow-up")
        XCTAssertTrue(noLineAnywhere(m))
    }

    /// P13 (a)–(e) through the ONE decision: with the other four holding, each condition alone stops the follow-up —
    /// the depth at `maxConsecutiveContinuations` included; with all five holding it starts.
    func testTheFollowUpDecision_eachConditionAloneStopsIt() {
        let maximum = CoachModel.maxConsecutiveContinuations
        func decide(granted: Bool = true, latest: Bool = true, running: Bool = false, pending: Bool = false,
                    depth: Int = 0) -> Bool {
            CoachModel.healthRecheckStartsFollowUp(healthConsentGranted: granted, latestWithNothingSentSince: latest,
                                                   turnRunning: running, cardPendingInLatestExchange: pending,
                                                   continuationDepth: depth)
        }
        XCTAssertTrue(decide(), "all five hold → it starts")
        XCTAssertTrue(decide(depth: maximum - 1), "a depth under the maximum → it starts")
        XCTAssertFalse(decide(granted: false), "(a) the Health consent no longer granted")
        XCTAssertFalse(decide(latest: false), "(b) not the latest exchange, or the user sent something since")
        XCTAssertFalse(decide(running: true), "(c) a turn is running")
        XCTAssertFalse(decide(pending: true), "(d) a card is pending in the latest exchange")
        XCTAssertFalse(decide(depth: maximum), "(e) the depth has reached maxConsecutiveContinuations")
        XCTAssertFalse(decide(depth: maximum + 1), "(e) past the maximum")
    }

    // MARK: - P14: no re-read where none is due

    /// P14: a typed turn whose reading was from yesterday — `get_readiness` awaited the refresh — shows no line and
    /// starts no second refresh.
    func testTypedTurnWhoseReadingWasFromYesterday_showsNoLine_andStartsNoSecondRefresh() async throws {
        let ctx = try makeContext()
        let source = RecheckReadiness()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        source.apply(.green, on: yesterday, at: Calendar.current.date(bySettingHour: 8, minute: 0, second: 0,
                                                                     of: yesterday) ?? yesterday)
        source.onRefresh = [refreshTo(.green), refreshTo(.orange)]
        let provider = ScriptedRecordingProvider(readinessTurn)
        let m = model(ctx, provider, consent(), source)

        await send(question, on: m, provider, untilRequests: 2)
        XCTAssertEqual(m.thread.first?.answer, answer)
        XCTAssertEqual(source.refreshCount, 1, "get_readiness awaited one refresh")
        XCTAssertTrue(noLineAnywhere(m), "no line")

        await settleQuiet()
        XCTAssertEqual(source.refreshCount, 1, "no second refresh")
        XCTAssertTrue(noLineAnywhere(m), "still no line")
        XCTAssertEqual(provider.requests.count, 2)
    }

    /// P14: a continuation that calls `get_readiness` with a reading from today — reached by Allow on a Health card —
    /// shows no line and starts no refresh.
    func testContinuationThatReadsToday_showsNoLine_andStartsNoRefresh() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        source.onRefresh = [refreshTo(.orange)]
        let provider = ScriptedRecordingProvider([
            .events(call("request_health_access")),
            .events(text("From your training log, a normal session today looks fine.")),
            .events(call("get_readiness", id: "call_2")),
            .events(text(followUpAnswer)),
        ])
        let m = model(ctx, provider, consent(healthGranted: false), source)
        await send(question, on: m, provider, untilRequests: 2)
        let exchangeID = try XCTUnwrap(m.thread.last?.id)
        XCTAssertEqual(m.healthCard(of: exchangeID), .pending)
        XCTAssertTrue(noLineAnywhere(m), "the ask turn read no Health, so no line")

        m.allowHealthTapped(exchangeID)
        await wait { provider.requests.count == 4 && m.phase != .running }
        XCTAssertEqual(provider.requests.count, 4, "the continuation called get_readiness, then answered")
        XCTAssertEqual(m.thread.count, 2)
        XCTAssertEqual(m.thread.last?.answer, followUpAnswer)
        XCTAssertTrue(noLineAnywhere(m), "no line on any exchange")
        XCTAssertEqual(source.refreshCount, 0, "no refresh")

        await settleQuiet()
        XCTAssertTrue(noLineAnywhere(m))
        XCTAssertEqual(source.refreshCount, 0)
        XCTAssertEqual(provider.requests.count, 4)
    }

    /// P14: a typed turn that calls only `get_readiness_history` shows no line and starts no refresh.
    func testTypedTurnThatCallsOnlyTheHistory_showsNoLine_andStartsNoRefresh() async throws {
        let ctx = try makeContext()
        let source = readEarlierToday()
        let provider = ScriptedRecordingProvider([
            .events(call("get_readiness_history", #"{"days":7}"#)), .events(text(answer)),
        ])
        let m = model(ctx, provider, consent(), source)

        await send(question, on: m, provider, untilRequests: 2)
        XCTAssertEqual(m.thread.first?.answer, answer)
        XCTAssertTrue(noLineAnywhere(m), "no line")
        await settleQuiet()
        XCTAssertTrue(noLineAnywhere(m))
        XCTAssertEqual(source.refreshCount, 0, "no refresh")
        XCTAssertEqual(provider.requests.count, 2)
    }

    // MARK: - The words

    /// The two lines and the signal are the approved texts.
    func testTheLinesAndTheSignal_areTheApprovedTexts() {
        XCTAssertEqual(CoachModel.healthRecheckingLine, checkingLine)
        XCTAssertEqual(CoachModel.healthNothingChangedLine(time: "7:31\u{202F}AM"), nothingChanged731)
        XCTAssertEqual(CoachModel.healthRecheckSignal, recheckSignal)
    }
}
#endif
