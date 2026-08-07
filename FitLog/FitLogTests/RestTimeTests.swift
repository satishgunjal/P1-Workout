import XCTest
import SwiftData
@testable import FitLog

/// Rest-time metric (`WorkoutRepository.averageRestByExercise`). Read-only over
/// existing signals (loggedAt, setKind, sessionID, status). Fixture exercises every
/// LOCKED rule: warmups excluded but don't break the chain, sub-15s and over-8min gaps
/// dropped, no cross-session gap, abandoned session excluded, per-exercise average.
final class RestTimeTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
        try seed()
    }

    // MARK: - Fixture

    private let base = { () -> Date in
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: "2026-05-01 08:00:00")!
    }()

    private func addSession(_ id: UUID, startedAt: Date, dayKey: String, status: String) {
        context.insert(WorkoutSession(
            id: id, startedAt: startedAt, finishedAt: status == "finished" ? startedAt.addingTimeInterval(3600) : nil,
            dayKey: dayKey, status: status, lastInteractionAt: startedAt
        ))
    }

    private var order = 0
    private func addSet(_ session: UUID, _ exercise: String, at date: Date, kind: String = "working") {
        order += 1
        context.insert(WorkoutSet(
            sessionID: session, exerciseID: exercise, variationKey: exercise,
            externalLoadKg: 60, reps: 5, orderIndex: order, setKind: kind, loggedAt: date
        ))
    }

    private let sessA = UUID(uuidString: "AAAA0000-0000-0000-0000-000000000001")!
    private let sessB = UUID(uuidString: "BBBB0000-0000-0000-0000-000000000002")!
    private let sessC = UUID(uuidString: "CCCC0000-0000-0000-0000-000000000003")!

    private func seed() throws {
        addSession(sessA, startedAt: base, dayKey: "2026-05-01", status: "finished")
        addSession(sessB, startedAt: base.addingTimeInterval(8 * 86400), dayKey: "2026-05-09", status: "finished")
        addSession(sessC, startedAt: base.addingTimeInterval(9 * 86400), dayKey: "2026-05-10", status: "active")

        func a(_ s: Double) -> Date { base.addingTimeInterval(s) }
        func b(_ s: Double) -> Date { base.addingTimeInterval(8 * 86400 + s) }
        func c(_ s: Double) -> Date { base.addingTimeInterval(9 * 86400 + s) }

        // Session A — Bench: working chain 100,220,320,325,1000 with a warmup at 130.
        // Working-to-working gaps: 120 (valid), 100 (valid), 5 (drop <15), 675 (drop >480).
        addSet(sessA, "bench_press", at: a(100))
        addSet(sessA, "bench_press", at: a(130), kind: "warmup")   // between working sets — must NOT split the 100→220 gap
        addSet(sessA, "bench_press", at: a(220))
        addSet(sessA, "bench_press", at: a(320))
        addSet(sessA, "bench_press", at: a(325))
        addSet(sessA, "bench_press", at: a(1000))

        // Session A — Squat: warmup then two working sets. Working gap 120 (valid).
        // If the warmup counted, the average/count would differ → proves warmup exclusion.
        addSet(sessA, "squat", at: a(2000), kind: "warmup")
        addSet(sessA, "squat", at: a(2060))
        addSet(sessA, "squat", at: a(2180))

        // Session A — Deadlift: a single working set → not a rest candidate → absent.
        addSet(sessA, "deadlift", at: a(3000))

        // Session B — Bench: gap 260 (valid). Proves no cross-session gap A→B is counted.
        addSet(sessB, "bench_press", at: b(0))
        addSet(sessB, "bench_press", at: b(260))

        // Session B — OHP: two working sets 600s apart (>480) → candidate, 0 valid gaps (low-data).
        addSet(sessB, "overhead_press", at: b(0))
        addSet(sessB, "overhead_press", at: b(600))

        // Session C (ACTIVE) — Bench: a perfectly valid 100s gap that MUST be excluded.
        addSet(sessC, "bench_press", at: c(0))
        addSet(sessC, "bench_press", at: c(100))

        try context.save()
    }

    private func byExercise(_ range: DateInterval? = nil) throws -> [String: ExerciseRestAverage] {
        Dictionary(uniqueKeysWithValues: try repo.averageRestByExercise(range: range).map { ($0.exerciseID, $0) })
    }

    // MARK: - Tests

    func testBench_averagesValidGapsAcrossFinishedSessions_excludesDropsAndActive() throws {
        let m = try byExercise()
        let bench = try XCTUnwrap(m["bench_press"])
        // Valid gaps: A[120,100] + B[260] = 3 gaps; C(active) 100 excluded; 5s & 675s dropped.
        XCTAssertEqual(bench.sampleCount, 3, "Only in-clamp, in-session, finished gaps count")
        XCTAssertEqual(bench.averageSeconds, (120 + 100 + 260) / 3.0, accuracy: 0.001)
    }

    func testSquat_warmupExcludedWithoutBreakingChain() throws {
        let squat = try XCTUnwrap(try byExercise()["squat"])
        XCTAssertEqual(squat.sampleCount, 1, "Warmup is not a working set; single working gap")
        XCTAssertEqual(squat.averageSeconds, 120, accuracy: 0.001)
    }

    func testDeadlift_singleWorkingSetIsNotACandidate() throws {
        XCTAssertNil(try byExercise()["deadlift"], "One working set can't have rest → not returned")
    }

    func testOHP_allGapsClampedOut_isLowDataCandidate() throws {
        let ohp = try XCTUnwrap(try byExercise()["overhead_press"])
        XCTAssertEqual(ohp.sampleCount, 0, "≥2 sets but the only gap (600s) exceeds 8min → 0 valid gaps")
    }

    func testRange_scopesBySetLoggedAt() throws {
        // Window covers only Session A (base .. base+1 day): bench A[120,100] avg 110, count 2.
        let range = DateInterval(start: base.addingTimeInterval(-3600), end: base.addingTimeInterval(86400))
        let m = try byExercise(range)
        let bench = try XCTUnwrap(m["bench_press"])
        XCTAssertEqual(bench.sampleCount, 2)
        XCTAssertEqual(bench.averageSeconds, 110, accuracy: 0.001)
        XCTAssertNil(m["overhead_press"], "OHP is in Session B, outside the window")
    }

    func testEmpty_whenNoFinishedRestData() throws {
        // A window before any data → no candidates.
        let range = DateInterval(start: base.addingTimeInterval(-100 * 86400), end: base.addingTimeInterval(-50 * 86400))
        XCTAssertTrue(try repo.averageRestByExercise(range: range).isEmpty)
    }
}
