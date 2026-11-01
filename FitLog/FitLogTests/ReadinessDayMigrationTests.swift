import XCTest
import SwiftData
import SQLite3
@testable import FitLog

/// v13 migration-sim: opens a temp COPY of the committed v12 store fixture under the CURRENT (v13) schema and proves the
/// lightweight migration (adding the `ReadinessDay` model, the daily readiness history) leaves the existing data
/// untouched — every table's row count, and every row's fields, read straight from the SQLite file BEFORE the
/// migration, are identical after it — that `AgentTurn` is still empty, and that the new table exists, is EMPTY (no
/// backfill), and takes a write and reads it back.
///
/// `store-v12.sqlite` is the golden-set fixture (RESTORED from the operator's 2026-08-29 backup — docs/data-model.md);
/// this is its first migration consumer. The committed file is never opened: opening writes the migration, so only a
/// temp copy is read and migrated. Its shape, measured with `sqlite3` on a copy (2026-11-01): 20 sessions, 180 sets,
/// 6 routines, 22 routine exercises, 3 custom exercises, 1 agent memory, 1 weigh-in, 19 exercise notes, 0 agent turns.
///
/// Structured like `AgentMemoryMigrationTests` (the previous model-add). PLANT: drop a row in the migration → RED.
final class ReadinessDayMigrationTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/store-v12.sqlite")
    }

    // MARK: - The raw rows, read from the SQLite file before SwiftData opens it

    /// Every row of `sql`, each column rendered as the SwiftData side renders it (`row(...)`): NULL → "nil", a 16-byte
    /// blob → its UUID, a number → its Double, text as is. Read through an IMMUTABLE connection, which writes nothing.
    private func rawRows(_ url: URL, _ sql: String, file: StaticString = #filePath, line: UInt = #line) -> [String] {
        var db: OpaquePointer?
        let uri = "file:\(url.path)?immutable=1"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            XCTFail("open failed: \(db.map { String(cString: sqlite3_errmsg($0)) } ?? "?")", file: file, line: line)
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            XCTFail("prepare failed: \(String(cString: sqlite3_errmsg(db)))", file: file, line: line)
            return []
        }
        defer { sqlite3_finalize(statement) }
        var rows: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let columns = (0..<sqlite3_column_count(statement)).map { index -> String in
                switch sqlite3_column_type(statement, index) {
                case SQLITE_NULL:
                    return "nil"
                case SQLITE_BLOB:
                    let count = Int(sqlite3_column_bytes(statement, index))
                    guard count == 16, let bytes = sqlite3_column_blob(statement, index) else { return "blob(\(count))" }
                    let b = Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: 16))
                    return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                                       b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])).uuidString
                case SQLITE_TEXT:
                    return String(cString: sqlite3_column_text(statement, index))
                default:
                    return "\(sqlite3_column_double(statement, index))"
                }
            }
            rows.append(columns.joined(separator: "|"))
        }
        return rows.sorted()
    }

    private func s(_ value: String?) -> String { value ?? "nil" }
    private func n(_ value: Double?) -> String { value.map { "\($0)" } ?? "nil" }
    private func n(_ value: Int?) -> String { value.map { "\(Double($0))" } ?? "nil" }
    private func d(_ value: Date?) -> String { value.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "nil" }
    private func row(_ columns: [String]) -> String { columns.joined(separator: "|") }

    // MARK: - The migration

    func testMigration_v12ToV13_everyRowUnchanged_readinessDayTableEmptyAndWritable() throws {
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "v12 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v12.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // BEFORE: every row of every existing table, straight from the v12 file.
        let sessionsBefore = rawRows(dst, """
            SELECT ZID, ZDAYKEY, ZSTATUS, ZSTARTEDAT, ZFINISHEDAT, ZLASTINTERACTIONAT, ZRESTENDSAT, ZNOTE,
                   ZBODYWEIGHTKG, ZAUDIOPATH, ZDURATIONSEC FROM ZWORKOUTSESSION
            """)
        let setsBefore = rawRows(dst, """
            SELECT ZID, ZSESSIONID, ZEXERCISEID, ZVARIATIONKEY, ZEXTERNALLOADKG, ZREPS, ZRIR, ZORDERINDEX, ZSETKIND,
                   ZLOGGEDAT, ZLOADMODE, ZSTACKPOSITION, ZBANDLABEL FROM ZWORKOUTSET
            """)
        let notesBefore = rawRows(dst, """
            SELECT ZID, ZSESSIONID, ZEXERCISEID, ZVARIATIONKEY, ZTEXT, ZCREATEDAT, ZAUDIOPATH, ZDURATIONSEC
            FROM ZEXERCISENOTE
            """)
        let weighInsBefore = rawRows(dst, "SELECT ZID, ZWEIGHTKG, ZLOGGEDAT, ZNOTE FROM ZBODYWEIGHTENTRY")
        let routinesBefore = rawRows(dst, "SELECT ZID, ZNAME, ZCREATEDAT, ZSORTORDER FROM ZROUTINE")
        let entriesBefore = rawRows(dst, """
            SELECT ZID, ZROUTINEID, ZORDERINDEX, ZEXERCISEID, ZVARIATIONKEY FROM ZROUTINEEXERCISE
            """)
        let customBefore = rawRows(dst, """
            SELECT ZID, ZNAME, ZDIMENSIONSJSON, ZLOADTYPE, ZLOADKIND, ZDEFAULTINCREMENTKG, ZDEFAULTRESTSECONDS,
                   ZCREATEDAT, ZARCHIVEDAT FROM ZCUSTOMEXERCISE
            """)
        let memoriesBefore = rawRows(dst, "SELECT ZID, ZTEXT, ZCREATEDAT, ZPROVENANCE FROM ZAGENTMEMORY")
        let turnsBefore = rawRows(dst, "SELECT Z_PK FROM ZAGENTTURN")

        // The fixture's shape, as measured.
        XCTAssertEqual(sessionsBefore.count, 20)
        XCTAssertEqual(setsBefore.count, 180)
        XCTAssertEqual(routinesBefore.count, 6)
        XCTAssertEqual(entriesBefore.count, 22)
        XCTAssertEqual(customBefore.count, 3)
        XCTAssertEqual(memoriesBefore.count, 1)
        XCTAssertEqual(weighInsBefore.count, 1)
        XCTAssertEqual(notesBefore.count, 19)
        XCTAssertEqual(turnsBefore.count, 0, "the v12 fixture's AgentTurn table is empty")

        // Open under the CURRENT (v13) schema → the real SwiftData lightweight migration (model-add).
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: dst, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = ModelContext(container)

        // AFTER: every row's fields identical, table by table.
        let sessions = try ctx.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.map {
            row([$0.id.uuidString, $0.dayKey, $0.status, d($0.startedAt), d($0.finishedAt), d($0.lastInteractionAt),
                 d($0.restEndsAt), s($0.note), n($0.bodyweightKg), s($0.audioPath), n($0.durationSec)])
        }.sorted(), sessionsBefore, "every session unchanged")
        let sets = try ctx.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(sets.map {
            row([$0.id.uuidString, $0.sessionID.uuidString, $0.exerciseID, $0.variationKey, n($0.externalLoadKg),
                 n($0.reps), n($0.rir), n($0.orderIndex), $0.setKind, d($0.loggedAt), s($0.loadMode),
                 n($0.stackPosition), s($0.bandLabel)])
        }.sorted(), setsBefore, "every set unchanged")
        let notes = try ctx.fetch(FetchDescriptor<ExerciseNote>())
        XCTAssertEqual(notes.map {
            row([$0.id.uuidString, $0.sessionID.uuidString, $0.exerciseID, $0.variationKey, $0.text, d($0.createdAt),
                 s($0.audioPath), n($0.durationSec)])
        }.sorted(), notesBefore, "every exercise note unchanged")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<BodyweightEntry>()).map {
            row([$0.id.uuidString, n($0.weightKg), d($0.loggedAt), s($0.note)])
        }.sorted(), weighInsBefore, "the weigh-in unchanged")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Routine>()).map {
            row([$0.id.uuidString, $0.name, d($0.createdAt), n($0.sortOrder)])
        }.sorted(), routinesBefore, "every routine unchanged")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<RoutineExercise>()).map {
            row([$0.id.uuidString, $0.routineID.uuidString, n($0.orderIndex), $0.exerciseID, $0.variationKey])
        }.sorted(), entriesBefore, "every routine exercise unchanged")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomExercise>()).map {
            row([$0.id, $0.name, $0.dimensionsJSON, $0.loadType, $0.loadKind, n($0.defaultIncrementKg),
                 n($0.defaultRestSeconds), d($0.createdAt), d($0.archivedAt)])
        }.sorted(), customBefore, "every custom exercise unchanged")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentMemory>()).map {
            row([$0.id.uuidString, $0.text, d($0.createdAt), $0.provenance])
        }.sorted(), memoriesBefore, "the agent memory unchanged")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<AgentTurn>()), 0, "AgentTurn still empty")

        // Sampled figures, stated outright: the counts, and the load modes the earlier backfill resolved.
        XCTAssertEqual(sessions.count, 20)
        XCTAssertEqual(sets.count, 180)
        XCTAssertEqual(notes.count, 19)
        XCTAssertEqual(sets.filter { $0.loadMode == LoadMode.external.rawValue }.count, 88)
        XCTAssertEqual(sets.filter { $0.loadMode == LoadMode.bodyweight.rawValue }.count, 72)
        XCTAssertEqual(sets.filter { $0.loadMode == LoadMode.added.rawValue }.count, 20)
        XCTAssertEqual(sets.map(\.reps).reduce(0, +), 898)
        XCTAssertEqual(sessions.filter { $0.audioPath != nil }.count, 10)
        XCTAssertEqual(notes.filter { $0.audioPath != nil }.count, 8)

        // The NEW table exists, is EMPTY (no backfill), and takes a write and reads it back.
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<ReadinessDay>()), 0, "no history is backfilled")
        let day = Date(timeIntervalSince1970: 1_793_491_200)
        ctx.insert(ReadinessDay(dayKey: "2026-11-01", day: day, recordedAt: day.addingTimeInterval(8 * 3600),
                                ruleVersion: 1, outcomeCode: "verdict", verdictCode: "takeItEasier",
                                learningNights: nil, detailJSON: "{\"flags\":[]}"))
        try ctx.save()
        let reread = try ModelContext(container).fetch(FetchDescriptor<ReadinessDay>())
        XCTAssertEqual(reread.count, 1)
        let record = try XCTUnwrap(reread.first)
        XCTAssertEqual(record.dayKey, "2026-11-01")
        XCTAssertEqual(record.day, day)
        XCTAssertEqual(record.recordedAt, day.addingTimeInterval(8 * 3600))
        XCTAssertEqual(record.ruleVersion, 1)
        XCTAssertEqual(record.outcomeCode, "verdict")
        XCTAssertEqual(record.verdictCode, "takeItEasier")
        XCTAssertNil(record.learningNights)
        XCTAssertEqual(record.detailJSON, "{\"flags\":[]}")

        // The existing data is untouched by the write.
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 180)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSession>()), 20)
    }
}
