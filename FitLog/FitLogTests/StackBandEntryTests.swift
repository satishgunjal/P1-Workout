import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 3d — stack/band ENTRY: entry-style derivation, notation for all six modes,
/// carry-forward, band quick-pick query, the excluded-volume note, and the round-trip that would
/// have caught the 3c data-loss path (entering a stack value no longer discarded on save).
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class StackBandEntryTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }
    override func tearDown() { ctx = nil; repo = nil; super.tearDown() }

    // MARK: Entry-style derivation from loadKind (item 1) — incl. bundled regression

    func testEntryStyle_fromLoadKind() {
        // Bundled regression: the four pre-3d cases are UNCHANGED.
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "external", loadType: "barbell", isDumbbellSelected: false), .barbell)
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "external", loadType: "dumbbell-capable", isDumbbellSelected: true), .dumbbell)
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "external", loadType: "dumbbell-capable", isDumbbellSelected: false), .barbell)
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "externalAdded", loadType: "bodyweight", isDumbbellSelected: false), .bodyweight)
        // New (Build 3d): stack/band key off loadKind regardless of loadType.
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "stack", loadType: "bodyweight", isDumbbellSelected: false), .stack)
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "band", loadType: "barbell", isDumbbellSelected: true), .band)
        // Unknown loadKind → safe default.
        XCTAssertEqual(LoadEntryStyle.resolve(loadKind: "weird", loadType: "barbell", isDumbbellSelected: false), .barbell)
    }

    func testEntryStyle_bundledSixUnchanged() {
        // The regression guard the prompt asks for: derive for every bundled exercise and assert the
        // style matches what it presented before Build 3d.
        func style(_ id: String, dumbbell: Bool = false) -> LoadEntryStyle {
            let ex = ExerciseCatalog.exercise(id: id)!
            return LoadEntryStyle.resolve(loadKind: ex.loadKind, loadType: ex.loadType, isDumbbellSelected: dumbbell)
        }
        XCTAssertEqual(style("bench_press"), .barbell)
        XCTAssertEqual(style("bench_press", dumbbell: true), .dumbbell)
        XCTAssertEqual(style("squat"), .barbell)
        XCTAssertEqual(style("deadlift"), .barbell)
        XCTAssertEqual(style("overhead_press"), .barbell)
        XCTAssertEqual(style("overhead_press", dumbbell: true), .dumbbell)
        XCTAssertEqual(style("pull_up"), .bodyweight)
        XCTAssertEqual(style("dip"), .bodyweight)
    }

    // MARK: Notation for all six load modes (item 4)

    private func set(mode: LoadMode, kg: Double? = nil, reps: Int = 5,
                     stack: Int? = nil, band: String? = nil, exerciseID: String = "bench_press") -> WorkoutSet {
        WorkoutSet(sessionID: UUID(), exerciseID: exerciseID, variationKey: exerciseID,
                   externalLoadKg: kg, reps: reps, orderIndex: 0,
                   loadMode: mode.rawValue, stackPosition: stack, bandLabel: band)
    }

    func testNotation_allSixModes() {
        XCTAssertEqual(SetFormatting.notation(for: set(mode: .external, kg: 100, reps: 5), displayUnit: "kg"), "100 × 5")
        // bodyweight/added/assisted use a bodyweight-loadType exercise so BW±/notation renders.
        XCTAssertEqual(SetFormatting.notation(for: set(mode: .bodyweight, kg: 0, reps: 8, exerciseID: "pull_up"), displayUnit: "kg"), "BW × 8")
        XCTAssertEqual(SetFormatting.notation(for: set(mode: .added, kg: 25, reps: 5, exerciseID: "pull_up"), displayUnit: "kg"), "+25 × 5")
        XCTAssertEqual(SetFormatting.notation(for: set(mode: .assisted, kg: -20, reps: 6, exerciseID: "pull_up"), displayUnit: "kg"), "−20 × 6")
        XCTAssertEqual(SetFormatting.notation(for: set(mode: .stack, reps: 10, stack: 7), displayUnit: "kg"), "Stack 7 × 10")
        XCTAssertEqual(SetFormatting.notation(for: set(mode: .band, reps: 12, band: "Green"), displayUnit: "kg"), "Green × 12")
    }

    // MARK: The 3c data-loss regression — a stack/band set round-trips with fields intact

    func testRoundTrip_stackAndBand_persistExactly_viaNormalizer() throws {
        // Simulate the logger write path exactly: mode from loadKind, fields through the normalizer.
        func write(exerciseID: String, loadKind: String, kg: Double?, stack: Int, band: String?) -> WorkoutSet {
            let mode = resolveLoadMode(loadKind: loadKind, externalLoadKg: kg)
            let f = mode.normalizedLoadFields(externalLoadKg: kg, stackPosition: stack, bandLabel: band)
            let s = WorkoutSet(sessionID: UUID(), exerciseID: exerciseID, variationKey: exerciseID,
                               externalLoadKg: f.externalLoadKg, reps: 10, orderIndex: 0,
                               loadMode: mode.rawValue, stackPosition: f.stackPosition, bandLabel: f.bandLabel)
            ctx.insert(s); return s
        }
        // Even with a stray kg entered, a stack set keeps ONLY the position (the 3c bug discarded it).
        let stack = write(exerciseID: "leg_press", loadKind: "stack", kg: 60, stack: 12, band: nil)
        XCTAssertEqual(stack.loadMode, LoadMode.stack.rawValue)
        XCTAssertEqual(stack.stackPosition, 12, "the entered stack position is PERSISTED, not discarded")
        XCTAssertNil(stack.externalLoadKg)
        XCTAssertNil(stack.bandLabel)

        let band = write(exerciseID: "band_row", loadKind: "band", kg: nil, stack: 1, band: "Green")
        XCTAssertEqual(band.loadMode, LoadMode.band.rawValue)
        XCTAssertEqual(band.bandLabel, "Green")
        XCTAssertNil(band.externalLoadKg)
        XCTAssertNil(band.stackPosition)
    }

    // MARK: Carry-forward via lastWorkingSet (item 5)

    func testLastWorkingSet_carriesStackAndBand() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-20", status: "active"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press",
                              reps: 10, orderIndex: 0, loadMode: LoadMode.stack.rawValue, stackPosition: 9))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "band_row", variationKey: "band_row",
                              reps: 15, orderIndex: 1, loadMode: LoadMode.band.rawValue, bandLabel: "Black"))
        try ctx.save()

        let lastStack = try XCTUnwrap(repo.lastWorkingSet(variationKey: "leg_press", currentSessionID: sid))
        XCTAssertEqual(lastStack.stackPosition, 9)
        XCTAssertEqual(lastStack.resolvedLoadMode, .stack)
        let lastBand = try XCTUnwrap(repo.lastWorkingSet(variationKey: "band_row", currentSessionID: sid))
        XCTAssertEqual(lastBand.bandLabel, "Black")
    }

    // MARK: Band quick-pick query (item 3) — distinct, case-insensitive, no cross-exercise bleed

    func testDistinctBandLabels_perExercise_caseInsensitiveDedup() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-21", status: "finished"))
        func band(_ ex: String, _ label: String, _ order: Int, _ t: TimeInterval) {
            let s = WorkoutSet(sessionID: sid, exerciseID: ex, variationKey: ex, reps: 12, orderIndex: order,
                               loadMode: LoadMode.band.rawValue, bandLabel: label)
            s.loggedAt = Date(timeIntervalSince1970: t)
            ctx.insert(s)
        }
        band("band_row", "Green", 0, 100)
        band("band_row", "green", 1, 200)   // case-dup of Green → collapses (keeps most-recent spelling "green")
        band("band_row", "Red", 2, 300)
        band("pull_up", "Blue", 3, 400)      // different exercise → must NOT bleed
        try ctx.save()

        let labels = try repo.distinctBandLabels(exerciseID: "band_row")
        XCTAssertEqual(labels, ["Red", "green"], "most-recent first, case-insensitive dedup, no cross-exercise")
        XCTAssertFalse(labels.contains("Blue"))
    }

    // MARK: Excluded-volume note (item 6)

    func testExcludedVolumeNote_presentWhenNonZero_absentWhenZero() {
        XCTAssertNil(SetFormatting.excludedVolumeNote(0))
        XCTAssertEqual(SetFormatting.excludedVolumeNote(1), "1 set not counted (stack/band)")
        XCTAssertEqual(SetFormatting.excludedVolumeNote(3), "3 sets not counted (stack/band)")
    }

    func testSessionVolume_mixedSession_excludesStackBand_countMatches() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-22", status: "finished", bodyweightKg: 80))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", attributes: [:],
                              externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working", loadMode: LoadMode.external.rawValue))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press",
                              reps: 10, orderIndex: 1, setKind: "working", loadMode: LoadMode.stack.rawValue, stackPosition: 8))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "band_row", variationKey: "band_row",
                              reps: 15, orderIndex: 2, setKind: "working", loadMode: LoadMode.band.rawValue, bandLabel: "Red"))
        try ctx.save()
        let v = try repo.sessionVolume(sessionID: sid)
        XCTAssertEqual(v.volumeKg, 500, accuracy: 0.001)
        XCTAssertEqual(v.excludedNonKgSetCount, 2)
        XCTAssertEqual(SetFormatting.excludedVolumeNote(v.excludedNonKgSetCount), "2 sets not counted (stack/band)")
    }
}
