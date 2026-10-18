import XCTest
import SwiftData
@testable import FitLog

/// (dr) — a session's volume DISPLAYS as "—" when nothing contributed kg: the volume is 0, and some set was stack or
/// band, or used the reps-only fallback (AN27, amended 2026-10-18 — the logger's rule). Tested where EACH screen
/// builds its text — `SessionRow.statLineText`, `TodayView.lastWorkoutStatLineText`,
/// `SessionDetailView.totalsLineText` and `AnalyticsView.noteVolumeText` — so a screen that goes back to its old
/// volume text fails here. Display only: no metric value changes, and `usedRepsOnlyFallback` keeps its LOCKED
/// meaning (docs/metrics.md) — it stays false for a stack/band-only workout. A weighted workout reads as before.
@MainActor
final class SessionVolumeDisplayTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }

    override func tearDownWithError() throws { ctx = nil; repo = nil }

    private enum Kind { case stack, band, bench }

    /// A finished workout with a note, holding one working set of each kind in `kinds`.
    private func workout(_ kinds: [Kind], bodyweight: Double? = 80) throws -> UUID {
        let sid = UUID()
        let s = WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished", note: "a note", bodyweightKg: bodyweight)
        s.startedAt = Date(timeIntervalSince1970: 1_800_000_000)
        s.finishedAt = Date(timeIntervalSince1970: 1_800_003_600)
        ctx.insert(s)
        for (i, kind) in kinds.enumerated() {
            switch kind {
            case .stack:
                ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press", reps: 10,
                                      orderIndex: i, loadMode: LoadMode.stack.rawValue, stackPosition: 9))
            case .band:
                ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "band_row", variationKey: "band_row", reps: 15,
                                      orderIndex: i, loadMode: LoadMode.band.rawValue, bandLabel: "Red"))
            case .bench:
                ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                      variationKey: "bench_press|angle=flat|equipment=barbell",
                                      externalLoadKg: 100, reps: 5, orderIndex: i, loadMode: LoadMode.external.rawValue))
            }
        }
        try ctx.save()
        return sid
    }

    /// Each screen's own text for `sid`, built from the same inputs the screen passes.
    private struct Texts { let sessionRow: String; let today: String; let history: String; let analytics: String }

    private func texts(_ sid: UUID, unit: String = "kg") throws -> Texts {
        let vol = try repo.sessionVolume(sessionID: sid)
        let count = try repo.workingSetCount(sessionID: sid)
        let noted = try XCTUnwrap(try repo.notedSessionsWithVolume().first { $0.id == sid })
        return Texts(
            sessionRow: SessionRow.statLineText(workingSetCount: count, volume: vol, minutes: 60, displayUnit: unit),
            today: TodayView.lastWorkoutStatLineText(workingSetCount: count, volume: vol, minutes: 60,
                                                    topNotation: nil, displayUnit: unit),
            history: SessionDetailView.totalsLineText(volume: vol, workingSetCount: count, exerciseCount: 1,
                                                      minutes: 60, displayUnit: unit),
            analytics: AnalyticsView.noteVolumeText(noted, unit: unit))
    }

    private func assertVolume(_ t: Texts, _ volume: String, _ count: Int, file: StaticString = #filePath, line: UInt = #line) {
        let sets = SetFormatting.setCountLabel(count)
        XCTAssertEqual(t.sessionRow, "\(sets) · \(volume) · 60 min", "SessionRow", file: file, line: line)
        XCTAssertEqual(t.today, "\(sets) · \(volume) · 60 min", "Today's Last Workout line", file: file, line: line)
        XCTAssertEqual(t.history, "\(volume) · \(sets) · 1 exercise · 60 min", "History's totals strip", file: file, line: line)
        XCTAssertEqual(t.analytics, volume, "Analytics' noted sessions", file: file, line: line)
    }

    // MARK: - Nothing contributed kg → "—" on every screen

    func testStackOnlyWorkout_showsDash_onEveryScreen() throws {
        let sid = try workout([.stack, .stack])
        assertVolume(try texts(sid), "—", 2)
        assertVolume(try texts(sid, unit: "lbs"), "—", 2)
    }

    func testBandOnlyWorkout_showsDash_onEveryScreen() throws {
        assertVolume(try texts(try workout([.band])), "—", 1)
    }

    func testStackAndBandOnlyWorkout_showsDash_onEveryScreen() throws {
        assertVolume(try texts(try workout([.stack, .band])), "—", 2)
    }

    // MARK: - No metric value changes; the flag keeps its meaning

    func testStackOnlyWorkout_metricValuesAndFlagUnchanged() throws {
        let vol = try repo.sessionVolume(sessionID: try workout([.stack, .band]))
        XCTAssertEqual(vol.volumeKg, 0, "stack/band contribute no kilograms, as before")
        XCTAssertFalse(vol.usedRepsOnlyFallback, "the flag still means only 'a kg-bearing set lacked a bodyweight'")
        XCTAssertEqual(vol.excludedNonKgSetCount, 2)
    }

    // MARK: - A workout with weight reads its weight, as before

    func testMixedWorkout_showsItsWeight_onEveryScreen() throws {
        let sid = try workout([.bench, .stack, .band])
        assertVolume(try texts(sid), UnitConversion.formatWeight(500, unit: "kg"), 3)
        assertVolume(try texts(sid, unit: "lbs"), UnitConversion.formatWeight(500, unit: "lbs"), 3)
    }

    func testWeightedWorkout_showsItsWeight_onEveryScreen() throws {
        assertVolume(try texts(try workout([.bench, .bench])), UnitConversion.formatWeight(1000, unit: "kg"), 2)
    }

    // MARK: - The rule itself

    func testRule_dashOnlyWhenTheVolumeIsZeroAndNothingContributedKg() {
        func text(_ kg: Double, fallback: Bool, excluded: Int) -> String {
            SetFormatting.sessionVolumeText(volumeKg: kg, usedRepsOnlyFallback: fallback,
                                            excludedNonKgSetCount: excluded, displayUnit: "kg")
        }
        XCTAssertEqual(text(0, fallback: true, excluded: 0), "—", "the reps-only fallback, as before")
        XCTAssertEqual(text(0, fallback: false, excluded: 2), "—", "stack/band sets and no kilograms")
        XCTAssertEqual(text(200, fallback: true, excluded: 0), UnitConversion.formatWeight(200, unit: "kg"),
                       "some volume was weighted → the weight, as before")
        XCTAssertEqual(text(500, fallback: false, excluded: 2), UnitConversion.formatWeight(500, unit: "kg"))
        XCTAssertEqual(text(0, fallback: false, excluded: 0), UnitConversion.formatWeight(0, unit: "kg"),
                       "no sets at all reads as before")
        XCTAssertEqual(SetFormatting.sessionVolumeText(nil, displayUnit: "kg"), "—", "a failed read → —, as before")
    }
}
