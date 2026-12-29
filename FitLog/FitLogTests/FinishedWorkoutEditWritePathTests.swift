import XCTest
import SwiftData
@testable import FitLog

/// HI9 (docs/features/history.md) — an edit never moves a finished workout in time. The write path (properties P1, P3
/// and P4 of "history-edit-finished-workout"):
/// - P1: `WriteCommandExecutor.updateSet` on a FINISHED workout's set stores the seven field values and leaves the
///   set's `loggedAt` and the session's times as they were, with no notifier call; on an ACTIVE workout it still stamps
///   both with the time of the write and reschedules the stale-workout alert.
/// - P3: `logSet` of a set built by `FinishedWorkoutEdit.addedSet` into a finished workout stores it and leaves the
///   session's times and status as they were, with no notifier call; into an active workout it still stamps
///   `lastInteractionAt` and reschedules.
/// - P4: a correction counts on the workout's own day — `WorkoutRepository.totalVolume(range:)` over a past range that
///   covers the workout's day includes the edited and the added set; over today it includes neither.
/// Each test runs on a fresh IN-MEMORY store; "the store" is read through a fresh `ModelContext` on the same container,
/// which sees saved data only. The fixture's dates are whole seconds, relative to the real today, so a value read back
/// compares exactly. Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class FinishedWorkoutEditWritePathTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    /// Records each notifier call.
    final class RecordingNotifier: WorkoutNotifying {
        enum Call: Equatable { case requestPermission, scheduleStale, cancelStale, cancelRestDone }
        private(set) var calls: [Call] = []
        func requestPermission() { calls.append(.requestPermission) }
        func scheduleStaleWorkoutAlert() { calls.append(.scheduleStale) }
        func cancelStaleWorkoutAlert() { calls.append(.cancelStale) }
        func cancelRestDoneAlert() { calls.append(.cancelRestDone) }
    }

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let dayKey = "2026-11-24"

    private struct Fixture {
        let ctx: ModelContext
        let session: WorkoutSession
        let f1: WorkoutSet, f2: WorkoutSet, i1: WorkoutSet, i2: WorkoutSet
        let todayStart: Date
        let day: Date
        func at(_ hour: Int, _ minute: Int) -> Date { day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60)) }
    }

    /// A fresh in-memory store holding a bench workout five days ago — started 10:00, last touched 10:55, finished
    /// 11:00 (`status` "finished"; "active" → no `finishedAt`) — with flat sets F1 (orderIndex 1, 10:05, 60 × 5, RIR 2)
    /// and F2 (3, 10:15, 62.5 × 5, RIR 1) and incline sets I1 (2, 10:10, 40 × 10) and I2 (7, 10:25, 42.5 × 8), all
    /// external working sets, saved.
    /// `storedDayOfMoments`: the session's stored day is the local day of its start (`DateFormatter.localDayKey`)
    /// rather than the fixed `dayKey` — for a test that reads the workout by its day through a range.
    private func fixture(status: String = "finished", storedDayOfMoments: Bool = false) throws -> Fixture {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let todayStart = Calendar.current.startOfDay(for: Date())
        let day = todayStart.addingTimeInterval(-5 * 86_400)
        func at(_ hour: Int, _ minute: Int) -> Date { day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60)) }
        let storedDay = storedDayOfMoments ? DateFormatter.localDayKey(from: at(10, 0)) : dayKey
        let session = WorkoutSession(startedAt: at(10, 0), finishedAt: status == "finished" ? at(11, 0) : nil,
                                     dayKey: storedDay, status: status, lastInteractionAt: at(10, 55))
        ctx.insert(session)
        func makeSet(_ key: String, _ attributes: [String: String], order: Int, at time: Date, kg: Double, reps: Int,
                     rir: Int?) -> WorkoutSet {
            let s = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: key,
                               attributes: attributes, externalLoadKg: kg, reps: reps, rir: rir, orderIndex: order,
                               setKind: "working", loggedAt: time, loadMode: "external")
            ctx.insert(s)
            return s
        }
        let flatAttributes = ["angle": "Flat", "equipment": "Barbell"]
        let inclineAttributes = ["angle": "Incline", "equipment": "Barbell"]
        let f1 = makeSet(flat, flatAttributes, order: 1, at: at(10, 5), kg: 60, reps: 5, rir: 2)
        let f2 = makeSet(flat, flatAttributes, order: 3, at: at(10, 15), kg: 62.5, reps: 5, rir: 1)
        let i1 = makeSet(incline, inclineAttributes, order: 2, at: at(10, 10), kg: 40, reps: 10, rir: nil)
        let i2 = makeSet(incline, inclineAttributes, order: 7, at: at(10, 25), kg: 42.5, reps: 8, rir: nil)
        try ctx.save()
        return Fixture(ctx: ctx, session: session, f1: f1, f2: f2, i1: i1, i2: i2, todayStart: todayStart, day: day)
    }

    /// A context that sees only what is saved.
    private func store(_ ctx: ModelContext) -> ModelContext { ModelContext(ctx.container) }

    private func fetchSet(_ id: UUID, _ ctx: ModelContext) throws -> WorkoutSet? {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == id })).first
    }

    private func fetchSession(_ id: UUID, _ ctx: ModelContext) throws -> WorkoutSession? {
        try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })).first
    }

    private func sessionSets(_ sid: UUID, _ ctx: ModelContext) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid }))
    }

    /// The edit of F1: external, 62.5 kg, 8 reps, warm-up, RIR 0.
    private func editF1(_ fx: Fixture, _ notifier: WorkoutNotifying) throws {
        try WriteCommandExecutor(context: fx.ctx, notifier: notifier).updateSet(
            fx.f1, loadMode: "external", externalLoadKg: 62.5, stackPosition: nil, bandLabel: nil, reps: 8,
            setKind: "warmup", rir: 0, in: fx.session, origin: .userUI)
    }

    /// A flat set added through the builder: 50 kg × 6, working, no RIR, from the session's sets fetched from the
    /// context, logged with `logSet`. Returns it.
    @discardableResult
    private func addFlatSet(_ fx: Fixture, _ notifier: WorkoutNotifying) throws -> WorkoutSet {
        let set = try XCTUnwrap(FinishedWorkoutEdit.addedSet(
            variationKey: flat, in: try sessionSets(fx.session.id, fx.ctx), loadMode: "external", externalLoadKg: 50,
            stackPosition: nil, bandLabel: nil, reps: 6, setKind: "working", rir: nil))
        try WriteCommandExecutor(context: fx.ctx, notifier: notifier).logSet(set, in: fx.session, origin: .userUI)
        return set
    }

    /// The session's times, day key and status are exactly the fixture's — in memory and read back.
    private func assertSessionUnchanged(_ fx: Fixture, file: StaticString = #filePath, line: UInt = #line) throws {
        let fresh = try XCTUnwrap(try fetchSession(fx.session.id, store(fx.ctx)), file: file, line: line)
        for (s, whereRead) in [(fx.session, "in memory"), (fresh, "read back")] {
            XCTAssertEqual(s.lastInteractionAt, fx.at(10, 55), "lastInteractionAt \(whereRead)", file: file, line: line)
            XCTAssertEqual(s.startedAt, fx.at(10, 0), "startedAt \(whereRead)", file: file, line: line)
            XCTAssertEqual(s.finishedAt, fx.at(11, 0), "finishedAt \(whereRead)", file: file, line: line)
            XCTAssertEqual(s.dayKey, dayKey, "dayKey \(whereRead)", file: file, line: line)
            XCTAssertEqual(s.status, "finished", "status \(whereRead)", file: file, line: line)
        }
    }

    // MARK: - P1 — an edit of a finished workout

    /// PLANT: skip one of the seven assignments for a finished session → RED.
    func testUpdateSet_finished_storesTheSevenValues_orderAndVariationUnchanged() throws {
        let fx = try fixture(); let n = RecordingNotifier()
        try editF1(fx, n)
        let fresh = try XCTUnwrap(try fetchSet(fx.f1.id, store(fx.ctx)))
        XCTAssertEqual(fresh.loadMode, "external")
        XCTAssertEqual(try XCTUnwrap(fresh.externalLoadKg), 62.5, accuracy: 0.0001)
        XCTAssertNil(fresh.stackPosition)
        XCTAssertNil(fresh.bandLabel)
        XCTAssertEqual(fresh.reps, 8)
        XCTAssertEqual(fresh.setKind, "warmup")
        XCTAssertEqual(fresh.rir, 0)
        XCTAssertEqual(fresh.orderIndex, 1)
        XCTAssertEqual(fresh.variationKey, flat)
        XCTAssertEqual(n.calls, [], "no notifier call for a finished workout")
    }

    /// PLANT: stamp `set.loggedAt = Date()` whatever the session's status → RED.
    func testUpdateSet_finished_keepsTheSetsLoggedAt() throws {
        let fx = try fixture()
        try editF1(fx, RecordingNotifier())
        XCTAssertEqual(fx.f1.loggedAt, fx.at(10, 5), "in memory")
        XCTAssertEqual(try XCTUnwrap(try fetchSet(fx.f1.id, store(fx.ctx))).loggedAt, fx.at(10, 5), "read back")
    }

    /// PLANT: stamp `session.lastInteractionAt = Date()` whatever the session's status → RED.
    func testUpdateSet_finished_keepsTheSessionsTimes() throws {
        let fx = try fixture(); let n = RecordingNotifier()
        try editF1(fx, n)
        try assertSessionUnchanged(fx)
        XCTAssertEqual(n.calls, [])
    }

    /// The logger's and Coach's edit of an ACTIVE workout is unchanged. PLANT: stop stamping for every session → RED.
    func testUpdateSet_active_stampsLoggedAtAndInteraction_andReschedules() throws {
        let fx = try fixture(status: "active"); let n = RecordingNotifier()
        let t0 = Date()
        try editF1(fx, n)
        let t1 = Date()
        XCTAssertTrue((t0...t1).contains(fx.f1.loggedAt), "the set's loggedAt is the time of the write")
        XCTAssertTrue((t0...t1).contains(fx.session.lastInteractionAt), "the session's interaction time too")
        XCTAssertEqual(fx.f1.reps, 8)
        XCTAssertEqual(n.calls, [.scheduleStale])
    }

    // MARK: - P3 — a set added to a finished workout

    /// PLANT: build the set with `loggedAt` now, or number it from its own variation → RED.
    func testLogSet_finished_storesTheAddedSet_inItsWorkoutsTime() throws {
        let fx = try fixture()
        let added = try addFlatSet(fx, RecordingNotifier())
        let readBack = store(fx.ctx)
        XCTAssertEqual(try sessionSets(fx.session.id, readBack).count, 5)
        let fresh = try XCTUnwrap(try fetchSet(added.id, readBack))
        XCTAssertEqual(fresh.orderIndex, 8)
        XCTAssertEqual(fresh.loggedAt, fx.at(10, 15), "F2's loggedAt")
        XCTAssertEqual(fresh.variationKey, flat)
        XCTAssertEqual(try XCTUnwrap(fresh.externalLoadKg), 50, accuracy: 0.0001)
        XCTAssertEqual(fresh.reps, 6)
        XCTAssertNil(fresh.rir)
    }

    /// PLANT: stamp `session.lastInteractionAt = Date()` in `logSet` whatever the session's status → RED.
    func testLogSet_finished_keepsTheSessionsTimes_noNotifierCall() throws {
        let fx = try fixture(); let n = RecordingNotifier()
        try addFlatSet(fx, n)
        try assertSessionUnchanged(fx)
        XCTAssertEqual(n.calls, [])
    }

    /// The logger's and Coach's log into an ACTIVE workout is unchanged. PLANT: stop stamping for every session → RED.
    func testLogSet_active_stampsTheInteraction_andReschedules() throws {
        let fx = try fixture(status: "active"); let n = RecordingNotifier()
        let set = WorkoutSet(sessionID: fx.session.id, exerciseID: "bench_press", variationKey: flat,
                             attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 50, reps: 6,
                             orderIndex: 8, setKind: "working", loadMode: "external")
        let t0 = Date()
        try WriteCommandExecutor(context: fx.ctx, notifier: n).logSet(set, in: fx.session, origin: .userUI)
        let t1 = Date()
        XCTAssertTrue((t0...t1).contains(fx.session.lastInteractionAt), "the session's interaction time is stamped")
        XCTAssertEqual(n.calls, [.scheduleStale])
    }

    // MARK: - P4 — a correction counts on the workout's own day

    /// The edited and the added set count in a past range covering the workout's day and never in today's.
    /// PLANT: stamp the edited set's `loggedAt`, or build the added set with `loggedAt` now → RED (past short, today > 0).
    func testCorrection_countsOnTheWorkoutsDay_neverToday() throws {
        // The workout's stored day is the day of its moments, five days ago — a range takes it by that day.
        let fx = try fixture(storedDayOfMoments: true)
        let repo = WorkoutRepository(context: fx.ctx)
        let pastRange = DateInterval(start: fx.day, end: fx.todayStart.addingTimeInterval(-1))
        let todayRange = DateInterval(start: fx.todayStart, duration: 86_400)
        XCTAssertEqual(try repo.totalVolume(range: pastRange).volumeKg, 1352.5, accuracy: 0.001, "baseline, past")
        XCTAssertEqual(try repo.totalVolume(range: todayRange).volumeKg, 0, accuracy: 0.001, "baseline, today")

        // F1 → 62.5 × 8, still a working set (the total counts working sets only).
        try WriteCommandExecutor(context: fx.ctx, notifier: RecordingNotifier()).updateSet(
            fx.f1, loadMode: "external", externalLoadKg: 62.5, stackPosition: nil, bandLabel: nil, reps: 8,
            setKind: "working", rir: 0, in: fx.session, origin: .userUI)
        XCTAssertEqual(try repo.totalVolume(range: pastRange).volumeKg, 1552.5, accuracy: 0.001, "edited, past")
        XCTAssertEqual(try repo.totalVolume(range: todayRange).volumeKg, 0, accuracy: 0.001, "edited, today")

        try addFlatSet(fx, RecordingNotifier())
        XCTAssertEqual(try repo.totalVolume(range: pastRange).volumeKg, 1852.5, accuracy: 0.001, "added, past")
        XCTAssertEqual(try repo.totalVolume(range: todayRange).volumeKg, 0, accuracy: 0.001, "added, today")
        XCTAssertEqual(try repo.totalVolume().volumeKg, 1852.5, accuracy: 0.001, "all time")
    }
}
