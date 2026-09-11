#if DEBUG
import Foundation
import SwiftData
import SQLite3
@testable import FitLog

/// Per-case fixture-reset infrastructure for the golden harness (Phase 5.3 — write-op support).
///
/// The harness runs cases against `store-v12.sqlite`. Read-only cases could share one temp copy, but a
/// WRITE case mutates the store and would pollute the next case — so every case must start from a PRISTINE
/// fixture. This helper is the SINGLE shared path used by BOTH `GoldenHarnessTests` (the API-driven harness)
/// and `GoldenFixtureResetTests` (the deterministic proof); there is no parallel reset path.
///
/// Flow:
/// - `makeMaster()` once per run: copy the committed fixture (+ any WAL sidecars) to a TEMP master, then
///   WAL-checkpoint it into a self-contained single file. The committed fixture is NEVER mutated. The master
///   is never opened by SwiftData, so it never re-grows sidecars — every copy from it is complete.
/// - `reset(from:into:)` per case: copy the master → a fresh per-case file, open a FRESH `ModelContainer`
///   (never reuse a container over a swapped file — stale cache), and assert the copy matches the frozen
///   reference shape.
///
/// See `docs/testing-the-agent.md` (Per-case fixture-reset infra).
enum GoldenFixtureReset {

    /// The persisted entity-type counts of `store-v12.sqlite`.
    ///
    /// **Measured 2026-09-01 from `store-v12.sqlite` (checkpointed complete load); frozen integrity reference —
    /// do NOT re-derive from the fixture.** The whole point of the integrity checks is that a swapped or
    /// corrupt fixture must FAIL the assertion, so this is a fixed constant, never a recomputation.
    static let referenceShape: [String: Int] = [
        "WorkoutSession": 20,
        "WorkoutSet": 180,
        "ExerciseNote": 19,
        "BodyweightEntry": 1,
        "Routine": 6,
        "RoutineExercise": 22,
        "CustomExercise": 3,
        "AgentTurn": 0,
        "AgentMemory": 1,
    ]

    enum ResetError: Error, CustomStringConvertible {
        case fixtureMissing(String)
        case checkpointFailed(String)
        case shapeMismatch(expected: [String: Int], actual: [String: Int])

        var description: String {
            switch self {
            case .fixtureMissing(let path):
                return "golden fixture missing at \(path)"
            case .checkpointFailed(let msg):
                return "WAL checkpoint failed: \(msg)"
            case .shapeMismatch(let expected, let actual):
                // Name only the entity types that differ, expected vs actual — never a silent pass.
                let diffs = expected.keys.sorted()
                    .filter { expected[$0] != actual[$0] }
                    .map { "\($0): expected \(expected[$0] ?? -1), got \(actual[$0] ?? -1)" }
                    .joined(separator: "; ")
                return "fixture shape mismatch — \(diffs.isEmpty ? "\(actual) vs \(expected)" : diffs)"
            }
        }
    }

    /// The committed fixture, resolved relative to THIS file (it sits in `Fixtures/` beside the test sources).
    static func committedFixtureURL(from filePath: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/store-v12.sqlite")
    }

    /// A checkpointed, self-contained master copy of the committed fixture, plus the temp dir holding it.
    /// The caller removes `dir` when the run is done.
    struct Master {
        let dir: URL
        let url: URL
    }

    /// Build the run-start master: copy the committed fixture (with any sidecars) into a temp dir and
    /// WAL-checkpoint it into a single self-contained file. The committed fixture is untouched.
    static func makeMaster() throws -> Master {
        let fm = FileManager.default
        let src = committedFixtureURL()
        guard fm.fileExists(atPath: src.path) else { throw ResetError.fixtureMissing(src.path) }

        let dir = fm.temporaryDirectory.appendingPathComponent("golden-master-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let master = dir.appendingPathComponent("store-v12.sqlite")

        // Copy the .sqlite AND any WAL/SHM sidecars present — copying only the .sqlite would give an
        // incomplete DB if the fixture were ever shipped mid-WAL. (Today it is already checkpointed.)
        try fm.copyItem(at: src, to: master)
        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: src.path + suffix)
            if fm.fileExists(atPath: sidecar.path) {
                try fm.copyItem(at: sidecar, to: URL(fileURLWithPath: master.path + suffix))
            }
        }
        // Consolidate into a single self-contained file so per-case copies (which copy the .sqlite only)
        // are always complete, and the master never has to be opened by SwiftData (sidecar-respawn trap).
        try checkpoint(master)
        return Master(dir: dir, url: master)
    }

    /// WAL-checkpoint (TRUNCATE) a store file via the SQLite C API, consolidating any WAL into the main file.
    static func checkpoint(_ url: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(db)
            throw ResetError.checkpointFailed(msg)
        }
        defer { sqlite3_close(db) }
        var logFrames: Int32 = 0
        var checkpointed: Int32 = 0
        guard sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_TRUNCATE, &logFrames, &checkpointed) == SQLITE_OK else {
            throw ResetError.checkpointFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    /// A fresh per-case store: its file, its own container, and a context over it.
    struct PerCaseStore {
        let url: URL
        let container: ModelContainer
        let context: ModelContext
    }

    /// Reset for one case: copy the master to a fresh file, open a FRESH container, and assert the copy
    /// matches the frozen reference shape (rule 15 — the helper confirms it did its job). The container is
    /// held by the returned value; dropping it (and removing the enclosing dir at run end) tears it down.
    static func reset(from master: URL, into dir: URL) throws -> PerCaseStore {
        let fm = FileManager.default
        let url = dir.appendingPathComponent("case-\(UUID().uuidString).sqlite")
        try fm.copyItem(at: master, to: url)

        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let actual = try measureShape(context: context)
        guard actual == referenceShape else {
            throw ResetError.shapeMismatch(expected: referenceShape, actual: actual)
        }
        return PerCaseStore(url: url, container: container, context: context)
    }

    /// Count every persisted entity type over an open context. The SINGLE integrity measurement both checks
    /// read from — `reset` (per case) and the run-start probe.
    static func measureShape(context: ModelContext) throws -> [String: Int] {
        [
            "WorkoutSession": try context.fetchCount(FetchDescriptor<WorkoutSession>()),
            "WorkoutSet": try context.fetchCount(FetchDescriptor<WorkoutSet>()),
            "ExerciseNote": try context.fetchCount(FetchDescriptor<ExerciseNote>()),
            "BodyweightEntry": try context.fetchCount(FetchDescriptor<BodyweightEntry>()),
            "Routine": try context.fetchCount(FetchDescriptor<Routine>()),
            "RoutineExercise": try context.fetchCount(FetchDescriptor<RoutineExercise>()),
            "CustomExercise": try context.fetchCount(FetchDescriptor<CustomExercise>()),
            "AgentTurn": try context.fetchCount(FetchDescriptor<AgentTurn>()),
            "AgentMemory": try context.fetchCount(FetchDescriptor<AgentMemory>()),
        ]
    }

    /// Assert an open store matches the frozen reference shape; throws `shapeMismatch` naming the diffs.
    static func assertShape(context: ModelContext) throws {
        let actual = try measureShape(context: context)
        guard actual == referenceShape else {
            throw ResetError.shapeMismatch(expected: referenceShape, actual: actual)
        }
    }

    // MARK: - Active-session fixture (Family 2, Build 2b) — INPUT-ONLY infra

    /// The committed `store-v12` is ALL-FINISHED — its 3a active-session block is the constant "No active
    /// workout session." line (the 3b-0 alignment relies on that). Write-tool goldens that need a NON-empty
    /// active block (finish_session, logging into the active session) need a DIFFERENT store. This builds one
    /// programmatically — ONE active session + two logged sets — in a fresh temp store, checkpointed like the
    /// v12 master. It is CODE-BUILT (not a committed binary): a faithful captured binary needs the device
    /// backup-restore recipe, and generating one requires running the build. It does NOT read or touch
    /// `store-v12`, so the v12 constant-block alignment is unaffected. No graded golden uses it yet — infra
    /// for a later grading step. See `docs/testing-the-agent.md` (active-session fixture).
    static let activeReferenceShape: [String: Int] = [
        "WorkoutSession": 1,   // one ACTIVE session
        "WorkoutSet": 2,       // two logged sets
        "ExerciseNote": 0, "BodyweightEntry": 0, "Routine": 0, "RoutineExercise": 0,
        "CustomExercise": 0, "AgentTurn": 0, "AgentMemory": 0,
    ]

    /// Build the active-session master (temp dir + a self-contained, checkpointed store file). Caller removes
    /// `dir` when done. Mirrors `makeMaster`'s return shape so future goldens reset from it identically.
    static func makeActiveMaster() throws -> Master {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("golden-active-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("active-session-master.sqlite")   // code-built temp; NOT a schema version
        try buildActiveStore(at: url)   // container is scoped inside → released before the checkpoint
        try checkpoint(url)             // consolidate WAL into the single file (self-contained copies)
        return Master(dir: dir, url: url)
    }

    /// Populate a fresh store at `url` with ONE active session + two working sets, then release the container.
    private static func buildActiveStore(at url: URL) throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let session = WorkoutSession(dayKey: "2026-09-04")   // status defaults "active"
        context.insert(session)
        context.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                                  externalLoadKg: 60, reps: 5, orderIndex: 1, setKind: "working", loadMode: "external"))
        context.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                                  externalLoadKg: 62.5, reps: 5, orderIndex: 2, setKind: "working", loadMode: "external"))
        try context.save()
    }
}
#endif
