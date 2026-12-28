import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 3 — THE STORED WORKOUT AND ITS SETS (P13, P14). A finished
/// source is seeded with the model initializers in a fresh in-memory store; the plan comes from
/// `AgentWorkoutCopyPlanner`, the objects from `AgentWorkoutCopyBuilder.build`, and the write from
/// `WriteCommandExecutor.copyWorkout` with origin `.userUI` and a recording notifier. "The store" is read through a
/// fresh `ModelContext` on the same container, which sees saved data only. Every date is a whole second.
@MainActor
final class AgentWorkoutCopyWriteTests: XCTestCase {

    private struct PlanMissing: Error {}

    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let flat = "bench_press|angle=flat|equipment=barbell"
    /// The source's start: 2026-12-21 18:00 UTC.
    private let sourceStart = Date(timeIntervalSince1970: 1_797_876_000)
    /// The moment of the copy: 2026-12-27 18:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_798_394_400)

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A finished source workout that lasted 65 min 59 s — inserted, not saved.
    @discardableResult
    private func insertSource(_ ctx: ModelContext, note: String? = nil, bodyweightKg: Double? = nil) -> WorkoutSession {
        let end = sourceStart.addingTimeInterval(3959)
        let session = WorkoutSession(startedAt: sourceStart, finishedAt: end, dayKey: "2026-12-21", status: "finished",
                                     lastInteractionAt: end, note: note, bodyweightKg: bodyweightKg)
        ctx.insert(session)
        return session
    }

    /// One set of `source`, with NO attributes (so a copy that kept the source's attributes would differ from one that
    /// takes them from the key) — inserted, not saved. `mode` defaults to "external".
    @discardableResult
    private func insertSet(_ ctx: ModelContext, _ source: WorkoutSession, _ exerciseID: String, _ key: String,
                           kg: Double?, reps: Int, rir: Int?, order: Int, kind: String = "working",
                           mode: String = "external", stack: Int? = nil, band: String? = nil) -> WorkoutSet {
        let set = WorkoutSet(sessionID: source.id, exerciseID: exerciseID, variationKey: key, externalLoadKg: kg,
                             reps: reps, rir: rir, orderIndex: order, setKind: kind,
                             loggedAt: sourceStart.addingTimeInterval(Double(60 * (order + 1))),
                             loadMode: mode, stackPosition: stack, bandLabel: band)
        ctx.insert(set)
        return set
    }

    /// The planner's plan for `source` (65 minutes, no note unless `request` says otherwise).
    private func makePlan(_ source: WorkoutSession, _ ctx: ModelContext,
                          _ request: AgentWorkoutCopyRequest = AgentWorkoutCopyRequest(duration: .minutes(65),
                                                                                       note: .noNote)) throws -> AgentWorkoutCopyPlan {
        let outcome = AgentWorkoutCopyPlanner.plan(sourceSessionID: source.id.uuidString, request: request, in: ctx)
        if case .plan(let plan) = outcome { return plan }
        XCTFail("expected a plan, got \(outcome)")
        throw PlanMissing()
    }

    /// Builds the copy of `plan` at `moment` (default `now`) and stores it through the executor, origin `.userUI`.
    @discardableResult
    private func storeCopy(_ plan: AgentWorkoutCopyPlan, _ ctx: ModelContext,
                           at moment: Date? = nil) throws -> AgentWorkoutCopyObjects {
        let objects = AgentWorkoutCopyBuilder.build(plan: plan, now: moment ?? now, in: ctx)
        try WriteCommandExecutor(context: ctx, notifier: CopyWriteRecordingNotifier())
            .copyWorkout(session: objects.session, sets: objects.sets, origin: .userUI)
        return objects
    }

    /// A context that sees only what is saved.
    private func store(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func fetchSession(_ id: UUID, in fresh: ModelContext) throws -> WorkoutSession? {
        try fresh.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })).first
    }

    /// The sets of session `id`, by `orderIndex`.
    private func fetchSets(ofSession id: UUID, in fresh: ModelContext) throws -> [WorkoutSet] {
        try fresh.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == id },
                                                    sortBy: [SortDescriptor(\.orderIndex)]))
    }

    /// The copy's workout as stored.
    private func storedCopy(_ objects: AgentWorkoutCopyObjects, in fresh: ModelContext) throws -> WorkoutSession {
        try XCTUnwrap(try fetchSession(objects.session.id, in: fresh), "the copy's workout is stored")
    }

    /// A stored set's values in the plan's terms; a nil `loadMode` reads as "" so it can never match a row.
    private func values(of set: WorkoutSet) -> AgentWorkoutCopySetValues {
        AgentWorkoutCopySetValues(loadMode: set.loadMode ?? "", externalLoadKg: set.externalLoadKg,
                                  stackPosition: set.stackPosition, bandLabel: set.bandLabel, reps: set.reps,
                                  rir: set.rir, setKind: set.setKind)
    }

    // MARK: - P13 — the stored workout

    /// P13a — the copy is stored FINISHED: finishedAt = now, startedAt = now − 65 min (not now), lastInteractionAt = now,
    /// a new id, and no rest timer, recording or recording length. PLANT: a copy left "active", or startedAt = now → RED.
    func testStoredWorkout_isFinished_finishedAtNow_startedAtNowMinusMinutes_interactionNow() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx), ctx)

        let fresh = store(ctx)
        let stored = try storedCopy(objects, in: fresh)
        XCTAssertEqual(stored.status, "finished", "the copy is finished, never active")
        XCTAssertNotEqual(stored.status, "active")
        XCTAssertEqual(stored.finishedAt, now)
        XCTAssertEqual(stored.startedAt, now.addingTimeInterval(-65 * 60))
        XCTAssertNotEqual(stored.startedAt, now, "the copy lasted 65 minutes")
        XCTAssertEqual(stored.lastInteractionAt, now)
        XCTAssertNotEqual(stored.id, source.id)
        XCTAssertNil(stored.restEndsAt)
        XCTAssertNil(stored.audioPath)
        XCTAssertNil(stored.durationSec)
    }

    /// P13b — `WorkoutRepository.durationMinutes(for:)` of the stored copy gives the stated 65 minutes.
    func testStoredWorkout_durationMinutes_is65() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx, AgentWorkoutCopyRequest(duration: .minutes(65), note: .noNote)), ctx)

        let fresh = store(ctx)
        XCTAssertEqual(WorkoutRepository(context: fresh).durationMinutes(for: try storedCopy(objects, in: fresh)), 65)
    }

    /// P13b — `WorkoutRepository.durationMinutes(for:)` of the stored copy gives the stated 1 minute.
    func testStoredWorkout_durationMinutes_is1() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx, AgentWorkoutCopyRequest(duration: .minutes(1), note: .noNote)), ctx)

        let fresh = store(ctx)
        XCTAssertEqual(WorkoutRepository(context: fresh).durationMinutes(for: try storedCopy(objects, in: fresh)), 1)
    }

    /// P13c — now is 00:30 local time and the copy lasted 65 minutes, so it started the day before: the dayKey is the
    /// local day of NOW, not of startedAt. PLANT: a dayKey taken from startedAt → RED.
    func testStoredWorkout_dayKeyIsTheLocalDayOfNow_whenStartedAtFallsOnTheDayBefore() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()
        let halfPastMidnight = try XCTUnwrap(Calendar.current.date(
            from: DateComponents(year: 2026, month: 12, day: 27, hour: 0, minute: 30, second: 0)))

        let objects = try storeCopy(try makePlan(source, ctx), ctx, at: halfPastMidnight)

        let fresh = store(ctx)
        let stored = try storedCopy(objects, in: fresh)
        XCTAssertEqual(stored.startedAt, halfPastMidnight.addingTimeInterval(-65 * 60))
        XCTAssertEqual(stored.dayKey, DateFormatter.localDayKey(from: halfPastMidnight))
        XCTAssertNotEqual(stored.dayKey, DateFormatter.localDayKey(from: stored.startedAt),
                          "the start falls on the day before; the day is NOW's")
    }

    /// P13d — a `.replace` note is stored trimmed, exactly as the plan has it (not the source's note).
    func testStoredWorkout_noteStored() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx, note: "Old note.")
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()
        let plan = try makePlan(source, ctx, AgentWorkoutCopyRequest(duration: .minutes(65),
                                                                 note: .replace("  Shoulder a bit tight.\n")))
        XCTAssertEqual(plan.note, "Shoulder a bit tight.")

        let objects = try storeCopy(plan, ctx)

        let fresh = store(ctx)
        XCTAssertEqual(try storedCopy(objects, in: fresh).note, "Shoulder a bit tight.")
    }

    /// P13d — a copy with no note stores nil, even when the source has a note.
    func testStoredWorkout_noNote_storesNil() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx, note: "Shoulder a bit tight.")
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx, AgentWorkoutCopyRequest(duration: .minutes(65), note: .noNote)), ctx)

        let fresh = store(ctx)
        XCTAssertNil(try storedCopy(objects, in: fresh).note)
    }

    /// P13e — two weigh-ins (the newer inserted first) and a source with a third body weight: the copy holds the NEWER
    /// weigh-in. PLANT: the source's body weight, or the older weigh-in → RED.
    func testStoredWorkout_bodyweightIsTheLatestWeighIn_notTheSources() throws {
        let ctx = try makeContext()
        ctx.insert(BodyweightEntry(weightKg: 82.5, loggedAt: sourceStart.addingTimeInterval(2 * 86_400)))
        ctx.insert(BodyweightEntry(weightKg: 80, loggedAt: sourceStart.addingTimeInterval(-2 * 86_400)))
        let source = insertSource(ctx, bodyweightKg: 78)
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx), ctx)

        let fresh = store(ctx)
        XCTAssertEqual(try storedCopy(objects, in: fresh).bodyweightKg, 82.5)
    }

    /// P13f — no weigh-in, a source WITH a body weight: the copy's body weight is nil. PLANT: the source's → RED.
    func testStoredWorkout_noWeighIn_bodyweightNil() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx, bodyweightKg: 78)
        insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx), ctx)

        let fresh = store(ctx)
        XCTAssertNil(try storedCopy(objects, in: fresh).bodyweightKg)
    }

    // MARK: - P14 — the stored sets

    /// P14a — five alternating sets inserted shuffled: the copy's stored sets, by orderIndex, are the rows to save one to
    /// one (exercise, key, values), orderIndex 1…5, logged at now, of the new workout, every id new. PLANT: a set keeping
    /// the source's id or session id, or the source's orderIndex → RED.
    func testStoredSets_exactlyTheRowsToSave_inPlanOrder_newIDs_newSessionID_orderIndexFromOne_loggedAtNow() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        let sourceSets = [
            insertSet(ctx, source, "bench_press", flat, kg: 80, reps: 5, rir: 0, order: 4),
            insertSet(ctx, source, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 1, mode: "bodyweight"),
            insertSet(ctx, source, "bench_press", incline, kg: 70, reps: 8, rir: 2, order: 2),
            insertSet(ctx, source, "bench_press", incline, kg: 60, reps: 8, rir: nil, order: 0, kind: "warmup"),
            insertSet(ctx, source, "dip", "dip", kg: 20, reps: 5, rir: 1, order: 3, mode: "added"),
        ]
        try ctx.save()
        let plan = try makePlan(source, ctx)
        XCTAssertEqual(plan.rowsToSave.count, 5)

        let objects = try storeCopy(plan, ctx)

        let fresh = store(ctx)
        let stored = try fetchSets(ofSession: objects.session.id, in: fresh)
        XCTAssertEqual(stored.count, plan.rowsToSave.count)
        XCTAssertEqual(stored.map(\.orderIndex), [1, 2, 3, 4, 5])
        XCTAssertEqual(stored.map(\.exerciseID), ["bench_press", "dip", "bench_press", "dip", "bench_press"])
        XCTAssertEqual(stored.map(\.exerciseID), plan.rowsToSave.map(\.exerciseID))
        XCTAssertEqual(stored.map(\.variationKey), plan.rowsToSave.map(\.variationKey))
        XCTAssertEqual(stored.map { values(of: $0) }, plan.rowsToSave.map(\.values))
        XCTAssertTrue(stored.allSatisfy { $0.loggedAt == now }, "every set is logged at now")
        XCTAssertTrue(stored.allSatisfy { $0.sessionID == objects.session.id }, "every set is the new workout's")
        let sourceIDs = Set(sourceSets.map(\.id) + [source.id])
        XCTAssertTrue(stored.allSatisfy { !sourceIDs.contains($0.id) }, "no set keeps a source id")
        XCTAssertEqual(Set(stored.map(\.id)).count, 5, "every set has its own id")
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<WorkoutSet>()), 10, "five source sets and five copied")
    }

    /// P14b — an external-load bench set, an added-load dip, a stack set (stack position, no kg) and a band set (band
    /// label, no kg): each stored with its load mode, kg, stack position and band label, and attributes from the key
    /// (the source sets have none). PLANT: a dropped stack position or band label, or attributes copied → RED.
    func testStoredSets_externalAddedStackBand_keepModeKgStackBand_andAttributesFromTheKey() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        let stackKey = "deadlift|bar_type=standard"
        let bandKey = "pull_up|grip_direction=neutral|grip_width=standard"
        insertSet(ctx, source, "bench_press", incline, kg: 70, reps: 8, rir: 2, order: 0)
        insertSet(ctx, source, "dip", "dip", kg: 20, reps: 5, rir: 1, order: 1, mode: "added")
        insertSet(ctx, source, "deadlift", stackKey, kg: nil, reps: 10, rir: 2, order: 2, mode: "stack", stack: 7)
        insertSet(ctx, source, "pull_up", bandKey, kg: nil, reps: 12, rir: nil, order: 3, mode: "band", band: "Red")
        try ctx.save()

        let objects = try storeCopy(try makePlan(source, ctx), ctx)

        let fresh = store(ctx)
        let stored = try fetchSets(ofSession: objects.session.id, in: fresh)
        XCTAssertEqual(stored.count, 4)
        guard stored.count == 4 else { return }
        let bench = stored[0], dip = stored[1], stack = stored[2], band = stored[3]

        XCTAssertEqual(bench.loadMode, "external")
        XCTAssertEqual(bench.externalLoadKg, 70)
        XCTAssertNil(bench.stackPosition)
        XCTAssertNil(bench.bandLabel)

        XCTAssertEqual(dip.loadMode, "added")
        XCTAssertEqual(dip.externalLoadKg, 20)
        XCTAssertNil(dip.stackPosition)
        XCTAssertNil(dip.bandLabel)

        XCTAssertEqual(stack.loadMode, "stack")
        XCTAssertNil(stack.externalLoadKg)
        XCTAssertEqual(stack.stackPosition, 7)
        XCTAssertNil(stack.bandLabel)

        XCTAssertEqual(band.loadMode, "band")
        XCTAssertNil(band.externalLoadKg)
        XCTAssertNil(band.stackPosition)
        XCTAssertEqual(band.bandLabel, "Red")

        for set in stored {
            XCTAssertEqual(set.attributes,
                           VariationFormatting.attributes(exerciseID: set.exerciseID, variationKey: set.variationKey),
                           "\(set.variationKey): attributes from the key")
        }
        XCTAssertFalse(bench.attributes.isEmpty, "the bench key has attributes")
    }

    /// P14c — one set left out and one set of an exercise not in the library: neither is stored; the store holds the
    /// source's three sets and exactly the one row to save. PLANT: a left-out or not-copied set stored → RED.
    func testStoredSets_leftOutAndNotCopiedRows_notStored() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx)
        insertSet(ctx, source, "bench_press", incline, kg: 70, reps: 8, rir: 2, order: 0)
        let dip = insertSet(ctx, source, "dip", "dip", kg: 20, reps: 5, rir: 1, order: 1, mode: "added")
        insertSet(ctx, source, "no_such_exercise", "no_such_exercise", kg: 40, reps: 8, rir: 2, order: 2)
        try ctx.save()
        let plan = try makePlan(source, ctx, AgentWorkoutCopyRequest(leaveOut: [dip.id.uuidString], duration: .minutes(65),
                                                                 note: .noNote))
        XCTAssertEqual(plan.rowsToSave.count, 1)

        let objects = try storeCopy(plan, ctx)

        let fresh = store(ctx)
        let stored = try fetchSets(ofSession: objects.session.id, in: fresh)
        XCTAssertEqual(stored.map(\.exerciseID), ["bench_press"])
        XCTAssertEqual(stored.map(\.variationKey), plan.rowsToSave.map(\.variationKey))
        XCTAssertEqual(stored.map { values(of: $0) }, plan.rowsToSave.map(\.values))
        XCTAssertFalse(stored.contains { $0.exerciseID == "dip" }, "the left-out set is not stored")
        XCTAssertFalse(stored.contains { $0.exerciseID == "no_such_exercise" }, "the not-copied set is not stored")
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<WorkoutSet>()), 4, "three source sets and one copied")
    }

    /// P14d — a copy with a changed set, a left-out set, the source's note and duration: afterwards the source workout
    /// (id, status, times, day, note, body weight) and each of its sets (id, session id, values, orderIndex, loggedAt)
    /// are exactly what they were, in the store and in memory. PLANT: a changed value written onto the source → RED.
    func testSource_workoutAndEverySet_unchanged() throws {
        let ctx = try makeContext()
        let source = insertSource(ctx, note: "Shoulder a bit tight.", bodyweightKg: 78)
        let s0 = insertSet(ctx, source, "bench_press", incline, kg: 70, reps: 8, rir: 2, order: 0)
        let s1 = insertSet(ctx, source, "bench_press", incline, kg: 70, reps: 7, rir: 2, order: 1)
        let s2 = insertSet(ctx, source, "dip", "dip", kg: 20, reps: 5, rir: 1, order: 2, mode: "added")
        try ctx.save()
        let before = try snapshot(sourceID: source.id, in: store(ctx))
        XCTAssertEqual(snapshot(source, [s0, s1, s2]), before)
        let request = AgentWorkoutCopyRequest(
            changes: [AgentWorkoutCopyChange(setID: s1.id.uuidString, reps: 6, rir: .set(0))],
            leaveOut: [s2.id.uuidString], duration: .sameAsSource, note: .keep)

        try storeCopy(try makePlan(source, ctx, request), ctx)

        XCTAssertEqual(try snapshot(sourceID: source.id, in: store(ctx)), before, "the stored source is unchanged")
        XCTAssertEqual(snapshot(source, [s0, s1, s2]), before, "the source in memory is unchanged")
    }

    // MARK: - Source snapshots (P14d)

    private struct SetSnapshot: Equatable {
        let id: UUID, sessionID: UUID, exerciseID: String, variationKey: String, attributes: [String: String]
        let loadMode: String?, externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?
        let reps: Int, rir: Int?, setKind: String, orderIndex: Int, loggedAt: Date
    }

    private struct SourceSnapshot: Equatable {
        let id: UUID, status: String, startedAt: Date, finishedAt: Date?, lastInteractionAt: Date
        let dayKey: String, note: String?, bodyweightKg: Double?
        let sets: [SetSnapshot]
    }

    private func snapshot(_ session: WorkoutSession, _ sets: [WorkoutSet]) -> SourceSnapshot {
        SourceSnapshot(
            id: session.id, status: session.status, startedAt: session.startedAt, finishedAt: session.finishedAt,
            lastInteractionAt: session.lastInteractionAt, dayKey: session.dayKey, note: session.note,
            bodyweightKg: session.bodyweightKg,
            sets: sets.sorted { $0.orderIndex < $1.orderIndex }.map {
                SetSnapshot(id: $0.id, sessionID: $0.sessionID, exerciseID: $0.exerciseID, variationKey: $0.variationKey,
                            attributes: $0.attributes, loadMode: $0.loadMode, externalLoadKg: $0.externalLoadKg,
                            stackPosition: $0.stackPosition, bandLabel: $0.bandLabel, reps: $0.reps, rir: $0.rir,
                            setKind: $0.setKind, orderIndex: $0.orderIndex, loggedAt: $0.loggedAt)
            })
    }

    /// The source as the store holds it.
    private func snapshot(sourceID: UUID, in fresh: ModelContext) throws -> SourceSnapshot {
        let session = try XCTUnwrap(try fetchSession(sourceID, in: fresh), "the source is stored")
        return snapshot(session, try fetchSets(ofSession: sourceID, in: fresh))
    }
}

/// Records every notifier call; the copies in this file are written with it (the calls are checked in
/// `AgentWorkoutCopyWriteSafetyTests`, P16b).
private final class CopyWriteRecordingNotifier: WorkoutNotifying {
    private(set) var calls: [String] = []
    func requestPermission() { calls.append("requestPermission") }
    func scheduleStaleWorkoutAlert() { calls.append("scheduleStaleWorkoutAlert") }
    func cancelStaleWorkoutAlert() { calls.append("cancelStaleWorkoutAlert") }
    func cancelRestDoneAlert() { calls.append("cancelRestDoneAlert") }
}
