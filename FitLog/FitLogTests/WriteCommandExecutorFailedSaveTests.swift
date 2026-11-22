import XCTest
import SwiftData
@testable import FitLog

/// A FAILED SET WRITE IS UNDONE (docs/features/agent-layer.md, "Write tools and the command layer"): when the save of
/// `WriteCommandExecutor.logSet`, `updateSet` or `deleteSet` throws, the executor undoes that write's own change — the
/// new set taken back out, the edited set's values put back, the deleted set kept — and nothing else, so no later save
/// stores what the user was told did not save, and every other pending change of the context survives. The failing save
/// is the executor's injectable `saveSetWrite` (a real SwiftData save error can't be forced). Each test runs on a fresh
/// IN-MEMORY store; "the store" is read through a fresh `ModelContext` on the same container, which sees saved data only.
/// `testLogSet_saveFailsAfterPendingChangesProcessed_takesTheSetBackOut_andARetryStoresItOnce` and
/// `testDeleteSet_saveFailsAfterPendingChangesProcessed_keepsTheSet` use a failing save that first makes the context
/// process its pending changes (`processPendingChanges()`) before it throws.
@MainActor
final class WriteCommandExecutorFailedSaveTests: XCTestCase {

    private struct InjectedFault: Error {}

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    /// Whole-second dates, so a value read back from the store compares exactly.
    private let storedLoggedAt = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let storedInteraction = Date(timeIntervalSinceReferenceDate: 800_000_100)
    private let pendingInteraction = Date(timeIntervalSinceReferenceDate: 810_000_000)

    // MARK: - Fixture

    /// A fresh in-memory store holding one ACTIVE session, saved, its interaction time `storedInteraction`.
    private func freshStore() throws -> (ModelContext, WorkoutSession) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)
        let session = WorkoutSession(dayKey: "2026-11-22", lastInteractionAt: storedInteraction)
        ctx.insert(session)
        try ctx.save()
        return (ctx, session)
    }

    /// An executor whose set-write save always throws `InjectedFault`; the default notifier.
    private func failing(_ ctx: ModelContext) -> WriteCommandExecutor {
        WriteCommandExecutor(context: ctx, saveSetWrite: { throw InjectedFault() })
    }

    /// An executor whose set-write save first makes `ctx` process its pending changes, then throws `InjectedFault`;
    /// the default notifier.
    private func failingAfterProcessing(_ ctx: ModelContext) -> WriteCommandExecutor {
        WriteCommandExecutor(context: ctx, saveSetWrite: {
            ctx.processPendingChanges()
            throw InjectedFault()
        })
    }

    /// A bench set of `session` — not inserted.
    private func benchSet(_ session: WorkoutSession, kg: Double = 80, reps: Int = 5, rir: Int? = 2,
                          orderIndex: Int = 1) -> WorkoutSet {
        WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: benchKey,
                   attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: kg, reps: reps, rir: rir,
                   orderIndex: orderIndex, setKind: "working", loggedAt: storedLoggedAt,
                   loadMode: LoadMode.external.rawValue)
    }

    /// Inserts and saves a bench set of `session`.
    @discardableResult
    private func storedSet(_ ctx: ModelContext, _ session: WorkoutSession, kg: Double = 80, reps: Int = 5,
                           orderIndex: Int = 1) throws -> WorkoutSet {
        let set = benchSet(session, kg: kg, reps: reps, orderIndex: orderIndex)
        ctx.insert(set)
        try ctx.save()
        return set
    }

    /// A context that sees only what is saved.
    private func store(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func allSets(_ ctx: ModelContext) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(sortBy: [SortDescriptor(\.orderIndex)]))
    }

    private func fetchSet(_ id: UUID, _ ctx: ModelContext) throws -> WorkoutSet? {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == id })).first
    }

    private func fetchSession(_ id: UUID, _ ctx: ModelContext) throws -> WorkoutSession? {
        try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })).first
    }

    private func assertInjected(_ error: Error, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(error is InjectedFault, "the save's own error is rethrown — got \(error)", file: file, line: line)
    }

    /// Three changes made and NOT saved: another stored set's reps (5 → 12), the session's note, and the session's
    /// interaction time (→ `pendingInteraction`).
    private func makePendingChanges(other: WorkoutSet, session: WorkoutSession) {
        other.reps = 12
        session.note = "pending note"
        session.lastInteractionAt = pendingInteraction
    }

    /// The three pending changes still hold in `ctx`'s memory.
    private func assertPendingChangesHold(other: WorkoutSet, session: WorkoutSession, _ when: String,
                                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(other.reps, 12, "the other set's pending reps \(when)", file: file, line: line)
        XCTAssertEqual(session.note, "pending note", "the session's pending note \(when)", file: file, line: line)
        XCTAssertEqual(session.lastInteractionAt, pendingInteraction,
                       "the session's interaction time is the pending one — not the stored one, not now — \(when)",
                       file: file, line: line)
    }

    /// After `ctx.save()`, the store holds the three pending values.
    private func assertPendingChangesStored(_ ctx: ModelContext, otherID: UUID, sessionID: UUID,
                                            file: StaticString = #filePath, line: UInt = #line) throws {
        let fresh = store(ctx)
        let other = try XCTUnwrap(try fetchSet(otherID, fresh), "the other set is stored", file: file, line: line)
        XCTAssertEqual(other.reps, 12, "the other set's reps were stored", file: file, line: line)
        let session = try XCTUnwrap(try fetchSession(sessionID, fresh), "the session is stored", file: file, line: line)
        XCTAssertEqual(session.note, "pending note", "the session's note was stored", file: file, line: line)
        XCTAssertEqual(session.lastInteractionAt, pendingInteraction, "the session's interaction time was stored",
                       file: file, line: line)
    }

    // MARK: - P4 — a failed log stores nothing; a retry stores the set once

    func testLogSet_saveFails_takesTheSetBackOut_andARetryStoresItOnce() throws {
        let (ctx, session) = try freshStore()
        let set = benchSet(session, kg: 81.6, reps: 8, rir: nil)

        XCTAssertThrowsError(try failing(ctx).logSet(set, in: session, origin: .userUI)) { assertInjected($0) }

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "the acting context holds no set")
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 0, "the store holds no set")

        // A later save of another change does not store the failed set.
        session.note = "after the failure"
        try ctx.save()
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 0,
                       "a later save stores no set")
        XCTAssertEqual(try fetchSession(session.id, store(ctx))?.note, "after the failure", "the later change was stored")

        // The retry — a new set with the same figures, a normal executor — stores exactly one.
        let retry = benchSet(session, kg: 81.6, reps: 8, rir: nil)
        try WriteCommandExecutor(context: ctx).logSet(retry, in: session, origin: .userUI)

        let stored = try allSets(store(ctx))
        XCTAssertEqual(stored.count, 1, "the retry stores the set ONCE")
        let only = try XCTUnwrap(stored.first)
        XCTAssertEqual(only.id, retry.id)
        XCTAssertEqual(only.exerciseID, "bench_press")
        XCTAssertEqual(only.variationKey, benchKey)
        XCTAssertEqual(only.externalLoadKg, 81.6)
        XCTAssertEqual(only.reps, 8)
        XCTAssertNil(only.rir)
        XCTAssertEqual(only.setKind, "working")
    }

    // MARK: - P5 — a failed edit puts the stored values back

    func testUpdateSet_saveFails_putsTheStoredValuesBack() throws {
        let (ctx, session) = try freshStore()
        let set = try storedSet(ctx, session)   // external · 80 kg · no stack · no band · 5 reps · working · RIR 2

        XCTAssertThrowsError(try failing(ctx).updateSet(
            set, loadMode: LoadMode.stack.rawValue, externalLoadKg: 90, stackPosition: 7, bandLabel: "Green",
            reps: 9, setKind: "warmup", rir: nil, in: session, origin: .userUI)) { assertInjected($0) }

        XCTAssertEqual(set.loadMode, LoadMode.external.rawValue, "loadMode put back in memory")
        XCTAssertEqual(set.externalLoadKg, 80, "externalLoadKg put back in memory")
        XCTAssertNil(set.stackPosition, "stackPosition put back in memory")
        XCTAssertNil(set.bandLabel, "bandLabel put back in memory")
        XCTAssertEqual(set.reps, 5, "reps put back in memory")
        XCTAssertEqual(set.setKind, "working", "setKind put back in memory")
        XCTAssertEqual(set.rir, 2, "rir put back in memory")
        XCTAssertEqual(set.loggedAt, storedLoggedAt, "loggedAt put back in memory")

        // A later save of another change stores none of the failed edit.
        session.note = "after the failure"
        try ctx.save()
        let fresh = try XCTUnwrap(try fetchSet(set.id, store(ctx)), "the set is stored")
        XCTAssertEqual(fresh.loadMode, LoadMode.external.rawValue, "the stored loadMode")
        XCTAssertEqual(fresh.externalLoadKg, 80, "the stored externalLoadKg")
        XCTAssertNil(fresh.stackPosition, "the stored stackPosition")
        XCTAssertNil(fresh.bandLabel, "the stored bandLabel")
        XCTAssertEqual(fresh.reps, 5, "the stored reps")
        XCTAssertEqual(fresh.setKind, "working", "the stored setKind")
        XCTAssertEqual(fresh.rir, 2, "the stored rir")
        XCTAssertEqual(fresh.loggedAt, storedLoggedAt, "the stored loggedAt")
    }

    // MARK: - P6 — a failed delete keeps the set

    func testDeleteSet_saveFails_keepsTheSet() throws {
        let (ctx, session) = try freshStore()
        let set = try storedSet(ctx, session, kg: 100, reps: 3)
        let id = set.id

        XCTAssertThrowsError(try failing(ctx).deleteSet(set, origin: .userUI)) { assertInjected($0) }

        XCTAssertNotNil(try fetchSet(id, ctx), "the acting context still holds the set")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "the acting context holds one set")

        // A later save of another change does not delete it.
        session.note = "after the failure"
        try ctx.save()
        let stored = try allSets(store(ctx))
        XCTAssertEqual(stored.count, 1, "the store still holds the one set")
        let fresh = try XCTUnwrap(stored.first)
        XCTAssertEqual(fresh.id, id, "the same set")
        XCTAssertEqual(fresh.externalLoadKg, 100, "its load")
        XCTAssertEqual(fresh.reps, 3, "its reps")
        XCTAssertEqual(fresh.rir, 2, "its RIR")
        XCTAssertEqual(fresh.setKind, "working", "its kind")
    }

    // MARK: - P7 — only the failed change is undone

    func testLogSet_saveFails_keepsOtherPendingChanges() throws {
        let (ctx, session) = try freshStore()
        let other = try storedSet(ctx, session, orderIndex: 1)
        makePendingChanges(other: other, session: session)
        let newSet = benchSet(session, kg: 60, reps: 10, orderIndex: 2)
        let newID = newSet.id

        XCTAssertThrowsError(try failing(ctx).logSet(newSet, in: session, origin: .userUI)) { assertInjected($0) }

        assertPendingChangesHold(other: other, session: session, "after the failed log")
        XCTAssertNil(try fetchSet(newID, ctx), "the failed log's set was taken back out")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "only the other set remains")

        try ctx.save()
        try assertPendingChangesStored(ctx, otherID: other.id, sessionID: session.id)
        XCTAssertNil(try fetchSet(newID, store(ctx)), "the failed log's set was not stored")
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 1, "the store holds the other set only")
    }

    func testUpdateSet_saveFails_keepsOtherPendingChanges() throws {
        let (ctx, session) = try freshStore()
        let target = try storedSet(ctx, session, kg: 80, reps: 5, orderIndex: 1)
        let other = try storedSet(ctx, session, kg: 70, reps: 5, orderIndex: 2)
        makePendingChanges(other: other, session: session)

        XCTAssertThrowsError(try failing(ctx).updateSet(
            target, loadMode: LoadMode.external.rawValue, externalLoadKg: 85, stackPosition: nil, bandLabel: nil,
            reps: 6, setKind: "warmup", rir: 0, in: session, origin: .userUI)) { assertInjected($0) }

        assertPendingChangesHold(other: other, session: session, "after the failed edit")
        XCTAssertEqual(target.externalLoadKg, 80, "the failed edit's load was put back")
        XCTAssertEqual(target.reps, 5, "the failed edit's reps were put back")
        XCTAssertEqual(target.setKind, "working", "the failed edit's kind was put back")
        XCTAssertEqual(target.rir, 2, "the failed edit's RIR was put back")
        XCTAssertEqual(target.loggedAt, storedLoggedAt, "the failed edit's loggedAt was put back")

        try ctx.save()
        try assertPendingChangesStored(ctx, otherID: other.id, sessionID: session.id)
        let fresh = try XCTUnwrap(try fetchSet(target.id, store(ctx)), "the edited set is stored")
        XCTAssertEqual(fresh.externalLoadKg, 80, "the store keeps the old load")
        XCTAssertEqual(fresh.reps, 5, "the store keeps the old reps")
        XCTAssertEqual(fresh.setKind, "working", "the store keeps the old kind")
        XCTAssertEqual(fresh.rir, 2, "the store keeps the old RIR")
        XCTAssertEqual(fresh.loggedAt, storedLoggedAt, "the store keeps the old loggedAt")
    }

    func testDeleteSet_saveFails_keepsOtherPendingChanges() throws {
        let (ctx, session) = try freshStore()
        let target = try storedSet(ctx, session, kg: 80, reps: 5, orderIndex: 1)
        let other = try storedSet(ctx, session, kg: 70, reps: 5, orderIndex: 2)
        let targetID = target.id
        makePendingChanges(other: other, session: session)

        XCTAssertThrowsError(try failing(ctx).deleteSet(target, origin: .userUI)) { assertInjected($0) }

        assertPendingChangesHold(other: other, session: session, "after the failed delete")
        XCTAssertNotNil(try fetchSet(targetID, ctx), "the failed delete's set is kept")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 2, "both sets remain")

        try ctx.save()
        try assertPendingChangesStored(ctx, otherID: other.id, sessionID: session.id)
        XCTAssertNotNil(try fetchSet(targetID, store(ctx)), "the store still holds the failed delete's set")
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 2, "the store holds both sets")
    }

    // MARK: - P11 — Coach's confirms get the same undo

    func testCoachLogSet_saveFails_storesNothing_alsoAfterALaterSave() throws {
        let (ctx, session) = try freshStore()
        let args = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press", variationKey: benchKey,
                              reps: 5, rir: nil, setKind: "working", loadKg: 60)

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmLogSet(args, context: ctx, executor: failing(ctx))) {
            assertInjected($0)
        }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "the acting context holds no set")

        session.note = "after the failure"
        try ctx.save()
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 0, "a later save stores no set")

        try ConfirmedAgentWrite.confirmLogSet(args, context: ctx, executor: WriteCommandExecutor(context: ctx))
        let stored = try allSets(store(ctx))
        XCTAssertEqual(stored.count, 1, "the second confirm stores exactly one set")
        XCTAssertEqual(stored.first?.externalLoadKg, 60)
        XCTAssertEqual(stored.first?.reps, 5)
    }

    func testCoachDeleteSet_saveFails_leavesTheSetStored() throws {
        let (ctx, session) = try freshStore()
        let set = try storedSet(ctx, session)
        let id = set.id

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmSetDelete(
            SetTargetArgs(setID: id.uuidString), context: ctx, executor: failing(ctx))) { assertInjected($0) }
        XCTAssertNotNil(try fetchSet(id, ctx), "the acting context still holds the set")

        session.note = "after the failure"
        try ctx.save()
        XCTAssertNotNil(try fetchSet(id, store(ctx)), "a later save does not delete the set")
    }

    // MARK: - P4 and P6 — the undo after the context processed its pending changes

    func testLogSet_saveFailsAfterPendingChangesProcessed_takesTheSetBackOut_andARetryStoresItOnce() throws {
        let (ctx, session) = try freshStore()
        let set = benchSet(session, kg: 81.6, reps: 8, rir: nil)

        XCTAssertThrowsError(try failingAfterProcessing(ctx).logSet(set, in: session, origin: .userUI)) {
            assertInjected($0)
        }

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "the acting context holds no set")
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 0, "the store holds no set")

        // A later save of another change does not store the failed set.
        session.note = "after the failure"
        try ctx.save()
        XCTAssertEqual(try store(ctx).fetchCount(FetchDescriptor<WorkoutSet>()), 0,
                       "a later save stores no set")
        XCTAssertEqual(try fetchSession(session.id, store(ctx))?.note, "after the failure", "the later change was stored")

        // The retry — a new set with the same figures, a normal executor — stores exactly one.
        let retry = benchSet(session, kg: 81.6, reps: 8, rir: nil)
        try WriteCommandExecutor(context: ctx).logSet(retry, in: session, origin: .userUI)

        let stored = try allSets(store(ctx))
        XCTAssertEqual(stored.count, 1, "the retry stores the set ONCE")
        let only = try XCTUnwrap(stored.first)
        XCTAssertEqual(only.id, retry.id)
        XCTAssertEqual(only.exerciseID, "bench_press")
        XCTAssertEqual(only.variationKey, benchKey)
        XCTAssertEqual(only.externalLoadKg, 81.6)
        XCTAssertEqual(only.reps, 8)
        XCTAssertNil(only.rir)
        XCTAssertEqual(only.setKind, "working")
    }

    func testDeleteSet_saveFailsAfterPendingChangesProcessed_keepsTheSet() throws {
        let (ctx, session) = try freshStore()
        let set = try storedSet(ctx, session, kg: 100, reps: 3)
        let id = set.id

        XCTAssertThrowsError(try failingAfterProcessing(ctx).deleteSet(set, origin: .userUI)) { assertInjected($0) }

        XCTAssertNotNil(try fetchSet(id, ctx), "the acting context still holds the set")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "the acting context holds one set")

        // A later save of another change does not delete it.
        session.note = "after the failure"
        try ctx.save()
        let stored = try allSets(store(ctx))
        XCTAssertEqual(stored.count, 1, "the store still holds the one set")
        let fresh = try XCTUnwrap(stored.first)
        XCTAssertEqual(fresh.id, id, "the same set")
        XCTAssertEqual(fresh.externalLoadKg, 100, "its load")
        XCTAssertEqual(fresh.reps, 3, "its reps")
        XCTAssertEqual(fresh.rir, 2, "its RIR")
        XCTAssertEqual(fresh.setKind, "working", "its kind")
    }
}
