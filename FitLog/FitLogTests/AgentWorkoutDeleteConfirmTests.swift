import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 5 — the delete cards at CONFIRM (P28, P30). Every card is recorded by the
/// REAL tool (`delete_workout` / `delete_workout_exercise`) through `WriteToolExecutor.execute`, placed in a `CoachModel`
/// through `pendingWrites:` and confirmed with `CoachModel.confirmWrite`. "The store" is read through a fresh
/// `ModelContext` on the same container, which sees saved data only. Expected date lines come from
/// `SessionFormatting.dateLabel(for: WorkoutDay(dayKey:startedAt:))` for the test's own dates — never a literal.
///
/// NO live network (LOCKED #5) — a queue-scripted provider answers the continuation a Confirm starts.
@MainActor
final class AgentWorkoutDeleteConfirmTests: XCTestCase {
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
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    private let flatKey = "bench_press|angle=flat|equipment=barbell"
    private let inclineKey = "bench_press|angle=incline|equipment=barbell"
    private let squatKey = "squat|bar_position=low_bar"
    private let dipKey = "dip"
    private let startedAt = Date(timeIntervalSince1970: 1_766_300_000)
    private let outOfDateLine = "This card is out of date — nothing was changed."
    private let goneLine = "That workout no longer exists, so nothing was changed."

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

    /// A finished workout `daysBefore` days before `startedAt`, saved.
    private func workout(_ ctx: ModelContext, daysBefore: Double = 0) throws -> WorkoutSession {
        let start = startedAt.addingTimeInterval(-daysBefore * 86_400)
        let s = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600),
                               dayKey: DateFormatter.localDayKey(from: start), status: "finished",
                               lastInteractionAt: start.addingTimeInterval(3500))
        ctx.insert(s); try ctx.save()
        return s
    }

    private func exerciseID(_ key: String) -> String { String(key.split(separator: "|").first ?? "") }

    @discardableResult
    private func sets(_ ctx: ModelContext, _ s: WorkoutSession, _ key: String, _ orders: [Int]) throws -> [WorkoutSet] {
        let made = orders.map {
            WorkoutSet(sessionID: s.id, exerciseID: exerciseID(key), variationKey: key, externalLoadKg: 60, reps: 5,
                       orderIndex: $0, loadMode: LoadMode.external.rawValue)
        }
        made.forEach { ctx.insert($0) }
        try ctx.save()
        return made
    }

    private func note(_ ctx: ModelContext, _ s: WorkoutSession, _ key: String, text: String) throws {
        ctx.insert(ExerciseNote(sessionID: s.id, exerciseID: exerciseID(key), variationKey: key, text: text))
        try ctx.save()
    }

    private func date(_ s: WorkoutSession) -> String {
        SessionFormatting.dateLabel(for: WorkoutDay(dayKey: s.dayKey, startedAt: s.startedAt))
    }

    /// The ONE card the real tool records.
    private func makeCard(_ ctx: ModelContext, _ name: String, _ args: [String: Any]) async throws -> WriteProposal {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("lbs"))
        let json = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let out = try await exec.execute(name: name, argumentsJSON: json)
        XCTAssertEqual(sink.proposals.count, 1, "one card — got \(out)")
        return try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
    }

    private func workoutCard(_ ctx: ModelContext, _ s: WorkoutSession) async throws -> WriteProposal {
        try await makeCard(ctx, "delete_workout", ["sessionId": s.id.uuidString])
    }

    private func exerciseCard(_ ctx: ModelContext, _ s: WorkoutSession, _ key: String) async throws -> WriteProposal {
        try await makeCard(ctx, "delete_workout_exercise", ["sessionId": s.id.uuidString, "variationKey": key])
    }

    /// A model with `proposals` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ proposals: [WriteProposal]) -> CoachModel {
        let provider = QueueProvider()
        return CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                   answer: "Here is what would be deleted — confirm below.", question: "delete that workout",
                   pendingWrites: proposals, audioDirectoryOverride: sandbox.audio)
    }

    private func exchange(_ m: CoachModel, _ proposal: WriteProposal) throws -> CoachModel.Exchange {
        try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == proposal.id } })
    }

    /// Confirm `proposal`; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ proposal: WriteProposal) async throws {
        m.confirmWrite(try exchange(m, proposal).id, proposal.id)
        await wait { m.phase != .running }
    }

    private func current(_ m: CoachModel, _ id: UUID) -> WriteProposal? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? { current(m, id)?.state }

    private func fresh(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func storedSets(_ ctx: ModelContext, of s: WorkoutSession) throws -> [WorkoutSet] {
        let sid = s.id
        return try fresh(ctx).fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid },
                                                               sortBy: [SortDescriptor(\.orderIndex)]))
    }

    private func storedNotes(_ ctx: ModelContext, of s: WorkoutSession) throws -> [ExerciseNote] {
        let sid = s.id
        return try fresh(ctx).fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.sessionID == sid }))
    }

    private func storedSession(_ ctx: ModelContext, _ s: WorkoutSession) throws -> WorkoutSession? {
        let sid = s.id
        return try fresh(ctx).fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == sid })).first
    }

    /// Bench Flat ×5, Squat ×5, Dip ×4 — three exercises, 14 sets — and a text note.
    private func threeExerciseWorkout(_ ctx: ModelContext) throws -> WorkoutSession {
        let s = try workout(ctx)
        try sets(ctx, s, flatKey, [1, 2, 3, 4, 5])
        try sets(ctx, s, squatKey, [6, 7, 8, 9, 10])
        try sets(ctx, s, dipKey, [11, 12, 13, 14])
        try note(ctx, s, flatKey, text: "Felt strong")
        return s
    }

    /// Flat bench ×4 with a note and incline bench ×2 with a note.
    private func benchWorkout(_ ctx: ModelContext) throws -> WorkoutSession {
        let s = try workout(ctx)
        try sets(ctx, s, flatKey, [1, 2, 3, 4])
        try sets(ctx, s, inclineKey, [5, 6])
        try note(ctx, s, flatKey, text: "Flat felt strong")
        try note(ctx, s, inclineKey, text: "Incline shoulder ok")
        return s
    }

    /// The session's fields that must never change, captured to compare before and after.
    private struct Times: Equatable {
        let startedAt: Date, finishedAt: Date?, dayKey: String, status: String, lastInteractionAt: Date
        init(_ s: WorkoutSession) {
            startedAt = s.startedAt; finishedAt = s.finishedAt; dayKey = s.dayKey; status = s.status
            lastInteractionAt = s.lastInteractionAt
        }
    }

    // MARK: - P28 — Confirm deletes the workout the card showed

    /// P28a — a finished workout of three exercises, 14 sets and a text note, beside ANOTHER finished workout with its
    /// sets: after Confirm the first workout, every set and every note of it are gone; the other workout and all its sets
    /// are there; the card is `.confirmed(verb: "Deleted")` — never "Discarded". PLANT: the discard's verb, or a delete
    /// that takes the other workout → RED.
    func testConfirm_workoutCard_deletesWorkoutSetsAndNotes_otherWorkoutUntouched_verbDeleted() async throws {
        let ctx = try makeContext()
        let a = try threeExerciseWorkout(ctx)
        let b = try workout(ctx, daysBefore: 3)
        try sets(ctx, b, squatKey, [1, 2, 3])
        try note(ctx, b, squatKey, text: "Other workout")
        let card = try await workoutCard(ctx, a)
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertNil(try storedSession(ctx, a), "the workout is gone")
        XCTAssertTrue(try storedSets(ctx, of: a).isEmpty, "every set of it is gone")
        XCTAssertTrue(try storedNotes(ctx, of: a).isEmpty, "every note of it is gone")
        XCTAssertNotNil(try storedSession(ctx, b), "the other workout is there")
        XCTAssertEqual(try storedSets(ctx, of: b).count, 3, "all its sets are there")
        XCTAssertEqual(try storedNotes(ctx, of: b).count, 1, "its note is there")
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Deleted"))
        XCTAssertNotEqual(state(m, card.id), .confirmed(verb: "Discarded"))
    }

    /// P28b — the line after Confirm (`AgentWorkoutDeleteWords.confirmedLine(for:)`) is exactly "Deleted — {date} —
    /// Bench Press, Squat, Dip · 14 sets". PLANT: the generic line, or the count left out → RED.
    func testConfirm_workoutCard_lineAfterConfirm_exact() async throws {
        let ctx = try makeContext()
        let a = try threeExerciseWorkout(ctx)
        let card = try await workoutCard(ctx, a)
        let m = model(ctx, [card])

        try await confirm(m, card)

        let confirmed = try XCTUnwrap(current(m, card.id))
        XCTAssertEqual(confirmed.state, .confirmed(verb: "Deleted"))
        XCTAssertEqual(AgentWorkoutDeleteWords.confirmedLine(for: confirmed),
                       "Deleted — \(date(a)) — Bench Press, Squat, Dip · 14 sets")
    }

    /// P28c — Cancel deletes nothing and leaves the card `.cancelled`. PLANT: a delete on Cancel → RED.
    func testCancel_workoutCard_cancelled_nothingDeleted() async throws {
        let ctx = try makeContext()
        let a = try threeExerciseWorkout(ctx)
        let card = try await workoutCard(ctx, a)
        let m = model(ctx, [card])

        m.cancelWrite(try exchange(m, card).id, card.id)

        XCTAssertEqual(state(m, card.id), .cancelled)
        XCTAssertNotNil(try storedSession(ctx, a))
        XCTAssertEqual(try storedSets(ctx, of: a).count, 14)
        XCTAssertEqual(try storedNotes(ctx, of: a).count, 1)
    }

    /// P28d — a set added to the workout after the card was made → `.rejected` with "This card is out of date — nothing
    /// was changed.", nothing deleted. PLANT: a delete although the workout changed → RED.
    func testConfirm_workoutCard_setAddedMeanwhile_rejectedOutOfDate_nothingDeleted() async throws {
        let ctx = try makeContext()
        let a = try threeExerciseWorkout(ctx)
        let card = try await workoutCard(ctx, a)
        try sets(ctx, a, dipKey, [15])
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(outOfDateLine))
        XCTAssertNotNil(try storedSession(ctx, a))
        XCTAssertEqual(try storedSets(ctx, of: a).count, 15, "every set is still there")
        XCTAssertEqual(try storedNotes(ctx, of: a).count, 1)
    }

    /// P28e — a set deleted from the workout after the card was made → the same refusal, nothing deleted.
    /// PLANT: a snapshot check that only notices added sets → RED.
    func testConfirm_workoutCard_setDeletedMeanwhile_rejectedOutOfDate_nothingDeleted() async throws {
        let ctx = try makeContext()
        let a = try threeExerciseWorkout(ctx)
        let card = try await workoutCard(ctx, a)
        let gone = try XCTUnwrap(try storedSets(ctx, of: a).last)
        let goneID = gone.id
        for set in try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == goneID })) {
            ctx.delete(set)
        }
        try ctx.save()
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(outOfDateLine))
        XCTAssertNotNil(try storedSession(ctx, a))
        XCTAssertEqual(try storedSets(ctx, of: a).count, 13, "the other sets are still there")
        XCTAssertEqual(try storedNotes(ctx, of: a).count, 1)
    }

    /// P28f — the workout deleted after the card was made → `.rejected` with "That workout no longer exists, so nothing
    /// was changed." PLANT: the generic toast, the card left pending → RED.
    func testConfirm_workoutCard_workoutGoneMeanwhile_rejectedWorkoutGoneLine() async throws {
        let ctx = try makeContext()
        let a = try threeExerciseWorkout(ctx)
        let b = try workout(ctx, daysBefore: 3)
        try sets(ctx, b, squatKey, [1, 2])
        let card = try await workoutCard(ctx, a)
        let sid = a.id
        for set in try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid })) {
            ctx.delete(set)
        }
        for n in try ctx.fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.sessionID == sid })) {
            ctx.delete(n)
        }
        ctx.delete(a)
        try ctx.save()
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(goneLine))
        XCTAssertEqual(try storedSets(ctx, of: b).count, 2, "nothing else is deleted")
    }

    // MARK: - P30 — Confirm deletes only that exercise

    /// P30a — flat (4 sets, a note) and incline (2 sets, a note): Confirm on the flat card → every flat set and the flat
    /// note are gone; the incline sets and note, and the workout with its `startedAt`, `finishedAt`, `dayKey`, status and
    /// `lastInteractionAt`, are exactly as before; the card is `.confirmed(verb: "Deleted")`. PLANT: a delete that takes
    /// the whole workout, or one that moves it in time → RED.
    func testConfirm_exerciseCard_deletesOnlyThatVariation_workoutAndOtherVariationUntouched() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let times = Times(s)
        let inclineIDs = try storedSets(ctx, of: s).filter { $0.variationKey == inclineKey }.map(\.id)
        let card = try await exerciseCard(ctx, s, flatKey)
        let m = model(ctx, [card])

        try await confirm(m, card)

        let after = try storedSets(ctx, of: s)
        XCTAssertFalse(after.contains { $0.variationKey == flatKey }, "every flat set is gone")
        XCTAssertEqual(after.map(\.id), inclineIDs, "the incline sets are exactly as before")
        let notes = try storedNotes(ctx, of: s)
        XCTAssertEqual(notes.map(\.variationKey), [inclineKey], "only the incline note is left")
        XCTAssertEqual(notes.first?.text, "Incline shoulder ok")
        let session = try XCTUnwrap(try storedSession(ctx, s), "the workout is there")
        XCTAssertEqual(Times(session), times, "the workout's times, day and status are unchanged")
        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Deleted"))
    }

    /// P30b — the line after Confirm is exactly "Deleted — {date} — Bench Press · Flat · Barbell: 4 sets".
    /// PLANT: the generic line → RED.
    func testConfirm_exerciseCard_lineAfterConfirm_exact() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let card = try await exerciseCard(ctx, s, flatKey)
        let m = model(ctx, [card])

        try await confirm(m, card)

        let confirmed = try XCTUnwrap(current(m, card.id))
        XCTAssertEqual(confirmed.state, .confirmed(verb: "Deleted"))
        XCTAssertEqual(AgentWorkoutDeleteWords.confirmedLine(for: confirmed),
                       "Deleted — \(date(s)) — Bench Press · Flat · Barbell: 4 sets")
    }

    /// P30c — an incline set deleted after the card was made → `.rejected` with the out-of-date line, every flat set
    /// still there. PLANT: a check over the flat sets only (which would then cascade the whole workout) → RED.
    func testConfirm_exerciseCard_otherVariationSetDeletedMeanwhile_rejectedOutOfDate_flatSetsStay() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let card = try await exerciseCard(ctx, s, flatKey)
        let incline = try XCTUnwrap(try storedSets(ctx, of: s).first { $0.variationKey == inclineKey })
        let inclineID = incline.id
        for set in try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == inclineID })) {
            ctx.delete(set)
        }
        try ctx.save()
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(outOfDateLine))
        XCTAssertEqual(try storedSets(ctx, of: s).filter { $0.variationKey == flatKey }.count, 4, "every flat set stays")
        XCTAssertEqual(try storedNotes(ctx, of: s).count, 2, "both notes stay")
    }

    /// P30d — `WriteCommandExecutor.deleteVariation` with origin `.agent` and no token throws
    /// `WriteGateError.confirmationRequired` and deletes nothing; with `.userUI` it deletes the variation's sets as before
    /// (the other variation stays, the workout too). PLANT: a `deleteVariation` that skips the gate → RED.
    func testExecutorDeleteVariation_agentWithoutToken_throwsConfirmationRequired_userUIDeletesAsBefore() throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let executor = WriteCommandExecutor(context: ctx, audioDirectoryOverride: sandbox.audio)

        XCTAssertThrowsError(try executor.deleteVariation(variationKey: flatKey, from: s, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("confirmationRequired — got \(error)")
            }
            XCTAssertEqual(command, .deleteVariation)
        }
        XCTAssertEqual(try storedSets(ctx, of: s).count, 6, "nothing is deleted without a token")
        XCTAssertEqual(try storedNotes(ctx, of: s).count, 2)

        let sessionDeleted = try executor.deleteVariation(variationKey: flatKey, from: s, origin: .userUI)
        XCTAssertFalse(sessionDeleted, "another variation remains, so the workout stays")
        let after = try storedSets(ctx, of: s)
        XCTAssertEqual(after.count, 2)
        XCTAssertTrue(after.allSatisfy { $0.variationKey == inclineKey }, "only the flat sets are deleted")
        XCTAssertNotNil(try storedSession(ctx, s))
    }
}
