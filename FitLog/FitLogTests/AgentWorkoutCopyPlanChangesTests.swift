import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 1 — CHANGES AND LEAVING OUT (P3, P4). One source of six sets in
/// three variations (bench incline barbell, dip, a machine-stack deadlift), inserted out of `orderIndex` order. Each
/// test compares the WHOLE row list with the source's rows, so the named row's every other field and every other
/// row are checked against the source too. Every user-facing line is asserted as a literal string.
@MainActor
final class AgentWorkoutCopyPlanChangesTests: XCTestCase {

    private typealias F = AgentWorkoutCopyPlanFixture

    /// The source, its sets in `orderIndex` order.
    private struct Source {
        let ctx: ModelContext
        let session: WorkoutSession
        let sets: [WorkoutSet]
        func id(_ index: Int) -> String { sets[index].id.uuidString }
    }

    private func makeSource() throws -> Source {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        let s4 = F.insertSet(in: ctx, session, "dip", "dip", kg: 20, reps: 5, rir: 2, order: 4, mode: "added")
        let s1 = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 1)
        let s5 = F.insertSet(in: ctx, session, "deadlift", "deadlift|bar_type=standard", kg: nil, reps: 10, rir: nil,
                             order: 5, mode: "stack", stack: 7)
        let s0 = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 60, reps: 8, rir: nil, order: 0,
                             kind: "warmup")
        let s3 = F.insertSet(in: ctx, session, "dip", "dip", kg: 0, reps: 10, rir: 1, order: 3, mode: "bodyweight")
        let s2 = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 7, rir: 2, order: 2)
        try ctx.save()
        return Source(ctx: ctx, session: session, sets: [s0, s1, s2, s3, s4, s5])
    }

    /// The rows the source gives with no change — every value written out as the source stores it.
    private func sourceRows(_ s: Source) -> [AgentWorkoutCopyRow] {
        [
            F.copied(s.sets[0], "bench_press", "bench_press|angle=incline|equipment=barbell", position: 1,
                     F.values("external", 60, reps: 8, rir: nil, kind: "warmup")),
            F.copied(s.sets[1], "bench_press", "bench_press|angle=incline|equipment=barbell", position: 2,
                     F.values("external", 70, reps: 8, rir: 2)),
            F.copied(s.sets[2], "bench_press", "bench_press|angle=incline|equipment=barbell", position: 3,
                     F.values("external", 70, reps: 7, rir: 2)),
            F.copied(s.sets[3], "dip", "dip", position: 1, F.values("bodyweight", 0, reps: 10, rir: 1)),
            F.copied(s.sets[4], "dip", "dip", position: 2, F.values("added", 20, reps: 5, rir: 2)),
            AgentWorkoutCopyRow(
                sourceSetID: s.sets[5].id, exerciseID: "deadlift", variationKey: "deadlift|bar_type=standard",
                position: 1,
                values: AgentWorkoutCopySetValues(loadMode: "stack", externalLoadKg: nil, stackPosition: 7,
                                                  bandLabel: nil, reps: 10, rir: nil, setKind: "working"),
                old: nil, state: .copied),
        ]
    }

    private func run(_ s: Source, changes: [AgentWorkoutCopyChange] = [],
                     leaveOut: [String] = []) -> AgentWorkoutCopyOutcome {
        F.run(s.session, in: s.ctx, AgentWorkoutCopyRequest(changes: changes, leaveOut: leaveOut,
                                                            duration: .minutes(65), note: .noNote))
    }

    // MARK: - P3 — changes

    /// P3a — new reps: CHANGED, the new reps beside the source's as old, all else as the source. PLANT: the change
    /// applied to the neighbouring row → RED.
    func testChange_reps() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [AgentWorkoutCopyChange(setID: s.id(1), reps: 6)])))

        var expected = sourceRows(s)
        expected[1] = F.changed(expected[1], to: F.values("external", 70, reps: 6, rir: 2))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows[1].state, .changed)
        XCTAssertEqual(plan.rows[1].values.reps, 6)
        XCTAssertEqual(plan.rows[1].old?.reps, 8)
        XCTAssertEqual(plan.rowsToSave, plan.rows)
    }

    /// P3b — a new kg load on an external-load set: the new kg, mode "external".
    func testChange_kgLoadOnExternalSet() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [AgentWorkoutCopyChange(setID: s.id(1), loadKg: 75)])))

        var expected = sourceRows(s)
        expected[1] = F.changed(expected[1], to: F.values("external", 75, reps: 8, rir: 2))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows[1].values.externalLoadKg, 75)
        XCTAssertEqual(plan.rows[1].values.loadMode, "external")
        XCTAssertEqual(plan.rows[1].old?.externalLoadKg, 70)
    }

    /// P3c — a dip at bodyweight (0 kg, "bodyweight") changed to +20 kg: mode "added", 20 kg; old keeps 0 /
    /// "bodyweight". PLANT: the mode kept as "bodyweight" → RED.
    func testChange_addedLoadOnBodyweightSet() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [AgentWorkoutCopyChange(setID: s.id(3), loadKg: 20)])))

        var expected = sourceRows(s)
        expected[3] = F.changed(expected[3], to: F.values("added", 20, reps: 10, rir: 1))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows[3].values.loadMode, "added")
        XCTAssertEqual(plan.rows[3].values.externalLoadKg, 20)
        XCTAssertEqual(plan.rows[3].old?.loadMode, "bodyweight")
        XCTAssertEqual(plan.rows[3].old?.externalLoadKg, 0)
    }

    /// P3d — a working set changed to a warmup.
    func testChange_workingToWarmup() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [AgentWorkoutCopyChange(setID: s.id(1), setKind: "warmup")])))

        var expected = sourceRows(s)
        expected[1] = F.changed(expected[1], to: F.values("external", 70, reps: 8, rir: 2, kind: "warmup"))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows[1].values.setKind, "warmup")
        XCTAssertEqual(plan.rows[1].old?.setKind, "working")
    }

    /// P3e — a new RIR.
    func testChange_newRIR() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [AgentWorkoutCopyChange(setID: s.id(1), rir: .set(4))])))

        var expected = sourceRows(s)
        expected[1] = F.changed(expected[1], to: F.values("external", 70, reps: 8, rir: 4))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows[1].values.rir, 4)
        XCTAssertEqual(plan.rows[1].old?.rir, 2)
    }

    /// P3f — the RIR cleared is stored as none, NOT as 0. PLANT: a cleared RIR stored as 0 → RED.
    func testChange_rirCleared_storedAsNilNotZero() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [AgentWorkoutCopyChange(setID: s.id(2), rir: .clear)])))

        var expected = sourceRows(s)
        expected[2] = F.changed(expected[2], to: F.values("external", 70, reps: 7, rir: nil))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertNil(plan.rows[2].values.rir)
        XCTAssertNotEqual(plan.rows[2].values.rir, 0)
        XCTAssertEqual(plan.rows[2].old?.rir, 2)
    }

    /// P3g — two sets changed in one plan, each with its own new value; the neighbours untouched.
    func testChange_twoSetsInOnePlan() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [
            AgentWorkoutCopyChange(setID: s.id(1), reps: 6),
            AgentWorkoutCopyChange(setID: s.id(4), loadKg: 25),
        ])))

        var expected = sourceRows(s)
        expected[1] = F.changed(expected[1], to: F.values("external", 70, reps: 6, rir: 2))
        expected[4] = F.changed(expected[4], to: F.values("added", 25, reps: 5, rir: 2))
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows.map(\.state), [.copied, .changed, .copied, .copied, .changed, .copied])
        XCTAssertEqual(plan.rowsToSave, plan.rows)
    }

    /// P3h — changes whose values equal the source's (the same reps and RIR; the same kg; no field at all) leave the
    /// rows COPIED with no old values.
    func testChange_equalToSource_staysCopied() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, changes: [
            AgentWorkoutCopyChange(setID: s.id(1), reps: 8, rir: .set(2)),
            AgentWorkoutCopyChange(setID: s.id(4), loadKg: 20),
            AgentWorkoutCopyChange(setID: s.id(2)),
        ])))

        XCTAssertEqual(plan.rows, sourceRows(s))
        XCTAssertEqual(plan.rows[1].state, .copied)
        XCTAssertNil(plan.rows[1].old)
        XCTAssertEqual(plan.rows[4].state, .copied)
        XCTAssertNil(plan.rows[4].old)
    }

    /// P3i — a kg load for a stack set refuses the plan with the no-kilogram line.
    func testChange_kgForStackSet_refusedWithNoKilogramLine() throws {
        let s = try makeSource()
        let outcome = run(s, changes: [AgentWorkoutCopyChange(setID: s.id(5), loadKg: 50)])

        XCTAssertEqual(outcome, .refused("This set has no kilogram load; I can't set a weight on it here."))
        XCTAssertNil(F.planOf(outcome))
    }

    /// P3j — a change for a set id the source does not have (a random UUID, and a string that is not a UUID).
    func testChange_unknownSetId_refusedWithNotInWorkoutLine() throws {
        let s = try makeSource()
        for id in [UUID().uuidString, "set-1"] {
            let outcome = run(s, changes: [AgentWorkoutCopyChange(setID: id, reps: 6)])
            XCTAssertEqual(outcome, .refused("That set isn't in the workout you're copying, so nothing was copied."), id)
        }
    }

    /// Decision 3, last bullet — an id named twice (twice in changes, twice in leave-out, or once in each) is an
    /// error, and no plan.
    func testChange_idNamedTwice_isError() throws {
        let s = try makeSource()
        let twiceInChanges = run(s, changes: [AgentWorkoutCopyChange(setID: s.id(1), reps: 6),
                                             AgentWorkoutCopyChange(setID: s.id(1), rir: .set(1))])
        let twiceInLeaveOut = run(s, leaveOut: [s.id(2), s.id(2)])
        let onceInEach = run(s, changes: [AgentWorkoutCopyChange(setID: s.id(3), reps: 12)], leaveOut: [s.id(3)])

        for outcome in [twiceInChanges, twiceInLeaveOut, onceInEach] {
            XCTAssertTrue(F.isError(outcome), "\(outcome)")
            XCTAssertNil(F.planOf(outcome))
        }
    }

    /// Decision 3, last bullet — the id of a NOT COPIED row, changed or left out, is an error, and no plan.
    func testChange_idOfNotCopiedRow_isError() throws {
        let s = try makeSource()
        let gone = F.insertSet(in: s.ctx, s.session, "no_such_exercise", "no_such_exercise", kg: 40, reps: 8, rir: 2,
                               order: 6)
        let refused = F.insertSet(in: s.ctx, s.session, "bench_press", "bench_press|angle=flat", kg: 80, reps: 5,
                                  rir: 1, order: 7)
        try s.ctx.save()

        for id in [gone.id.uuidString, refused.id.uuidString] {
            let changed = run(s, changes: [AgentWorkoutCopyChange(setID: id, reps: 6)])
            let leftOut = run(s, leaveOut: [id])
            for outcome in [changed, leftOut] {
                XCTAssertTrue(F.isError(outcome), "\(outcome)")
                XCTAssertNil(F.planOf(outcome))
            }
        }
    }

    // MARK: - P4 — leaving out

    /// P4a — one named set is LEFT OUT (its position kept) and is not among the rows to save; all others are.
    /// PLANT: a left-out row still saved → RED.
    func testLeaveOut_oneSet_leftOutAndNotSaved() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, leaveOut: [s.id(2)])))

        var expected = sourceRows(s)
        expected[2] = F.leftOut(expected[2])
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rows[2].state, .leftOut)
        XCTAssertEqual(plan.rows[2].position, 3)
        XCTAssertNil(plan.rows[2].old)
        XCTAssertEqual(plan.rowsToSave, [expected[0], expected[1], expected[3], expected[4], expected[5]])
    }

    /// P4b — sets of two variations left out together.
    func testLeaveOut_setsOfTwoVariations() throws {
        let s = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(s, leaveOut: [s.id(4), s.id(1)])))

        var expected = sourceRows(s)
        expected[1] = F.leftOut(expected[1])
        expected[4] = F.leftOut(expected[4])
        XCTAssertEqual(plan.rows, expected)
        XCTAssertEqual(plan.rowsToSave, [expected[0], expected[2], expected[3], expected[5]])
    }

    /// P4c — every set left out refuses the plan.
    func testLeaveOut_everySet_refusedWithNothingLeftLine() throws {
        let s = try makeSource()
        let outcome = run(s, leaveOut: (0..<6).map { s.id($0) })

        XCTAssertEqual(outcome, .refused("Nothing would be left to copy."))
        XCTAssertNil(F.planOf(outcome))
    }

    /// P4d — the same refusal when the only sets not left out are NOT COPIED.
    func testLeaveOut_onlyNotCopiedRemain_refusedWithNothingLeftLine() throws {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx)
        F.insertSet(in: ctx, session, "no_such_exercise", "no_such_exercise", kg: 40, reps: 8, rir: 2, order: 2)
        let copyable = F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 0)
        F.insertSet(in: ctx, session, "bench_press", "bench_press|angle=flat", kg: 80, reps: 5, rir: 1, order: 1)
        try ctx.save()

        let outcome = F.run(session, in: ctx, AgentWorkoutCopyRequest(leaveOut: [copyable.id.uuidString],
                                                                     duration: .minutes(65), note: .noNote))

        XCTAssertEqual(outcome, .refused("Nothing would be left to copy."))
        XCTAssertNil(F.planOf(outcome))
    }

    /// P4e — a leave-out id the source does not have.
    func testLeaveOut_unknownSetId_refusedWithNotInWorkoutLine() throws {
        let s = try makeSource()
        for id in [UUID().uuidString, "set-1"] {
            let outcome = run(s, leaveOut: [id])
            XCTAssertEqual(outcome, .refused("That set isn't in the workout you're copying, so nothing was copied."), id)
        }
    }
}
