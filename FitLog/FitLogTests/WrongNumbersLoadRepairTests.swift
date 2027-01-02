import XCTest
import SwiftData
@testable import FitLog

/// Feature "wrong-numbers", slice 4 (P10, P11, P12): the repair of sets of a bodyweight exercise (load kind
/// `externalAdded`) stored without a load, `BodyweightLoadRepair` — which sets it rewrites to 0 kilograms and
/// "bodyweight" and that it touches nothing else; once at the app's start by its key; and after each of the four restore
/// actions of `SettingsBackupActions`, before the report.
///
/// Every result is read through a FRESH `ModelContext` on the same container, which sees saved data only. No
/// custom-exercise provider is registered here: the repair must find a custom exercise in the context it is given. All
/// data is invented.
@MainActor
final class WrongNumbersLoadRepairTests: XCTestCase {

    private var sandbox: TestSandbox!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Fixture

    /// The start-up key, spelled out: a renamed key would repair every phone again.
    private let startUpKey = "didRepairBodyweightLoads_v1"

    /// 2026-12-21 18:00 UTC — whole seconds, as a backup file keeps them.
    private static let start = Date(timeIntervalSince1970: 1_797_876_000)

    /// Every stored field of a set, read from the store.
    private struct StoredSet: Equatable {
        let id: UUID
        let sessionID: UUID
        let exerciseID: String
        let variationKey: String
        let attributes: [String: String]
        var externalLoadKg: Double?
        let reps: Int
        let rir: Int?
        let orderIndex: Int
        let setKind: String
        let loggedAt: Date
        var loadMode: String?
        let stackPosition: Int?
        let bandLabel: String?

        init(_ s: WorkoutSet) {
            id = s.id; sessionID = s.sessionID; exerciseID = s.exerciseID; variationKey = s.variationKey
            attributes = s.attributes; externalLoadKg = s.externalLoadKg; reps = s.reps; rir = s.rir
            orderIndex = s.orderIndex; setKind = s.setKind; loggedAt = s.loggedAt; loadMode = s.loadMode
            stackPosition = s.stackPosition; bandLabel = s.bandLabel
        }

        /// This set as the repair must leave it: 0 kilograms and "bodyweight", every other field its own.
        var repaired: StoredSet {
            var copy = self
            copy.externalLoadKg = 0
            copy.loadMode = "bodyweight"
            return copy
        }
    }

    /// A set put into the store, and whether the repair must rewrite it.
    private struct Placed {
        let label: String
        let id: UUID
        let isFaulty: Bool
    }

    /// The reports a restore action made, with the saved sets at the moment of each.
    @MainActor private final class Reports {
        var calls = 0
        var storedAtReport: [[UUID: StoredSet]] = []
        /// The faulty set as the test's own iCloud restore saved it.
        var savedByICloud: StoredSet?
    }

    @MainActor private final class Counter { var calls = 0 }

    /// A store of its own, the actions on it, and their reports.
    private struct Target {
        let container: ModelContainer
        var actions: SettingsBackupActions
        let reports: Reports
    }

    private struct RepairTestError: Error {}
    private struct ICloudTestError: Error {}

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WrongNumbersLoadRepairTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private static func makeSession(finished: Bool) -> WorkoutSession {
        finished
            ? WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600), dayKey: "2026-12-21",
                             status: "finished", lastInteractionAt: start.addingTimeInterval(3600))
            : WorkoutSession(startedAt: start.addingTimeInterval(86_400), dayKey: "2026-12-22", status: "active",
                             lastInteractionAt: start.addingTimeInterval(86_400 + 1200))
    }

    /// A set with its own order, reps and past time, each from `order`.
    private static func makeSet(_ session: WorkoutSession, _ exerciseID: String, kg: Double? = nil, mode: String?,
                                order: Int, stackPosition: Int? = nil, bandLabel: String? = nil) -> WorkoutSet {
        let variation: (key: String, attributes: [String: String])
        switch exerciseID {
        case "pull_up":
            variation = ("pull_up|grip_direction=overhand|grip_width=wide",
                         ["grip_direction": "Overhand", "grip_width": "Wide"])
        case "bench_press":
            variation = ("bench_press|angle=flat|equipment=barbell", ["angle": "Flat", "equipment": "Barbell"])
        default:
            variation = (exerciseID, [:])
        }
        return WorkoutSet(sessionID: session.id, exerciseID: exerciseID, variationKey: variation.key,
                          attributes: variation.attributes, externalLoadKg: kg, reps: 3 + order, rir: order % 4,
                          orderIndex: order, setKind: order == 1 ? "warmup" : "working",
                          loggedAt: session.startedAt.addingTimeInterval(Double(order) * 180), loadMode: mode,
                          stackPosition: stackPosition, bandLabel: bandLabel)
    }

    /// Saves a FINISHED workout with one dip set without a load (mode "external" unless named) and returns that set as
    /// stored.
    @discardableResult
    private static func saveFaultyDip(in context: ModelContext, mode: String? = "external") throws -> StoredSet {
        let session = makeSession(finished: true)
        let set = makeSet(session, "dip", mode: mode, order: 2)
        context.insert(session)
        context.insert(set)
        try context.save()
        let stored = try XCTUnwrap(try storedSets(context.container)[set.id], "sanity: the dip set is stored")
        XCTAssertNil(stored.externalLoadKg, "sanity: the stored dip set has no load")
        XCTAssertEqual(stored.loadMode, mode, "sanity: the stored dip set's mode")
        return stored
    }

    /// Every SAVED set, by id.
    private static func storedSets(_ container: ModelContainer) throws -> [UUID: StoredSet] {
        let sets = try ModelContext(container).fetch(FetchDescriptor<WorkoutSet>())
        return Dictionary(uniqueKeysWithValues: sets.map { ($0.id, StoredSet($0)) })
    }

    /// Each saved workout's last-interaction time, by id.
    private func lastInteractions(_ container: ModelContainer) throws -> [UUID: Date] {
        let sessions = try ModelContext(container).fetch(FetchDescriptor<WorkoutSession>())
        return Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.lastInteractionAt) })
    }

    // MARK: - P10 — the right sets, and only them

    /// P10 — in a finished workout and in the one in progress: the pull-up, dip and archived custom bodyweight sets
    /// without a load become bodyweight sets, every other field their own; every other set is unchanged, field for field;
    /// no workout's time moves. A second run changes nothing. A repair that skips the workout in progress, rewrites a
    /// barbell or band set, or moves `loggedAt` → RED.
    func testRun_repairsOnlyBodyweightSetsWithoutALoad_andNothingElse() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let rings = CustomExercise(name: "Ring Row", dimensionsJSON: "[]", loadType: "bodyweight",
                                   loadKind: "externalAdded", archivedAt: Self.start)
        let cable = CustomExercise(name: "Cable Row", dimensionsJSON: "[]", loadType: "bodyweight", loadKind: "stack")
        let band = CustomExercise(name: "Band Curl", dimensionsJSON: "[]", loadType: "bodyweight", loadKind: "band")
        for exercise in [rings, cable, band] { context.insert(exercise) }

        var placed: [Placed] = []
        for finished in [true, false] {
            let session = Self.makeSession(finished: finished)
            context.insert(session)
            func place(_ label: String, faulty: Bool, _ set: WorkoutSet) {
                context.insert(set)
                placed.append(Placed(label: "\(label), \(finished ? "finished workout" : "workout in progress")",
                                     id: set.id, isFaulty: faulty))
            }
            place("pull-up, no load, external", faulty: true, Self.makeSet(session, "pull_up", mode: "external", order: 1))
            place("dip, no load, no mode", faulty: true, Self.makeSet(session, "dip", mode: nil, order: 2))
            place("archived custom bodyweight exercise, no load", faulty: true,
                  Self.makeSet(session, rings.id, mode: "external", order: 3))
            place("bench press, no load, external", faulty: false,
                  Self.makeSet(session, "bench_press", mode: "external", order: 4))
            place("bench press, no load, no mode", faulty: false,
                  Self.makeSet(session, "bench_press", mode: nil, order: 5))
            place("custom stack exercise", faulty: false,
                  Self.makeSet(session, cable.id, mode: "stack", order: 6, stackPosition: 7))
            place("custom band exercise", faulty: false,
                  Self.makeSet(session, band.id, mode: "band", order: 7, bandLabel: "Green"))
            place("pull-up with mode band, no load", faulty: false,
                  Self.makeSet(session, "pull_up", mode: "band", order: 8))
            place("pull-up +11.34 kg", faulty: false,
                  Self.makeSet(session, "pull_up", kg: 11.34, mode: "added", order: 9))
            place("unknown exercise, no load", faulty: false,
                  Self.makeSet(session, "no_such_exercise", mode: "external", order: 10))
        }
        try context.save()

        let before = try Self.storedSets(container)
        let timesBefore = try lastInteractions(container)
        XCTAssertEqual(before.count, placed.count, "sanity: every set is stored")
        XCTAssertEqual(timesBefore.count, 2, "sanity: both workouts are stored")

        XCTAssertEqual(try BodyweightLoadRepair.run(context: ModelContext(container)), 6, "the number of sets it changed")

        let after = try Self.storedSets(container)
        XCTAssertEqual(after.count, before.count, "no set added or removed")
        for set in placed {
            let old = try XCTUnwrap(before[set.id], "sanity: \(set.label) is stored")
            if set.isFaulty { XCTAssertNil(old.externalLoadKg, "sanity: \(set.label) has no load") }
            XCTAssertEqual(after[set.id], set.isFaulty ? old.repaired : old, set.label)
        }
        XCTAssertEqual(try lastInteractions(container), timesBefore, "no workout's last-interaction time moved")

        XCTAssertEqual(try BodyweightLoadRepair.run(context: ModelContext(container)), 0, "a second run changes none")
        let afterSecondRun = try Self.storedSets(container)
        for set in placed {
            XCTAssertEqual(afterSecondRun[set.id], after[set.id], "second run: \(set.label)")
        }
        XCTAssertEqual(try lastInteractions(container), timesBefore, "second run: no workout's time moved")
    }

    /// P10 — a pull-up set without a load or a mode that holds a stack position, and one that holds a band label: both
    /// carry a load of another kind, so both are left alone.
    func testRun_leavesABodyweightSetWithAStackPositionOrABandLabelAlone() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let session = Self.makeSession(finished: true)
        let withPosition = Self.makeSet(session, "pull_up", mode: nil, order: 1, stackPosition: 4)
        let withLabel = Self.makeSet(session, "pull_up", mode: nil, order: 2, bandLabel: "Red")
        context.insert(session)
        context.insert(withPosition)
        context.insert(withLabel)
        try context.save()
        let before = try Self.storedSets(container)
        XCTAssertEqual(before.count, 2, "sanity: both sets are stored")

        XCTAssertEqual(try BodyweightLoadRepair.run(context: ModelContext(container)), 0, "it changes none")

        let after = try Self.storedSets(container)
        XCTAssertEqual(after[withPosition.id], before[withPosition.id], "pull-up with a stack position")
        XCTAssertEqual(after[withLabel.id], before[withLabel.id], "pull-up with a band label")
    }

    // MARK: - P11 — once, by its key

    /// P11 — with the key unset the start repairs the store and sets the key; a faulty set put in afterwards is left as
    /// it is. A gate that runs every time, or never sets its key → RED.
    func testRunOnce_repairsAndSetsItsKey_thenLeavesALaterFaultySet() throws {
        let container = try makeContainer()
        let first = try Self.saveFaultyDip(in: ModelContext(container))
        XCTAssertNil(sandbox.defaults.object(forKey: startUpKey), "sanity: the key is unset")

        BodyweightLoadRepair.runOnce(context: ModelContext(container), defaults: sandbox.defaults)

        XCTAssertEqual(try Self.storedSets(container)[first.id], first.repaired, "the first start repairs the dip set")
        XCTAssertTrue(sandbox.defaults.bool(forKey: startUpKey), "and sets its key")

        let later = try Self.saveFaultyDip(in: ModelContext(container))
        BodyweightLoadRepair.runOnce(context: ModelContext(container), defaults: sandbox.defaults)

        XCTAssertEqual(try Self.storedSets(container)[later.id], later, "the key is set: the later dip set is left alone")
    }

    /// P11 — a repair that fails leaves the key unset and the set as it was; the next start repairs it and sets the key.
    func testRunOnce_failedRepair_leavesTheKeyUnset_andTheNextStartRepairs() throws {
        let container = try makeContainer()
        let dip = try Self.saveFaultyDip(in: ModelContext(container))

        BodyweightLoadRepair.runOnce(context: ModelContext(container), defaults: sandbox.defaults,
                                     repair: { _ in throw RepairTestError() })

        XCTAssertNil(sandbox.defaults.object(forKey: startUpKey), "a failed repair leaves the key unset")
        XCTAssertEqual(try Self.storedSets(container)[dip.id], dip, "and the dip set as it was")

        BodyweightLoadRepair.runOnce(context: ModelContext(container), defaults: sandbox.defaults)

        XCTAssertEqual(try Self.storedSets(container)[dip.id], dip.repaired, "the next start repairs the dip set")
        XCTAssertTrue(sandbox.defaults.bool(forKey: startUpKey), "and sets the key")
    }

    // MARK: - P12 — after each restore

    /// The actions on a fresh store, its service isolated to the sandbox (its safety copies in `snapshots`, or the
    /// sandbox's own folder). Each report reads the SAVED sets at its own moment.
    private func makeTarget(snapshots: URL? = nil) throws -> Target {
        let container = try makeContainer()
        var service = BackupService(context: ModelContext(container), audioDirectoryOverride: try makeTempDir())
        if let snapshots { service.snapshotLocation = sandbox.snapshotLocation(at: snapshots) }
        let reports = Reports()
        let actions = SettingsBackupActions(service: service.isolated(sandbox), onDataReplaced: {
            reports.calls += 1
            do {
                reports.storedAtReport.append(try Self.storedSets(container))
            } catch {
                XCTFail("couldn't read the store at the report: \(error)")
            }
        })
        return Target(container: container, actions: actions, reports: reports)
    }

    /// Exports a backup container to `url` from a store whose one finished workout holds a dip set without a load, and
    /// returns that set as the source holds it.
    private func exportContainer(to url: URL) throws -> StoredSet {
        let source = ModelContext(try makeContainer())
        let dip = try Self.saveFaultyDip(in: source)
        try BackupService(context: source).isolated(sandbox).exportContainer(to: url)
        return dip
    }

    /// The restored dip set has 0 and "bodyweight" and is otherwise the source's; one report, and the set was already
    /// repaired in the store at that moment; the start-up key is untouched.
    private func assertRepairedThenReportedOnce(_ target: Target, _ dip: StoredSet, file: StaticString = #filePath,
                                                line: UInt = #line) throws {
        XCTAssertEqual(try Self.storedSets(target.container)[dip.id], dip.repaired, "the restored dip set is repaired",
                       file: file, line: line)
        XCTAssertEqual(target.reports.calls, 1, "exactly one report", file: file, line: line)
        XCTAssertEqual(target.reports.storedAtReport.first?[dip.id], dip.repaired,
                       "at the report the stored dip set was already repaired", file: file, line: line)
        XCTAssertNil(sandbox.defaults.object(forKey: startUpKey), "the start-up key is not written", file: file, line: line)
    }

    /// P12 — an action that reports without running the repair → RED (each of the four).
    func testAddFromBackupFile_repairsTheRestoredSet_andReportsOnce() throws {
        let backup = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        let dip = try exportContainer(to: backup)
        let target = try makeTarget()

        try target.actions.addFromBackupFile(at: backup)

        try assertRepairedThenReportedOnce(target, dip)
    }

    func testRestoreFromFile_repairsTheRestoredSet_andReportsOnce() throws {
        let backup = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        let dip = try exportContainer(to: backup)
        let target = try makeTarget()

        try target.actions.restoreFromFile(at: backup)

        try assertRepairedThenReportedOnce(target, dip)
    }

    func testUndoLastRestore_repairsTheRestoredSet_andReportsOnce() throws {
        // The container seeded as a trusted safety copy: `pre-restore-<seconds>` in the sandbox's snapshot folder.
        let dip = try exportContainer(
            to: sandbox.snapshots.appendingPathComponent("pre-restore-1700000000", isDirectory: true))
        let target = try makeTarget(snapshots: sandbox.snapshots)

        try target.actions.undoLastRestore()

        try assertRepairedThenReportedOnce(target, dip)
    }

    func testRestoreFromICloud_repairsTheRestoredSet_andReportsOnce() async throws {
        var target = try makeTarget()
        let reports = target.reports
        target.actions.iCloudRestore = { context in reports.savedByICloud = try Self.saveFaultyDip(in: context) }

        try await target.actions.restoreFromICloud()

        let dip = try XCTUnwrap(reports.savedByICloud, "sanity: the test's iCloud restore ran")
        try assertRepairedThenReportedOnce(target, dip)
    }

    /// P12 — a service call that throws: the error comes out, the store's own faulty dip set still has no load, and
    /// nothing is reported. A repair that runs whether or not the restore succeeded → RED.
    func testFailedActions_repairNothing_andReportNothing() async throws {
        let emptyFolder = try makeTempDir()      // no payload.json: the restore and the import both throw
        let noSafetyCopy = try makeTempDir()     // no `pre-restore-<seconds>` folder: the undo throws

        let calls: [(String, @MainActor (SettingsBackupActions) async throws -> Void)] = [
            ("Add from a Backup File", { @MainActor actions in try actions.addFromBackupFile(at: emptyFolder) }),
            ("Restore from a File", { @MainActor actions in try actions.restoreFromFile(at: emptyFolder) }),
            ("Undo Last Restore", { @MainActor actions in try actions.undoLastRestore() }),
            ("Restore from iCloud", { @MainActor actions in try await actions.restoreFromICloud() }),
        ]
        for (name, call) in calls {
            var target = try makeTarget(snapshots: noSafetyCopy)
            target.actions.iCloudRestore = { _ in throw ICloudTestError() }
            let dip = try Self.saveFaultyDip(in: ModelContext(target.container))

            do {
                try await call(target.actions)
                XCTFail("\(name): the call should throw")
            } catch {
                if name == "Restore from iCloud" {
                    XCTAssertTrue(error is ICloudTestError, "\(name): the error is rethrown unchanged — got \(error)")
                }
            }

            XCTAssertEqual(try Self.storedSets(target.container)[dip.id], dip, "\(name): the dip set is as it was")
            XCTAssertEqual(target.reports.calls, 0, "\(name): no report")
        }
    }

    /// P12 — the restore succeeded and only the repair after it failed: no action throws, and each reports exactly once.
    func testRepairFailsAfterARestoreThatSucceeded_theActionStillSucceeds_andReportsOnce() async throws {
        let backup = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        _ = try exportContainer(to: backup)
        let safetyCopies = try makeTempDir()
        _ = try exportContainer(to: safetyCopies.appendingPathComponent("pre-restore-1700000000", isDirectory: true))

        let calls: [(String, URL?, @MainActor (SettingsBackupActions) async throws -> Void)] = [
            ("Add from a Backup File", nil, { @MainActor actions in try actions.addFromBackupFile(at: backup) }),
            ("Restore from a File", nil, { @MainActor actions in try actions.restoreFromFile(at: backup) }),
            ("Undo Last Restore", safetyCopies, { @MainActor actions in try actions.undoLastRestore() }),
            ("Restore from iCloud", nil, { @MainActor actions in try await actions.restoreFromICloud() }),
        ]
        for (name, snapshots, call) in calls {
            var target = try makeTarget(snapshots: snapshots)
            let repairs = Counter()
            target.actions.iCloudRestore = { context in try Self.saveFaultyDip(in: context) }
            target.actions.loadRepair = { _ in
                repairs.calls += 1
                throw RepairTestError()
            }

            do {
                try await call(target.actions)
            } catch {
                XCTFail("\(name): a failed repair must not fail the restore — \(error)")
            }

            XCTAssertEqual(repairs.calls, 1, "\(name): sanity: the repair was tried")
            XCTAssertEqual(try Self.storedSets(target.container).count, 1, "\(name): the restored set is there")
            XCTAssertEqual(target.reports.calls, 1, "\(name): exactly one report")
        }
    }
}
