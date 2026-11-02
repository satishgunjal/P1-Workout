import XCTest
import SwiftData
@testable import FitLog

/// BUILD 0 — store-schema stamp (`BackupPayload.storeSchemaVersion`).
///
/// The exported payload records the CURRENT store schema version as INFORMATIONAL metadata,
/// sourced from `fitLogStoreSchemaVersion` (not a hardcoded literal). It is additive + optional:
/// the payload FORMAT stays "4.0"; older payloads decode it as nil; restore reads + logs it but
/// NEVER gates on it. These tests pin: (a) export stamps the current value; (b) a 4.0 payload
/// WITHOUT the stamp still restores; (c) a "future" stamp value does not gate; (d) 3.0 import
/// back-compat is unregressed (and carries no stamp).
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class BackupStoreSchemaStampTests: XCTestCase {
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
            .appendingPathComponent("StampTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func decodePayload(_ url: URL) throws -> BackupPayload {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try dec.decode(BackupPayload.self, from: Data(contentsOf: url))
    }

    private func writeContainer(_ payload: BackupPayload) throws -> URL {
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try enc.encode(payload).write(to: container.appendingPathComponent("payload.json"))
        return container
    }

    private func finishedSessionPayload(schemaVersion: String, storeSchemaVersion: Int?) -> BackupPayload {
        let sid = UUID()
        return BackupPayload(
            schemaVersion: schemaVersion, exportedAt: Date(timeIntervalSince1970: 1_800_000_000),
            sessions: [SessionBackup(id: sid, startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                     finishedAt: Date(timeIntervalSince1970: 1_800_003_600), dayKey: "2026-06-03",
                                     status: "finished", lastInteractionAt: Date(timeIntervalSince1970: 1_800_000_000),
                                     note: nil, bodyweightKg: 75)],
            sets: [], notes: [], bodyweightEntries: nil, routines: nil, routineExercises: nil, settings: nil,
            storeSchemaVersion: storeSchemaVersion)
    }

    // (a) A fresh export carries the stamp with the current value.
    func testExport_containsCurrentStoreSchemaStamp() throws {
        let src = try makeStore()
        src.insert(WorkoutSession(dayKey: "2026-06-03", status: "finished"))
        try src.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let payload = try decodePayload(container.appendingPathComponent("payload.json"))
        XCTAssertEqual(payload.storeSchemaVersion, fitLogStoreSchemaVersion)
        XCTAssertEqual(payload.storeSchemaVersion, 14, "current store schema is v14")
        XCTAssertEqual(payload.schemaVersion, "4.0", "payload FORMAT version is unchanged by the stamp")
    }

    // DRIFT GUARD (Build 1, item 7): the `fitLogStoreSchemaVersion` constant lives in
    // Data/StoreSchemaVersion.swift while the schema lives in FitLogSchema.swift — they can drift
    // silently, stamping every backup with a wrong version. This ties the constant to the ACTUAL
    // persisted-attribute shape of the models: any field add/remove changes a count below, failing
    // this test and FORCING a conscious version bump. (Field RENAMES are caught separately by
    // BackupCouplingGuardTests' per-model name lists.)
    func testStoreSchemaStamp_matchesSchemaShape_v14() {
        XCTAssertEqual(fitLogStoreSchemaVersion, 14,
                       "If the schema shape changed, bump fitLogStoreSchemaVersion AND the counts below.")
        let schema = Schema(fitLogModels)
        func attrCount(_ name: String) -> Int {
            schema.entities.first { $0.name == name }?.attributes.count ?? -1
        }
        // Persisted-attribute counts per model at v14 (includes the model's own `id`; ReadinessDay's key is `dayKey`).
        XCTAssertEqual(attrCount("WorkoutSession"), 11)
        XCTAssertEqual(attrCount("WorkoutSet"), 14, "11 v8 fields + loadMode/stackPosition/bandLabel")
        XCTAssertEqual(attrCount("ExerciseNote"), 8)
        XCTAssertEqual(attrCount("BodyweightEntry"), 4)
        XCTAssertEqual(attrCount("Routine"), 5, "4 v8 fields + v14 weekdayMask")
        XCTAssertEqual(attrCount("RoutineExercise"), 5)
        XCTAssertEqual(attrCount("CustomExercise"), 9, "v10 new model")
        XCTAssertEqual(attrCount("AgentTurn"), 15, "v11 new model (agent turn log)")
        XCTAssertEqual(attrCount("AgentMemory"), 4, "v12 new model (id, text, createdAt, provenance)")
        XCTAssertEqual(attrCount("ReadinessDay"), 8,
                       "v13 new model (dayKey, day, recordedAt, ruleVersion, outcomeCode, verdictCode, learningNights, detailJSON)")
        let names = ["WorkoutSession", "WorkoutSet", "ExerciseNote", "BodyweightEntry",
                     "Routine", "RoutineExercise", "CustomExercise", "AgentTurn", "AgentMemory", "ReadinessDay"]
        XCTAssertEqual(names.map(attrCount).reduce(0, +), 83,
                       "total persisted attributes across all ten models at v14")
        XCTAssertEqual(schema.entities.count, names.count, "every model in fitLogModels is counted here")
    }

    // (b) A 4.0 container WITHOUT the stamp restores cleanly (older 4.0 backups predate the field).
    func testRestore_4_0_withoutStamp_restoresCleanly() throws {
        let payload = finishedSessionPayload(schemaVersion: "4.0", storeSchemaVersion: nil)
        // Sanity: the encoded payload really omits / nils the stamp.
        let container = try writeContainer(payload)
        let decoded = try decodePayload(container.appendingPathComponent("payload.json"))
        XCTAssertNil(decoded.storeSchemaVersion, "no stamp present")

        let dst = try makeStore()
        XCTAssertNoThrow(try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container))
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "restored despite no stamp")
    }

    // (c) A stamp from a NEWER/unknown store schema does not gate the restore (informational only).
    func testRestore_futureStoreSchemaStamp_doesNotGate() throws {
        let payload = finishedSessionPayload(schemaVersion: "4.0", storeSchemaVersion: 999)
        let container = try writeContainer(payload)

        let dst = try makeStore()
        XCTAssertNoThrow(try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container))
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1,
                       "a future store-schema stamp is informational — restore proceeds")
    }

    // (d) 3.0 import back-compat is unregressed and carries no stamp.
    func testImport_3_0_stillMerges_andHasNoStamp() throws {
        let payload = finishedSessionPayload(schemaVersion: "3.0", storeSchemaVersion: nil)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(payload)

        // Decodes with a nil stamp (3.0 predates the field entirely).
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        XCTAssertNil(try dec.decode(BackupPayload.self, from: data).storeSchemaVersion)

        let dst = try makeStore()
        XCTAssertNoThrow(try BackupService(context: dst).isolated(sandbox).importData(from: data))
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "3.0 add/merge import unregressed")
    }
}
