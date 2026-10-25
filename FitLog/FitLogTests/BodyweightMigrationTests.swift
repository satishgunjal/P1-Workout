import XCTest
import SwiftData
@testable import FitLog

/// Proves the schema v4 → v5 migration (add `BodyweightEntry` + backfill from
/// `WorkoutSession.bodyweightKg`) is safe. Nothing here runs against the real
/// device store — every test builds a throwaway file/in-memory store.
///
/// Covers:
///  - Step 2 (export safety net): BackupService produces a valid backup file.
///  - Step 3 (migrate on a copy): open a v4 file store, reopen it with the v5
///    schema (real SwiftData lightweight migration), then backfill and assert.
///  - Step 4 (rollback): the step-2 backup re-imports cleanly into a fresh store.
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class BodyweightMigrationTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!

    private var tempDir: URL!

    override func setUpWithError() throws {
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - Helpers

    private func date(_ s: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)!
    }

    /// Fixed fixture UUIDs so we can assert per-session mapping precisely.
    private let s1ID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")! // day A, bw 80
    private let s2ID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000002")! // day A, bw 80.5 (same day as s1)
    private let s3ID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000003")! // day B, bw nil
    private let s4ID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000004")! // day C, bw 79

    /// Seeds a realistic v4-shaped fixture into `ctx`:
    ///  - 4 sessions: two on the SAME day (both with bodyweight), one with NIL
    ///    bodyweight, one on another day with bodyweight.
    ///  - some working sets and one note, to prove they survive untouched.
    /// Returns (sessionCount, setCount, noteCount, nonNilBodyweightCount).
    @discardableResult
    private func seedV4Fixture(into ctx: ModelContext) throws
        -> (sessions: Int, sets: Int, notes: Int, nonNilBW: Int) {

        let s1 = WorkoutSession(id: s1ID, startedAt: date("2026-05-01 09:00"),
                                finishedAt: date("2026-05-01 10:00"), dayKey: "2026-05-01",
                                status: "finished", bodyweightKg: 80.0)
        let s2 = WorkoutSession(id: s2ID, startedAt: date("2026-05-01 17:30"),
                                finishedAt: date("2026-05-01 18:15"), dayKey: "2026-05-01",
                                status: "finished", bodyweightKg: 80.5)
        let s3 = WorkoutSession(id: s3ID, startedAt: date("2026-05-02 08:00"),
                                finishedAt: date("2026-05-02 08:40"), dayKey: "2026-05-02",
                                status: "finished", bodyweightKg: nil)
        let s4 = WorkoutSession(id: s4ID, startedAt: date("2026-05-03 07:15"),
                                finishedAt: date("2026-05-03 08:05"), dayKey: "2026-05-03",
                                status: "finished", bodyweightKg: 79.0)
        [s1, s2, s3, s4].forEach { ctx.insert($0) }

        // A few working sets across sessions.
        let sets: [(UUID, String, String, Double, Int)] = [
            (s1ID, "bench_press", "bench_press|angle=flat|equipment=barbell", 60, 5),
            (s1ID, "squat",       "squat|bar_position=high bar",              80, 5),
            (s3ID, "pull_up",     "pull_up|grip_direction=overhand|grip_width=standard", 0, 8),
            (s4ID, "deadlift",    "deadlift|bar_type=standard",              100, 3),
        ]
        for (i, (sid, ex, vk, load, reps)) in sets.enumerated() {
            ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex, variationKey: vk,
                                  externalLoadKg: load, reps: reps, orderIndex: i))
        }

        // One note.
        ctx.insert(ExerciseNote(sessionID: s1ID, exerciseID: "bench_press",
                                variationKey: "bench_press|angle=flat|equipment=barbell",
                                text: "felt strong", createdAt: date("2026-05-01 09:30")))

        try ctx.save()
        return (sessions: 4, sets: 4, notes: 1, nonNilBW: 3)
    }

    // MARK: - Step 3: migrate a COPY (v4 file store → v5 schema → backfill)

    func testMigration_v4ToV5_backfillsFromSessionBodyweight() throws {
        let storeURL = tempDir.appendingPathComponent("migrate.sqlite")

        // --- Phase 1: create a v4 store on disk and seed it. Scoped so the
        //     container releases and flushes before we reopen with v5. ---
        var expected = (sessions: 0, sets: 0, notes: 0, nonNilBW: 0)
        try autoreleasepool {
            let v4Schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
            let v4Config = ModelConfiguration(schema: v4Schema, url: storeURL, cloudKitDatabase: .none)
            let v4Container = try ModelContainer(for: v4Schema, configurations: [v4Config])
            let v4ctx = ModelContext(v4Container)
            expected = try seedV4Fixture(into: v4ctx)
        }

        // --- Phase 2: reopen the SAME file with the v5 schema. This is the real
        //     SwiftData lightweight migration (adds the BodyweightEntry table). ---
        let v5Schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self, BodyweightEntry.self])
        let v5Config = ModelConfiguration(schema: v5Schema, url: storeURL, cloudKitDatabase: .none)
        let v5Container = try ModelContainer(for: v5Schema, configurations: [v5Config])
        let v5ctx = ModelContext(v5Container)

        // Existing data survived the migration untouched.
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<WorkoutSession>()).count, expected.sessions)
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<WorkoutSet>()).count, expected.sets)
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<ExerciseNote>()).count, expected.notes)
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<BodyweightEntry>()).count, 0,
                       "No BodyweightEntry rows before the backfill runs")

        // --- Phase 3: run the backfill. ---
        let created = try BodyweightBackfill.run(context: v5ctx)

        // Count created == count of sessions with non-nil bodyweight.
        XCTAssertEqual(created, expected.nonNilBW, "One entry per non-nil-bodyweight session")

        let entries = try v5ctx.fetch(FetchDescriptor<BodyweightEntry>())
        XCTAssertEqual(entries.count, expected.nonNilBW)

        // Nil-bodyweight session (s3) produced NO entry: its startedAt is absent.
        let entryTimes = Set(entries.map { $0.loggedAt })
        XCTAssertFalse(entryTimes.contains(date("2026-05-02 08:00")),
                       "Nil-bodyweight session must produce no entry")

        // Two sessions on the SAME day (s1, s2) each produced their own entry.
        let dayAEntries = entries.filter {
            Calendar(identifier: .gregorian).isDate($0.loggedAt, inSameDayAs: date("2026-05-01 12:00"))
        }
        XCTAssertEqual(dayAEntries.count, 2, "Two same-day sessions → two entries")

        // Value + timestamp mapping is correct (weightKg = bodyweightKg, loggedAt = startedAt).
        let byTime = Dictionary(uniqueKeysWithValues: entries.map { ($0.loggedAt, $0.weightKg) })
        XCTAssertEqual(byTime[date("2026-05-01 09:00")], 80.0)
        XCTAssertEqual(byTime[date("2026-05-01 17:30")], 80.5)
        XCTAssertEqual(byTime[date("2026-05-03 07:15")], 79.0)

        // Existing tables STILL untouched after backfill (counts before == after).
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<WorkoutSession>()).count, expected.sessions)
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<WorkoutSet>()).count, expected.sets)
        XCTAssertEqual(try v5ctx.fetch(FetchDescriptor<ExerciseNote>()).count, expected.notes)

        // bodyweightKg STILL present on sessions (copied, not moved).
        let targetID = s1ID
        let s1 = try v5ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == targetID })).first
        XCTAssertEqual(s1?.bodyweightKg, 80.0, "bodyweightKg must remain on WorkoutSession")
    }

    // MARK: - Step 2: export safety net (BackupService writes a valid file)

    func testExport_writesValidBackupFileWithCounts() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)
        try seedV4Fixture(into: ctx) // all 4 sessions are "finished" → all exported

        let data = try BackupService(context: ctx).isolated(sandbox).export()

        // Write it to a real file, as the Settings export path does.
        let fileURL = tempDir.appendingPathComponent("fitlog-backup-test.json")
        try data.write(to: fileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "Backup file must be written")

        // Decode and count.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(BackupPayload.self, from: data)

        XCTAssertEqual(payload.sessions.count, 4)
        XCTAssertEqual(payload.sets.count, 4)
        XCTAssertEqual(payload.notes?.count, 1)

        // Emit a machine-greppable line so the run log reports path + counts.
        print("BACKUP-PROOF path=\(fileURL.path) bytes=\(data.count) sessions=\(payload.sessions.count) sets=\(payload.sets.count) notes=\(payload.notes?.count ?? 0)")
    }

    // MARK: - Step 4: rollback (re-import the backup into a fresh store)

    func testRollback_reimportBackupIntoFreshStore() throws {
        // Source store → export.
        let srcSchema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let srcConfig = ModelConfiguration(schema: srcSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let srcContainer = try ModelContainer(for: srcSchema, configurations: [srcConfig])
        let srcCtx = ModelContext(srcContainer)
        try seedV4Fixture(into: srcCtx)
        let data = try BackupService(context: srcCtx).isolated(sandbox).export()

        // Fresh empty store → import.
        let dstSchema = Schema([WorkoutSession.self, WorkoutSet.self, ExerciseNote.self])
        let dstConfig = ModelConfiguration(schema: dstSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let dstContainer = try ModelContainer(for: dstSchema, configurations: [dstConfig])
        let dstCtx = ModelContext(dstContainer)

        XCTAssertEqual(try dstCtx.fetch(FetchDescriptor<WorkoutSession>()).count, 0, "Fresh store starts empty")

        try BackupService(context: dstCtx).isolated(sandbox).importData(from: data)

        XCTAssertEqual(try dstCtx.fetch(FetchDescriptor<WorkoutSession>()).count, 4)
        XCTAssertEqual(try dstCtx.fetch(FetchDescriptor<WorkoutSet>()).count, 4)
        XCTAssertEqual(try dstCtx.fetch(FetchDescriptor<ExerciseNote>()).count, 1)

        // Spot-check a restored bodyweight value survives the round trip.
        let targetID = s4ID
        let restored = try dstCtx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == targetID })).first
        XCTAssertEqual(restored?.bodyweightKg, 79.0)
    }
}
