import XCTest
import SwiftData
@testable import FitLog

/// Note ↔ performance simple pairing (`notedSessionsWithVolume`). Read-only over
/// note/status/startedAt + existing `sessionVolume` — no schema change. Finished +
/// non-empty-note sessions only, most-recent-first, volume via the existing path
/// (incl. reps-only fallback, never zeroed for a nil-bodyweight understatement).
final class NotePerformanceTests: XCTestCase {

    var container: ModelContainer!
    var context: ModelContext!
    var repo: WorkoutRepository!

    private let sA = UUID(uuidString: "F00D0000-0000-0000-0000-0000000000A0")! // finished, noted, vol 500
    private let sB = UUID(uuidString: "F00D0000-0000-0000-0000-0000000000B0")! // finished, no note (nil)
    private let sC = UUID(uuidString: "F00D0000-0000-0000-0000-0000000000C0")! // finished, empty note
    private let sD = UUID(uuidString: "F00D0000-0000-0000-0000-0000000000D0")! // active, noted
    private let sE = UUID(uuidString: "F00D0000-0000-0000-0000-0000000000E0")! // finished, noted, nil bw
    private let sF = UUID(uuidString: "F00D0000-0000-0000-0000-0000000000F0")! // finished, noted, newest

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

    private func session(_ id: UUID, start: Date, status: String, note: String?, bw: Double? = 80) {
        context.insert(WorkoutSession(
            id: id, startedAt: start, finishedAt: status == "finished" ? start.addingTimeInterval(3600) : nil,
            dayKey: "2026-05-01", status: status, lastInteractionAt: start, note: note, bodyweightKg: bw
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
        session(sA, start: day(0), status: "finished", note: "great session"); barbell(sA, 100, 5) // vol 500
        session(sB, start: day(1), status: "finished", note: nil);            barbell(sB, 100, 5)
        session(sC, start: day(2), status: "finished", note: "");             barbell(sC, 100, 5)
        session(sD, start: day(3), status: "active",   note: "abandoned mid-workout"); barbell(sD, 100, 5)

        // sE — nil bodyweight: barbell 100×5 (500) + a pull-up bodyweight set that falls
        // back to reps-only (contributes 0) → volume 500, understated, NOT zero.
        session(sE, start: day(4), status: "finished", note: "pr day", bw: nil)
        barbell(sE, 100, 5, order: 1)
        context.insert(WorkoutSet(
            sessionID: sE, exerciseID: "pull_up",
            variationKey: "pull_up|grip_direction=overhand|grip_width=standard",
            externalLoadKg: 0, reps: 8, orderIndex: 2, setKind: "working", loggedAt: base
        ))

        session(sF, start: day(6), status: "finished", note: "leg day"); barbell(sF, 80, 5) // newest

        try context.save()
    }

    func testNotedSession_appearsWithVolume() throws {
        let a = try XCTUnwrap(try repo.notedSessionsWithVolume().first { $0.id == sA })
        XCTAssertEqual(a.note, "great session")
        XCTAssertEqual(a.volumeKg, 500, accuracy: 0.0001)   // 100 × 5
    }

    func testNoNote_excluded() throws {
        XCTAssertNil(try repo.notedSessionsWithVolume().first { $0.id == sB }, "nil note → excluded")
    }

    func testEmptyNote_excluded() throws {
        XCTAssertNil(try repo.notedSessionsWithVolume().first { $0.id == sC }, "empty-string note → excluded")
    }

    func testAbandonedWithNote_excluded() throws {
        XCTAssertNil(try repo.notedSessionsWithVolume().first { $0.id == sD }, "active/abandoned session excluded")
    }

    func testOrder_mostRecentFirst() throws {
        let ids = try repo.notedSessionsWithVolume().map(\.id)
        XCTAssertEqual(ids, [sF, sE, sA], "most-recent-first by startedAt (day6, day4, day0)")
    }

    func testNilBodyweight_volumeRepsOnlyFallbackNotZero() throws {
        let e = try XCTUnwrap(try repo.notedSessionsWithVolume().first { $0.id == sE })
        // Pull-up (nil bodyweight) contributes 0 → volume from the barbell only: 500.
        XCTAssertEqual(e.volumeKg, 500, accuracy: 0.0001, "reps-only fallback understates, never zeroes")
        XCTAssertGreaterThan(e.volumeKg, 0)
        XCTAssertTrue(e.usedRepsOnlyFallback, "fallback flagged because the pull-up couldn't be weighted")
    }
}
