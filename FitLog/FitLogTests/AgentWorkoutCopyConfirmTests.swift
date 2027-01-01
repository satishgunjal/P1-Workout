import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 4 — CONFIRM (P20, P21, P23). A card is made by the REAL tool
/// (`copy_workout` through `WriteToolExecutor`) from a seeded finished source — with a change, a left-out set and the
/// source's note — placed in a `CoachModel` through `pendingWrites:`, and confirmed with `confirmWrite`. The moment of
/// the tap comes from the model's `copyConfirmClock` seam and a failing save from `copyConfirmSaveFault`. "The store" is
/// read through a fresh `ModelContext` on the same container, which sees saved data only.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout.
@MainActor
final class AgentWorkoutCopyConfirmTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }
    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    // MARK: - Harness

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    private struct SaveFault: Error {}
    private struct CardMissing: Error {}

    private let outOfDate = "This card is out of date — nothing was changed."
    private let incline = "bench_press|angle=incline|equipment=barbell"
    /// The source's start: 2026-12-21 18:00 UTC; it lasted 65 min 59 s.
    private let sourceStart = Date(timeIntervalSince1970: 1_797_876_000)

    private struct Source {
        let session: WorkoutSession
        let sets: [WorkoutSet]
    }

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

    /// A finished workout stored on 2026-12-21 with a note: incline bench 70 kg × 8 warmup, 70 × 8 RIR 2, 70 × 7 RIR 2;
    /// dip BW × 10, +20 × 5, +20 × 4 — or the `rows` given. Saved.
    private func seedSource(_ ctx: ModelContext,
                            rows: [(String, String, Double, Int, Int?, String, String)]? = nil) throws -> Source {
        let end = sourceStart.addingTimeInterval(3959)
        let session = WorkoutSession(startedAt: sourceStart, finishedAt: end, dayKey: "2026-12-21", status: "finished",
                                     lastInteractionAt: end, note: "  Shoulder a bit tight. ")
        ctx.insert(session)
        let all = rows ?? [
            ("bench_press", incline, 70, 8, nil, "warmup", "external"),
            ("bench_press", incline, 70, 8, 2, "working", "external"),
            ("bench_press", incline, 70, 7, 2, "working", "external"),
            ("dip", "dip", 0, 10, nil, "working", "bodyweight"),
            ("dip", "dip", 20, 5, nil, "working", "added"),
            ("dip", "dip", 20, 4, nil, "working", "added"),
        ]
        let sets = all.enumerated().map { index, row in
            WorkoutSet(sessionID: session.id, exerciseID: row.0, variationKey: row.1, externalLoadKg: row.2,
                       reps: row.3, rir: row.4, orderIndex: index, setKind: row.5,
                       loggedAt: sourceStart.addingTimeInterval(Double(60 * (index + 1))), loadMode: row.6)
        }
        sets.forEach { ctx.insert($0) }
        try ctx.save()
        return Source(session: session, sets: sets)
    }

    /// The REAL tool's card: 65 minutes, the source's note, set 3 of the bench changed to RIR 0, set 3 of the dip left
    /// out — or the `args` given.
    private func makeCard(_ ctx: ModelContext, _ source: Source, args: [String: Any]? = nil) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let payload = args ?? ["sourceSessionId": source.session.id.uuidString, "durationMinutes": 65, "noteMode": "keep",
                               "changes": [["setId": source.sets[2].id.uuidString, "rir": 0]],
                               "leaveOut": [source.sets[5].id.uuidString]]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let out = try await exec.execute(name: "copy_workout", argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
    }

    private func card(of proposal: WriteProposal) throws -> AgentWorkoutCopyCard {
        guard case .copyWorkout(let card) = proposal.payload else {
            XCTFail("expected a copyWorkout card, got \(proposal)")
            throw CardMissing()
        }
        return card
    }

    /// A model with `proposals` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ provider: QueueProvider, _ proposals: [WriteProposal]) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                   answer: "Here's the copy — confirm below.", question: "copy Monday's workout",
                   pendingWrites: proposals, audioDirectoryOverride: sandbox.audio)
    }

    /// A moment of the tap on the card's own local day, one second away from `madeAt` (so a copy stamped with `madeAt`
    /// instead of the tap reads differently).
    private func tapMoment(for card: AgentWorkoutCopyCard) -> Date {
        let later = card.madeAt.addingTimeInterval(1)
        return DateFormatter.localDayKey(from: later) == DateFormatter.localDayKey(from: card.madeAt)
            ? later : card.madeAt.addingTimeInterval(-1)
    }

    /// Confirm `proposal` in the model's latest exchange; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ proposal: WriteProposal) async throws {
        m.confirmWrite(try XCTUnwrap(m.thread.last).id, proposal.id)
        await wait { m.phase != .running }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }

    /// (workouts, sets) as the store holds them.
    private func counts(_ ctx: ModelContext) throws -> (sessions: Int, sets: Int) {
        let fresh = ModelContext(ctx.container)
        return (try fresh.fetchCount(FetchDescriptor<WorkoutSession>()), try fresh.fetchCount(FetchDescriptor<WorkoutSet>()))
    }

    /// The stored workouts other than `excluded`.
    private func storedCopies(_ ctx: ModelContext, excluding excluded: [UUID]) throws -> [WorkoutSession] {
        try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSession>()).filter { !excluded.contains($0.id) }
    }

    /// The stored sets of workout `id`, by `orderIndex`.
    private func storedSets(_ ctx: ModelContext, ofSession id: UUID) throws -> [WorkoutSet] {
        try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == id }, sortBy: [SortDescriptor(\.orderIndex)]))
    }

    /// A stored set's values in the plan's terms; a nil `loadMode` reads as "" so it can never match a row.
    private func values(of set: WorkoutSet) -> AgentWorkoutCopySetValues {
        AgentWorkoutCopySetValues(loadMode: set.loadMode ?? "", externalLoadKg: set.externalLoadKg,
                                  stackPosition: set.stackPosition, bandLabel: set.bandLabel, reps: set.reps,
                                  rir: set.rir, setKind: set.setKind)
    }

    // MARK: - P20 — Confirm writes the card

    /// P20a — the stored workout is finished, ended at the tap, started the card's minutes before, with the card's note;
    /// its sets are exactly the rows to save (values, order 1…n); the card reads `.confirmed(verb: "Copied")`. PLANT: a
    /// copy left active, or a left-out set stored → RED.
    func testConfirm_storesTheWorkoutAndExactlyTheRowsToSave_confirmedCopied() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let card = try self.card(of: proposal)
        let tap = tapMoment(for: card)
        let m = model(ctx, QueueProvider(), [proposal])
        m.copyConfirmClock = { tap }

        try await confirm(m, proposal)

        XCTAssertEqual(state(m, proposal.id), .confirmed(verb: "Copied"))
        let copies = try storedCopies(ctx, excluding: [source.session.id])
        XCTAssertEqual(copies.count, 1, "one workout stored")
        let copy = try XCTUnwrap(copies.first)
        XCTAssertEqual(copy.status, "finished")
        XCTAssertEqual(copy.finishedAt, tap, "ended at the moment of the tap")
        XCTAssertEqual(copy.startedAt, tap.addingTimeInterval(-Double(card.plan.durationMinutes) * 60))
        XCTAssertEqual(card.plan.durationMinutes, 65)
        XCTAssertEqual(copy.note, "Shoulder a bit tight.")
        let stored = try storedSets(ctx, ofSession: copy.id)
        let rows = card.plan.rowsToSave
        XCTAssertEqual(rows.count, 5, "six source sets, one left out")
        XCTAssertEqual(stored.map(\.orderIndex), rows.indices.map { $0 + 1 })
        XCTAssertEqual(stored.map(\.exerciseID), rows.map(\.exerciseID))
        XCTAssertEqual(stored.map(\.variationKey), rows.map(\.variationKey))
        XCTAssertEqual(stored.map { values(of: $0) }, rows.map(\.values))
        guard stored.count == rows.count else { return }
        XCTAssertEqual(stored[2].rir, 0, "the changed set is stored with its new RIR")
    }

    /// P20b — a second Confirm of the same card stores nothing more. PLANT: a Confirm that writes twice → RED.
    func testConfirm_secondTap_storesNothingMore() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let tap = tapMoment(for: try self.card(of: proposal))
        let m = model(ctx, QueueProvider(), [proposal])
        m.copyConfirmClock = { tap }
        let exchangeID = try XCTUnwrap(m.thread.last).id

        m.confirmWrite(exchangeID, proposal.id)
        await wait { m.phase != .running }
        let afterFirst = try counts(ctx)
        m.confirmWrite(exchangeID, proposal.id)
        await wait { m.phase != .running }

        let afterSecond = try counts(ctx)
        XCTAssertEqual(afterSecond.sessions, afterFirst.sessions, "no second workout")
        XCTAssertEqual(afterSecond.sets, afterFirst.sets, "no second set of sets")
        XCTAssertEqual(try storedCopies(ctx, excluding: [source.session.id]).count, 1)
        XCTAssertEqual(state(m, proposal.id), .confirmed(verb: "Copied"))
    }

    /// P20c — a source set edited after the card was made (reps and load): what is stored is what the card showed.
    /// PLANT: a Confirm that reads the source again → RED.
    func testConfirm_sourceEditedAfterTheCard_storesWhatTheCardShowed() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let card = try self.card(of: proposal)
        let edited = source.sets[1]
        edited.reps = 12
        edited.externalLoadKg = 80
        try ctx.save()
        let m = model(ctx, QueueProvider(), [proposal])
        let tap = tapMoment(for: card)
        m.copyConfirmClock = { tap }

        try await confirm(m, proposal)

        let copy = try XCTUnwrap(try storedCopies(ctx, excluding: [source.session.id]).first, "the copy is stored")
        let stored = try storedSets(ctx, ofSession: copy.id)
        XCTAssertEqual(stored.map { values(of: $0) }, card.plan.rowsToSave.map(\.values), "the card's values")
        XCTAssertEqual(stored.count, 5)
        guard stored.count == 5 else { return }
        XCTAssertEqual(stored[1].reps, 8, "the card showed 8 reps, not the edited 12")
        XCTAssertEqual(stored[1].externalLoadKg, 70, "the card showed 70 kg, not the edited 80")
    }

    // MARK: - P21 — Confirm refuses and fails cleanly

    /// P21a — a workout started after the card was made: `.rejected` with the already-active line, nothing stored.
    /// PLANT: a copy stored beside an active workout → RED.
    func testConfirm_workoutStartedAfterTheCard_rejectedAlreadyActive_nothingStored() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let active = WorkoutSession(dayKey: DateFormatter.localDayKey(from: Date()), status: "active")
        ctx.insert(active)
        try ctx.save()
        let before = try counts(ctx)
        let m = model(ctx, QueueProvider(), [proposal])
        let tap = tapMoment(for: try self.card(of: proposal))
        m.copyConfirmClock = { tap }

        try await confirm(m, proposal)

        XCTAssertEqual(state(m, proposal.id), .rejected(ConfirmedAgentWrite.alreadyActiveMessage(active)))
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions, "no workout stored")
        XCTAssertEqual(after.sets, before.sets, "no set stored")
    }

    /// P21b — a custom exercise of a row to save deleted after the card was made: `.rejected` with the out-of-date line,
    /// nothing stored.
    func testConfirm_exerciseDeletedAfterTheCard_rejectedOutOfDate_nothingStored() async throws {
        let ctx = try makeContext()
        let custom = CustomExercise(id: "custom_zercher_carry", name: "Zercher Carry", dimensionsJSON: "[]",
                                    loadType: "barbell", loadKind: "external")
        ctx.insert(custom)
        try ctx.save()
        ExerciseCatalog.registerCustomProvider { [ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }
        let source = try seedSource(ctx, rows: [
            ("bench_press", incline, 70, 8, 2, "working", "external"),
            (custom.id, custom.id, 40, 10, 1, "working", "external"),
        ])
        let proposal = try await makeCard(ctx, source, args: ["sourceSessionId": source.session.id.uuidString,
                                                              "durationMinutes": 30, "noteMode": "none"])
        let card = try self.card(of: proposal)
        XCTAssertTrue(card.plan.rowsToSave.contains { $0.exerciseID == custom.id }, "sanity: the custom set is to save")
        ctx.delete(custom)
        try ctx.save()
        XCTAssertNil(ExerciseCatalog.exercise(id: "custom_zercher_carry"), "sanity: the exercise is gone")
        let before = try counts(ctx)
        let m = model(ctx, QueueProvider(), [proposal])
        let tap = tapMoment(for: card)
        m.copyConfirmClock = { tap }

        try await confirm(m, proposal)

        XCTAssertEqual(state(m, proposal.id), .rejected(outOfDate))
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions, "no workout stored")
        XCTAssertEqual(after.sets, before.sets, "no set stored")
    }

    /// P21c — a card confirmed on the next calendar day after it was made: `.rejected` with the out-of-date line,
    /// nothing stored.
    func testConfirm_onALaterLocalDay_rejectedOutOfDate_nothingStored() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let card = try self.card(of: proposal)
        let nextDay = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: card.madeAt))
        let before = try counts(ctx)
        let m = model(ctx, QueueProvider(), [proposal])
        m.copyConfirmClock = { nextDay }

        try await confirm(m, proposal)

        XCTAssertEqual(state(m, proposal.id), .rejected(outOfDate))
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions, "no workout stored")
        XCTAssertEqual(after.sets, before.sets, "no set stored")
    }

    /// P21d — the save throws: the toast "Couldn't save the workout — please try again", the card still pending, nothing
    /// stored — also after a later save of the context. PLANT: a card shown as confirmed after a failed save → RED.
    func testConfirm_saveThrows_toast_cardStillPending_nothingStored() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let before = try counts(ctx)
        let m = model(ctx, QueueProvider(), [proposal])
        let tap = tapMoment(for: try self.card(of: proposal))
        m.copyConfirmClock = { tap }
        m.copyConfirmSaveFault = { throw SaveFault() }
        let token = ErrorReporter.shared.token

        try await confirm(m, proposal)

        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one toast")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save the workout — please try again")
        XCTAssertEqual(state(m, proposal.id), .pending, "the card stays pending")
        try ctx.save()   // a later save stores nothing of the failed copy
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions, "no workout stored")
        XCTAssertEqual(after.sets, before.sets, "no set stored")
    }

    /// P21e — after a failed save, a second Confirm stores the copy exactly once.
    func testConfirm_afterAFailedSave_secondConfirmStoresTheCopyOnce() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let card = try self.card(of: proposal)
        let before = try counts(ctx)
        let m = model(ctx, QueueProvider(), [proposal])
        let tap = tapMoment(for: card)
        m.copyConfirmClock = { tap }
        m.copyConfirmSaveFault = { throw SaveFault() }
        try await confirm(m, proposal)
        XCTAssertEqual(state(m, proposal.id), .pending, "sanity: the first Confirm failed")

        m.copyConfirmSaveFault = nil
        try await confirm(m, proposal)

        XCTAssertEqual(state(m, proposal.id), .confirmed(verb: "Copied"))
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions + 1, "exactly one workout stored")
        XCTAssertEqual(after.sets, before.sets + card.plan.rowsToSave.count, "exactly the rows to save, once")
        XCTAssertEqual(try storedCopies(ctx, excluding: [source.session.id]).count, 1)
    }

    // MARK: - P23 — after the tap

    /// P23a — a confirmed copy with no other card pending starts exactly ONE continuation, whose signal (its last
    /// system message) holds "Copied: " + the card's first line and the rule for what the request still needs.
    /// RENAMED from `…signalHoldsCopiedFirstLineAndMultiStepRule`: the one-step rule is gone (feature
    /// "coach-cards-whole-request", decision 11). PLANT: a confirmed copy that starts no continuation → RED.
    func testAfterTap_confirmedCopy_startsExactlyOneContinuation_signalHoldsCopiedFirstLineAndTheRemainingWorkRule() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let tap = tapMoment(for: try self.card(of: proposal))
        let provider = QueueProvider()
        let m = model(ctx, provider, [proposal])
        m.copyConfirmClock = { tap }
        let sent = provider.requests.count

        try await confirm(m, proposal)
        await wait { provider.requests.count > sent && m.phase != .running }
        try? await Task.sleep(nanoseconds: 300_000_000)   // room for a second continuation, which must not come

        XCTAssertEqual(provider.requests.count, sent + 1, "exactly one continuation request")
        let request = try XCTUnwrap(provider.requests.last)
        let signal = request.messages.compactMap { message -> String? in
            if case .text(.system, let content) = message.kind { return content }
            return nil
        }.last ?? ""
        let firstLine = try XCTUnwrap(proposal.summary.components(separatedBy: "\n").first)
        XCTAssertTrue(firstLine.hasPrefix("Copy of "), firstLine)
        XCTAssertTrue(signal.contains("Copied: " + firstLine), signal)
        XCTAssertTrue(signal.contains("propose ALL of it now"), signal)
        XCTAssertTrue(signal.contains("in ONE card wherever a tool takes several items, never one card for each item"), signal)
        XCTAssertTrue(signal.contains("never proposing again what a card shows as SAVED or WAITING"), signal)
        XCTAssertFalse(signal.contains("ONE step at a time"), signal)
        XCTAssertFalse(signal.contains("propose ONLY the immediate next step"), signal)
    }

    /// P23b — Cancel keeps the copy card in its place as `.cancelled`, stores nothing and starts no continuation.
    /// PLANT: a cancel that writes, or that removes the card → RED.
    func testAfterTap_cancel_marksTheCardCancelled_storesNothing_noContinuation() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try await makeCard(ctx, source)
        let before = try counts(ctx)
        let provider = QueueProvider()
        let m = model(ctx, provider, [proposal])
        let sent = provider.requests.count

        m.cancelWrite(try XCTUnwrap(m.thread.last).id, proposal.id)
        try? await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(state(m, proposal.id), .cancelled, "the card stays, cancelled")
        XCTAssertEqual(try XCTUnwrap(m.thread.last).proposals.map(\.id), [proposal.id], "still in its place")
        XCTAssertNotEqual(m.phase, .running, "no run started")
        XCTAssertEqual(provider.requests.count, sent, "no continuation request")
        let after = try counts(ctx)
        XCTAssertEqual(after.sessions, before.sessions, "no workout stored")
        XCTAssertEqual(after.sets, before.sets, "no set stored")
    }
}
