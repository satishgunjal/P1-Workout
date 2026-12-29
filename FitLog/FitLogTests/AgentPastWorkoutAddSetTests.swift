import XCTest
import SwiftData
@testable import FitLog

/// Coach adds a set to a FINISHED workout (feature "coach-edit-finished-workout", slice 4): `log_set` on a finished
/// workout offers a card that names the workout's date (`WriteProposal.finishedWorkoutDate`) — only for a variation
/// already in that workout, matched by `variationKey` — and its Confirm stores the set History's Add Set would build
/// (`FinishedWorkoutEdit.addedSet`): its variation's identity, attributes and `loggedAt`, numbered after the workout's
/// highest set, so the workout never moves in time (docs/features/history.md HI9). The date label is always the app's
/// own stored-day line (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`) — never a literal.
@MainActor
final class AgentPastWorkoutAddSetTests: XCTestCase {

    private let flatKey = "bench_press|angle=flat|equipment=barbell"
    private let inclineKey = "bench_press|angle=incline|equipment=barbell"
    private let flatAddLine = "That workout has no Bench Press · Flat · Barbell set, so nothing was changed. "
        + "A set can only be added to an exercise already in that workout."
    private let inclineAddLine = "That workout has no Bench Press · Incline · Barbell set, so nothing was changed. "
        + "A set can only be added to an exercise already in that workout."
    private let goneLine = "That workout no longer exists, so nothing was changed."
    private let startedAt = Date(timeIntervalSince1970: 1_763_900_000)

    // MARK: - Harness

    private struct Fixture {
        let session: WorkoutSession
        let f1: WorkoutSet
        let f2: WorkoutSet
        let i1: WorkoutSet?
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

    /// A set's stored values, captured to prove an existing set is untouched.
    private struct SetValues: Equatable {
        let variationKey: String, kg: Double?, reps: Int, rir: Int?, order: Int, kind: String, loggedAt: Date
        init(_ s: WorkoutSet) {
            variationKey = s.variationKey; kg = s.externalLoadKg; reps = s.reps; rir = s.rir; order = s.orderIndex
            kind = s.setKind; loggedAt = s.loggedAt
        }
    }

    /// A recording notifier: any call on it is a failure for a finished workout.
    final class RecordingNotifier: WorkoutNotifying {
        private(set) var calls: [String] = []
        func requestPermission() { calls.append("requestPermission") }
        func scheduleStaleWorkoutAlert() { calls.append("scheduleStale") }
        func cancelStaleWorkoutAlert() { calls.append("cancelStale") }
        func cancelRestDoneAlert() { calls.append("cancelRestDone") }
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
        let set = WorkoutSet(sessionID: s.id, exerciseID: exerciseID, variationKey: key,
                             attributes: VariationFormatting.attributes(exerciseID: exerciseID, variationKey: key),
                             externalLoadKg: kg, reps: reps, rir: rir, orderIndex: order, setKind: "working",
                             loggedAt: startedAt.addingTimeInterval(loggedAfter), loadMode: loadMode)
        ctx.insert(set); try ctx.save()
        return set
    }

    /// Flat F1 (order 2, +120 s, 60 kg × 5, RIR 2), Flat F2 (order 4, +240 s, 62.5 kg × 6, RIR 1) and — unless
    /// `flatOnly` — Incline I1 (order 7, +600 s, 50 kg × 8), so ANOTHER variation holds the highest `orderIndex`.
    private func fixture(_ ctx: ModelContext, finished: Bool = true, flatOnly: Bool = false) throws -> Fixture {
        let s = try session(ctx, finished: finished)
        let f1 = try insertSet(ctx, s, key: flatKey, kg: 60, reps: 5, rir: 2, order: 2, loggedAfter: 120)
        let f2 = try insertSet(ctx, s, key: flatKey, kg: 62.5, reps: 6, rir: 1, order: 4, loggedAfter: 240)
        let i1: WorkoutSet? = try flatOnly ? nil
            : insertSet(ctx, s, key: inclineKey, kg: 50, reps: 8, rir: nil, order: 7, loggedAfter: 600)
        return Fixture(session: s, f1: f1, f2: f2, i1: i1)
    }

    private func executor(_ ctx: ModelContext, _ sink: WriteProposalSink) -> WriteToolExecutor {
        WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func result(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], "not JSON: \(raw)")
    }

    /// log_set's arguments: reps 4, RIR 3, warm-up, 70 kg, for `key` in `s`.
    private func addJSON(_ s: WorkoutSession, key: String) -> String {
        #"{"sessionId":"\#(s.id.uuidString)","exerciseId":"bench_press","variationKey":"\#(key)","reps":4,"rir":3,"setKind":"warmup","load":70,"loadUnit":"kg"}"#
    }

    /// The canonical args `addJSON` stands for, and today's undated log summary of them.
    private func addArgs(_ s: WorkoutSession) -> LogSetArgs {
        LogSetArgs(sessionID: s.id.uuidString, exerciseID: "bench_press", variationKey: flatKey,
                   reps: 4, rir: 3, setKind: "warmup", loadKg: 70)
    }
    private func todaysSummary(_ s: WorkoutSession) -> String {
        ConfirmedAgentWrite.summary(for: addArgs(s), displayUnit: "kg")
    }
    private func dateLabel(_ s: WorkoutSession) -> String { SessionFormatting.dateLabel(for: WorkoutDay(s)) }

    private func propose(_ ctx: ModelContext, _ json: String) async throws
        -> (result: [String: Any], cards: [WriteProposal]) {
        let sink = WriteProposalSink()
        let r = try result(try await executor(ctx, sink).execute(name: "log_set", argumentsJSON: json))
        return (r, sink.proposals)
    }

    /// Propose and return the ONE card.
    private func card(_ ctx: ModelContext, _ json: String) async throws -> WriteProposal {
        let out = try await propose(ctx, json)
        XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(out.cards.count, 1, "log_set records one card")
        return try XCTUnwrap(out.cards.first)
    }

    /// Confirm `proposal` through the real Coach tap and return the card's resulting state.
    private func confirmThroughCoach(_ ctx: ModelContext, _ proposal: WriteProposal) throws -> WriteProposal.State {
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { ScriptedAgentProvider(.text("")) },
                           phase: .completed, answer: "Ready.", question: "add a set", pendingWrites: [proposal])
        let ex = try XCTUnwrap(m.thread.last)
        m.confirmWrite(ex.id, proposal.id)
        return try XCTUnwrap(m.thread.last?.proposals.first { $0.id == proposal.id }).state
    }

    private func sets(_ ctx: ModelContext, _ sid: UUID) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid },
                                                  sortBy: [SortDescriptor(\.orderIndex)]))
    }

    // MARK: - P10: propose

    /// A finished workout that holds the variation: ONE pending dated card, the dated summary also returned, nothing
    /// stored, the workout unchanged.
    /// PLANT: drop the date from log_set's summary on a finished workout → RED.
    func testPropose_finishedWorkout_variationInWorkout_oneDatedCard_nothingStored() async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx)
        let before = Times(fx.session)
        let expected = dateLabel(fx.session) + " — " + todaysSummary(fx.session)

        let out = try await propose(ctx, addJSON(fx.session, key: flatKey))

        XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(out.result["summary"] as? String, expected)
        XCTAssertEqual(out.cards.count, 1, "one card")
        let c = try XCTUnwrap(out.cards.first)
        XCTAssertEqual(c.summary, expected)
        XCTAssertEqual(c.finishedWorkoutDate, dateLabel(fx.session))
        XCTAssertEqual(c.state, .pending)
        XCTAssertEqual(c.payload, .logSet(addArgs(fx.session)))
        XCTAssertEqual(try sets(ctx, fx.session.id).count, 3, "nothing is stored at propose")
        XCTAssertEqual(Times(fx.session), before)
    }

    /// A key passed in another order and letter case is the same variation: the same card, its payload canonical.
    /// PLANT: match the raw key instead of the canonical one → RED (no card).
    func testPropose_finishedWorkout_keyInAnotherOrderAndCase_sameDatedCard() async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx)

        let c = try await card(ctx, addJSON(fx.session, key: "bench_press|EQUIPMENT=Barbell|angle=Flat"))

        guard case .logSet(let args) = c.payload else { return XCTFail("expected a log_set payload") }
        XCTAssertEqual(args.variationKey, flatKey, "the stored key is canonical")
        XCTAssertEqual(c.summary, dateLabel(fx.session) + " — " + todaysSummary(fx.session))
        XCTAssertEqual(c.finishedWorkoutDate, dateLabel(fx.session))
    }

    /// A valid key that no set of the workout has (Incline, in a workout holding Flat only): NO card, `unavailable`,
    /// exactly the add line. The same exercise is in the workout, so a match by `exerciseID` would offer a card.
    /// PLANT: offer the card without the variation check, or match by `exerciseID` → RED.
    func testPropose_finishedWorkout_variationNotInWorkout_noCard_addLine() async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx, flatOnly: true)
        let before = Times(fx.session)

        let out = try await propose(ctx, addJSON(fx.session, key: inclineKey))

        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, inclineAddLine)
        XCTAssertTrue(out.cards.isEmpty, "no card for a variation not in the workout")
        XCTAssertEqual(try sets(ctx, fx.session.id).count, 2)
        XCTAssertEqual(Times(fx.session), before)
    }

    /// The ACTIVE workout: today's card, no date, today's summary.
    func testPropose_activeWorkout_cardHasNoDate_todaysSummary() async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx, finished: false)

        let c = try await card(ctx, addJSON(fx.session, key: flatKey))

        XCTAssertNil(c.finishedWorkoutDate)
        XCTAssertEqual(c.summary, todaysSummary(fx.session))
    }

    // MARK: - P11: confirm

    /// Confirmed through Coach: one new set with its OWN variation's last `loggedAt` and attributes, numbered after the
    /// workout's highest (another variation's), the card's values; the other sets and the session unchanged.
    /// PLANT: stamp the added set with now, number it from its variation's highest, or let the session's
    /// `lastInteractionAt` move → RED.
    func testConfirm_finishedAdd_throughCoach_oneNewSet_ownVariationsTimeAndAttributes_lastInWorkout_sessionUnchanged()
        async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx)
        let before = Times(fx.session)
        let i1 = try XCTUnwrap(fx.i1)
        let old = [fx.f1, fx.f2, i1].map { ($0.id, SetValues($0)) }
        let c = try await card(ctx, addJSON(fx.session, key: flatKey))

        XCTAssertEqual(try confirmThroughCoach(ctx, c), .confirmed(verb: "Logged"))

        let all = try sets(ctx, fx.session.id)
        XCTAssertEqual(all.count, 4, "exactly one set is added")
        let oldIDs = Set(old.map(\.0))
        let added = try XCTUnwrap(all.first { !oldIDs.contains($0.id) })
        XCTAssertEqual(added.variationKey, flatKey)
        XCTAssertEqual(added.exerciseID, "bench_press")
        XCTAssertEqual(added.loggedAt, startedAt.addingTimeInterval(240), "F2's loggedAt — never now")
        XCTAssertEqual(added.attributes, fx.f2.attributes)
        XCTAssertEqual(added.orderIndex, 8, "the workout's highest (Incline's 7) + 1")
        XCTAssertEqual(added.reps, 4)
        XCTAssertEqual(added.setKind, "warmup")
        XCTAssertEqual(added.rir, 3)
        XCTAssertEqual(added.externalLoadKg, 70)
        XCTAssertEqual(added.loadMode, "external")
        for (id, values) in old {
            XCTAssertEqual(SetValues(try XCTUnwrap(all.first { $0.id == id })), values, "an existing set is unchanged")
        }
        XCTAssertEqual(Times(fx.session), before, "the workout never moves in time")
    }

    /// The load fields are the ones `confirmLogSet` gives for the same arguments on an active workout (a Dip with added
    /// weight); the set takes the Dip's `loggedAt`, numbered after the workout's highest; the notifier got no call.
    /// PLANT: work the load out another way for the dated path, or call the notifier → RED.
    func testConfirm_finishedAdd_loadFieldsEqualConfirmLogSetsForTheSameArgs_notifierGotNoCall() throws {
        let ctx = try makeContext()
        let finished = try session(ctx)
        let dip = try insertSet(ctx, finished, exerciseID: "dip", key: "dip", kg: 5, reps: 8, rir: nil, order: 3,
                                loggedAfter: 300, loadMode: "added")
        try insertSet(ctx, finished, key: flatKey, kg: 60, reps: 5, rir: 2, order: 6, loggedAfter: 900)
        let before = Times(finished)
        let recorder = RecordingNotifier()
        func dipArgs(_ s: WorkoutSession) -> LogSetArgs {
            LogSetArgs(sessionID: s.id.uuidString, exerciseID: "dip", variationKey: "dip",
                       reps: 6, rir: 1, setKind: "working", loadKg: 10)
        }

        let added = try ConfirmedAgentWrite.confirmLogSet(
            dipArgs(finished), context: ctx, executor: WriteCommandExecutor(context: ctx, notifier: recorder),
            finishedWorkout: true)

        let activeCtx = try makeContext()
        let active = try session(activeCtx, finished: false)
        let reference = try ConfirmedAgentWrite.confirmLogSet(
            dipArgs(active), context: activeCtx,
            executor: WriteCommandExecutor(context: activeCtx, notifier: RecordingNotifier()))

        XCTAssertEqual(added.loadMode, reference.loadMode)
        XCTAssertEqual(added.externalLoadKg, reference.externalLoadKg)
        XCTAssertEqual(added.stackPosition, reference.stackPosition)
        XCTAssertEqual(added.bandLabel, reference.bandLabel)
        XCTAssertEqual(added.sessionID, finished.id)
        XCTAssertEqual(added.orderIndex, 7, "the workout's highest (6) + 1")
        XCTAssertEqual(added.loggedAt, dip.loggedAt)
        XCTAssertEqual(try sets(ctx, finished.id).count, 3)
        XCTAssertTrue(recorder.calls.isEmpty, "no notification for a finished workout — got \(recorder.calls)")
        XCTAssertEqual(Times(finished), before)
    }

    // MARK: - P12: confirm refused

    /// Every set of the variation deleted while the card waited: `.rejected` with exactly the add line, nothing stored.
    /// PLANT: build the set without the variation check at confirm → RED.
    func testConfirm_finishedAdd_everySetOfTheVariationDeleted_rejectedWithAddLine_nothingStored() async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx)
        let i1 = try XCTUnwrap(fx.i1)
        let c = try await card(ctx, addJSON(fx.session, key: flatKey))
        ctx.delete(fx.f1); ctx.delete(fx.f2); try ctx.save()   // deleted in History while the card waited

        XCTAssertEqual(try confirmThroughCoach(ctx, c), .rejected(flatAddLine))

        let left = try sets(ctx, fx.session.id)
        XCTAssertEqual(left.map(\.id), [i1.id], "only I1 is left — nothing was added")
    }

    /// The workout deleted while the card waited: `.rejected` with exactly the workout-gone line, nothing stored.
    func testConfirm_finishedAdd_workoutDeleted_rejectedWithGoneLine_nothingStored() async throws {
        let ctx = try makeContext()
        let fx = try fixture(ctx)
        let c = try await card(ctx, addJSON(fx.session, key: flatKey))
        let sid = fx.session.id
        ctx.delete(fx.session); try ctx.save()

        XCTAssertEqual(try confirmThroughCoach(ctx, c), .rejected(goneLine))

        XCTAssertEqual(try sets(ctx, sid).count, 3, "no set was stored")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 3)
    }

    // MARK: - P14: description

    /// PLANT: offer a finished workout in log_set's description without the two limits → RED.
    func testLogSetDescription_namesThePastWorkoutLimits_andStillTheActiveSession() throws {
        let ctx = try makeContext()
        let tool = try XCTUnwrap(
            WriteToolExecutor(context: ctx, sink: WriteProposalSink()).schemas.first { $0.name == "log_set" })
        XCTAssertTrue(tool.description.contains("ONLY when the user asked to add a set to a PAST workout they named"),
                      tool.description)
        XCTAssertTrue(tool.description.contains("NEVER pick a finished workout because no workout is active"),
                      tool.description)
        XCTAssertTrue(tool.description.contains("ACTIVE workout session"), tool.description)
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(tool.parametersJSON.utf8)) as? [String: Any])
        let properties = try XCTUnwrap(json["properties"] as? [String: Any])
        let sessionId = try XCTUnwrap(properties["sessionId"] as? [String: Any])
        let text = try XCTUnwrap(sessionId["description"] as? String)
        XCTAssertTrue(text.contains("the FINISHED workout's the user named"), text)
    }
}
