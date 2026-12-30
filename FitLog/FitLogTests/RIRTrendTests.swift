import XCTest
import SwiftData
@testable import FitLog

/// RIR trend series (`sessionAverageRIRSeries`). Read-only over rir/setKind/sessionID/
/// status/startedAt — no schema change. Session-average over WORKING sets with a
/// NON-NIL rir; nil excluded (never treated as 0); rir==0 included; a session with no
/// rir on any working set produces no point; abandoned sessions excluded.
final class RIRTrendTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    private let sA = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000A0")! // rir [2,3,4] → 3.0
    private let sB = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000B0")! // rir [nil,2,nil,4] → 3.0
    private let sC = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000C0")! // working rir 3 + warmup rir 0 → 3.0
    private let sD = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000D0")! // all nil → no point
    private let sE = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000E0")! // active → excluded
    private let sF = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000F0")! // rir [0,0,2] → 2/3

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

    private func session(_ id: UUID, start: Date, status: String) {
        context.insert(WorkoutSession(
            id: id, startedAt: start, finishedAt: status == "finished" ? start.addingTimeInterval(3600) : nil,
            dayKey: "2026-05-01", status: status, lastInteractionAt: start
        ))
    }

    /// Adds a set with the given rir (Int? — nil means not logged) and kind.
    private func set(_ sid: UUID, rir: Int?, kind: String = "working", order: Int) {
        context.insert(WorkoutSet(
            sessionID: sid, exerciseID: "bench_press",
            variationKey: "bench_press|angle=flat|equipment=barbell",
            externalLoadKg: 60, reps: 5, rir: rir, orderIndex: order, setKind: kind, loggedAt: base
        ))
    }

    private func seed() throws {
        session(sA, start: day(0), status: "finished")
        set(sA, rir: 2, order: 1); set(sA, rir: 3, order: 2); set(sA, rir: 4, order: 3)

        session(sB, start: day(1), status: "finished")
        set(sB, rir: nil, order: 1); set(sB, rir: 2, order: 2)
        set(sB, rir: nil, order: 3); set(sB, rir: 4, order: 4)

        session(sC, start: day(2), status: "finished")
        set(sC, rir: 3, kind: "working", order: 1)
        set(sC, rir: 0, kind: "warmup", order: 2)   // warmup with rir → must be excluded

        session(sD, start: day(3), status: "finished")
        set(sD, rir: nil, order: 1); set(sD, rir: nil, order: 2)

        session(sE, start: day(4), status: "active")
        set(sE, rir: 2, order: 1)

        session(sF, start: day(5), status: "finished")
        set(sF, rir: 0, order: 1); set(sF, rir: 0, order: 2); set(sF, rir: 2, order: 3)

        try context.save()
    }

    private func byDate() throws -> [Date: Double] {
        Dictionary(uniqueKeysWithValues: try repo.sessionAverageRIRSeries().map { ($0.date, $0.value) })
    }

    func testAverage_knownRIRs() throws {
        XCTAssertEqual(try XCTUnwrap(try byDate()[day(0)]), 3.0, accuracy: 0.0001)  // (2+3+4)/3
    }

    func testMixedNilNonNil_excludesNil() throws {
        // nil sets dropped → average over [2, 4] = 3.0 (not (2+4)/4).
        XCTAssertEqual(try XCTUnwrap(try byDate()[day(1)]), 3.0, accuracy: 0.0001)
    }

    func testWarmupWithRIR_excluded() throws {
        // Warmup rir 0 excluded → average over the single working set (rir 3) = 3.0, not 1.5.
        XCTAssertEqual(try XCTUnwrap(try byDate()[day(2)]), 3.0, accuracy: 0.0001)
    }

    func testAllNilRIR_producesNoPoint() throws {
        XCTAssertNil(try byDate()[day(3)], "A finished session with no rir on any working set = gap")
    }

    func testAbandonedSessionExcluded() throws {
        XCTAssertNil(try byDate()[day(4)], "Active/abandoned session excluded")
    }

    func testRIRZeroIncluded_notTreatedAsNil() throws {
        // rir [0, 0, 2] → 2/3 ≈ 0.667. If 0 were dropped like nil, this would be 2.0.
        XCTAssertEqual(try XCTUnwrap(try byDate()[day(5)]), 2.0 / 3.0, accuracy: 0.0001)
    }

    /// P18 — the series plots the one average-RIR function: working sets RIR 1, 2, 2 and one with none give 5/3
    /// (a missing RIR counted as 0 would give 5/4); a finished workout whose working sets have no RIR has no point.
    /// Seeded here, not in `seed()`, so the other tests' fixture is untouched.
    func testAverageRIRSeries_missingLeftOut_isFiveThirds() throws {
        let mixed = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000A1")!
        let noRIR = UUID(uuidString: "EEEE0000-0000-0000-0000-0000000000B1")!
        session(mixed, start: day(6), status: "finished")
        set(mixed, rir: 1, order: 1); set(mixed, rir: 2, order: 2)
        set(mixed, rir: 2, order: 3); set(mixed, rir: nil, order: 4)
        session(noRIR, start: day(7), status: "finished")
        set(noRIR, rir: nil, order: 1); set(noRIR, rir: nil, order: 2)
        try context.save()

        let points = try byDate()
        XCTAssertEqual(try XCTUnwrap(points[day(6)]), 5.0 / 3.0, accuracy: 1e-9, "a missing RIR is left out")
        XCTAssertNil(points[day(7)], "no RIR on any working set → no point")
    }
}
