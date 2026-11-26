import XCTest
import SwiftData
@testable import FitLog

/// P7 — a FINISHED workout's surfaces keep counting working sets only (docs/features/history.md, "The session title on
/// Today"): the Last Workout card's stat line (`TodayView.lastWorkoutStatLineText`) and the workout row
/// (`SessionRow.statLineText`) read "3 sets" for a workout of 3 working sets and 2 warm-ups, while the in-progress
/// card's count (`TodayActiveCard.countText`) over the same sets names the warm-ups. The inputs are the ones the screens
/// pass: `WorkoutRepository.workingSetCount` and `sessionVolume`.
@MainActor
final class TodayLastWorkoutCountTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!
    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }

    override func tearDownWithError() throws { ctx = nil; repo = nil }

    /// A finished workout: 2 Bench Press warm-ups (40 kg × 5), then 3 working sets (100 kg × 5).
    private func finishedWorkout() throws -> UUID {
        let sid = UUID()
        let s = WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished", bodyweightKg: 80)
        s.startedAt = Date(timeIntervalSince1970: 1_800_000_000)
        s.finishedAt = Date(timeIntervalSince1970: 1_800_003_600)
        ctx.insert(s)
        let kinds: [(kind: String, kg: Double)] = [("warmup", 40), ("warmup", 40),
                                                   ("working", 100), ("working", 100), ("working", 100)]
        for (i, entry) in kinds.enumerated() {
            ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press", variationKey: benchKey,
                                  externalLoadKg: entry.kg, reps: 5, orderIndex: i + 1, setKind: entry.kind,
                                  loadMode: LoadMode.external.rawValue))
        }
        try ctx.save()
        return sid
    }

    private func sessionSets(_ sid: UUID) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid }))
    }

    /// The Last Workout card's stat line and the workout row, built from the inputs the screens pass.
    private func finishedTexts(_ sid: UUID) throws -> (card: String, row: String, volumeText: String) {
        let count = try repo.workingSetCount(sessionID: sid)
        let vol = try repo.sessionVolume(sessionID: sid)
        XCTAssertEqual(count, 3, "the repository counts the 3 working sets, not the warm-ups")
        let card = TodayView.lastWorkoutStatLineText(workingSetCount: count, volume: vol, minutes: 60,
                                                     topNotation: nil, displayUnit: "kg")
        let row = SessionRow.statLineText(workingSetCount: count, volume: vol, minutes: 60, displayUnit: "kg")
        return (card, row, SetFormatting.sessionVolumeText(vol, displayUnit: "kg"))
    }

    /// P7, the Last Workout card's stat line. PLANT: count the warm-ups on a finished workout's line → RED.
    func testLastWorkoutStatLine_3Working2Warmups_reads3Sets() throws {
        let t = try finishedTexts(try finishedWorkout())
        XCTAssertEqual(t.card, "3 sets \u{00B7} \(t.volumeText) \u{00B7} 60 min")
        XCTAssertFalse(t.card.contains("warmup"), "a finished workout's line names no warm-ups — got '\(t.card)'")
    }

    /// P7, the workout row. PLANT: count the warm-ups on a finished workout's row → RED.
    func testWorkoutRow_3Working2Warmups_reads3Sets() throws {
        let t = try finishedTexts(try finishedWorkout())
        XCTAssertEqual(t.row, "3 sets \u{00B7} \(t.volumeText) \u{00B7} 60 min")
        XCTAssertEqual(t.row, t.card, "the row and the Last Workout card read the same")
        XCTAssertFalse(t.row.contains("warmup"), "a finished workout's row names no warm-ups — got '\(t.row)'")
    }

    /// P7 against P5: the same sets — the in-progress card names the warm-ups, the finished surfaces do not.
    func testSameSets_inProgressCountNamesWarmups_finishedSurfacesDoNot() throws {
        let sid = try finishedWorkout()
        let sets = try sessionSets(sid)
        XCTAssertEqual(sets.count, 5, "the fixture holds 3 working sets and 2 warm-ups")
        XCTAssertEqual(TodayActiveCard.countText(for: sets), "3 sets \u{00B7} 2 warmup")
        let t = try finishedTexts(sid)
        XCTAssertTrue(t.card.hasPrefix("3 sets \u{00B7} "), "the Last Workout card's line — got '\(t.card)'")
        XCTAssertTrue(t.row.hasPrefix("3 sets \u{00B7} "), "the workout row — got '\(t.row)'")
    }
}
