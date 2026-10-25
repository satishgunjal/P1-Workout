import XCTest
import SwiftData
@testable import FitLog

/// Follow-up (y), HIGH (2026-10-06) — every copy card is TIED to its source set, so a stale copy card can never log a
/// set twice. A `log_set` card carries `copyTie` (the copy's identity + the source index) when it stands for the copy
/// target captured as its turn BEGAN: a copy continuation's card, or a typed-turn card that exactly matches that target.
/// The copy advances only when the card for its next set is confirmed (C18, amended 2026-10-06); an untied card is
/// saved as asked and never moves it; a tied card the copy has passed is retired — "This card is out of date — nothing
/// was changed." — or refused at confirm. Typed-turn cards are never corrected (pinned by
/// `AgentCopyValidationTests.testUserDrivenLogDuringCopy_untouched`).
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout. Every test here is
/// CODE-level; the PLANT line on each names the change that turns it red.
@MainActor
final class AgentCopyTieTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Harness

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

    private let outOfDate = CoachModel.copyCardOutOfDateLine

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
    private func activeSessionID(_ ctx: ModelContext) throws -> UUID {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first).id
    }
    private func setsIn(_ ctx: ModelContext, _ session: UUID) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == session }))
    }
    private func lastText(_ r: LLMRequest?) -> String {
        guard let m = r?.messages.last, case .text(_, let c) = m.kind else { return "" }
        return c
    }

    private func logSetJSON(session: UUID, exerciseID: String, variationKey: String, reps: Int,
                            setKind: String, loadKg: Double?, rir: Int?) -> LLMEvent {
        var obj: [String: Any] = ["sessionId": session.uuidString, "exerciseId": exerciseID,
                                  "variationKey": variationKey, "reps": reps, "setKind": setKind]
        if let l = loadKg { obj["loadKg"] = l }
        if let r = rir { obj["rir"] = r }
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return .toolCall(id: "c-\(UUID().uuidString.prefix(4))", name: "log_set",
                         argumentsJSON: String(data: data, encoding: .utf8)!)
    }
    private func target(_ t: CoachModel.CopyTarget, session: UUID) -> LLMEvent {
        logSetJSON(session: session, exerciseID: t.exerciseID, variationKey: t.variationKey, reps: t.reps,
                   setKind: t.setKind, loadKg: t.loadKg, rir: t.rir)
    }
    private func sessionTool(_ name: String, session: UUID) -> LLMEvent {
        .toolCall(id: "s-\(UUID().uuidString.prefix(4))", name: name,
                  argumentsJSON: "{\"sessionId\":\"\(session.uuidString)\"}")
    }
    private func extraBench(_ session: UUID) -> LLMEvent {
        logSetJSON(session: session, exerciseID: "bench_press", variationKey: flat, reps: 8,
                   setKind: "working", loadKg: 60, rir: nil)
    }

    private let flat = "bench_press|angle=flat|equipment=barbell"

    /// A FINISHED source. Default (2 sets): bench WORKING 60 × 5 RIR 2, then dip WARMUP BW × 7, no RIR.
    private func seedSource(_ ctx: ModelContext, _ sets: [(String, String, Double, Int, Int?, String, String)]? = nil) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        let rows = sets ?? [("bench_press", flat, 60, 5, 2, "working", "external"),
                            ("dip", "dip", 0, 7, nil, "warmup", "bodyweight")]
        for (i, r) in rows.enumerated() {
            ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: r.0, variationKey: r.1, externalLoadKg: r.2, reps: r.3,
                                  rir: r.4, orderIndex: i, setKind: r.5, loadMode: r.6))
        }
        try ctx.save()
        return s.id
    }

    /// Start a copy of `source` (the start confirm builds the ledger; its continuation answers "ok", no card).
    private func startCopy(_ ctx: ModelContext, _ provider: QueueProvider, source: UUID) async throws -> (CoachModel, UUID) {
        let start = WriteProposal(command: .startSession,
                                  payload: .startSession(StartSessionArgs(sourceSessionID: source.uuidString)),
                                  summary: "Start workout")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start],
                           audioDirectoryOverride: sandbox.audio)
        m.confirmWrite(m.thread.last!.id, start.id)
        await wait { m.phase == .completed }
        return (m, try activeSessionID(ctx))
    }

    /// A TYPED turn whose model proposes `events` (then a text follow-up). Returns the new exchange.
    @discardableResult
    private func typed(_ m: CoachModel, _ provider: QueueProvider, _ text: String, _ events: [LLMEvent],
                       reply: String = "ready") async throws -> CoachModel.Exchange {
        let before = m.thread.count
        // A turn with no tool call makes ONE request; with one, a second request follows the tool result.
        provider.scripts = events.isEmpty ? [[.textDelta(reply), .completed]]
                                          : [events + [.completed], [.textDelta(reply), .completed]]
        m.input = text; m.sendTapped()
        await wait { m.phase != .running && m.thread.count > before }
        return try XCTUnwrap(m.thread.last)
    }

    /// Confirm one card, quieting the continuation it may fire with `next` (default: nothing — the copy pauses).
    private func confirm(_ m: CoachModel, _ provider: QueueProvider, _ ex: UUID, _ card: UUID,
                         next: [[LLMEvent]] = [[.completed]]) async {
        let sent = provider.sendCount
        provider.scripts = next
        m.confirmWrite(ex, card)
        await wait { m.phase != .running }
        if provider.sendCount == sent { provider.scripts = [] }   // no continuation fired: drop the unused script
    }

    private func state(_ m: CoachModel, _ card: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == card }?.state
    }
    private func card(_ m: CoachModel, _ card: UUID) -> WriteProposal? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == card }
    }
    private func logCard(_ ex: CoachModel.Exchange, _ n: Int = 0) throws -> WriteProposal {
        let cards = ex.proposals.filter { $0.command == .logSet }
        XCTAssertGreaterThan(cards.count, n, "expected a log_set card")
        return cards[n]
    }
    private func count(_ sets: [WorkoutSet], exercise: String, reps: Int) -> Int {
        sets.filter { $0.exerciseID == exercise && $0.reps == reps }.count
    }

    /// A continuation card for set 1: the copy is paused after its start, and Continue copy proposes target 0.
    private func continuationCardForSetOne(_ m: CoachModel, _ provider: QueueProvider, _ active: UUID)
        async throws -> (exchange: UUID, card: UUID) {
        XCTAssertTrue(m.showsContinueCopyButton, "precondition: paused after the start")
        let before = m.thread.count
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.completed]]
        m.continueCopyTapped()
        await wait { m.phase != .running && m.thread.count > before }
        let ex = try XCTUnwrap(m.thread.last)
        let c = try logCard(ex)
        XCTAssertEqual(c.copyTie?.index, 0, "precondition: a continuation card is tied to its target")
        return (ex.id, c.id)
    }

    // MARK: - The duplicate (the original repro)

    /// EXTRA FIRST: a continuation card A waits for set 1; the user asks for an extra and confirms it; the continuation
    /// re-offers set 1 as card C. Confirming both logs set 1 ONCE: C is the card for the set, A is out of date.
    /// The end-to-end repro. No single plant turns it red: the retire when C attaches, the retire when C is confirmed
    /// and the confirm-time check each protect it on their own — that redundancy is the point.
    func testDuplicate_extraFirst_theSetIsLoggedOnce_theOldCardIsOutOfDate() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let (exA, cardA) = try await continuationCardForSetOne(m, provider, active)
        let exB = try await typed(m, provider, "add an extra bench set of 60 x 8", [extraBench(active)])
        let cardB = try logCard(exB)
        XCTAssertNil(cardB.copyTie, "the extra is untied")
        // Confirming the extra fires a continuation that re-offers set 1 (the pointer stayed on it).
        await confirm(m, provider, exB.id, cardB.id, next: [[target(m.copyLedger[0], session: active), .completed], [.completed]])
        XCTAssertEqual(m.copyPointer, 0, "the extra did not move the copy")
        let exC = try XCTUnwrap(m.thread.last)
        let cardC = try logCard(exC)
        XCTAssertEqual(cardC.copyTie?.index, 0)
        XCTAssertEqual(m.copySetLine(for: cardC), "Set 1 of 2")

        await confirm(m, provider, exC.id, cardC.id)
        m.confirmWrite(exA, cardA)                              // the old card, after the re-offer was confirmed

        let sets = try setsIn(ctx, active)
        XCTAssertEqual(count(sets, exercise: "bench_press", reps: 5), 1, "source set 1 is logged ONCE")
        XCTAssertEqual(count(sets, exercise: "bench_press", reps: 8), 1, "the extra is saved")
        XCTAssertEqual(state(m, cardA), .rejected(outOfDate), "the old card reads out of date")
        XCTAssertEqual(m.copyPointer, 1)
    }

    /// OLD CARD FIRST, re-offer from a TYPED turn: card A waits; the user types "continue" and, while that turn runs,
    /// confirms A. The re-offered card is BORN DONE — retired as it attaches — so set 1 is logged once.
    /// PLANT: drop the born-done check in `settleCopyTies` → RED (the re-offer is left pending).
    func testDuplicate_oldCardFirst_reOfferFromATypedTurn_isBornDone() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let (exA, cardA) = try await continuationCardForSetOne(m, provider, active)
        let before = m.thread.count
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.textDelta("here it is"), .completed]]
        m.input = "continue"; m.sendTapped()
        XCTAssertEqual(m.phase, .running)
        m.confirmWrite(exA, cardA)                              // mid-run: the old card first
        await wait { m.phase != .running && m.thread.count > before }

        let reOffer = try logCard(try XCTUnwrap(m.thread.last))
        XCTAssertEqual(reOffer.copyTie?.index, 0, "the typed exact match is tied to the captured target")
        XCTAssertEqual(reOffer.state, .rejected(outOfDate), "born done: its set was already logged")
        XCTAssertEqual(count(try setsIn(ctx, active), exercise: "bench_press", reps: 5), 1, "set 1 logged once")
        XCTAssertEqual(m.copyPointer, 1)
    }

    /// OLD CARD FIRST, re-offer from a CONTINUE COPY tap: card A waits on an older exchange (a text reply followed it,
    /// so the copy is paused); the user taps Continue copy and, while it runs, confirms A. The re-offer is born done.
    /// PLANT: drop the born-done check in `settleCopyTies` → RED.
    func testDuplicate_oldCardFirst_reOfferFromContinueCopy_isBornDone() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let exA = try await typed(m, provider, "log set one", [target(m.copyLedger[0], session: active)])
        let cardA = try logCard(exA)
        try await typed(m, provider, "how is it going?", [], reply: "Fine.")
        XCTAssertTrue(m.showsContinueCopyButton, "precondition: paused, card A on an older exchange")
        let before = m.thread.count
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.completed]]
        m.continueCopyTapped()
        m.confirmWrite(exA.id, cardA.id)                        // mid-run: the old card first
        await wait { m.phase != .running && m.thread.count > before }

        let reOffer = try logCard(try XCTUnwrap(m.thread.last))
        XCTAssertEqual(reOffer.state, .rejected(outOfDate), "born done")
        XCTAssertEqual(count(try setsIn(ctx, active), exercise: "bench_press", reps: 5), 1, "set 1 logged once")
        XCTAssertTrue(m.showsContinueCopyButton, "the copy is paused at set 2, ready to continue")
    }

    /// THE CONFIRM CHECK: a tied card whose copy is not the current one is refused with the out-of-date line — no
    /// write, no continuation. Every behavioural path also retires such a card first, so this seeds one directly.
    /// PLANT (P1): remove the confirm-time tie check → RED (the set is written).
    func testConfirm_aTiedCardOfACopyThatIsNotCurrent_isRefused_noWrite() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let session = WorkoutSession(dayKey: "2026-10-06"); ctx.insert(session); try ctx.save()
        let args = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press", variationKey: flat,
                              reps: 5, rir: 2, setKind: "working", loadKg: 60)
        let stale = WriteProposal(command: .logSet, payload: .logSet(args), summary: "Log Bench Press",
                                  copyTie: WriteProposal.CopyTie(copyID: UUID(), index: 0))
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy", pendingWrites: [stale],
                           audioDirectoryOverride: sandbox.audio)
        let sent = provider.sendCount
        m.confirmWrite(m.thread.last!.id, stale.id)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(state(m, stale.id), .rejected(outOfDate))
        XCTAssertTrue(try setsIn(ctx, session.id).isEmpty, "nothing written")
        XCTAssertEqual(provider.sendCount, sent, "no continuation")
    }

    // MARK: - Retirement when a newer card attaches (6a)

    /// A typed "continue" re-offers a set whose card still waits: the OLDER card is retired the moment the newer one
    /// attaches — before anything is confirmed. PLANT (P2): remove the retire in `settleCopyTies` → RED.
    func testTypedContinue_reOfferingAWaitingSet_retiresTheOlderCard() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let (_, cardA) = try await continuationCardForSetOne(m, provider, active)
        let exC = try await typed(m, provider, "continue", [target(m.copyLedger[0], session: active)])
        let cardC = try logCard(exC)
        XCTAssertEqual(cardC.state, .pending, "the newer card is the card for set 1")
        XCTAssertEqual(state(m, cardA), .rejected(outOfDate), "the older card is retired at once")
        XCTAssertEqual(m.copySetLine(for: cardC), "Set 1 of 2")
        XCTAssertTrue(m.thread.contains { $0.proposals.contains { $0.id == cardA } }, "the retired card stays in the thread")
    }

    // MARK: - Identical consecutive source sets (P3)

    /// THE DRIFT: with identical consecutive source sets, a set confirmed by value could count as the NEXT one and
    /// move the copy past a set it never logged. Now only a tie advances: a second identical card in one typed turn is
    /// an untied extra, a stale tied card is retired, and the copy lands on every source set exactly once.
    /// PLANT (P3): restore value-based advancing for untied cards → RED (the extra advances the copy to set 3).
    func testIdenticalConsecutiveSets_staleCardRefused_theCopyNeverDrifts() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx, [("dip", "dip", 0, 7, nil, "warmup", "bodyweight"),
                                          ("dip", "dip", 0, 7, nil, "warmup", "bodyweight"),
                                          ("bench_press", flat, 60, 5, 2, "working", "external")])
        let (m, active) = try await startCopy(ctx, provider, source: source)
        let dip = m.copyLedger[0]
        // One typed turn, two identical dips: the first is the card for set 1, the second is an extra.
        let exA = try await typed(m, provider, "log two warmup dips of 7", [target(dip, session: active), target(dip, session: active)])
        let a1 = try logCard(exA, 0), a2 = try logCard(exA, 1)
        XCTAssertEqual(a1.copyTie?.index, 0); XCTAssertNil(a2.copyTie, "only the first exact match is tied")
        await confirm(m, provider, exA.id, a1.id)
        XCTAssertEqual(m.copyPointer, 1)
        let sent = provider.sendCount
        await confirm(m, provider, exA.id, a2.id, next: [[target(dip, session: active), .completed], [.completed]])
        XCTAssertEqual(m.copyPointer, 1, "the extra never advances the copy, though it equals set 2")
        XCTAssertGreaterThan(provider.sendCount, sent, "the extra's confirm fired a continuation")
        XCTAssertTrue(lastText(provider.requests[sent]).contains("set 2 of 3: exerciseId=dip"),
                      "the continuation offers set 2, not set 3 — got \(lastText(provider.requests[sent]))")
        let exD = try XCTUnwrap(m.thread.last)
        let cardD = try logCard(exD)
        XCTAssertEqual(cardD.copyTie?.index, 1)
        // The user types "continue" while D waits: E is the card for set 2 now, and D is out of date.
        let exE = try await typed(m, provider, "continue", [target(dip, session: active)])
        let cardE = try logCard(exE)
        XCTAssertEqual(state(m, cardD.id), .rejected(outOfDate))
        await confirm(m, provider, exE.id, cardE.id)
        m.confirmWrite(exD.id, cardD.id)                        // the stale card writes nothing
        XCTAssertEqual(count(try setsIn(ctx, active), exercise: "dip", reps: 7), 3, "two source dips + the one extra")
        XCTAssertEqual(m.copyPointer, 2, "the copy stands at set 3 (bench), having logged sets 1 and 2 once each")
    }

    // MARK: - A card confirmed while a turn runs (P4)

    /// A copy continuation starts at set 1; while it runs the user confirms an older card for set 1. The new card is
    /// validated against the target CAPTURED when the turn began (set 1, so it is not "corrected" into set 2) and is
    /// born done, because set 1 is already logged. PLANT (P4): validate against the settle-time pointer → RED (the
    /// bench card is rewritten into a dip card and left pending).
    func testMidRun_continuationCard_validatedAgainstTheCapturedTarget_andBornDone() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let exA = try await typed(m, provider, "log set one", [target(m.copyLedger[0], session: active)])
        let cardA = try logCard(exA)
        try await typed(m, provider, "how is it going?", [], reply: "Fine.")
        let before = m.thread.count
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.completed]]
        m.continueCopyTapped()                                  // captures set 1
        m.confirmWrite(exA.id, cardA.id)                        // mid-run: pointer → set 2
        XCTAssertEqual(m.copyPointer, 1)
        await wait { m.phase != .running && m.thread.count > before }

        let newCard = try logCard(try XCTUnwrap(m.thread.last))
        guard case .logSet(let payload) = newCard.payload else { return XCTFail("expected a log_set") }
        XCTAssertEqual(payload.exerciseID, "bench_press", "validated against the CAPTURED target, not set 2")
        XCTAssertNil(newCard.correctionNote, "nothing was corrected")
        XCTAssertEqual(newCard.copyTie?.index, 0)
        XCTAssertEqual(newCard.state, .rejected(outOfDate), "born done: set 1 was already logged")
        XCTAssertEqual(count(try setsIn(ctx, active), exercise: "bench_press", reps: 5), 1)
    }

    /// The same for a TYPED turn: its exact match of the CAPTURED target is tied to it — never compared with the
    /// pointer at settle — and born done. PLANT (P4): tie against the settle-time pointer → RED (untied, pending).
    func testMidRun_typedTurnCard_tiedToTheCapturedTarget_andBornDone() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let exA = try await typed(m, provider, "log set one", [target(m.copyLedger[0], session: active)])
        let cardA = try logCard(exA)
        let before = m.thread.count
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.textDelta("again"), .completed]]
        m.input = "log set one again"; m.sendTapped()           // captures set 1
        m.confirmWrite(exA.id, cardA.id)                        // mid-run
        await wait { m.phase != .running && m.thread.count > before }
        let newCard = try logCard(try XCTUnwrap(m.thread.last))
        XCTAssertEqual(newCard.copyTie?.index, 0, "tied to the captured set 1")
        XCTAssertEqual(newCard.state, .rejected(outOfDate), "born done")
    }

    // MARK: - The copy ends or is replaced (P5)

    /// A cancel ends the copy (D10): every card still waiting for one of its sets is retired — it stays in the thread
    /// with the out-of-date line and never writes. PLANT (P5): remove the retire in `clearCopyLedger` → RED.
    func testCancel_retiresPendingTiedCards() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let (exA, cardA) = try await continuationCardForSetOne(m, provider, active)
        let exB = try await typed(m, provider, "add an extra bench set", [extraBench(active)])
        m.cancelWrite(exB.id, try logCard(exB).id)
        XCTAssertFalse(m.isCopyActive, "a cancel ends the copy")
        XCTAssertEqual(state(m, cardA), .rejected(outOfDate), "the waiting copy card is retired")
        m.confirmWrite(exA, cardA)
        XCTAssertTrue(try setsIn(ctx, active).isEmpty, "and writes nothing")
    }

    /// A confirmed FINISH ends the copy: its waiting cards are retired.
    func testConfirmedFinish_retiresPendingTiedCards() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let (_, cardA) = try await continuationCardForSetOne(m, provider, active)
        let exF = try await typed(m, provider, "finish my workout", [sessionTool("finish_session", session: active)])
        let finish = try XCTUnwrap(exF.proposals.first { $0.command == .finishSession })
        await confirm(m, provider, exF.id, finish.id)
        XCTAssertFalse(m.isCopyActive)
        XCTAssertEqual(state(m, cardA), .rejected(outOfDate))
    }

    /// A confirmed DISCARD ends the copy: its waiting cards are retired.
    func testConfirmedDiscard_retiresPendingTiedCards() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let (_, cardA) = try await continuationCardForSetOne(m, provider, active)
        let exD = try await typed(m, provider, "discard my workout", [sessionTool("discard_session", session: active)])
        let discard = try XCTUnwrap(exD.proposals.first { $0.command == .deleteSession })
        await confirm(m, provider, exD.id, discard.id)
        XCTAssertFalse(m.isCopyActive)
        XCTAssertEqual(state(m, cardA), .rejected(outOfDate))
    }

    /// A NEW copy replaces the old one (the old workout was finished outside Coach, so the ledger was still held): the
    /// old copy's waiting cards are retired, and the new copy has its own identity.
    func testNewCopy_retiresTheOldCopysPendingCards() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx)
        let (m, active) = try await startCopy(ctx, provider, source: source)
        let (_, cardA) = try await continuationCardForSetOne(m, provider, active)
        let oldCopy = m.copyID
        // The user finishes the copied workout on Today, which Coach does not see.
        let session = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == active })).first)
        session.status = "finished"; session.finishedAt = Date(); try ctx.save()
        let startJSON = "{\"sourceSessionId\":\"\(source.uuidString)\"}"
        let exS = try await typed(m, provider, "copy that workout again",
                                  [.toolCall(id: "st", name: "start_session", argumentsJSON: startJSON)])
        let start = try XCTUnwrap(exS.proposals.first { $0.command == .startSession })
        await confirm(m, provider, exS.id, start.id, next: [[.textDelta("ok"), .completed]])
        XCTAssertNotNil(m.copyID); XCTAssertNotEqual(m.copyID, oldCopy, "the new copy has its own identity")
        XCTAssertEqual(state(m, cardA), .rejected(outOfDate), "the old copy's card is retired")
    }

    // MARK: - "Set N of M" (P6)

    /// A tied card names its place: N = its 1-based source position, M = the source's set count — including an
    /// un-copyable set the user skipped. PLANT (P6): use the 0-based index → RED.
    func testSetLine_tiedCard_namesItsPlace_countingUncopyableSets() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx, [("bench_press", flat, 60, 5, 2, "working", "external"),
                                          ("bench_press", "bench_press|angle=sideways|equipment=barbell", 60, 5, nil, "working", "external"),
                                          ("dip", "dip", 0, 7, nil, "warmup", "bodyweight")])
        let (m, active) = try await startCopy(ctx, provider, source: source)
        let exA = try await typed(m, provider, "log set one", [target(m.copyLedger[0], session: active)])
        let cardA = try logCard(exA)
        XCTAssertEqual(m.copySetLine(for: cardA), "Set 1 of 3")
        await confirm(m, provider, exA.id, cardA.id, next: [[.textDelta("Set 2 can't be copied."), .completed]])
        XCTAssertNil(m.copySetLine(for: try XCTUnwrap(card(m, cardA.id))), "no line once the card is confirmed")
        XCTAssertTrue(m.showsSkipSetButton, "precondition: set 2 can't be copied")
        let before = m.thread.count
        provider.scripts = [[target(m.copyLedger[2], session: active), .completed], [.completed]]
        m.skipSetTapped()
        await wait { m.phase != .running && m.thread.count > before }
        let card3 = try logCard(try XCTUnwrap(m.thread.last))
        XCTAssertEqual(m.copySetLine(for: card3), "Set 3 of 3", "the skipped set still counts in M")
    }

    /// An untied extra has no line. PLANT: show the line on every log_set card → RED.
    func testSetLine_absentOnAnUntiedExtra() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let exB = try await typed(m, provider, "add an extra bench set", [extraBench(active)])
        let cardB = try logCard(exB)
        XCTAssertNil(cardB.copyTie)
        XCTAssertNil(m.copySetLine(for: cardB))
    }

    // MARK: - Untied cards never advance (P3)

    /// An untied card is saved as asked and never moves the copy — even when, by the time it is confirmed, its values
    /// equal the copy's NEXT set. PLANT (P3): restore value-based advancing for untied cards → RED.
    func testUntiedCard_neverAdvancesThePointer() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        // At set 1 (bench), the user asks for a warmup dip of 7 — what set 2 will be — as an extra: untied.
        let exB = try await typed(m, provider, "log a warmup dip of 7", [target(m.copyLedger[1], session: active)])
        let cardB = try logCard(exB)
        XCTAssertNil(cardB.copyTie, "it does not match the target captured for its turn (set 1)")
        let exA = try await typed(m, provider, "log set one", [target(m.copyLedger[0], session: active)])
        await confirm(m, provider, exA.id, try logCard(exA).id)
        XCTAssertEqual(m.copyPointer, 1, "now at set 2, which the extra's values equal")
        let before = try setsIn(ctx, active).count
        await confirm(m, provider, exB.id, cardB.id)
        XCTAssertEqual(try setsIn(ctx, active).count, before + 1, "the extra is saved")
        XCTAssertEqual(m.copyPointer, 1, "but it never advances the copy")
    }

    // MARK: - The accepted residual (operator decision 4, 2026-10-06)

    /// DOCUMENTS the accepted residual: a typed request for an "extra" that EXACTLY matches the next copy set is tied
    /// to that set and counted as it (coach.md Known issues). Not a defect to fix — pinned so a change to it is seen.
    func testAcceptedResidual_aTypedExactMatchIsTied_andCountedAsTheNextSet() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await startCopy(ctx, provider, source: try seedSource(ctx))
        let ex = try await typed(m, provider, "add an extra bench set of 60 x 5, RIR 2", [target(m.copyLedger[0], session: active)])
        let c = try logCard(ex)
        XCTAssertEqual(c.copyTie?.index, 0, "an exact match of the next set is tied to it")
        XCTAssertEqual(m.copySetLine(for: c), "Set 1 of 2")
        await confirm(m, provider, ex.id, c.id)
        XCTAssertEqual(m.copyPointer, 1, "and counted as that set")
    }
}
