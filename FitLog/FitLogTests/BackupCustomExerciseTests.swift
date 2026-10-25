import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 3a — backup/restore of CustomExercise (v10). A custom exercise with 2 dimensions +
/// an archived one survive export→restore with dimension ORDER intact and archivedAt preserved.
final class BackupCustomExerciseTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupCustom-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testRoundTrip_customExercises_dimensionOrderAndArchivedPreserved() throws {
        let src = try makeStore()

        // Active custom exercise with TWO ordered dimensions.
        let dims = [
            Dimension(key: "grip_width", label: "Grip Width", options: ["Wide", "Narrow"], defaultValue: "Wide"),
            Dimension(key: "angle", label: "Angle", options: ["Low", "High"], defaultValue: "Low"),
        ]
        let activeID = CustomExercise.makeID()
        src.insert(CustomExercise(id: activeID, name: "Cable Row",
                                  dimensionsJSON: CustomExercise.encodeDimensions(dims),
                                  loadType: "dumbbell-capable", loadKind: "external"))
        // Archived custom exercise.
        let archivedID = CustomExercise.makeID()
        src.insert(CustomExercise(id: archivedID, name: "Old Machine",
                                  dimensionsJSON: CustomExercise.encodeDimensions([]),
                                  loadType: "bodyweight", loadKind: "externalAdded",
                                  archivedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        try src.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)

        let restored = try dst.fetch(FetchDescriptor<CustomExercise>())
        XCTAssertEqual(restored.count, 2)

        let active = try XCTUnwrap(restored.first { $0.id == activeID })
        XCTAssertEqual(active.name, "Cable Row")
        XCTAssertEqual(active.loadType, "dumbbell-capable")
        XCTAssertEqual(active.loadKind, "external")
        XCTAssertNil(active.archivedAt)
        // Dimension ORDER intact (grip_width THEN angle), incl options + defaults.
        XCTAssertEqual(active.dimensions.map(\.key), ["grip_width", "angle"])
        XCTAssertEqual(active.dimensions[0].options, ["Wide", "Narrow"])
        XCTAssertEqual(active.dimensions[1].defaultValue, "Low")

        let archived = try XCTUnwrap(restored.first { $0.id == archivedID })
        XCTAssertEqual(archived.name, "Old Machine")
        XCTAssertEqual(archived.archivedAt, Date(timeIntervalSince1970: 1_800_000_000), "archived flag preserved")
        XCTAssertTrue(archived.dimensions.isEmpty)
    }

    /// restoreReplace: a full replace clears + rebuilds custom exercises too (they're in clearAllData
    /// and insertPayload). Confirms custom rows are cleared then restored, and inserted independently
    /// of the sets that reference them.
    func testRestoreReplace_replacesCustomExercises_andSetsResolveThem() throws {
        // Destination A has its OWN custom exercise that must be wiped.
        let a = try makeStore()
        a.insert(CustomExercise(name: "Stale", dimensionsJSON: "[]", loadType: "barbell", loadKind: "external"))
        try a.save()

        // Source B: a custom exercise + a session/set that reference it by id.
        let b = try makeStore()
        let bID = CustomExercise.makeID()
        b.insert(CustomExercise(id: bID, name: "Sled Push", dimensionsJSON: "[]",
                                loadType: "barbell", loadKind: "external"))
        let sid = UUID()
        let sess = WorkoutSession(id: sid, dayKey: "2026-06-14", status: "finished")
        sess.finishedAt = Date()
        b.insert(sess)
        b.insert(WorkoutSet(sessionID: sid, exerciseID: bID, variationKey: bID,
                            externalLoadKg: 120, reps: 5, orderIndex: 0, setKind: "working",
                            loadMode: LoadMode.external.rawValue))
        try b.save()
        let container = try makeTempDir().appendingPathComponent("c", isDirectory: true)
        try BackupService(context: b).isolated(sandbox).exportContainer(to: container)

        try BackupService(context: a, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        let customs = try a.fetch(FetchDescriptor<CustomExercise>())
        XCTAssertEqual(customs.count, 1)
        XCTAssertEqual(customs.first?.name, "Sled Push", "A's 'Stale' custom is replaced by B's")
        // The restored set references the restored custom exercise id.
        let set = try XCTUnwrap(try a.fetch(FetchDescriptor<WorkoutSet>()).first)
        XCTAssertEqual(set.exerciseID, bID)
    }
}
