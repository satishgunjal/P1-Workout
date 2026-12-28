import XCTest
import SwiftData
@testable import FitLog

/// P8, P9 and P10 — when the cards note is sent (feature "coach-cards-whole-request", decisions 10 and 11;
/// agent-layer.md A50), through the real `CoachModel` → `AgentLoop.live` path.
/// - P8 — a typed message carries the note as ONE system message after it; none when no card is in the last 10
///   exchanges; the stored `userText` is the typed text alone.
/// - P9 — the signal after a confirmed card is decision 11's text, without the one-step rule; the continuation sends
///   the signal, an empty line and the note.
/// - P10 — the Health continuation Allow starts carries the note after its signal; the signal alone with no card.
///
/// In-memory SwiftData; a queue-scripted, request-recording provider; a fake readiness source; no cutoff store; an
/// unlimited spend gate. NO live network (LOCKED #5).
@MainActor
final class CoachCardsNoteSendTests: XCTestCase {

    // MARK: - Stubs

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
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

    // MARK: - Harness

    private let cardsHead = "CARDS — written by the app"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func role(of m: LLMMessage) -> LLMMessage.Role? {
        if case .text(let r, _) = m.kind { return r }; return nil
    }
    private func content(of m: LLMMessage) -> String {
        if case .text(_, let c) = m.kind { return c }; return ""
    }

    /// A model whose thread holds ONE settled exchange with `cards` (none → an empty thread, idle).
    private func model(_ ctx: ModelContext, _ provider: QueueProvider, cards: [WriteProposal]) -> CoachModel {
        if cards.isEmpty {
            return CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, cutoffStore: NoCutoff(),
                              spendGate: UnlimitedAgentSpendGate(), healthReadiness: FakeReadiness())
        }
        return CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, cutoffStore: NoCutoff(),
                          spendGate: UnlimitedAgentSpendGate(), phase: .completed, answer: "Ready — confirm below.",
                          question: "log a warmup bench set", pendingWrites: cards, healthReadiness: FakeReadiness())
    }

    private func logCard() -> WriteProposal {
        let args = LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              reps: 8, rir: nil, setKind: "warmup", loadKg: 60)
        return WriteProposal(command: .logSet, payload: .logSet(args),
                             summary: ConfirmedAgentWrite.summary(for: args, displayUnit: "kg"))
    }

    /// The start_session card, through the real handler.
    private func startCard(_ ctx: ModelContext) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        _ = try await WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
            .execute(name: "start_session", argumentsJSON: "{}")
        XCTAssertEqual(sink.proposals.count, 1, "exactly one card")
        return try XCTUnwrap(sink.proposals.first)
    }

    /// Types `text` and waits until the provider holds `requests` requests and the turn has settled.
    private func send(_ text: String, on m: CoachModel, _ provider: QueueProvider, untilRequests requests: Int) async {
        m.input = text
        m.sendTapped()
        await wait { provider.sendCount == requests && m.phase != .running }
    }

    /// P8 (a)'s turn: a model with one waiting card, the note taken before sending, and a typed turn.
    private func typedTurnWithACard(_ ctx: ModelContext, _ provider: QueueProvider, typed: String) async throws
        -> (model: CoachModel, expected: String) {
        let m = model(ctx, provider, cards: [logCard()])
        let expected = try XCTUnwrap(CoachCardsNote.text(for: m.thread), "the thread holds a card")
        await send(typed, on: m, provider, untilRequests: 1)
        XCTAssertEqual(provider.sendCount, 1)
        XCTAssertEqual(m.phase, .completed)
        return (m, expected)
    }

    // MARK: - P8 (a)

    /// PLANT: send the typed message with no note (statusNote nil), or an empty note → RED.
    func testTypedTurn_withACard_endsWithUserMessageThenOneSystemMessage_theNote() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let typed = "How many sets have I done?"
        let (_, expected) = try await typedTurnWithACard(ctx, provider, typed: typed)

        let messages = try XCTUnwrap(provider.requests.first).messages
        let last = try XCTUnwrap(messages.last)
        XCTAssertEqual(role(of: last), .system, "the request ends with a system message")
        XCTAssertEqual(content(of: last), expected, "…that is the note for the thread as it stood")
        XCTAssertTrue(expected.contains("Card 1 — Log this set? — WAITING"), expected)
        let beforeLast = messages[messages.count - 2]
        XCTAssertEqual(role(of: beforeLast), .user, "the user's message stands right before it")
        XCTAssertEqual(content(of: beforeLast), typed)
        let lastUser = try XCTUnwrap(messages.lastIndex { role(of: $0) == .user })
        XCTAssertEqual(messages.count - lastUser - 1, 1, "exactly one message follows the user's message")
    }

    // MARK: - P8 (b)

    /// PLANT: read the whole thread for the note instead of the last 10 exchanges → RED.
    func testTypedTurn_cardOnlyOutsideTheWindow_endsWithUserMessage_noSystemMessageAfter() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let m = model(ctx, provider, cards: [logCard()])
        for n in 1...10 {
            await send("question \(n)", on: m, provider, untilRequests: n)
            XCTAssertEqual(m.thread.count, n + 1, "turn \(n) answered and joined the thread")
        }
        // Sanity: the tenth request started with the card's exchange still the 10th-newest, so it carried the note.
        XCTAssertEqual(role(of: try XCTUnwrap(provider.requests[9].messages.last)), .system)

        let typed = "What should I do next?"
        await send(typed, on: m, provider, untilRequests: 11)
        XCTAssertEqual(provider.sendCount, 11)

        let messages = try XCTUnwrap(provider.requests.last).messages
        let last = try XCTUnwrap(messages.last)
        XCTAssertEqual(role(of: last), .user, "the request ends with the user's message")
        XCTAssertEqual(content(of: last), typed)
        XCTAssertFalse(messages.contains { content(of: $0).contains(cardsHead) }, "no cards note anywhere")
    }

    // MARK: - P8 (c)

    /// PLANT: store the note with the user's text → RED.
    func testTypedTurn_storedUserText_isTypedTextAlone() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let typed = "How many sets have I done?"
        let (m, _) = try await typedTurnWithACard(ctx, provider, typed: typed)

        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1, "one turn stored")
        XCTAssertEqual(turns.first?.userText, typed, "the stored userText is the typed text alone")
        XCTAssertEqual(m.thread.last?.userText, typed, "the thread shows the typed text alone")
    }

    // MARK: - P9 (a)

    /// PLANT: change one word of the signal → RED.
    func testContinuationSignal_equalsDecision11Text() throws {
        let ctx = try makeContext()
        let m = model(ctx, QueueProvider(), cards: [])
        let card = WriteProposal(command: .logSet,
                                 payload: .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "dip",
                                                             variationKey: "dip", reps: 5, rir: nil,
                                                             setKind: "working", loadKg: 0)),
                                 summary: "Dip: BW × 5")
        XCTAssertEqual(CoachModel.confirmedVerb(for: .logSet), "Logged", "sanity: the verb")
        let expected = "CONTINUATION — there is no new user message. The user just tapped Confirm on a card and the app saved it:\nLogged: Dip: BW × 5\nThe user's request is earlier in this conversation. Check the current state in the ACTIVE WORKOUT SESSION context and in the CARDS note below, then do exactly ONE of these: if the request still needs something that no card shows as SAVED or WAITING, propose ALL of it now — in ONE card wherever a tool takes several items, never one card for each item — never proposing again what a card shows as SAVED or WAITING, and never starting a new workout while one is active; or, if the request is now fully done, tell the user briefly that it is complete and stop without proposing anything further."
        XCTAssertEqual(m.continuationSignal(forConfirmed: card), expected)
    }

    // MARK: - P9 (b)

    /// PLANT: bring the one-step rule back into the signal → RED.
    func testContinuationSignal_holdsNoOneStepRule() async throws {
        let ctx = try makeContext()
        let m = model(ctx, QueueProvider(), cards: [])
        let start = try await startCard(ctx)
        for card in [logCard(), start] {
            let signal = m.continuationSignal(forConfirmed: card)
            XCTAssertFalse(signal.contains("ONE step at a time"), signal)
            XCTAssertFalse(signal.contains("propose ONLY the immediate next step"), signal)
            XCTAssertFalse(signal.contains("never more than one step at once"), signal)
        }
    }

    // MARK: - P9 (c)

    /// PLANT: send the continuation without the note, or the note without the empty line → RED.
    func testConfirmedCardContinuation_endsWithSignalEmptyLineNote() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let card = try await startCard(ctx)
        let m = model(ctx, provider, cards: [card])

        m.confirmWrite(try XCTUnwrap(m.thread.last).id, card.id)
        let note = try XCTUnwrap(CoachCardsNote.text(for: m.thread), "the thread holds the saved card")
        XCTAssertTrue(note.contains("Card 1 — Start a workout? — SAVED"), note)
        await wait { provider.sendCount == 1 && m.phase != .running }
        XCTAssertEqual(provider.sendCount, 1, "one continuation request")

        let messages = try XCTUnwrap(provider.requests.first).messages
        let last = try XCTUnwrap(messages.last)
        XCTAssertEqual(role(of: last), .system)
        XCTAssertEqual(content(of: last), m.continuationSignal(forConfirmed: card) + "\n\n" + note)
        XCTAssertFalse(messages.dropLast().contains { content(of: $0).contains(cardsHead) },
                       "no other message of the request holds the note")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).first?.userText, "",
                       "the continuation stores an empty userText — never the note")
    }

    // MARK: - P10

    /// A typed turn that calls `request_health_access` and answers, then Allow on its card; returns the continuation's
    /// request and the note taken right after the tap.
    private func allowContinuation(_ m: CoachModel, _ provider: QueueProvider, priorRequests: Int) async throws
        -> (request: LLMRequest, note: String?) {
        provider.scripts = [[.toolCall(id: "call_ask_1", name: "request_health_access", argumentsJSON: "{}"), .completed],
                            [.textDelta("From your training log, a normal session today looks fine."), .completed],
                            [.textDelta("Going by your readiness too, train as planned."), .completed]]
        await send("Am I ready to train today?", on: m, provider, untilRequests: priorRequests + 2)
        let exchange = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(exchange.healthCard, .pending, "the asked turn settled with the Health card")

        m.allowHealthTapped(exchange.id)
        let note = CoachCardsNote.text(for: m.thread)
        await wait { provider.sendCount == priorRequests + 3 && m.phase != .running }
        XCTAssertEqual(provider.sendCount, priorRequests + 3, "one continuation request")
        return (try XCTUnwrap(provider.requests.last), note)
    }

    /// P10 (i). PLANT: start a Health continuation without the note → RED.
    func testHealthAllowContinuation_withSavedCardEarlier_sendsSignalEmptyLineNote() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let m = model(ctx, provider, cards: [logCard()])
        m.updateExchange(try XCTUnwrap(m.thread.last).id) { $0.proposals[0].state = .confirmed(verb: "Logged") }

        let (request, note) = try await allowContinuation(m, provider, priorRequests: 0)

        let expectedNote = try XCTUnwrap(note, "the thread holds the saved card")
        XCTAssertTrue(expectedNote.contains("— SAVED"), expectedNote)
        let last = try XCTUnwrap(request.messages.last)
        XCTAssertEqual(role(of: last), .system)
        XCTAssertEqual(content(of: last), CoachModel.healthAllowedSignal + "\n\n" + expectedNote)
    }

    /// P10 (ii). PLANT: send an empty line (or a note) after the signal with no card in the thread → RED.
    func testHealthAllowContinuation_withoutCards_sendsSignalAlone() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let m = model(ctx, provider, cards: [])

        let (request, note) = try await allowContinuation(m, provider, priorRequests: 0)

        XCTAssertNil(note, "no card in the thread")
        let last = try XCTUnwrap(request.messages.last)
        XCTAssertEqual(role(of: last), .system)
        XCTAssertEqual(content(of: last), CoachModel.healthAllowedSignal)
    }
}
