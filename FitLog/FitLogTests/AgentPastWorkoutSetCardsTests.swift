import XCTest
import SwiftData
@testable import FitLog

/// Coach edits, re-rates and deletes a set of a FINISHED workout (feature "coach-edit-finished-workout", slice 3):
/// `change_set_rir`, `edit_set` and `delete_set` offer a card that names the workout's date
/// (`WriteProposal.finishedWorkoutDate`), and its Confirm writes through the same executor methods as today, so the
/// workout never moves in time (docs/features/history.md HI9). The only set of a variation is never deleted through
/// Coach: no card at propose, and a rejected card at Confirm when the other set went meanwhile. The date label is
/// always the app's own stored-day line (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`) — never a literal.
@MainActor
final class AgentPastWorkoutSetCardsTests: XCTestCase {

    private let flatKey = "bench_press|angle=flat|equipment=barbell"
    private let inclineKey = "bench_press|angle=incline|equipment=barbell"
    private let flatOnlySetLine = "That is the only Bench Press · Flat · Barbell set in that workout, so nothing was "
        + "changed. Ask Coach to delete the exercise instead."
    private let dipOnlySetLine = "That is the only Dip set in that workout, so nothing was changed. "
        + "Ask Coach to delete the exercise instead."
    private let startedAt = Date(timeIntervalSince1970: 1_763_900_000)

    // MARK: - Harness

    private struct Fixture {
        let session: WorkoutSession
        let a: WorkoutSet
        let b: WorkoutSet
        let note: ExerciseNote
    }

    /// The session's fields that must never change, captured to compare before and after.
    private struct Times: Equatable {
        let startedAt: Date
        let finishedAt: Date?
        let dayKey: String
        let lastInteractionAt: Date
        let status: String
        init(_ s: WorkoutSession) {
            startedAt = s.startedAt; finishedAt = s.finishedAt; dayKey = s.dayKey
            lastInteractionAt = s.lastInteractionAt; status = s.status
        }
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func session(_ ctx: ModelContext, finished: Bool = true) throws -> WorkoutSession {
        let s = WorkoutSession(startedAt: startedAt,
                               finishedAt: finished ? startedAt.addingTimeInterval(3600) : nil,
                               dayKey: DateFormatter.localDayKey(from: startedAt),
                               status: finished ? "finished" : "active",
                               lastInteractionAt: startedAt.addingTimeInterval(3500))
        ctx.insert(s); try ctx.save()
        return s
    }

    @discardableResult
    private func insertSet(_ ctx: ModelContext, _ s: WorkoutSession, exerciseID: String = "bench_press",
                           key: String, kg: Double, reps: Int, rir: Int?, order: Int, loggedAfter: TimeInterval,
                           loadMode: String = "external") throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: s.id, exerciseID: exerciseID, variationKey: key, externalLoadKg: kg,
                             reps: reps, rir: rir, orderIndex: order, setKind: "working",
                             loggedAt: startedAt.addingTimeInterval(loggedAfter), loadMode: loadMode)
        ctx.insert(set); try ctx.save()
        return set
    }

    @discardableResult
    private func insertNote(_ ctx: ModelContext, _ s: WorkoutSession, exerciseID: String = "bench_press",
                            key: String) throws -> ExerciseNote {
        let note = ExerciseNote(sessionID: s.id, exerciseID: exerciseID, variationKey: key, text: "Felt strong")
        ctx.insert(note); try ctx.save()
        return note
    }

    /// Bench Flat set A (orderIndex 2, 60 kg × 5, RIR 2) and B (orderIndex 5, 62.5 kg × 6, RIR 1), and a Flat note.
    private func fixture(_ ctx: ModelContext, finished: Bool = true) throws -> Fixture {
        let s = try session(ctx, finished: finished)
        let a = try insertSet(ctx, s, key: flatKey, kg: 60, reps: 5, rir: 2, order: 2, loggedAfter: 120)
        let b = try insertSet(ctx, s, key: flatKey, kg: 62.5, reps: 6, rir: 1, order: 5, loggedAfter: 240)
        return Fixture(session: s, a: a, b: b, note: try insertNote(ctx, s, key: flatKey))
    }

    private func executor(_ ctx: ModelContext, _ sink: WriteProposalSink) -> WriteToolExecutor {
        WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func result(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], "not JSON: \(raw)")
    }

    /// The three set tools on `set`, each with the undated summary today's tool builds for it (taken now).
    private func calls(_ set: WorkoutSet) -> [(name: String, json: String, summary: String)] {
        let id = set.id.uuidString
        let edit = SetEditArgs(target: SetTargetArgs(setID: id), loadKg: nil, reps: 9, setKind: nil, loadMode: nil)
        return [
            ("change_set_rir", #"{"setId":"\#(id)","rir":0}"#,
             ConfirmedAgentWrite.summaryForSetRIR(set: set, newRIR: 0, displayUnit: "kg")),
            ("edit_set", #"{"setId":"\#(id)","reps":9}"#,
             ConfirmedAgentWrite.summaryForSetEdit(set: set, args: edit, displayUnit: "kg")),
            ("delete_set", #"{"setId":"\#(id)"}"#,
             ConfirmedAgentWrite.summaryForSetDelete(set: set, position: 2, displayUnit: "kg")),
        ]
    }

    /// Propose `call` and return the tool result and the sink's cards.
    private func propose(_ ctx: ModelContext, _ name: String, _ json: String) async throws
        -> (result: [String: Any], cards: [WriteProposal]) {
        let sink = WriteProposalSink()
        let r = try result(try await executor(ctx, sink).execute(name: name, argumentsJSON: json))
        return (r, sink.proposals)
    }

    /// Propose `call` and return its ONE card.
    private func card(_ ctx: ModelContext, _ name: String, _ json: String) async throws -> WriteProposal {
        let out = try await propose(ctx, name, json)
        XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation", name)
        XCTAssertEqual(out.cards.count, 1, "\(name) records one card")
        return try XCTUnwrap(out.cards.first, name)
    }

    /// Confirm `proposal` through the real Coach tap and return the card's resulting state.
    private func confirmThroughCoach(_ ctx: ModelContext, _ proposal: WriteProposal) throws -> WriteProposal.State {
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { ScriptedAgentProvider(.text("")) },
                           phase: .completed, answer: "Ready.", question: "change it", pendingWrites: [proposal])
        let ex = try XCTUnwrap(m.thread.last)
        m.confirmWrite(ex.id, proposal.id)
        return try XCTUnwrap(m.thread.last?.proposals.first { $0.id == proposal.id }).state
    }

    private func sets(_ ctx: ModelContext, _ s: WorkoutSession) throws -> [WorkoutSet] {
        let sid = s.id
        return try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid },
                                                         sortBy: [SortDescriptor(\.orderIndex)]))
    }

    private func noteCount(_ ctx: ModelContext, _ s: WorkoutSession) throws -> Int {
        let sid = s.id
        return try ctx.fetchCount(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.sessionID == sid }))
    }

    // MARK: - P4: propose

    /// On a FINISHED workout with two Flat sets, each tool on B records ONE pending card whose summary is exactly
    /// D + " — " + today's summary S, carrying D; the result returns the same dated summary; nothing is stored.
    /// PLANT: drop the date from the summary or from `finishedWorkoutDate` → RED.
    func testPropose_finishedWorkout_twoSets_eachToolRecordsOneDatedCard_nothingStored() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx)
        let times = Times(f.session)
        let date = SessionFormatting.dateLabel(for: WorkoutDay(f.session))

        for call in calls(f.b) {
            let out = try await propose(ctx, call.name, call.json)
            let dated = date + " — " + call.summary
            XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation", call.name)
            XCTAssertEqual(out.result["summary"] as? String, dated, call.name)
            XCTAssertEqual(out.cards.count, 1, "\(call.name) records one card")
            let card = try XCTUnwrap(out.cards.first)
            XCTAssertEqual(card.summary, dated, call.name)
            XCTAssertEqual(card.finishedWorkoutDate, date, call.name)
            XCTAssertEqual(card.state, .pending, call.name)
        }

        XCTAssertEqual(try sets(ctx, f.session).count, 2, "nothing deleted at propose")
        XCTAssertEqual(f.b.reps, 6); XCTAssertEqual(f.b.rir, 1); XCTAssertEqual(f.b.externalLoadKg, 62.5)
        XCTAssertEqual(f.b.loggedAt, startedAt.addingTimeInterval(240))
        XCTAssertEqual(Times(f.session), times, "the session is unchanged at propose")
    }

    /// The same three calls on a set of the ACTIVE workout record a card with NO date and today's summary exactly.
    /// PLANT: date every card whatever its workout → RED.
    func testPropose_activeWorkout_sameCalls_cardHasNoDate_todaysSummary() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx, finished: false)

        for call in calls(f.b) {
            let out = try await propose(ctx, call.name, call.json)
            XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation", call.name)
            XCTAssertEqual(out.result["summary"] as? String, call.summary, call.name)
            XCTAssertEqual(out.cards.count, 1, "\(call.name) records one card")
            let card = try XCTUnwrap(out.cards.first)
            XCTAssertEqual(card.summary, call.summary, call.name)
            XCTAssertNil(card.finishedWorkoutDate, call.name)
        }
        XCTAssertEqual(try sets(ctx, f.session).count, 2)
    }

    // MARK: - P5: confirm

    /// The dated edit card stores the new reps; the set's `loggedAt` and the session's times and status stay.
    /// PLANT: stamp `loggedAt` / `lastInteractionAt` on a Coach edit of a finished workout → RED.
    func testConfirm_finishedEdit_storesNewReps_timesUnchanged() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx)
        let times = Times(f.session)
        let proposal = try await card(ctx, "edit_set", calls(f.b)[1].json)

        XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .confirmed(verb: "Updated"))
        XCTAssertEqual(f.b.reps, 9)
        XCTAssertEqual(f.b.rir, 1, "edit_set never touches RIR")
        XCTAssertEqual(f.b.externalLoadKg, 62.5)
        XCTAssertEqual(f.b.loggedAt, startedAt.addingTimeInterval(240), "the set keeps its loggedAt")
        XCTAssertEqual(Times(f.session), times, "the workout never moves in time")
    }

    /// The dated RIR card stores the new RIR; the set's `loggedAt` and the session's times and status stay.
    func testConfirm_finishedRIRChange_storesNewRIR_timesUnchanged() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx)
        let times = Times(f.session)
        let proposal = try await card(ctx, "change_set_rir", calls(f.b)[0].json)

        XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .confirmed(verb: "Updated"))
        XCTAssertEqual(f.b.rir, 0)
        XCTAssertEqual(f.b.reps, 6)
        XCTAssertEqual(f.b.loggedAt, startedAt.addingTimeInterval(240), "the set keeps its loggedAt")
        XCTAssertEqual(Times(f.session), times, "the workout never moves in time")
    }

    /// The dated delete card removes exactly B: A stays with its `orderIndex`, the Flat note stays, and the
    /// session's times and status stay.
    /// PLANT: delete the variation (sets and note) instead of the one set → RED.
    func testConfirm_finishedDelete_removesOnlyThatSet_noteAndOtherSetStay() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx)
        let times = Times(f.session)
        let aID = f.a.id
        let proposal = try await card(ctx, "delete_set", calls(f.b)[2].json)

        XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .confirmed(verb: "Deleted"))
        let remaining = try sets(ctx, f.session)
        XCTAssertEqual(remaining.map(\.id), [aID], "only B was deleted")
        XCTAssertEqual(remaining.first?.orderIndex, 2, "A keeps its orderIndex")
        XCTAssertEqual(remaining.first?.loggedAt, startedAt.addingTimeInterval(120))
        XCTAssertEqual(try noteCount(ctx, f.session), 1, "the Flat note stays")
        XCTAssertEqual(Times(f.session), times, "the workout never moves in time")
    }

    // MARK: - P7: the only set is never deleted at propose

    /// A Dip set alone in a finished workout: NO card, `unavailable` with the Dip only-set line; set and note stay.
    /// PLANT: remove the only-set check from delete_set's propose → RED (a card is recorded).
    func testProposeDelete_onlySetAloneInWorkout_noCard_onlySetLine() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let dip = try insertSet(ctx, s, exerciseID: "dip", key: "dip", kg: 0, reps: 8, rir: nil, order: 1,
                                loggedAfter: 60, loadMode: "bodyweight")
        try insertNote(ctx, s, exerciseID: "dip", key: "dip")

        let out = try await propose(ctx, "delete_set", #"{"setId":"\#(dip.id.uuidString)"}"#)

        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, dipOnlySetLine)
        XCTAssertTrue(out.cards.isEmpty, "no card for the workout's only set")
        XCTAssertEqual(try sets(ctx, s).count, 1)
        XCTAssertEqual(try noteCount(ctx, s), 1)
    }

    /// One Flat set beside two Incline sets: deleting the Flat set → NO card, the Flat only-set line (matched by
    /// `variationKey`, not `exerciseID`); deleting an Incline set → one card.
    func testProposeDelete_onlySetBesideAnotherVariation_noCard_onlySetLine() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let flat = try insertSet(ctx, s, key: flatKey, kg: 60, reps: 5, rir: 2, order: 1, loggedAfter: 60)
        try insertNote(ctx, s, key: flatKey)
        let incline = try insertSet(ctx, s, key: inclineKey, kg: 50, reps: 8, rir: 2, order: 2, loggedAfter: 120)
        try insertSet(ctx, s, key: inclineKey, kg: 50, reps: 7, rir: 1, order: 3, loggedAfter: 180)

        let out = try await propose(ctx, "delete_set", #"{"setId":"\#(flat.id.uuidString)"}"#)
        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, flatOnlySetLine)
        XCTAssertTrue(out.cards.isEmpty, "no card for a variation's only set")
        XCTAssertEqual(try sets(ctx, s).count, 3)
        XCTAssertEqual(try noteCount(ctx, s), 1)

        _ = try await card(ctx, "delete_set", #"{"setId":"\#(incline.id.uuidString)"}"#)
    }

    // MARK: - P8: confirm after the workout changed

    /// A dated delete card on B, confirmed after A was deleted in History: `.rejected` with the Flat only-set line;
    /// B and the note stay.
    /// PLANT: remove the only-set check from `confirmSetDelete` → RED (B is deleted).
    func testConfirm_finishedDelete_otherSetDeletedMeanwhile_rejectedWithOnlySetLine_setStays() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx)
        let bID = f.b.id
        let proposal = try await card(ctx, "delete_set", calls(f.b)[2].json)

        ctx.delete(f.a); try ctx.save()   // deleted in History while the card waited

        XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .rejected(flatOnlySetLine))
        XCTAssertEqual(try sets(ctx, f.session).map(\.id), [bID], "B is still stored")
        XCTAssertEqual(try noteCount(ctx, f.session), 1, "the note is still stored")
    }

    /// The three dated cards on B, confirmed after B was deleted: each ends `.gone` and writes nothing.
    func testConfirm_finishedSetCards_setDeletedBeforeConfirm_gone_nothingWritten() async throws {
        let ctx = try makeContext()
        let f = try fixture(ctx)
        let times = Times(f.session)
        var proposals: [WriteProposal] = []
        for call in calls(f.b) { proposals.append(try await card(ctx, call.name, call.json)) }

        ctx.delete(f.b); try ctx.save()

        for proposal in proposals {
            XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .gone, "\(proposal.command)")
        }
        XCTAssertEqual(try sets(ctx, f.session).map(\.id), [f.a.id])
        XCTAssertEqual(f.a.reps, 5); XCTAssertEqual(f.a.rir, 2); XCTAssertEqual(f.a.orderIndex, 2)
        XCTAssertEqual(f.a.loggedAt, startedAt.addingTimeInterval(120))
        XCTAssertEqual(Times(f.session), times)
    }
}
