import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 3e — loadType/loadKind audit sweep. Asserts that the load-SEMANTICS decisions
/// (volume bodyweight-add, e1RM applicability, BW/+/− labelling, the Progress bodyweight helper) all
/// derive from `loadKind`, NOT `loadType` (equipment). Two things are proven per site:
///   1. NO-OP TODAY: for every bundled exercise the loadKind-based decision equals the old
///      loadType-based decision (loadType "bodyweight" ⟺ loadKind "externalAdded"), so nothing the
///      user sees changed.
///   2. DIVERGES CORRECTLY for stack/band — the custom load kinds whose derived loadType is
///      "bodyweight" but which are NOT bodyweight-style. This is the behaviour the sweep unlocks.
/// The dumbbell ×2 path (the one LEGITIMATE loadType consumer) is asserted untouched.
///
/// View-private helpers re-keyed by this build have no testable seam and are NOT covered here:
/// `ActiveWorkoutView.isBodyweightLoadKind` / `LoggerVariationCard.showsE1RM` (SwiftUI computed vars)
/// and `HistoryView.VariationCard.isBodyweightLoadKind` / `isNonKg`. Their basis is the same
/// `loadKind == "externalAdded"` / `loadKind == "external"` rule proven below via ProgressUI + repo.
final class LoadKindAuditTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
        ExerciseCatalog.registerCustomProvider { [ctx] in
            (try? ctx!.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
    }

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)
        ctx = nil; repo = nil
        super.tearDown()
    }

    // MARK: - No-op-today property: the equivalence every fixed site relies on

    /// For EVERY bundled exercise, the loadKind-based questions equal the old loadType-based ones.
    /// This is the single fact that makes all the re-keys invisible for shipped data.
    func testBundled_loadKindMirrorsLoadType_forEverySite() {
        let bundled = ExerciseCatalog.all.filter { !$0.id.hasPrefix("custom_") }
        XCTAssertEqual(bundled.count, 6, "expected the bundled six")
        for ex in bundled {
            // "is bodyweight-style?" (volume-add, BW label, History BW tile, Progress helper)
            XCTAssertEqual(ex.loadKind == "externalAdded", ex.loadType == "bodyweight",
                           "\(ex.id): bodyweight-style must be identical under both keys")
            // "does e1RM apply?" (repo guard uses != externalAdded; logger card uses == external)
            XCTAssertEqual(ex.loadKind == "external", ex.loadType != "bodyweight",
                           "\(ex.id): e1RM-applicability must be identical under both keys")
        }
    }

    // MARK: - ProgressUI.isBodyweightLoadKind (renamed + re-keyed)

    func testProgressUI_isBodyweightLoadKind_keysOffLoadKind() {
        func def(_ kind: String, _ type: String) -> ExerciseDefinition {
            ExerciseDefinition(id: "x", name: "X", category: "c", dimensions: [],
                               loadType: type, loadKind: kind, defaultIncrementKg: 1,
                               defaultRestSeconds: 60, sortOrder: 1)
        }
        XCTAssertTrue(ProgressUI.isBodyweightLoadKind(def("externalAdded", "bodyweight")))
        XCTAssertFalse(ProgressUI.isBodyweightLoadKind(def("external", "barbell")))
        // The divergence: a stack/band exercise has loadType "bodyweight" but is NOT bodyweight-style.
        XCTAssertFalse(ProgressUI.isBodyweightLoadKind(def("stack", "bodyweight")))
        XCTAssertFalse(ProgressUI.isBodyweightLoadKind(def("band", "bodyweight")))
    }

    // MARK: - movedLoadKg (volume): bodyweight-add branch keys off loadKind

    func testMovedLoadKg_bodyweightAdd_keysOffLoadKind() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished", bodyweightKg: 80))
        // Bundled external (bench): bodyweight is NOT added.
        let bench = WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                               variationKey: "bench_press|angle=flat|equipment=barbell",
                               externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working")
        ctx.insert(bench)
        // Bundled externalAdded (pull-up): bodyweight IS added.
        let pull = WorkoutSet(sessionID: sid, exerciseID: "pull_up",
                              variationKey: "pull_up|grip_direction=overhand|grip_width=standard",
                              externalLoadKg: 25, reps: 5, orderIndex: 1, setKind: "working")
        ctx.insert(pull)
        try ctx.save()

        XCTAssertEqual(try XCTUnwrap(repo.movedLoadKg(for: bench, bodyweightKg: 80)), 100, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(repo.movedLoadKg(for: pull, bodyweightKg: 80)), 105, accuracy: 0.001)
        XCTAssertNil(repo.movedLoadKg(for: pull, bodyweightKg: nil), "no bodyweight → nil, never 0")
    }

    /// The LEGITIMATE loadType consumer — dumbbell counts both hands — must be UNCHANGED by the sweep.
    func testMovedLoadKg_dumbbellDoublesPerHand_unchanged() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished"))
        let db = WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                            variationKey: "bench_press|angle=flat|equipment=dumbbell",
                            attributes: ["equipment": "Dumbbell", "angle": "Flat"],
                            externalLoadKg: 30, reps: 8, orderIndex: 0, setKind: "working")
        ctx.insert(db); try ctx.save()
        XCTAssertEqual(try XCTUnwrap(repo.movedLoadKg(for: db, bodyweightKg: nil)), 60, accuracy: 0.001)
    }

    func testMovedLoadKg_stackAndBand_areNil() throws {
        let stack = try repo.createCustomExercise(name: "Lat Pulldown", dimensions: [], loadType: "bodyweight", loadKind: "stack")
        let band = try repo.createCustomExercise(name: "Band Row", dimensions: [], loadType: "bodyweight", loadKind: "band")
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished", bodyweightKg: 80))
        let sSet = WorkoutSet(sessionID: sid, exerciseID: stack.id, variationKey: stack.id,
                              reps: 10, orderIndex: 0, setKind: "working", stackPosition: 7)
        let bSet = WorkoutSet(sessionID: sid, exerciseID: band.id, variationKey: band.id,
                              reps: 12, orderIndex: 1, setKind: "working", bandLabel: "Green")
        ctx.insert(sSet); ctx.insert(bSet); try ctx.save()
        XCTAssertNil(repo.movedLoadKg(for: sSet, bodyweightKg: 80))
        XCTAssertNil(repo.movedLoadKg(for: bSet, bodyweightKg: 80))
    }

    // MARK: - e1RM applicability keys off loadKind

    func testE1RM_appliesToExternalOnly_keysOffLoadKind() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished"))
        let bench = WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                               variationKey: "bench_press|angle=flat|equipment=barbell",
                               externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working")
        let pull = WorkoutSet(sessionID: sid, exerciseID: "pull_up",
                              variationKey: "pull_up|grip_direction=overhand|grip_width=standard",
                              externalLoadKg: 25, reps: 5, orderIndex: 1, setKind: "working")
        ctx.insert(bench); ctx.insert(pull)
        let stack = try repo.createCustomExercise(name: "Row Machine", dimensions: [], loadType: "bodyweight", loadKind: "stack")
        let sSet = WorkoutSet(sessionID: sid, exerciseID: stack.id, variationKey: stack.id,
                              reps: 8, orderIndex: 2, setKind: "working", stackPosition: 9)
        ctx.insert(sSet); try ctx.save()

        XCTAssertEqual(try XCTUnwrap(repo.e1RM(for: bench)), 100 * (1 + 5.0 / 30.0), accuracy: 0.001)
        XCTAssertNil(repo.e1RM(for: pull), "e1RM never for bodyweight (externalAdded) lifts")
        XCTAssertNil(repo.e1RM(for: sSet), "e1RM never for stack")
    }

    // MARK: - SetFormatting labelling keys off loadKind

    func testNotation_bwLabelKeysOffLoadKind_andStackBandDiverge() throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished"))
        let bench = WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                               variationKey: "bench_press|angle=flat|equipment=barbell",
                               externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working")
        let bw = WorkoutSet(sessionID: sid, exerciseID: "pull_up",
                            variationKey: "pull_up|grip_direction=overhand|grip_width=standard",
                            externalLoadKg: 0, reps: 8, orderIndex: 1, setKind: "working")
        let added = WorkoutSet(sessionID: sid, exerciseID: "pull_up",
                               variationKey: "pull_up|grip_direction=overhand|grip_width=standard",
                               externalLoadKg: 25, reps: 5, orderIndex: 2, setKind: "working")
        ctx.insert(bench); ctx.insert(bw); ctx.insert(added)
        let stack = try repo.createCustomExercise(name: "Lat Pulldown", dimensions: [], loadType: "bodyweight", loadKind: "stack")
        let sSet = WorkoutSet(sessionID: sid, exerciseID: stack.id, variationKey: stack.id,
                              reps: 10, orderIndex: 3, setKind: "working", stackPosition: 7)
        ctx.insert(sSet); try ctx.save()

        XCTAssertEqual(SetFormatting.notation(for: bench, displayUnit: "kg"), "100 × 5")   // external → plain
        XCTAssertEqual(SetFormatting.notation(for: bw, displayUnit: "kg"), "BW × 8")       // externalAdded, 0
        XCTAssertEqual(SetFormatting.notation(for: added, displayUnit: "kg"), "+25 × 5")   // externalAdded, +
        XCTAssertEqual(SetFormatting.notation(for: sSet, displayUnit: "kg"), "Stack 7 × 10") // stack diverges
    }
}
