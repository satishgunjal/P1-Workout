import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 1 — metrics per load mode (LOCKED, amends docs/metrics.md):
/// - VOLUME: kg-bearing sets only; stack/band contribute nothing AND surface an exclusion signal.
/// - e1RM: never for stack/band.
/// - PRs: stack → heaviest (by ordinal stackPosition, within its own variation) + most reps;
///        band → most reps ONLY (no heaviest — band labels have no order).
final class LoadModeMetricsTests: XCTestCase {

    private func makeRepo() throws -> (WorkoutRepository, ModelContext) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        return (WorkoutRepository(context: ctx), ctx)
    }

    @discardableResult
    private func finishedSession(_ ctx: ModelContext, day: String, bodyweight: Double? = 80,
                                 startedAt: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> UUID {
        let id = UUID()
        let s = WorkoutSession(id: id, dayKey: day, status: "finished", bodyweightKg: bodyweight)
        s.startedAt = startedAt
        s.finishedAt = startedAt.addingTimeInterval(3600)
        ctx.insert(s)
        return id
    }

    // MARK: Volume — mixed kg + stack/band

    func testSessionVolume_excludesStackAndBand_surfacesExclusionSignal() throws {
        let (repo, ctx) = try makeRepo()
        let sid = finishedSession(ctx, day: "2026-06-06")
        // kg set: bench 100 × 5 = 500.
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", attributes: [:],
                              externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.external.rawValue))
        // stack set: excluded.
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press",
                              attributes: [:], externalLoadKg: nil, reps: 10, orderIndex: 1, setKind: "working",
                              loadMode: LoadMode.stack.rawValue, stackPosition: 9))
        // band set: excluded.
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "band_row", variationKey: "band_row",
                              attributes: [:], externalLoadKg: nil, reps: 15, orderIndex: 2, setKind: "working",
                              loadMode: LoadMode.band.rawValue, bandLabel: "Red"))
        try ctx.save()

        let v = try repo.sessionVolume(sessionID: sid)
        XCTAssertEqual(v.volumeKg, 500, accuracy: 0.001, "only the kg set counts")
        XCTAssertEqual(v.excludedNonKgSetCount, 2, "stack + band excluded — signal surfaced, not silently dropped")
        XCTAssertFalse(v.usedRepsOnlyFallback, "no kg-bearing set was left unweighted")
    }

    func testE1RM_nilForStackAndBand() throws {
        let (repo, _) = try makeRepo()
        let stack = WorkoutSet(sessionID: UUID(), exerciseID: "leg_press", variationKey: "leg_press",
                               externalLoadKg: nil, reps: 8, orderIndex: 0,
                               loadMode: LoadMode.stack.rawValue, stackPosition: 12)
        let band = WorkoutSet(sessionID: UUID(), exerciseID: "band_row", variationKey: "band_row",
                              externalLoadKg: nil, reps: 12, orderIndex: 0,
                              loadMode: LoadMode.band.rawValue, bandLabel: "Blue")
        XCTAssertNil(repo.e1RM(for: stack))
        XCTAssertNil(repo.e1RM(for: band))
    }

    // MARK: PRs — stack

    func testPRs_stack_heaviestByStackPosition_andMostReps_noVolumeNoE1RM() throws {
        let (repo, ctx) = try makeRepo()
        let s1 = finishedSession(ctx, day: "2026-06-01")
        let s2 = finishedSession(ctx, day: "2026-06-08")
        // Same variation "leg_press", two stack sets. Higher stackPosition = heavier.
        ctx.insert(WorkoutSet(sessionID: s1, exerciseID: "leg_press", variationKey: "leg_press",
                              externalLoadKg: nil, reps: 12, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.stack.rawValue, stackPosition: 8))     // most reps
        ctx.insert(WorkoutSet(sessionID: s2, exerciseID: "leg_press", variationKey: "leg_press",
                              externalLoadKg: nil, reps: 6, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.stack.rawValue, stackPosition: 14))    // heaviest
        try ctx.save()

        let pr = try repo.personalRecords(variationKey: "leg_press")
        XCTAssertEqual(pr.heaviest?.value, 14, "heaviest is the higher stackPosition")
        XCTAssertEqual(pr.heaviest?.set.stackPosition, 14)
        XCTAssertEqual(pr.mostReps?.value, 12, "most reps across the stack sets")
        XCTAssertNil(pr.bestE1RM, "no e1RM for stack")
        XCTAssertNil(pr.bestVolume, "no volume PR for stack (non-kg)")
    }

    func testNewPRs_stack_heaviestRegistersLiveByStackPosition() throws {
        let (repo, ctx) = try makeRepo()
        let prior = finishedSession(ctx, day: "2026-06-01")
        ctx.insert(WorkoutSet(sessionID: prior, exerciseID: "leg_press", variationKey: "leg_press",
                              externalLoadKg: nil, reps: 10, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.stack.rawValue, stackPosition: 10))
        // A heavier stack set in a new (active) session.
        let active = UUID()
        let a = WorkoutSession(id: active, dayKey: "2026-06-09", status: "active")
        ctx.insert(a)
        let heavier = WorkoutSet(sessionID: active, exerciseID: "leg_press", variationKey: "leg_press",
                                 externalLoadKg: nil, reps: 6, orderIndex: 0, setKind: "working",
                                 loadMode: LoadMode.stack.rawValue, stackPosition: 13)
        ctx.insert(heavier)
        try ctx.save()

        let prs = try repo.newPRs(for: heavier)
        XCTAssertTrue(prs.contains(.heaviest), "a higher stackPosition is a live heaviest PR")
        XCTAssertFalse(prs.contains(.e1RM))
        XCTAssertFalse(prs.contains(.volume))
    }

    // MARK: newPRCount — the Progress "New PRs" count follows the same per-mode rule

    /// A working set in variation `vk`, logged at `minute` minutes past a fixed time.
    private func set(_ ctx: ModelContext, session: UUID, exercise: String, vk: String, mode: LoadMode,
                     kg: Double? = nil, pin: Int? = nil, band: String? = nil, reps: Int, minute: Double) {
        ctx.insert(WorkoutSet(sessionID: session, exerciseID: exercise, variationKey: vk, attributes: [:],
                              externalLoadKg: kg, reps: reps, orderIndex: Int(minute), setKind: "working",
                              loggedAt: Date(timeIntervalSince1970: 1_800_000_000 + minute * 60),
                              loadMode: mode.rawValue, stackPosition: pin, bandLabel: band))
    }

    /// The window holding only the set logged at `minute`.
    private func window(around minute: Double) -> DateInterval {
        DateInterval(start: Date(timeIntervalSince1970: 1_800_000_000 + minute * 60 - 1), duration: 2)
    }

    /// A stack set at a higher pin than any before it IN ITS VARIATION is a new heaviest PR — even though a
    /// different variation earlier reached a higher pin (never compared across exercises).
    func testNewPRCount_stack_higherPinThanBeforeInItsVariation_countsAsHeaviestPR() throws {
        let (repo, ctx) = try makeRepo()
        // Each set in its own finished workout on its own day (days 0, 1, 2 — moments in increasing order), so a range
        // covering one workout's day holds exactly that workout: a range takes whole workouts by their day.
        let starts = (0..<3).map { Date(timeIntervalSince1970: 1_800_000_000 + Double($0) * 86_400) }
        let w = starts.map { finishedSession(ctx, day: DateFormatter.localDayKey(from: $0), startedAt: $0) }
        set(ctx, session: w[0], exercise: "cable_row", vk: "cable_row", mode: .stack, pin: 20, reps: 10, minute: 0)
        set(ctx, session: w[1], exercise: "leg_press", vk: "leg_press", mode: .stack, pin: 8, reps: 12, minute: 1441)
        set(ctx, session: w[2], exercise: "leg_press", vk: "leg_press", mode: .stack, pin: 14, reps: 6, minute: 2881)
        try ctx.save()

        XCTAssertEqual(try repo.newPRCount(range: window(around: 2881)), 1,
                       "pin 14 beats leg press's pin 8 — a heaviest PR (cable row's pin 20 is another exercise)")
        // All time: cable row first-ever heaviest + reps (2); leg press pin 8 first-ever heaviest + reps (2);
        // pin 14 heaviest (1). No e1RM or volume for stack.
        XCTAssertEqual(try repo.newPRCount(), 5)
    }

    /// A band set never counts as a heaviest PR — band labels have no order — only most reps.
    func testNewPRCount_band_neverCountsAsHeaviestPR() throws {
        let (repo, ctx) = try makeRepo()
        // Each set in its own finished workout on its own day (days 0 and 1), so the range of day 1 holds one set.
        let starts = (0..<2).map { Date(timeIntervalSince1970: 1_800_000_000 + Double($0) * 86_400) }
        let w = starts.map { finishedSession(ctx, day: DateFormatter.localDayKey(from: $0), startedAt: $0) }
        set(ctx, session: w[0], exercise: "band_row", vk: "band_row", mode: .band, band: "Red", reps: 12, minute: 0)
        set(ctx, session: w[1], exercise: "band_row", vk: "band_row", mode: .band, band: "Black", reps: 10, minute: 1441)
        try ctx.save()

        XCTAssertEqual(try repo.newPRCount(range: window(around: 1441)), 0,
                       "a 'heavier-looking' band with fewer reps is no PR of any kind")
        XCTAssertEqual(try repo.newPRCount(), 1, "only the first band set's most-reps PR")
    }

    /// External sets count exactly as before: e1RM, heaviest (kg), volume and most reps.
    func testNewPRCount_external_countsExactlyAsBefore() throws {
        let (repo, ctx) = try makeRepo()
        // Each set in its own finished workout on its own day (days 0 and 1), so the range of day 1 holds one set.
        let starts = (0..<2).map { Date(timeIntervalSince1970: 1_800_000_000 + Double($0) * 86_400) }
        let w = starts.map { finishedSession(ctx, day: DateFormatter.localDayKey(from: $0), startedAt: $0) }
        let vk = "bench_press|angle=flat|equipment=barbell"
        set(ctx, session: w[0], exercise: "bench_press", vk: vk, mode: .external, kg: 100, reps: 5, minute: 0)
        set(ctx, session: w[1], exercise: "bench_press", vk: vk, mode: .external, kg: 90, reps: 8, minute: 1441)
        try ctx.save()

        // 100 × 5, first-ever → all four kinds. 90 × 8 → e1RM 114 < 116.7 and lighter, but volume 720 > 500 and
        // reps 8 > 5 → 2. Total 6.
        XCTAssertEqual(try repo.newPRCount(range: window(around: 1441)), 2)
        XCTAssertEqual(try repo.newPRCount(), 6)
    }

    // MARK: PRs — band (most reps ONLY, never heaviest)

    func testPRs_band_mostRepsOnly_neverHeaviest() throws {
        let (repo, ctx) = try makeRepo()
        let s1 = finishedSession(ctx, day: "2026-06-01")
        let s2 = finishedSession(ctx, day: "2026-06-08")
        ctx.insert(WorkoutSet(sessionID: s1, exerciseID: "band_row", variationKey: "band_row",
                              externalLoadKg: nil, reps: 12, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.band.rawValue, bandLabel: "Red"))
        ctx.insert(WorkoutSet(sessionID: s2, exerciseID: "band_row", variationKey: "band_row",
                              externalLoadKg: nil, reps: 20, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.band.rawValue, bandLabel: "Black"))
        try ctx.save()

        let pr = try repo.personalRecords(variationKey: "band_row")
        XCTAssertNil(pr.heaviest, "band has no meaningful heaviest (labels are unordered)")
        XCTAssertEqual(pr.mostReps?.value, 20)
        XCTAssertNil(pr.bestE1RM)
        XCTAssertNil(pr.bestVolume)
    }
}
