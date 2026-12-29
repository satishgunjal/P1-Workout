import XCTest
import SwiftData
@testable import FitLog

/// Two display fixes from the 2026-10-10 gate (ui-reviewer), operator decision 2026-10-10:
/// 1. The Progress screen's RANGE total (`totalVolume(range:)`) now returns how many of the range's working sets are
///    stack/band (`excludedNonKgSetCount`, the same `!isKgBearing` rule as `sessionVolume`, counted in the same pass
///    as the figure), so the Progress strip shows the same "N sets not counted (stack/band)" note the session screens
///    show. The figure itself is unchanged.
/// 2. Every displayed set count goes through ONE helper, `SetFormatting.setCountLabel`, so no screen says "1 sets".
/// Every test is CODE-level; the PLANT line names the change that turns it red.
final class RangeVolumeNoteAndSetCountTests: XCTestCase {

    private func makeRepo() throws -> (WorkoutRepository, ModelContext) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        return (WorkoutRepository(context: ctx), ctx)
    }

    private let may = Date(timeIntervalSince1970: 1_778_000_000)      // a day in May 2026
    private let june = Date(timeIntervalSince1970: 1_780_700_000)     // a day in June 2026

    private func finishedSession(_ ctx: ModelContext, at date: Date, dayKey: String = "2026-05-01",
                                 bodyweightKg: Double? = 80) -> UUID {
        let id = UUID()
        let s = WorkoutSession(id: id, dayKey: dayKey, status: "finished", bodyweightKg: bodyweightKg)
        s.startedAt = date
        s.finishedAt = date.addingTimeInterval(3600)
        ctx.insert(s)
        return id
    }
    private func kgSet(_ ctx: ModelContext, _ sid: UUID, at date: Date, kind: String = "working") {
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", externalLoadKg: 100, reps: 5,
                              orderIndex: 0, setKind: kind, loggedAt: date, loadMode: LoadMode.external.rawValue))
    }
    private func stackSet(_ ctx: ModelContext, _ sid: UUID, at date: Date, kind: String = "working") {
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press", reps: 10,
                              orderIndex: 1, setKind: kind, loggedAt: date, loadMode: LoadMode.stack.rawValue,
                              stackPosition: 9))
    }
    private func bandSet(_ ctx: ModelContext, _ sid: UUID, at date: Date) {
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "band_row", variationKey: "band_row", reps: 15,
                              orderIndex: 2, loggedAt: date, loadMode: LoadMode.band.rawValue, bandLabel: "Red"))
    }

    // MARK: - 1. The Progress range total's excluded count and note

    /// A range with stack and band working sets counts them, and the note names them. PLANT: drop the
    /// `excludedNonKg += 1` in `totalVolume` → RED (count 0, no note).
    func testRangeTotal_withStackAndBand_countsThem_andShowsTheNote() throws {
        let (repo, ctx) = try makeRepo()
        let sid = finishedSession(ctx, at: may)
        kgSet(ctx, sid, at: may)
        stackSet(ctx, sid, at: may)
        bandSet(ctx, sid, at: may)
        stackSet(ctx, sid, at: may, kind: "warmup")                      // a warm-up is never in the total or the count
        try ctx.save()
        let total = try repo.totalVolume()
        XCTAssertEqual(total.excludedNonKgSetCount, 2, "the stack and the band WORKING sets")
        XCTAssertEqual(SetFormatting.excludedVolumeNote(total.excludedNonKgSetCount), "2 sets not counted (stack/band)")
    }

    /// A range of kg sets only → count 0 → no note.
    func testRangeTotal_withoutStackOrBand_hasNoNote() throws {
        let (repo, ctx) = try makeRepo()
        let sid = finishedSession(ctx, at: may)
        kgSet(ctx, sid, at: may)
        try ctx.save()
        let total = try repo.totalVolume()
        XCTAssertEqual(total.excludedNonKgSetCount, 0)
        XCTAssertNil(SetFormatting.excludedVolumeNote(total.excludedNonKgSetCount))
    }

    /// The count follows the RANGE, exactly like the figure: a stack set outside the window is not counted.
    func testRangeTotal_countIsScopedToTheRange_likeTheFigure() throws {
        let (repo, ctx) = try makeRepo()
        let a = finishedSession(ctx, at: may)
        kgSet(ctx, a, at: may)
        stackSet(ctx, a, at: may)
        // Its stored day is June's — a range takes whole workouts by their day.
        let b = finishedSession(ctx, at: june, dayKey: DateFormatter.localDayKey(from: june))
        kgSet(ctx, b, at: june)
        try ctx.save()
        let juneOnly = DateInterval(start: june.addingTimeInterval(-86_400), end: june.addingTimeInterval(86_400))
        let total = try repo.totalVolume(range: juneOnly)
        XCTAssertEqual(total.volumeKg, 500, accuracy: 0.001)
        XCTAssertEqual(total.excludedNonKgSetCount, 0, "May's stack set is outside the window")
        XCTAssertEqual(try repo.totalVolume().excludedNonKgSetCount, 1, "all time includes it")
    }

    /// P8 — THE PARTIAL FLAG HAS ONE MEANING: with one barbell and one stack working set, every body weight stored,
    /// the stack set adds nothing to the kg total and is counted in `excludedNonKgSetCount` alone — it does NOT set
    /// `usedRepsOnlyFallback` (that flag means a kg-bearing set could not be weighed, as in `sessionVolume`).
    /// PLANT: let a stack set set the fallback in `workingVolume(of:)` → RED.
    func testRangeTotal_stackSet_isExcluded_notAFallback() throws {
        let (repo, ctx) = try makeRepo()
        let sid = finishedSession(ctx, at: may)
        kgSet(ctx, sid, at: may)
        stackSet(ctx, sid, at: may)
        try ctx.save()
        let total = try repo.totalVolume()
        XCTAssertEqual(total.volumeKg, 500, accuracy: 0.001, "only the kg set counts")
        XCTAssertFalse(total.usedRepsOnlyFallback, "a stack set carries no kilograms by design — not a fallback")
        XCTAssertEqual(total.excludedNonKgSetCount, 1, "the stack set is counted as excluded")
    }

    /// P8 — THE PARTIAL FLAG HAS ONE MEANING: a bodyweight working set whose workout stored no body weight cannot be
    /// weighed, so the range total's `usedRepsOnlyFallback` is true. PLANT: never set the fallback → RED.
    func testRangeTotal_bodyweightSetWithoutBodyWeight_setsTheFlag() throws {
        let (repo, ctx) = try makeRepo()
        let sid = finishedSession(ctx, at: may, bodyweightKg: nil)
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "pull_up",
                              variationKey: "pull_up|grip_direction=overhand|grip_width=wide", externalLoadKg: 0,
                              reps: 8, orderIndex: 0, loggedAt: may, loadMode: LoadMode.bodyweight.rawValue))
        try ctx.save()
        let total = try repo.totalVolume()
        XCTAssertTrue(total.usedRepsOnlyFallback, "a bodyweight set with no body weight could not be weighed")
        XCTAssertEqual(total.excludedNonKgSetCount, 0)
        XCTAssertEqual(total.volumeKg, 0, accuracy: 0.001)
    }

    // MARK: - 2. "1 set", never "1 sets"

    /// The one helper every set count uses. PLANT: drop the singular (always "sets") → RED.
    func testSetCountLabel_singularAndPlural() {
        XCTAssertEqual(SetFormatting.setCountLabel(1), "1 set")
        XCTAssertEqual(SetFormatting.setCountLabel(0), "0 sets")
        XCTAssertEqual(SetFormatting.setCountLabel(3), "3 sets")
        XCTAssertEqual(SetFormatting.setCountLabel(1, working: true), "1 working set")
        XCTAssertEqual(SetFormatting.setCountLabel(4, working: true), "4 working sets")
    }
}
