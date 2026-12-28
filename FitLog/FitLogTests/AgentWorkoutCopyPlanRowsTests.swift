import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 1 — THE COPY PLAN'S ROWS AND ITS SOURCE CHECKS (P1, P2, P7).
/// `AgentWorkoutCopyPlanner` is pure apart from reading the store: an in-memory store, sessions and sets seeded with
/// the model initializers, sets inserted OUT of `orderIndex` order where order matters. Every user-facing line and
/// every canonical key is asserted as a literal string.
@MainActor
final class AgentWorkoutCopyPlanRowsTests: XCTestCase {

    private typealias F = AgentWorkoutCopyPlanFixture

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    // MARK: - P1 — the plan's rows

    /// P1a — three variations whose sets alternate, inserted shuffled: one COPIED row per set in ascending orderIndex,
    /// each with its exercise, canonical key, position within its variation (never over the workout), load mode,
    /// load, reps, RIR (nil and 0 kept) and kind (a warmup kept). PLANT: rows in insertion order, a dropped RIR, a
    /// position counted over the workout → RED.
    func testRows_threeAlternatingVariations_oneCopiedRowPerSetInOrderIndexOrder() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let s3 = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 3)
        let s0 = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 60, reps: 8, rir: nil, order: 0,
                             kind: "warmup")
        let s5 = F.insertSet(in: ctx, session, "bench_press", F.flat, kg: 80, reps: 5, rir: 1, order: 5)
        let s1 = F.insertSet(in: ctx, session, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 1, mode: "bodyweight")
        let s4 = F.insertSet(in: ctx, session, "dip", "dip", kg: 20, reps: 5, rir: 1, order: 4, mode: "added")
        let s2 = F.insertSet(in: ctx, session, "bench_press", F.flat, kg: 80, reps: 5, rir: 0, order: 2)
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.sourceSessionID, session.id)
        XCTAssertEqual(plan.sourceDay, WorkoutDay(year: 2026, month: 12, day: 21))
        XCTAssertEqual(plan.rows.map(\.sourceSetID), [s0.id, s1.id, s2.id, s3.id, s4.id, s5.id])
        XCTAssertEqual(plan.rows, [
            F.copied(s0, "bench_press", "bench_press|angle=incline|equipment=barbell", position: 1,
                     F.values("external", 60, reps: 8, rir: nil, kind: "warmup")),
            F.copied(s1, "dip", "dip", position: 1, F.values("bodyweight", 0, reps: 10, rir: 2)),
            F.copied(s2, "bench_press", "bench_press|angle=flat|equipment=barbell", position: 1,
                     F.values("external", 80, reps: 5, rir: 0)),
            F.copied(s3, "bench_press", "bench_press|angle=incline|equipment=barbell", position: 2,
                     F.values("external", 70, reps: 8, rir: 2)),
            F.copied(s4, "dip", "dip", position: 2, F.values("added", 20, reps: 5, rir: 1)),
            F.copied(s5, "bench_press", "bench_press|angle=flat|equipment=barbell", position: 2,
                     F.values("external", 80, reps: 5, rir: 1)),
        ])
        XCTAssertNil(plan.rows[0].values.rir, "a nil RIR stays nil")
        XCTAssertEqual(plan.rows[2].values.rir, 0, "a RIR of 0 stays 0")
        XCTAssertEqual(plan.rows[0].values.setKind, "warmup")
        XCTAssertEqual(plan.rows.map(\.position), [1, 1, 1, 2, 2, 2])
        XCTAssertTrue(plan.rows.allSatisfy { $0.state == .copied && $0.old == nil })
        XCTAssertEqual(plan.rowsToSave, plan.rows)
        XCTAssertEqual(plan.durationMinutes, 65)
        XCTAssertNil(plan.note)
    }

    /// P1b — a machine-stack set is an ordinary COPIED row with its stack position. PLANT: a stack set left out of
    /// the plan or marked not copied → RED.
    func testRows_stackSet_keepsStackPosition() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let set = F.insertSet(in: ctx, session, "deadlift", "deadlift|bar_type=standard", kg: nil, reps: 10, rir: 2,
                              order: 0, mode: "stack", stack: 7)
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows, [AgentWorkoutCopyRow(
            sourceSetID: set.id, exerciseID: "deadlift", variationKey: "deadlift|bar_type=standard", position: 1,
            values: AgentWorkoutCopySetValues(loadMode: "stack", externalLoadKg: nil, stackPosition: 7, bandLabel: nil,
                                              reps: 10, rir: 2, setKind: "working"),
            old: nil, state: .copied)])
        XCTAssertEqual(plan.rows[0].values.stackPosition, 7)
        XCTAssertNil(plan.rows[0].values.externalLoadKg)
        XCTAssertEqual(plan.rowsToSave.count, 1)
    }

    /// P1c — a band set is a COPIED row with its band label.
    func testRows_bandSet_keepsBandLabel() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let set = F.insertSet(in: ctx, session, "pull_up", "pull_up|grip_direction=neutral|grip_width=standard",
                              kg: nil, reps: 12, rir: nil, order: 0, mode: "band", band: "Red")
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows, [AgentWorkoutCopyRow(
            sourceSetID: set.id, exerciseID: "pull_up", variationKey: "pull_up|grip_direction=neutral|grip_width=standard",
            position: 1,
            values: AgentWorkoutCopySetValues(loadMode: "band", externalLoadKg: nil, stackPosition: nil, bandLabel: "Red",
                                              reps: 12, rir: nil, setKind: "working"),
            old: nil, state: .copied)])
        XCTAssertEqual(plan.rows[0].values.bandLabel, "Red")
        XCTAssertEqual(plan.rowsToSave.count, 1)
    }

    /// P1d — a dip at +20 kg ("added") and a pull-up at −15 kg ("assisted") keep their signed kg and their mode.
    func testRows_addedAndAssistedBodyweight_keepSignedKgAndMode() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let pull = F.insertSet(in: ctx, session, "pull_up", "pull_up|grip_direction=overhand|grip_width=wide",
                               kg: -15, reps: 6, rir: 1, order: 1, mode: "assisted")
        let dip = F.insertSet(in: ctx, session, "dip", "dip", kg: 20, reps: 5, rir: 2, order: 0, mode: "added")
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows, [
            F.copied(dip, "dip", "dip", position: 1, F.values("added", 20, reps: 5, rir: 2)),
            F.copied(pull, "pull_up", "pull_up|grip_direction=overhand|grip_width=wide", position: 1,
                     F.values("assisted", -15, reps: 6, rir: 1)),
        ])
        XCTAssertEqual(plan.rows[0].values.externalLoadKg, 20)
        XCTAssertEqual(plan.rows[0].values.loadMode, "added")
        XCTAssertEqual(plan.rows[1].values.externalLoadKg, -15)
        XCTAssertEqual(plan.rows[1].values.loadMode, "assisted")
    }

    /// P1e — a source key that differs only in dimension order and letter case is tidied to the canonical key.
    /// PLANT: the stored key kept untidied → RED.
    func testRows_formattingVariantKey_tidiedToCanonical() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        F.insertSet(in: ctx, session, "bench_press", "bench_press|equipment=Barbell|angle=Incline", kg: 70, reps: 8,
                    rir: 2, order: 0)
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows.count, 1)
        XCTAssertEqual(plan.rows[0].variationKey, "bench_press|angle=incline|equipment=barbell")
        XCTAssertEqual(plan.rows[0].state, .copied)
        XCTAssertEqual(plan.rows[0].position, 1)
    }

    // MARK: - P2 — rows that cannot be copied

    /// P2a — a set whose exercise is not in the library is NOT COPIED.
    func testRows_exerciseNotInLibrary_notCopied() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let gone = F.insertSet(in: ctx, session, "no_such_exercise", "no_such_exercise", kg: 40, reps: 8, rir: 2,
                               order: 1)
        F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 0)
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows.count, 2)
        XCTAssertEqual(plan.rows[1].sourceSetID, gone.id)
        XCTAssertEqual(plan.rows[1].state, .notCopied(.exerciseMissing))
        XCTAssertEqual(plan.rows[1].variationKey, "no_such_exercise")
        XCTAssertNil(plan.rows[1].old)
        XCTAssertFalse(plan.rowsToSave.contains { $0.sourceSetID == gone.id })
    }

    /// Decision 2 — the library is "built-in and custom, archived ones included": a set of an active custom exercise
    /// and one of an archived custom exercise (both with no dimensions, so the canonical key is the bare id) are both
    /// COPIED rows and both saved. PLANT: look the exercise up in `ExerciseCatalog.all` (which skips archived ones)
    /// or in `ExerciseCatalog.bundled` only → RED.
    func testRows_customExercise_activeAndArchived_areCopied() throws {
        let ctx = try F.makeContext()
        let repo = WorkoutRepository(context: ctx)
        let active = try repo.createCustomExercise(name: "Hack Squat", dimensions: [], loadType: "barbell",
                                                   loadKind: "external")
        let archived = try repo.createCustomExercise(name: "Old Machine", dimensions: [], loadType: "barbell",
                                                     loadKind: "external")
        try repo.archiveCustomExercise(archived)
        ExerciseCatalog.registerCustomProvider { [ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }

        XCTAssertTrue(archived.isArchived)
        XCTAssertFalse(ExerciseCatalog.all.contains { $0.id == archived.id })

        let session = F.insertSession(in: ctx)
        let a = F.insertSet(in: ctx, session, active.id, active.id, kg: 40, reps: 8, rir: 2, order: 0)
        let b = F.insertSet(in: ctx, session, archived.id, archived.id, kg: 50, reps: 6, rir: 1, order: 1)
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows, [
            F.copied(a, active.id, active.id, position: 1, F.values("external", 40, reps: 8, rir: 2)),
            F.copied(b, archived.id, archived.id, position: 1, F.values("external", 50, reps: 6, rir: 1)),
        ])
        XCTAssertEqual(plan.rows.map(\.state), [.copied, .copied])
        XCTAssertEqual(plan.rowsToSave, plan.rows)
    }

    /// P2b — a set whose key the validator refuses (equipment missing) is NOT COPIED, and its key stays exactly as
    /// stored — no dimension filled in. PLANT: default-filling "equipment=barbell" → RED.
    func testRows_refusedKey_notCopied_noDimensionFilled() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let refused = F.insertSet(in: ctx, session, "bench_press", "bench_press|angle=flat", kg: 80, reps: 5, rir: 1,
                                  order: 0)
        F.insertSet(in: ctx, session, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 1, mode: "bodyweight")
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows[0].sourceSetID, refused.id)
        XCTAssertEqual(plan.rows[0].state, .notCopied(.variationRefused))
        XCTAssertEqual(plan.rows[0].variationKey, "bench_press|angle=flat")
        XCTAssertFalse(plan.rowsToSave.contains { $0.sourceSetID == refused.id })
    }

    /// P2c — a source mixing copyable, missing-exercise and refused-key sets: the rows to save are exactly the
    /// copyable rows, in order. PLANT: a NOT COPIED row among the rows to save → RED.
    func testRowsToSave_exactlyTheOtherRows_inOrder() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let s4 = F.insertSet(in: ctx, session, "bench_press", F.flat, kg: 80, reps: 5, rir: 1, order: 4)
        let s2 = F.insertSet(in: ctx, session, "bench_press", "bench_press|angle=sideways|equipment=barbell", kg: 70,
                             reps: 8, rir: 2, order: 2)
        let s0 = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 0)
        let s3 = F.insertSet(in: ctx, session, "dip", "dip", kg: 20, reps: 5, rir: 1, order: 3, mode: "added")
        let s1 = F.insertSet(in: ctx, session, "no_such_exercise", "no_such_exercise", kg: 40, reps: 8, rir: 2, order: 1)
        try ctx.save()

        let plan = try XCTUnwrap(F.planOf(F.run(session, in: ctx)))

        XCTAssertEqual(plan.rows.map(\.sourceSetID), [s0.id, s1.id, s2.id, s3.id, s4.id])
        XCTAssertEqual(plan.rows.map(\.state), [.copied, .notCopied(.exerciseMissing), .notCopied(.variationRefused),
                                                .copied, .copied])
        XCTAssertEqual(plan.rowsToSave, [plan.rows[0], plan.rows[3], plan.rows[4]])
        XCTAssertFalse(plan.rowsToSave.contains { $0.isNotCopied })
    }

    // MARK: - P7 — the source

    /// P7a — an id that names no workout (a random UUID, and a string that is not a UUID).
    func testSource_unknownId_refusedWithNoLongerExistsLine() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        F.insertSet(in: ctx, session, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 0, mode: "bodyweight")
        try ctx.save()

        for id in [UUID().uuidString, "not-a-uuid", ""] {
            let outcome = AgentWorkoutCopyPlanner.plan(sourceSessionID: id, request: F.fullRequest, in: ctx)
            XCTAssertEqual(outcome, .refused("That workout no longer exists, so nothing was copied."), id)
        }
    }

    /// P7b — the workout in progress, with sets and a full request, is refused; no plan. PLANT: a plan built for an
    /// active source → RED.
    func testSource_activeWorkout_refusedWithOnlyFinishedLine() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx, status: "active", seconds: nil)
        F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 0)
        F.insertSet(in: ctx, session, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 1, mode: "bodyweight")
        try ctx.save()

        let outcome = F.run(session, in: ctx, AgentWorkoutCopyRequest(duration: .minutes(65), note: .noNote))

        XCTAssertEqual(outcome, .refused("Only a finished workout can be copied."))
        XCTAssertNil(F.planOf(outcome))
    }

    /// P7c — a finished workout with no set is refused; no plan.
    func testSource_noSets_refusedWithNoSetsLine() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        try ctx.save()

        let outcome = F.run(session, in: ctx)

        XCTAssertEqual(outcome, .refused("That workout has no sets to copy."))
        XCTAssertNil(F.planOf(outcome))
    }
}

// MARK: - Shared fixture (the three AgentWorkoutCopyPlan*Tests files)

/// Seeds an in-memory store with one source workout and its sets, runs the planner, and builds expected rows.
/// The source's stored day is 2026-12-21 (a Monday); by default it lasted 65 min 59 s and has no note.
@MainActor
enum AgentWorkoutCopyPlanFixture {

    static let incline = "bench_press|angle=incline|equipment=barbell"
    static let flat = "bench_press|angle=flat|equipment=barbell"
    /// The source's start: 2026-12-21 18:00 UTC.
    static let startedAt = Date(timeIntervalSince1970: 1_797_876_000)
    /// A request with every choice given: 65 minutes, no note.
    static let fullRequest = AgentWorkoutCopyRequest(duration: .minutes(65), note: .noNote)

    static func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A source workout. `seconds` is how long it lasted (nil = not finished: no `finishedAt`).
    @discardableResult
    static func insertSession(in ctx: ModelContext, status: String = "finished", seconds: Double? = 3959,
                              note: String? = nil, audioPath: String? = nil) -> WorkoutSession {
        let session = WorkoutSession(startedAt: startedAt, finishedAt: seconds.map { startedAt.addingTimeInterval($0) },
                                     dayKey: "2026-12-21", status: status, lastInteractionAt: startedAt, note: note,
                                     audioPath: audioPath)
        ctx.insert(session)
        return session
    }

    /// One set of `session`. `mode` defaults to "external" (a barbell set).
    @discardableResult
    static func insertSet(in ctx: ModelContext, _ session: WorkoutSession, _ exerciseID: String, _ key: String,
                          kg: Double?, reps: Int, rir: Int?, order: Int, kind: String = "working",
                          mode: String = "external", stack: Int? = nil, band: String? = nil) -> WorkoutSet {
        let set = WorkoutSet(sessionID: session.id, exerciseID: exerciseID, variationKey: key, externalLoadKg: kg,
                             reps: reps, rir: rir, orderIndex: order, setKind: kind, loggedAt: startedAt,
                             loadMode: mode, stackPosition: stack, bandLabel: band)
        ctx.insert(set)
        return set
    }

    /// The planner's outcome for `session` and `request` (nil = `fullRequest`). The default is resolved in the body,
    /// on the main actor: a default argument is evaluated in a nonisolated context and cannot read `fullRequest`.
    static func run(_ session: WorkoutSession, in ctx: ModelContext,
                    _ request: AgentWorkoutCopyRequest? = nil) -> AgentWorkoutCopyOutcome {
        AgentWorkoutCopyPlanner.plan(sourceSessionID: session.id.uuidString, request: request ?? fullRequest, in: ctx)
    }

    static func planOf(_ outcome: AgentWorkoutCopyOutcome) -> AgentWorkoutCopyPlan? {
        if case .plan(let plan) = outcome { return plan }
        return nil
    }

    static func askOf(_ outcome: AgentWorkoutCopyOutcome) -> AgentWorkoutCopyAsk? {
        if case .ask(let ask) = outcome { return ask }
        return nil
    }

    static func isError(_ outcome: AgentWorkoutCopyOutcome) -> Bool {
        if case .error = outcome { return true }
        return false
    }

    /// The values of a kg-bearing set.
    static func values(_ mode: String, _ kg: Double?, reps: Int, rir: Int?,
                       kind: String = "working") -> AgentWorkoutCopySetValues {
        AgentWorkoutCopySetValues(loadMode: mode, externalLoadKg: kg, stackPosition: nil, bandLabel: nil,
                                  reps: reps, rir: rir, setKind: kind)
    }

    /// A COPIED row for `set`.
    static func copied(_ set: WorkoutSet, _ exerciseID: String, _ key: String, position: Int,
                       _ values: AgentWorkoutCopySetValues) -> AgentWorkoutCopyRow {
        AgentWorkoutCopyRow(sourceSetID: set.id, exerciseID: exerciseID, variationKey: key, position: position,
                            values: values, old: nil, state: .copied)
    }

    /// `row` as CHANGED: `values` new, the row's values as `old`, every other field kept.
    static func changed(_ row: AgentWorkoutCopyRow, to values: AgentWorkoutCopySetValues) -> AgentWorkoutCopyRow {
        AgentWorkoutCopyRow(sourceSetID: row.sourceSetID, exerciseID: row.exerciseID, variationKey: row.variationKey,
                            position: row.position, values: values, old: row.values, state: .changed)
    }

    /// `row` as LEFT OUT, every other field kept.
    static func leftOut(_ row: AgentWorkoutCopyRow) -> AgentWorkoutCopyRow {
        AgentWorkoutCopyRow(sourceSetID: row.sourceSetID, exerciseID: row.exerciseID, variationKey: row.variationKey,
                            position: row.position, values: row.values, old: nil, state: .leftOut)
    }
}
