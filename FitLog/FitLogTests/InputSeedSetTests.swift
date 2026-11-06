import XCTest
import SwiftData
@testable import FitLog

/// The logger's inputs follow the "Last time" highlight (CLAUDE.md #5, docs/features/logger.md "Load entry"):
/// `WorkoutRepository.inputSeedSet` returns last time's (N+1)th working set of the variation, N being the current
/// session's working sets of that key — counted from the STORE — and past last time's count, or with no history,
/// `lastWorkingSet`. In-memory store.
@MainActor
final class InputSeedSetTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    private let lb = { (x: Double) in x / 2.20462 }
    private let bench = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let squat = "squat|bar_position=high_bar|stance=standard"
    private let pullUp = "pull_up|grip_direction=neutral|grip_width=standard"
    private let today = "2026-11-04"

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }
    override func tearDown() { ctx = nil; repo = nil; super.tearDown() }

    // MARK: - Fixture

    private var order = 0

    private func session(_ dayKey: String, hour: Int = 9, status: String = "finished") -> WorkoutSession {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        let start = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
        let s = WorkoutSession(startedAt: start, finishedAt: status == "finished" ? start.addingTimeInterval(3600) : nil,
                               dayKey: dayKey, status: status, lastInteractionAt: start, bodyweightKg: 80)
        ctx.insert(s)
        return s
    }

    @discardableResult
    private func add(_ s: WorkoutSession, _ variationKey: String, _ exerciseID: String = "bench_press",
                     kg: Double? = nil, reps: Int, kind: String = "working", mode: LoadMode = .external,
                     stack: Int? = nil, band: String? = nil) -> WorkoutSet {
        order += 1
        let set = WorkoutSet(sessionID: s.id, exerciseID: exerciseID, variationKey: variationKey,
                             externalLoadKg: kg, reps: reps, orderIndex: order, setKind: kind,
                             loadMode: mode.rawValue, stackPosition: stack, bandLabel: band)
        ctx.insert(set)
        return set
    }

    /// An older bench session (165 × 8 × 3), then last time (2026-11-01): a warm-up and 175 × 7 · 175 × 6 · 155 × 6 ·
    /// 155 × 5. Returns last time's session.
    @discardableResult
    private func seedBenchHistory() -> WorkoutSession {
        let older = session("2026-10-25")
        for _ in 0..<3 { add(older, bench, kg: lb(165), reps: 8) }
        let last = session("2026-11-01")
        add(last, bench, kg: lb(95), reps: 10, kind: "warmup")
        for (load, reps) in [(175.0, 7), (175, 6), (155, 6), (155, 5)] { add(last, bench, kg: lb(load), reps: reps) }
        return last
    }

    private func seed(_ key: String, _ current: WorkoutSession) throws -> WorkoutSet? {
        try repo.inputSeedSet(variationKey: key, currentSessionID: current.id, dayKey: today)
    }

    private func assertSet(_ set: WorkoutSet?, lbs: Double, reps: Int, _ message: String,
                           file: StaticString = #filePath, line: UInt = #line) {
        guard let set else { return XCTFail("no seed set — \(message)", file: file, line: line) }
        XCTAssertEqual(set.externalLoadKg ?? .nan, lb(lbs), accuracy: 1e-9, "load — \(message)", file: file, line: line)
        XCTAssertEqual(set.reps, reps, "reps — \(message)", file: file, line: line)
    }

    // MARK: - Last time's matching set

    func testSetOne_isLastTimesSetOne_loadAndReps() throws {
        let last = seedBenchHistory()
        let current = session(today, status: "active")
        try ctx.save()

        let result = try seed(bench, current)
        assertSet(result, lbs: 175, reps: 7, "set 1 is last time's set 1")
        XCTAssertEqual(result?.sessionID, last.id, "from last time, not the older session")
    }

    /// After N working sets today, the (N+1)th — even when today departed from last time (180 × 7 logged, set 2 still
    /// pre-fills 175 × 6).
    func testAfterNWorkingSets_isTheNPlusOneth() throws {
        seedBenchHistory()
        let current = session(today, status: "active")
        try ctx.save()

        let expected: [(Double, Int)] = [(175, 6), (155, 6), (155, 5)]
        for (n, want) in expected.enumerated() {
            add(current, bench, kg: lb(180), reps: 7)
            try ctx.save()
            assertSet(try seed(bench, current), lbs: want.0, reps: want.1, "after \(n + 1) working set(s)")
        }
    }

    func testTodaysWarmupsAndOtherVariations_notCounted() throws {
        seedBenchHistory()
        let current = session(today, status: "active")
        add(current, bench, kg: lb(95), reps: 10, kind: "warmup")
        add(current, bench, kg: lb(135), reps: 5, kind: "warmup")
        add(current, incline, kg: lb(135), reps: 8)
        add(current, incline, kg: lb(135), reps: 8)
        try ctx.save()

        assertSet(try seed(bench, current), lbs: 175, reps: 7, "warm-ups and incline sets leave N at 0")
    }

    func testPastLastTimesCount_isTheCurrentSessionsLatest() throws {
        seedBenchHistory()
        let current = session(today, status: "active")
        for _ in 0..<3 { add(current, bench, kg: lb(175), reps: 6) }
        add(current, bench, kg: lb(160), reps: 4)
        try ctx.save()
        assertSet(try seed(bench, current), lbs: 160, reps: 4, "at last time's count — today's latest")

        add(current, bench, kg: lb(150), reps: 3)
        try ctx.save()
        assertSet(try seed(bench, current), lbs: 150, reps: 3, "past last time's count — today's latest")
    }

    func testNoHistory_isTheFallback() throws {
        let current = session(today, status: "active")
        try ctx.save()
        XCTAssertNil(try seed(bench, current), "no history, no sets today — nothing to seed")

        add(current, bench, kg: lb(135), reps: 5)
        add(current, bench, kg: lb(145), reps: 4)
        try ctx.save()
        assertSet(try seed(bench, current), lbs: 145, reps: 4, "no last time — today's latest, as lastWorkingSet")
        XCTAssertEqual(try seed(bench, current)?.id,
                       try repo.lastWorkingSet(variationKey: bench, currentSessionID: current.id)?.id)
    }

    // MARK: - Every load mode

    func testStackBandAndSignedBodyweight_eachSeeded() throws {
        let stackID = "custom_stack", bandID = "custom_band"
        let last = session("2026-11-01")
        add(last, stackID, stackID, reps: 10, mode: .stack, stack: 7)
        add(last, stackID, stackID, reps: 8, mode: .stack, stack: 8)
        add(last, bandID, bandID, reps: 12, mode: .band, band: "Green")
        add(last, bandID, bandID, reps: 10, mode: .band, band: "Blue")
        add(last, pullUp, "pull_up", kg: lb(25), reps: 6, mode: .added)
        add(last, pullUp, "pull_up", kg: lb(-20), reps: 8, mode: .assisted)
        let current = session(today, status: "active")
        try ctx.save()

        XCTAssertEqual(try seed(stackID, current)?.stackPosition, 7, "stack, set 1")
        XCTAssertEqual(try seed(bandID, current)?.bandLabel, "Green", "band, set 1")
        assertSet(try seed(pullUp, current), lbs: 25, reps: 6, "added +25, set 1")

        add(current, stackID, stackID, reps: 10, mode: .stack, stack: 7)
        add(current, bandID, bandID, reps: 12, mode: .band, band: "Green")
        add(current, pullUp, "pull_up", kg: lb(25), reps: 6, mode: .added)
        try ctx.save()

        let stack = try XCTUnwrap(seed(stackID, current))
        XCTAssertEqual(stack.stackPosition, 8, "stack, set 2")
        XCTAssertEqual(stack.reps, 8)
        let band = try XCTUnwrap(seed(bandID, current))
        XCTAssertEqual(band.bandLabel, "Blue", "band, set 2")
        XCTAssertEqual(band.reps, 10)
        assertSet(try seed(pullUp, current), lbs: -20, reps: 8, "assisted −20, set 2 — the sign kept")
    }

    // MARK: - Today's sets changing

    func testEditToWarmup_andDelete_moveItBack() throws {
        seedBenchHistory()
        let current = session(today, status: "active")
        let first = add(current, bench, kg: lb(175), reps: 7)
        let second = add(current, bench, kg: lb(175), reps: 6)
        try ctx.save()
        assertSet(try seed(bench, current), lbs: 155, reps: 6, "two working sets — set 3")

        second.setKind = "warmup"
        try ctx.save()
        assertSet(try seed(bench, current), lbs: 175, reps: 6, "an edit to warm-up moves it back to set 2")

        ctx.delete(first)
        try ctx.save()
        assertSet(try seed(bench, current), lbs: 175, reps: 7, "a delete moves it back to set 1")
    }

    // MARK: - Which "last time"

    /// Two finished sessions of the variation on one day: the later START is last time, whichever was saved first.
    func testSameDay_laterSessionWins() throws {
        for laterFirst in [true, false] {
            try setUpWithError()
            func finished(_ hour: Int, lbs: Double) -> WorkoutSession {
                let s = session("2026-11-01", hour: hour)
                add(s, bench, kg: lb(lbs), reps: 5)
                add(s, bench, kg: lb(lbs - 10), reps: 4)
                return s
            }
            let later: WorkoutSession
            if laterFirst { later = finished(18, lbs: 185); _ = finished(7, lbs: 135) }
            else { _ = finished(7, lbs: 135); later = finished(18, lbs: 185) }
            let current = session(today, status: "active")
            try ctx.save()

            let result = try seed(bench, current)
            XCTAssertEqual(result?.sessionID, later.id, "later saved first: \(laterFirst)")
            assertSet(result, lbs: 185, reps: 5, "the later session's set 1 — later saved first: \(laterFirst)")
        }
    }

    /// T1: the seed is asked for the exercise just selected, before the view's own recap reloads. It fetches its own
    /// sets, so a DIFFERENT exercise's key returns that exercise's last time — never another's — and N counts only
    /// that key's sets today.
    func testDifferentExercise_returnsItsOwnLastTime() throws {
        seedBenchHistory()
        let squatLast = session("2026-11-02")
        add(squatLast, squat, "squat", kg: lb(225), reps: 5)
        add(squatLast, squat, "squat", kg: lb(235), reps: 3)
        let current = session(today, status: "active")
        add(current, bench, kg: lb(175), reps: 7)
        add(current, bench, kg: lb(175), reps: 6)
        try ctx.save()

        let squatSeed = try XCTUnwrap(seed(squat, current))
        XCTAssertEqual(squatSeed.variationKey, squat, "squat's own set, never bench's")
        XCTAssertEqual(squatSeed.sessionID, squatLast.id)
        assertSet(squatSeed, lbs: 225, reps: 5, "squat's set 1 — today's bench sets not counted")
        assertSet(try seed(bench, current), lbs: 155, reps: 6, "bench, after two — set 3")
    }
}
