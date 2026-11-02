import XCTest
import SwiftData
import SQLite3
@testable import FitLog

/// v14 migration-sim: opens a temp COPY of the committed v13 store fixture under the CURRENT (v14) schema and proves the
/// lightweight migration (the field-add `Routine.weekdayMask`, routines linked to weekdays) leaves the existing data
/// untouched — every row of every table, read straight from the SQLite file BEFORE the migration, is identical after
/// it — that all six routines open with NO weekdays (nil, no backfill), their `sortOrder` and every entry unchanged,
/// and that a weekday value written after the migration reads back after the store is closed and reopened.
///
/// `store-v13.sqlite` is this migration's OWN fixture (a field-add needs one — CLAUDE.md, docs/data-model.md): the
/// committed `store-v12.sqlite` opened once under the v13 schema (the real v12 → v13 `ReadinessDay` model-add), then
/// WAL-checkpointed. Its shape, measured with `sqlite3` (2026-11-01): 20 sessions, 180 sets, 6 routines, 22 routine
/// exercises, 3 custom exercises, 1 agent memory, 1 weigh-in, 19 exercise notes, 0 agent turns, 0 readiness days —
/// store-v12's rows exactly. The committed file is never opened: opening writes the migration, so only a temp copy is
/// read and migrated.
///
/// Structured like `ReadinessDayMigrationTests`. PLANT: lose a migrated row → RED.
final class RoutineWeekdaysMigrationTests: XCTestCase {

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
            .appendingPathComponent("Fixtures/store-v13.sqlite")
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

    private func open(_ url: URL) throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - The migration

    func testMigration_v13ToV14_everyRowUnchanged_routinesOpenWithNoWeekdays_aWeekdayWriteSurvivesReopening() throws {
        XCTAssertEqual(fitLogStoreSchemaVersion, 14, "this test proves the v13 → v14 migration")
        let src = fixtureURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "v13 fixture missing at \(src.path)")
        let dst = tempDir.appendingPathComponent("store-v13.sqlite")
        try FileManager.default.copyItem(at: src, to: dst)

        // BEFORE: every row of every table, straight from the v13 file.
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
        let readinessBefore = rawRows(dst, "SELECT Z_PK FROM ZREADINESSDAY")

        // The fixture's shape, as measured.
        XCTAssertEqual(sessionsBefore.count, 20)
        XCTAssertEqual(setsBefore.count, 180)
        XCTAssertEqual(routinesBefore.count, 6)
        XCTAssertEqual(entriesBefore.count, 22)
        XCTAssertEqual(customBefore.count, 3)
        XCTAssertEqual(memoriesBefore.count, 1)
        XCTAssertEqual(weighInsBefore.count, 1)
        XCTAssertEqual(notesBefore.count, 19)
        XCTAssertEqual(turnsBefore.count, 0, "the v13 fixture's AgentTurn table is empty")
        XCTAssertEqual(readinessBefore.count, 0, "the v13 fixture's ReadinessDay table is empty")

        var writtenID: UUID?
        do {
            // Open under the CURRENT (v14) schema → the real SwiftData lightweight migration (field-add).
            let container = try open(dst)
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
                row([$0.id.uuidString, $0.sessionID.uuidString, $0.exerciseID, $0.variationKey, $0.text,
                     d($0.createdAt), s($0.audioPath), n($0.durationSec)])
            }.sorted(), notesBefore, "every exercise note unchanged")
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<BodyweightEntry>()).map {
                row([$0.id.uuidString, n($0.weightKg), d($0.loggedAt), s($0.note)])
            }.sorted(), weighInsBefore, "the weigh-in unchanged")
            let routines = try ctx.fetch(FetchDescriptor<Routine>())
            XCTAssertEqual(routines.map {
                row([$0.id.uuidString, $0.name, d($0.createdAt), n($0.sortOrder)])
            }.sorted(), routinesBefore, "every routine unchanged — name, createdAt, sortOrder")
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
            XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<ReadinessDay>()), 0, "ReadinessDay still empty")

            // Sampled figures, stated outright.
            XCTAssertEqual(sessions.count, 20)
            XCTAssertEqual(sets.count, 180)
            XCTAssertEqual(sets.map(\.reps).reduce(0, +), 898)

            // THE NEW FIELD: all six routines open with NO weekdays — nil, never 0; no backfill.
            XCTAssertEqual(routines.count, 6)
            for routine in routines {
                XCTAssertNil(routine.weekdayMask, "\(routine.name) migrates with no weekdays")
                XCTAssertEqual(routine.weekdays, [], "\(routine.name) has no weekdays")
            }

            // A weekday value written after the migration (Monday and Thursday, through the executor's write).
            let first = try XCTUnwrap(routines.sorted { $0.sortOrder < $1.sortOrder }.first)
            writtenID = first.id
            try WriteCommandExecutor(context: ctx).setRoutineWeekdays(first, to: [2, 5], origin: .userUI)
            XCTAssertEqual(first.weekdayMask, 0b0010010)
        }

        // Reopen the store from disk: the value is there, and nothing else moved.
        let reopened = ModelContext(try open(dst))
        let routinesAfter = try reopened.fetch(FetchDescriptor<Routine>())
        let written = try XCTUnwrap(routinesAfter.first { $0.id == writtenID })
        XCTAssertEqual(written.weekdayMask, 0b0010010, "the weekdays read back after reopening")
        XCTAssertEqual(written.weekdays, [2, 5])
        XCTAssertEqual(routinesAfter.filter { $0.id != writtenID }.map(\.weekdayMask), Array(repeating: nil, count: 5),
                       "the other five routines still have no weekdays")
        XCTAssertEqual(routinesAfter.map {
            row([$0.id.uuidString, $0.name, d($0.createdAt), n($0.sortOrder)])
        }.sorted(), routinesBefore, "every routine's other fields unchanged by the write")
        XCTAssertEqual(try reopened.fetchCount(FetchDescriptor<WorkoutSet>()), 180)
        XCTAssertEqual(try reopened.fetchCount(FetchDescriptor<RoutineExercise>()), 22)
    }
}
