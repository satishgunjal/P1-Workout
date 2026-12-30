import XCTest
import SwiftData
@testable import FitLog

/// Workout duration & density series (`sessionDurationSeries` / `sessionDensitySeries`).
/// Read-only over startedAt/finishedAt/status + existing `sessionVolume` — no schema
/// change. Fixture covers: a known finished session, an active (nil-finishedAt)
/// session, a status-finished-but-nil-finishedAt session, a sub-60s session, and a
/// nil-bodyweight session whose density is understated (reps-only fallback), not zeroed.
final class DurationDensityTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    // Fixed session ids so we can look points up by session.
    private let sA = UUID(uuidString: "DDDD0000-0000-0000-0000-0000000000A0")! // finished 60min, vol 500
    private let sB = UUID(uuidString: "DDDD0000-0000-0000-0000-0000000000B0")! // active (nil finishedAt)
    private let sC = UUID(uuidString: "DDDD0000-0000-0000-0000-0000000000C0")! // status finished, finishedAt nil
    private let sD = UUID(uuidString: "DDDD0000-0000-0000-0000-0000000000D0")! // sub-60s
    private let sE = UUID(uuidString: "DDDD0000-0000-0000-0000-0000000000E0")! // nil bodyweight, understated

    private let base: Date = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: "2026-05-01 08:00:00")!
    }()

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        repo = WorkoutRepository(context: context)
        try seed()
    }

    private func day(_ n: Int) -> Date { base.addingTimeInterval(Double(n) * 86400) }

    private func session(_ id: UUID, start: Date, finish: Date?, status: String, bw: Double?) {
        context.insert(WorkoutSession(
            id: id, startedAt: start, finishedAt: finish, dayKey: "2026-05-01",
            status: status, lastInteractionAt: start, bodyweightKg: bw
        ))
    }

    private func barbell(_ sid: UUID, _ loadKg: Double, _ reps: Int, order: Int = 1) {
        context.insert(WorkoutSet(
            sessionID: sid, exerciseID: "bench_press",
            variationKey: "bench_press|angle=flat|equipment=barbell",
            externalLoadKg: loadKg, reps: reps, orderIndex: order, setKind: "working", loggedAt: base
        ))
    }

    private func seed() throws {
        // sA — finished, exactly 60 min, one barbell set 100×5 → volume 500 kg.
        session(sA, start: day(0), finish: day(0).addingTimeInterval(3600), status: "finished", bw: 80)
        barbell(sA, 100, 5)

        // sB — active, no finishedAt → excluded from both series.
        session(sB, start: day(1), finish: nil, status: "active", bw: 80)
        barbell(sB, 100, 5)

        // sC — status "finished" but finishedAt nil (defensive) → excluded from both.
        session(sC, start: day(2), finish: nil, status: "finished", bw: 80)
        barbell(sC, 100, 5)

        // sD — finished but only 30s long → in DURATION, excluded from DENSITY.
        session(sD, start: day(3), finish: day(3).addingTimeInterval(30), status: "finished", bw: 80)
        barbell(sD, 100, 5)

        // sE — finished 60 min, NIL bodyweight. Barbell 100×5 (vol 500) + a pull-up
        // bodyweight set that falls back to reps-only (contributes 0) → density
        // understated to 500/60, NOT zero.
        session(sE, start: day(4), finish: day(4).addingTimeInterval(3600), status: "finished", bw: nil)
        barbell(sE, 100, 5, order: 1)
        context.insert(WorkoutSet(
            sessionID: sE, exerciseID: "pull_up",
            variationKey: "pull_up|grip_direction=overhand|grip_width=standard",
            externalLoadKg: 0, reps: 8, orderIndex: 2, setKind: "working", loggedAt: base
        ))

        try context.save()
    }

    private func durationByDate() throws -> [Date: Double] {
        Dictionary(uniqueKeysWithValues: try repo.sessionDurationSeries().map { ($0.date, $0.value) })
    }
    private func densityByDate() throws -> [Date: Double] {
        Dictionary(uniqueKeysWithValues: try repo.sessionDensitySeries().map { ($0.date, $0.value) })
    }

    // MARK: - Duration

    func testDuration_valuesAndExclusions() throws {
        let d = try durationByDate()
        // sA (60 min), sD (0.5 min), sE (60 min) present; sB (active) and sC (nil finishedAt) absent.
        XCTAssertEqual(d.count, 3)
        XCTAssertEqual(try XCTUnwrap(d[day(0)]), 60, accuracy: 0.0001)      // sA wall-clock minutes
        XCTAssertEqual(try XCTUnwrap(d[day(4)]), 60, accuracy: 0.0001)      // sE
        XCTAssertNil(d[day(1)], "Active session excluded")
        XCTAssertNil(d[day(2)], "Finished-but-nil-finishedAt excluded")
    }

    func testDuration_includesSub60sSession() throws {
        let d = try durationByDate()
        XCTAssertEqual(try XCTUnwrap(d[day(3)]), 0.5, accuracy: 0.0001, "Sub-60s session still appears on the duration chart")
    }

    // MARK: - Density

    func testDensity_valueAndExclusions() throws {
        let d = try densityByDate()
        // sA = 500 kg / 60 min; sE present (understated); sB/sC/sD excluded.
        XCTAssertEqual(try XCTUnwrap(d[day(0)]), 500.0 / 60.0, accuracy: 0.0001)
        XCTAssertNil(d[day(1)], "Active session excluded")
        XCTAssertNil(d[day(2)], "Finished-but-nil-finishedAt excluded")
    }

    func testDensity_excludesSub60sSession() throws {
        XCTAssertNil(try densityByDate()[day(3)], "Sub-60s session excluded from density (60s floor)")
    }

    func testDensity_nilBodyweightUnderstatedNotZero() throws {
        let d = try densityByDate()
        let sEDensity = try XCTUnwrap(d[day(4)])
        // Pull-up (nil bodyweight) contributes 0 → density from the barbell only, understated
        // but positive: 500 / 60. Explicitly NOT zeroed.
        XCTAssertGreaterThan(sEDensity, 0)
        XCTAssertEqual(sEDensity, 500.0 / 60.0, accuracy: 0.0001, "Reps-only fallback understates, never zeroes")
    }

    /// P17 — the series point is volume ÷ EXACT minutes, and it is the one density function's value. A workout of
    /// 2,750 s (45 min 50 s) and 5,000 kg plots 5000 / (2750 / 60) = 109.09…; whole minutes (5000 / 45 = 111.11…)
    /// fail it. Seeded here, not in `seed()`, so the other tests' counts are untouched.
    func testDensitySeries_isVolumeOverExactMinutes() throws {
        let id = UUID(uuidString: "DDDD0000-0000-0000-0000-0000000000F0")!
        let start = day(5)
        session(id, start: start, finish: start.addingTimeInterval(2750), status: "finished", bw: 80)
        for order in 1...5 { barbell(id, 100, 10, order: order) }   // 5 × 100 kg × 10 = 5,000 kg
        try context.save()

        let expected = 5000 / (2750 / 60.0)
        let point = try XCTUnwrap(try densityByDate()[start])
        XCTAssertEqual(point, expected, accuracy: 1e-9, "volume ÷ exact minutes, never whole minutes")
        let workout = try XCTUnwrap(try context.fetch(FetchDescriptor<WorkoutSession>()).first { $0.id == id })
        let shared = try XCTUnwrap(try repo.sessionDensityKgPerMinute(for: workout))
        XCTAssertEqual(shared, expected, accuracy: 1e-9, "the series plots the one density function's value")
    }
}
