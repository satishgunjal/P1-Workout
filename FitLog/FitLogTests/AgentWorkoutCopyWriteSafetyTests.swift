import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 3 — ALL OR NOTHING, THE GATE AND THE NOTIFIER (P15, P16) of
/// `WriteCommandExecutor.copyWorkout`. A finished source of three sets is seeded with the model initializers in a fresh
/// in-memory store and saved; the plan comes from `AgentWorkoutCopyPlanner`, the objects from
/// `AgentWorkoutCopyBuilder.build`. A failed save is the executor's injectable `saveCopyWrite` (a real SwiftData save
/// error can't be forced). "The store" is read through a fresh `ModelContext` on the same container, which sees saved
/// data only. Every date is a whole second.
@MainActor
final class AgentWorkoutCopyWriteSafetyTests: XCTestCase {

    private struct InjectedFault: Error, Equatable { let id = UUID() }
    private struct PlanMissing: Error {}

    /// The number of workouts and of sets in a context.
    private struct Counts: Equatable {
        let sessions: Int
        let sets: Int
    }

    /// The source's start: 2026-12-21 18:00 UTC.
    private let sourceStart = Date(timeIntervalSince1970: 1_797_876_000)
    /// The moment of the copy: 2026-12-27 18:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_798_394_400)

    // MARK: - Fixture

    /// A fresh in-memory store holding one finished source workout of three sets, saved, and the plan of its copy
    /// (every set copied, 65 minutes, no note).
    private func seeded() throws -> (ModelContext, AgentWorkoutCopyPlan) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let end = sourceStart.addingTimeInterval(3959)
        let source = WorkoutSession(startedAt: sourceStart, finishedAt: end, dayKey: "2026-12-21", status: "finished",
                                    lastInteractionAt: end, bodyweightKg: 78)
        ctx.insert(source)
        let rows: [(String, String, Double?, Int, String)] = [
            ("bench_press", "bench_press|angle=incline|equipment=barbell", 70, 8, "external"),
            ("dip", "dip", 20, 5, "added"),
            ("bench_press", "bench_press|angle=flat|equipment=barbell", 80, 5, "external"),
        ]
        for (index, row) in rows.enumerated() {
            ctx.insert(WorkoutSet(sessionID: source.id, exerciseID: row.0, variationKey: row.1, externalLoadKg: row.2,
                                  reps: row.3, rir: 2, orderIndex: index,
                                  loggedAt: sourceStart.addingTimeInterval(Double(60 * (index + 1))), loadMode: row.4))
        }
        try ctx.save()
        let outcome = AgentWorkoutCopyPlanner.plan(
            sourceSessionID: source.id.uuidString,
            request: AgentWorkoutCopyRequest(duration: .minutes(65), note: .noNote), in: ctx)
        guard case .plan(let plan) = outcome else {
            XCTFail("expected a plan, got \(outcome)")
            throw PlanMissing()
        }
        XCTAssertEqual(plan.rowsToSave.count, 3)
        return (ctx, plan)
    }

    /// A context that sees only what is saved.
    private func store(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func counts(_ ctx: ModelContext) throws -> Counts {
        Counts(sessions: try ctx.fetchCount(FetchDescriptor<WorkoutSession>()),
               sets: try ctx.fetchCount(FetchDescriptor<WorkoutSet>()))
    }

    private func assertInjected(_ error: Error, _ fault: InjectedFault,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(error as? InjectedFault, fault, "the save's own error leaves the method — got \(error)",
                       file: file, line: line)
    }

    // MARK: - P15 — all or nothing

    /// P15a — the copy's save throws: that same error leaves the method, and neither the store nor the acting context
    /// holds a workout or a set of the copy. PLANT: the workout or some sets left behind → RED.
    func testFailedSave_rethrows_storesNoWorkoutAndNoSet() throws {
        let (ctx, plan) = try seeded()
        let before = try counts(store(ctx))
        let objects = AgentWorkoutCopyBuilder.build(plan: plan, now: now, in: ctx)
        let fault = InjectedFault()
        let executor = WriteCommandExecutor(context: ctx, notifier: CopySafetyRecordingNotifier(),
                                            saveCopyWrite: { throw fault })

        XCTAssertThrowsError(try executor.copyWorkout(session: objects.session, sets: objects.sets, origin: .userUI)) {
            assertInjected($0, fault)
        }

        XCTAssertEqual(try counts(store(ctx)), before, "the store holds nothing of the copy")
        XCTAssertEqual(try counts(ctx), before, "the acting context holds nothing of the copy")
    }

    /// P15a (harder variant) — the failing save first makes the context process its pending changes, then throws: the
    /// same error leaves the method, and nothing of the copy is stored or held.
    func testFailedSaveAfterPendingChangesProcessed_rethrows_storesNothing() throws {
        let (ctx, plan) = try seeded()
        let before = try counts(store(ctx))
        let objects = AgentWorkoutCopyBuilder.build(plan: plan, now: now, in: ctx)
        let fault = InjectedFault()
        let executor = WriteCommandExecutor(context: ctx, notifier: CopySafetyRecordingNotifier(), saveCopyWrite: {
            ctx.processPendingChanges()
            throw fault
        })

        XCTAssertThrowsError(try executor.copyWorkout(session: objects.session, sets: objects.sets, origin: .userUI)) {
            assertInjected($0, fault)
        }

        XCTAssertEqual(try counts(store(ctx)), before, "the store holds nothing of the copy")
        XCTAssertEqual(try counts(ctx), before, "the acting context holds nothing of the copy")
    }

    /// P15b — after the failed copy, an unrelated weigh-in is inserted and the same context's `save()` succeeds: the
    /// store holds the weigh-in and nothing of the copy. PLANT: a copy whose objects a later save stores → RED.
    func testFailedSave_aLaterSuccessfulSaveOfTheSameContext_storesNothingOfTheCopy() throws {
        let (ctx, plan) = try seeded()
        let before = try counts(store(ctx))
        let objects = AgentWorkoutCopyBuilder.build(plan: plan, now: now, in: ctx)
        let fault = InjectedFault()
        let executor = WriteCommandExecutor(context: ctx, notifier: CopySafetyRecordingNotifier(),
                                            saveCopyWrite: { throw fault })
        XCTAssertThrowsError(try executor.copyWorkout(session: objects.session, sets: objects.sets, origin: .userUI)) {
            assertInjected($0, fault)
        }

        ctx.insert(BodyweightEntry(weightKg: 81, loggedAt: now))
        try ctx.save()

        let fresh = store(ctx)
        XCTAssertEqual(try counts(fresh), before, "the later save stores no workout and no set of the copy")
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<BodyweightEntry>()), 1, "the unrelated change is stored")
        let copyID = objects.session.id
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == copyID })),
                       0, "no workout with the copy's id")
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == copyID })),
                       0, "no set of the copy")
    }

    // MARK: - P16 — the gate and the notifier

    /// P16a — origin `.agent` with no token: throws `WriteGateError.confirmationRequired(.copyWorkout)` before anything
    /// is inserted; the store and the acting context are unchanged, and the notifier is not called. PLANT: a copy that
    /// writes on the `.agent` path without a token → RED.
    func testAgentOriginWithoutToken_throwsConfirmationRequired_storesNothing() throws {
        let (ctx, plan) = try seeded()
        let before = try counts(store(ctx))
        let objects = AgentWorkoutCopyBuilder.build(plan: plan, now: now, in: ctx)
        let notifier = CopySafetyRecordingNotifier()

        XCTAssertThrowsError(try WriteCommandExecutor(context: ctx, notifier: notifier)
            .copyWorkout(session: objects.session, sets: objects.sets, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected WriteGateError.confirmationRequired, got \(error)")
            }
            XCTAssertEqual(command, .copyWorkout)
        }

        XCTAssertEqual(try counts(store(ctx)), before, "the store is unchanged")
        XCTAssertEqual(try counts(ctx), before, "nothing was inserted before the gate refused")
        XCTAssertEqual(notifier.calls, [])
    }

    /// P16b — a successful `.userUI` copy is stored and makes NO notifier call: no permission request, no stale-workout
    /// alert scheduled or cancelled, no rest alert cancelled. PLANT: a copy that schedules the stale-workout alert → RED.
    func testSuccessfulCopy_makesNoNotifierCall() throws {
        let (ctx, plan) = try seeded()
        let before = try counts(store(ctx))
        let objects = AgentWorkoutCopyBuilder.build(plan: plan, now: now, in: ctx)
        let notifier = CopySafetyRecordingNotifier()

        try WriteCommandExecutor(context: ctx, notifier: notifier)
            .copyWorkout(session: objects.session, sets: objects.sets, origin: .userUI)

        XCTAssertEqual(try counts(store(ctx)), Counts(sessions: before.sessions + 1, sets: before.sets + 3),
                       "the copy was stored")
        XCTAssertEqual(notifier.calls, [], "the copy calls no notifier method")
    }

    /// The command — `WriteCommand.copyWorkout` is confirmable and carries no UI redirect.
    func testCommand_copyWorkout_isConfirmable_withNoRedirect() {
        XCTAssertEqual(WriteCommand.copyWorkout.confirmClass, .confirmable)
        XCTAssertNil(WriteCommand.copyWorkout.uiRedirect)
    }
}

/// Records every notifier call, by method name.
private final class CopySafetyRecordingNotifier: WorkoutNotifying {
    private(set) var calls: [String] = []
    func requestPermission() { calls.append("requestPermission") }
    func scheduleStaleWorkoutAlert() { calls.append("scheduleStaleWorkoutAlert") }
    func cancelStaleWorkoutAlert() { calls.append("cancelStaleWorkoutAlert") }
    func cancelRestDoneAlert() { calls.append("cancelRestDoneAlert") }
}
