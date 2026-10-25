import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 1 — backup/restore of the v9 load mode.
/// - A PRE-v9 payload (no `loadMode` key) restores with modes RESOLVED via the shared
///   `resolveLoadMode` (NOT defaulted) — a synthetic assisted set comes back as `.assisted`.
/// - A v9 payload with explicit `loadMode` + `stackPosition` + `bandLabel` round-trips intact,
///   including stack and band sets.
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class BackupLoadModeTests: XCTestCase {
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
            .appendingPathComponent("BackupLoadMode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func writeContainer(_ payload: BackupPayload) throws -> URL {
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try enc.encode(payload).write(to: container.appendingPathComponent("payload.json"))
        return container
    }

    // MARK: pre-v9 payload → restore resolves modes (incl. synthetic assisted)

    func testRestore_preV9Payload_resolvesModes_notDefaults() throws {
        let sid = UUID()
        // A pre-v9 4.0 payload: SetBackup with NO loadMode (nil). Three sets:
        //   bench (external loadKind, +100) → .external
        //   pull_up bodyweight (externalAdded, 0) → .bodyweight
        //   pull_up ASSISTED (externalAdded, -20) → .assisted  [synthetic — fixture has none]
        let benchID = UUID(); let bwID = UUID(); let assistedID = UUID()
        let payload = BackupPayload(
            schemaVersion: "4.0", exportedAt: Date(timeIntervalSince1970: 1_800_000_000),
            sessions: [SessionBackup(id: sid, startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                     finishedAt: Date(timeIntervalSince1970: 1_800_003_600), dayKey: "2026-06-04",
                                     status: "finished", lastInteractionAt: Date(timeIntervalSince1970: 1_800_000_000),
                                     note: nil, bodyweightKg: 80)],
            sets: [
                SetBackup(id: benchID, sessionID: sid, exerciseID: "bench_press",
                          variationKey: "bench_press|angle=flat|equipment=barbell", attributes: [:],
                          externalLoadKg: 100, reps: 5, rir: nil, orderIndex: 0, setKind: "working",
                          loggedAt: Date(timeIntervalSince1970: 1_800_000_100)),
                SetBackup(id: bwID, sessionID: sid, exerciseID: "pull_up", variationKey: "pull_up",
                          attributes: [:], externalLoadKg: 0, reps: 8, rir: nil, orderIndex: 1,
                          setKind: "working", loggedAt: Date(timeIntervalSince1970: 1_800_000_200)),
                SetBackup(id: assistedID, sessionID: sid, exerciseID: "pull_up", variationKey: "pull_up",
                          attributes: [:], externalLoadKg: -20, reps: 8, rir: nil, orderIndex: 2,
                          setKind: "working", loggedAt: Date(timeIntervalSince1970: 1_800_000_300)),
            ],
            notes: [], bodyweightEntries: nil, routines: nil, routineExercises: nil, settings: nil)
        // Sanity: the payload genuinely carries NO loadMode.
        XCTAssertTrue(payload.sets.allSatisfy { $0.loadMode == nil })

        let container = try writeContainer(payload)
        let dst = try makeStore()
        try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        func mode(_ id: UUID) throws -> String? {
            try dst.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == id })).first?.loadMode
        }
        XCTAssertEqual(try mode(benchID), LoadMode.external.rawValue)
        XCTAssertEqual(try mode(bwID), LoadMode.bodyweight.rawValue)
        XCTAssertEqual(try mode(assistedID), LoadMode.assisted.rawValue,
                       "an assisted set restores as .assisted, never external+negative")
        // The assisted set kept its negative kg (the value is unchanged; only the mode was resolved).
        let assisted = try dst.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.id == assistedID })).first
        XCTAssertEqual(assisted?.externalLoadKg, -20)
    }

    // MARK: v9 payload round-trip (stack + band survive)

    func testRoundTrip_v9_stackAndBand_survive() throws {
        let src = try makeStore()
        let sid = UUID()
        let session = WorkoutSession(id: sid, dayKey: "2026-06-05", status: "finished", bodyweightKg: 80)
        session.finishedAt = Date(timeIntervalSince1970: 1_800_003_600)
        src.insert(session)

        let stackID = UUID(); let bandID = UUID(); let extID = UUID()
        // Stack set: no kg, ordinal stackPosition, explicit .stack mode.
        src.insert(WorkoutSet(id: stackID, sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press",
                              attributes: [:], externalLoadKg: nil, reps: 10, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.stack.rawValue, stackPosition: 12))
        // Band set: no kg, free-text bandLabel, explicit .band mode.
        src.insert(WorkoutSet(id: bandID, sessionID: sid, exerciseID: "band_row", variationKey: "band_row",
                              attributes: [:], externalLoadKg: nil, reps: 15, orderIndex: 1, setKind: "working",
                              loadMode: LoadMode.band.rawValue, bandLabel: "Red"))
        // A normal external kg set alongside them (mixed session).
        src.insert(WorkoutSet(id: extID, sessionID: sid, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", attributes: [:],
                              externalLoadKg: 100, reps: 5, orderIndex: 2, setKind: "working",
                              loadMode: LoadMode.external.rawValue))
        try src.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)

        func set(_ id: UUID) throws -> WorkoutSet? {
            try dst.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == id })).first
        }
        let stack = try XCTUnwrap(try set(stackID))
        XCTAssertEqual(stack.loadMode, LoadMode.stack.rawValue)
        XCTAssertEqual(stack.stackPosition, 12)
        XCTAssertNil(stack.externalLoadKg)
        XCTAssertNil(stack.bandLabel)

        let band = try XCTUnwrap(try set(bandID))
        XCTAssertEqual(band.loadMode, LoadMode.band.rawValue)
        XCTAssertEqual(band.bandLabel, "Red")
        XCTAssertNil(band.externalLoadKg)
        XCTAssertNil(band.stackPosition)

        let ext = try XCTUnwrap(try set(extID))
        XCTAssertEqual(ext.loadMode, LoadMode.external.rawValue)
        XCTAssertEqual(ext.externalLoadKg, 100)
    }
}
