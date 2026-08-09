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
    private func finishedSession(_ ctx: ModelContext, day: String, bodyweight: Double? = 80) -> UUID {
        let id = UUID()
        let s = WorkoutSession(id: id, dayKey: day, status: "finished", bodyweightKg: bodyweight)
        s.startedAt = Date(timeIntervalSince1970: 1_800_000_000)
        s.finishedAt = Date(timeIntervalSince1970: 1_800_003_600)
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
