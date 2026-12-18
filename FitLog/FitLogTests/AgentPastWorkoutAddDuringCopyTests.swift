import XCTest
import SwiftData
@testable import FitLog

/// A set added to a FINISHED workout during a running copy (feature "coach-edit-finished-workout", slice 4, P13): on a
/// TYPED turn a `log_set` card that names a finished workout's date (`WriteProposal.finishedWorkoutDate`) is never part
/// of the copy — never tied to it (`copyTie`) and never corrected by it — even when its exercise, variation, reps, load,
/// kind and RIR equal the copy's next set; confirming it stores the set in the finished workout, and the copy stays
/// where it was. On a copy CONTINUATION turn (the user typed nothing) no card for a finished workout is offered at all
/// (review finding R4-1:F1, operator decision q2): the copy pauses where it is; undated cards are offered and tied as
/// before.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout; the harness is
/// `AgentCopyTieTests`'s, re-declared.
@MainActor
final class AgentPastWorkoutAddDuringCopyTests: XCTestCase {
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

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let sourceStartedAt = Date(timeIntervalSince1970: 1_758_268_800)   // a fixed day in 2025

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
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == session },
                                                  sortBy: [SortDescriptor(\.orderIndex)]))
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

    /// The copy's source: ONE FINISHED session on a fixed 2025 day — bench Flat WORKING 60 × 5 RIR 2 (order 0), then a
    /// dip WARMUP BW × 7, no RIR (order 1).
    private func seedSource(_ ctx: ModelContext) throws -> WorkoutSession {
        let s = WorkoutSession(startedAt: sourceStartedAt, finishedAt: sourceStartedAt.addingTimeInterval(3600),
                               dayKey: DateFormatter.localDayKey(from: sourceStartedAt), status: "finished",
                               lastInteractionAt: sourceStartedAt.addingTimeInterval(3500))
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: flat,
                              attributes: VariationFormatting.attributes(exerciseID: "bench_press", variationKey: flat),
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working",
                              loggedAt: sourceStartedAt.addingTimeInterval(120), loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "dip", variationKey: "dip", externalLoadKg: 0, reps: 7,
                              rir: nil, orderIndex: 1, setKind: "warmup",
                              loggedAt: sourceStartedAt.addingTimeInterval(300), loadMode: "bodyweight"))
        try ctx.save()
        return s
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
    private func logCard(_ ex: CoachModel.Exchange, _ n: Int = 0) throws -> WriteProposal {
        let cards = ex.proposals.filter { $0.command == .logSet }
        XCTAssertGreaterThan(cards.count, n, "expected a log_set card")
        return cards[n]
    }

    // MARK: - P13

    /// A typed turn adds to the SOURCE (a finished workout) exactly the copy's next set: the card is dated and untied;
    /// confirmed, it stores the set in the finished workout, and the copy's pointer and next target stay.
    /// PLANT: drop `finishedWorkoutDate == nil` from `tiedTypedTurnProposals` → RED (the card is tied and the copy
    /// advances).
    func testTypedTurn_addToFinishedWorkout_equalToTheCopysNextSet_untied_copyStaysWhereItIs() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx)
        let date = SessionFormatting.dateLabel(for: WorkoutDay(source))
        let (m, active) = try await startCopy(ctx, provider, source: source.id)
        let pointer = m.copyPointer
        let nextTarget = m.copyLedger[m.copyPointer]

        let ex = try await typed(m, provider, "add a bench set of 60 x 5, RIR 2 to that past workout",
                                 [target(nextTarget, session: source.id)])
        let card = try logCard(ex)

        XCTAssertNil(card.copyTie, "a finished workout's card is never tied to the copy")
        XCTAssertEqual(card.finishedWorkoutDate, date)
        XCTAssertTrue(card.summary.hasPrefix(date + " — "), card.summary)
        XCTAssertNil(card.correctionNote)
        XCTAssertNil(m.copySetLine(for: card), "no \"Set N of M\" line")

        await confirm(m, provider, ex.id, card.id)

        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Logged"))
        let sourceSets = try setsIn(ctx, source.id)
        XCTAssertEqual(sourceSets.count, 3, "the set is stored in the finished workout")
        XCTAssertEqual(sourceSets.last?.orderIndex, 2)
        XCTAssertTrue(try setsIn(ctx, active).isEmpty, "nothing is stored in the copy's workout")
        XCTAssertEqual(m.copyPointer, pointer, "the copy stays where it was")
        XCTAssertEqual(m.copyLedger[m.copyPointer], nextTarget, "the copy's next target is unchanged")
    }

    /// Run one Continue-copy turn whose model proposes `event`, then answers with a short text (so the turn joins the
    /// thread and its exchange can be read). Returns that exchange.
    private func continuationTurn(_ m: CoachModel, _ provider: QueueProvider, _ event: LLMEvent) async throws
        -> CoachModel.Exchange {
        XCTAssertTrue(m.showsContinueCopyButton, "precondition: the copy is paused")
        let before = m.thread.count
        provider.scripts = [[event, .completed], [.textDelta("Here it is."), .completed]]
        m.continueCopyTapped()
        await wait { m.phase != .running && m.thread.count > before }
        return try XCTUnwrap(m.thread.last)
    }

    /// No card for a finished workout anywhere in the thread.
    private func noDatedCard(_ m: CoachModel) -> Bool {
        !m.thread.contains { $0.proposals.contains { $0.finishedWorkoutDate != nil } }
    }

    /// A copy CONTINUATION (Continue copy — the user typed nothing) whose model proposes a `log_set` for the finished
    /// SOURCE: no card is offered, nothing is stored anywhere, and the copy pauses where it is.
    /// PLANT: remove `AgentPastWorkoutCopyTurn.droppingFinishedWorkoutCards` from settle → RED (a dated card is shown).
    func testCopyContinuation_cardForFinishedWorkout_notOffered_copyStaysWhereItIs() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx)
        let (m, active) = try await startCopy(ctx, provider, source: source.id)
        let pointer = m.copyPointer
        let nextTarget = m.copyLedger[m.copyPointer]

        let ex = try await continuationTurn(m, provider, target(nextTarget, session: source.id))

        XCTAssertTrue(ex.proposals.isEmpty, "no card for a finished workout on a continuation turn")
        XCTAssertTrue(noDatedCard(m))
        XCTAssertEqual(try setsIn(ctx, source.id).count, 2, "the source is unchanged")
        XCTAssertTrue(try setsIn(ctx, active).isEmpty, "nothing is stored in the copy's workout")
        XCTAssertTrue(m.isCopyActive, "the copy is still active")
        XCTAssertEqual(m.copyPointer, pointer, "the copy stays where it was")
        XCTAssertEqual(m.copyLedger[m.copyPointer], nextTarget, "the copy's next target is unchanged")
        XCTAssertTrue(m.showsContinueCopyButton, "the copy pauses, ready to continue")
    }

    /// The same for a set tool: a continuation turn whose model proposes `change_set_rir` on a set of the finished
    /// SOURCE offers no card, and the set is unchanged.
    /// PLANT: drop only dated `log_set` cards → RED (the dated RIR card is shown).
    func testCopyContinuation_datedSetToolCard_notOffered() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx)
        let bench = try XCTUnwrap(try setsIn(ctx, source.id).first { $0.exerciseID == "bench_press" })
        let (m, _) = try await startCopy(ctx, provider, source: source.id)
        let pointer = m.copyPointer
        let rirCall = LLMEvent.toolCall(id: "r-1", name: "change_set_rir",
                                        argumentsJSON: #"{"setId":"\#(bench.id.uuidString)","rir":0}"#)

        let ex = try await continuationTurn(m, provider, rirCall)

        XCTAssertTrue(ex.proposals.isEmpty, "no card for a finished workout's set on a continuation turn")
        XCTAssertTrue(noDatedCard(m))
        XCTAssertEqual(bench.rir, 2, "the set is unchanged")
        XCTAssertEqual(bench.reps, 5)
        XCTAssertEqual(try setsIn(ctx, source.id).count, 2)
        XCTAssertEqual(m.copyPointer, pointer)
        XCTAssertTrue(m.isCopyActive)
    }

    /// An UNDATED card on a continuation turn — the copy's next set, aimed at the ACTIVE copy workout — is offered and
    /// tied exactly as before: the drop touches dated cards only.
    /// PLANT: drop every card on a copy continuation → RED (no card).
    func testCopyContinuation_undatedLogSet_stillOfferedAndTied() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedSource(ctx)
        let (m, active) = try await startCopy(ctx, provider, source: source.id)

        let ex = try await continuationTurn(m, provider, target(m.copyLedger[0], session: active))

        let card = try logCard(ex)
        XCTAssertNil(card.finishedWorkoutDate)
        XCTAssertEqual(card.copyTie?.index, 0, "tied to the copy's next set as before")
        XCTAssertEqual(card.state, .pending)
        guard case .logSet(let args) = card.payload else { return XCTFail("expected a log_set payload") }
        XCTAssertEqual(args.sessionID, active.uuidString)
    }
}
