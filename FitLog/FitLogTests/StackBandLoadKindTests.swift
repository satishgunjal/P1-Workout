import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 3b — stack/band become REACHABLE via loadKind. No schema change; verifies the
/// write-path invariant, the loadKind freeze, that existing data is unaffected, and that the (Build 1)
/// metrics rules behave correctly once stack/band are reachable end-to-end.
final class StackBandLoadKindTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUpWithError() throws {
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
        ExerciseCatalog.registerCustomProvider { [ctx] in
            (try? ctx!.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
    }

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)
        ctx = nil; repo = nil
        super.tearDown()
    }

    // MARK: loadKind freeze (item 4) — mirrors the 3a dimension freeze

    func testLoadKind_editableAtZeroRefs_frozenAtOneOrMore_invalidRejected() throws {
        let ex = try repo.createCustomExercise(name: "Leg Ext", dimensions: [], loadType: "bodyweight", loadKind: "externalAdded")
        // Zero references → loadKind editable (flip to stack).
        XCTAssertEqual(try repo.referenceCount(forExerciseID: ex.id), 0)
        XCTAssertNoThrow(try repo.setCustomExerciseLoadKind(ex, to: "stack"))
        XCTAssertEqual(ex.loadKind, "stack")
        // Invalid value rejected (vocabulary is the source of truth).
        XCTAssertThrowsError(try repo.setCustomExerciseLoadKind(ex, to: "machine")) { err in
            guard case CustomExerciseError.invalidLoadKind("machine") = err else { return XCTFail("got \(err)") }
        }

        // A set now references it → loadKind FROZEN; name still editable.
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-15", status: "finished"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: ex.id,
                              reps: 10, orderIndex: 0, loadMode: LoadMode.stack.rawValue, stackPosition: 8))
        try ctx.save()
        XCTAssertThrowsError(try repo.setCustomExerciseLoadKind(ex, to: "band")) { err in
            guard case CustomExerciseError.loadKindFrozen(let n) = err else { return XCTFail("got \(err)") }
            XCTAssertEqual(n, 1)
        }
        XCTAssertNoThrow(try repo.renameCustomExercise(ex, to: "Leg Extension"))
    }

    // MARK: existing data unaffected (item 6) — every store-v9 set resolves identically

    func testStoreV9_loadModesUnchanged_byThisBuild() throws {
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/store-v9.sqlite")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
        try FileManager.default.copyItem(at: src, to: tmp)
        addTeardownBlock { try? FileManager.default.removeItem(at: tmp) }

        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: tmp, cloudKitDatabase: .none)
        let store = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let sets = try store.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(sets.count, 135)

        // For every set: re-resolving from its bundled loadKind + kg yields the SAME stored loadMode
        // (proves the external/externalAdded branches are untouched by the stack/band additions).
        for s in sets {
            let loadKind = ExerciseCatalog.exercise(id: s.exerciseID)?.loadKind ?? "external"
            XCTAssertEqual(resolveLoadMode(loadKind: loadKind, externalLoadKg: s.externalLoadKg).rawValue,
                           s.loadMode, "set \(s.id) must resolve to its stored loadMode")
        }
        func c(_ m: LoadMode) -> Int { sets.filter { $0.loadMode == m.rawValue }.count }
        XCTAssertEqual(c(.external), 67); XCTAssertEqual(c(.bodyweight), 56); XCTAssertEqual(c(.added), 12)
        XCTAssertEqual(c(.assisted), 0)
        XCTAssertEqual(sets.filter { $0.loadMode == nil }.count, 0)
    }

    // MARK: metrics reachable end-to-end via loadKind (item 7 — verify, not redesign)

    func testStackExercise_viaLoadKind_excludedFromVolume_andPRs() throws {
        // A custom STACK exercise; sets carry NO explicit loadMode → resolved via catalog loadKind.
        let ex = try repo.createCustomExercise(name: "Lat Pulldown", dimensions: [], loadType: "bodyweight", loadKind: "stack")
        let s1 = UUID(); let s2 = UUID()
        ctx.insert(WorkoutSession(id: s1, dayKey: "2026-06-01", status: "finished", bodyweightKg: 80))
        ctx.insert(WorkoutSession(id: s2, dayKey: "2026-06-08", status: "finished", bodyweightKg: 80))
        // A kg set alongside a stack set in the SAME session for the exclusion signal.
        ctx.insert(WorkoutSet(sessionID: s1, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", attributes: [:],
                              externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: s1, exerciseID: ex.id, variationKey: ex.id,
                              reps: 12, orderIndex: 1, setKind: "working", stackPosition: 8))   // pin 8, most reps
        ctx.insert(WorkoutSet(sessionID: s2, exerciseID: ex.id, variationKey: ex.id,
                              reps: 6, orderIndex: 0, setKind: "working", stackPosition: 14))    // pin 14, heaviest
        try ctx.save()

        // resolvedLoadMode reaches .stack via the catalog loadKind (no stored loadMode on the stack sets).
        let stackSet = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSet>()).first { $0.exerciseID == ex.id })
        XCTAssertEqual(stackSet.resolvedLoadMode, .stack)

        // Volume: kg set counts (500), the stack set is excluded + surfaced.
        let vol = try repo.sessionVolume(sessionID: s1)
        XCTAssertEqual(vol.volumeKg, 500, accuracy: 0.001)
        XCTAssertEqual(vol.excludedNonKgSetCount, 1)
        // e1RM: never for stack.
        XCTAssertNil(repo.e1RM(for: stackSet))
        // PRs: heaviest by stackPosition (14, within its own variation), most reps (12); no e1RM/volume.
        let pr = try repo.personalRecords(variationKey: ex.id)
        XCTAssertEqual(pr.heaviest?.value, 14)
        XCTAssertEqual(pr.mostReps?.value, 12)
        XCTAssertNil(pr.bestE1RM); XCTAssertNil(pr.bestVolume)
    }

    func testBandExercise_viaLoadKind_mostRepsOnly_noHeaviest() throws {
        let ex = try repo.createCustomExercise(name: "Band Pull-apart", dimensions: [], loadType: "bodyweight", loadKind: "band")
        let s1 = UUID(); let s2 = UUID()
        ctx.insert(WorkoutSession(id: s1, dayKey: "2026-06-01", status: "finished"))
        ctx.insert(WorkoutSession(id: s2, dayKey: "2026-06-08", status: "finished"))
        ctx.insert(WorkoutSet(sessionID: s1, exerciseID: ex.id, variationKey: ex.id,
                              reps: 15, orderIndex: 0, setKind: "working", bandLabel: "Red"))
        ctx.insert(WorkoutSet(sessionID: s2, exerciseID: ex.id, variationKey: ex.id,
                              reps: 25, orderIndex: 0, setKind: "working", bandLabel: "Black"))
        try ctx.save()

        let bandSet = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSet>()).first)
        XCTAssertEqual(bandSet.resolvedLoadMode, .band)
        let pr = try repo.personalRecords(variationKey: ex.id)
        XCTAssertNil(pr.heaviest, "band labels are unordered → no heaviest")
        XCTAssertEqual(pr.mostReps?.value, 25)
        XCTAssertNil(pr.bestE1RM); XCTAssertNil(pr.bestVolume)
    }

    // MARK: backup round-trip (item 8)

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StackBand-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testBackup_stackAndBandSets_roundTrip_withoutAcquiringKg() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-16", status: "finished"))
        let stackID = UUID(); let bandID = UUID()
        ctx.insert(WorkoutSet(id: stackID, sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press",
                              reps: 10, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.stack.rawValue, stackPosition: 12))
        ctx.insert(WorkoutSet(id: bandID, sessionID: sid, exerciseID: "band_row", variationKey: "band_row",
                              reps: 15, orderIndex: 1, setKind: "working",
                              loadMode: LoadMode.band.rawValue, bandLabel: "Green"))
        // A custom exercise declaring loadKind "stack".
        ctx.insert(CustomExercise(id: "custom_\(UUID().uuidString)", name: "Hack Squat",
                                  dimensionsJSON: "[]", loadType: "bodyweight", loadKind: "stack"))
        try ctx.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: ctx).isolated(sandbox).exportContainer(to: container)

        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let dst = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)

        let stack = try XCTUnwrap(try dst.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == stackID })).first)
        XCTAssertEqual(stack.loadMode, LoadMode.stack.rawValue)
        XCTAssertEqual(stack.stackPosition, 12)
        XCTAssertNil(stack.externalLoadKg, "a restored stack set must NOT acquire a kg value")
        XCTAssertNil(stack.bandLabel)

        let band = try XCTUnwrap(try dst.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == bandID })).first)
        XCTAssertEqual(band.loadMode, LoadMode.band.rawValue)
        XCTAssertEqual(band.bandLabel, "Green")
        XCTAssertNil(band.externalLoadKg, "a restored band set must NOT acquire a kg value")
        XCTAssertNil(band.stackPosition)

        let custom = try XCTUnwrap(try dst.fetch(FetchDescriptor<CustomExercise>()).first)
        XCTAssertEqual(custom.loadKind, "stack", "custom exercise loadKind 'stack' round-trips")
    }
}
