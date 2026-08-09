import XCTest
import SwiftData
@testable import FitLog

/// Phase 4 Build 3a — CustomExercise model + merged catalog + repository guards. No UI; tests only.
///
/// The merged catalog reads custom exercises through a registered provider (static). Every test that
/// makes custom exercises visible registers a provider bound to its own context and CLEARS it in
/// tearDown, so no provider leaks into other test classes (e.g. the bundled count-pin).
final class CustomExerciseTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
        // Merged catalog sees THIS context's custom exercises.
        ExerciseCatalog.registerCustomProvider { [ctx] in
            (try? ctx!.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
    }

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak into other suites
        ctx = nil; repo = nil
        super.tearDown()
    }

    // MARK: id scheme — collision-proof by construction

    func testNoBundledIdStartsWithCustomPrefix() {
        for def in ExerciseCatalog.bundled {
            XCTAssertFalse(def.id.hasPrefix(CustomExercise.idPrefix),
                           "bundled id \(def.id) must never start with 'custom_' (future library growth)")
        }
    }

    func testMakeID_shape() {
        for _ in 0..<20 {
            let id = CustomExercise.makeID()
            XCTAssertTrue(id.hasPrefix("custom_"))
            let uuidPart = String(id.dropFirst("custom_".count))
            XCTAssertNotNil(UUID(uuidString: uuidPart), "the suffix is a real UUID: \(id)")
        }
    }

    // MARK: merged catalog + ordering

    func testMergedOrdering_bundledBySortOrderThenCustomAlphabetical_caseInsensitive() throws {
        // Mixed-case names to prove case-insensitive alphabetical for the custom tail.
        try repo.createCustomExercise(name: "zercher squat", dimensions: [], loadType: "barbell", loadKind: "external")
        try repo.createCustomExercise(name: "Ab Wheel", dimensions: [], loadType: "bodyweight", loadKind: "externalAdded")
        try repo.createCustomExercise(name: "cable fly", dimensions: [], loadType: "dumbbell-capable", loadKind: "external")

        let all = ExerciseCatalog.all
        // First six are the bundled, in sortOrder.
        XCTAssertEqual(Array(all.prefix(6)).map(\.id),
                       ["bench_press", "squat", "deadlift", "overhead_press", "pull_up", "dip"])
        // Then custom alphabetical (case-insensitive): Ab Wheel, cable fly, zercher squat.
        XCTAssertEqual(Array(all.dropFirst(6)).map(\.name), ["Ab Wheel", "cable fly", "zercher squat"])
    }

    // MARK: archived — excluded from pickable, resolvable by id

    func testArchived_excludedFromAll_butResolvableById_withCorrectName() throws {
        let ex = try repo.createCustomExercise(name: "Pendlay Row", dimensions: [], loadType: "barbell", loadKind: "external")
        // Active: in the pickable list.
        XCTAssertTrue(ExerciseCatalog.all.contains { $0.id == ex.id })

        try repo.archiveCustomExercise(ex)
        XCTAssertFalse(ExerciseCatalog.all.contains { $0.id == ex.id }, "archived → NOT pickable")
        // Still resolvable by id (so past sets render the right name, not a placeholder).
        XCTAssertEqual(ExerciseCatalog.exercise(id: ex.id)?.name, "Pendlay Row")

        try repo.unarchiveCustomExercise(ex)
        XCTAssertTrue(ExerciseCatalog.all.contains { $0.id == ex.id }, "un-archive → pickable again")
    }

    /// A set logged against an archived custom exercise still displays its name via the repo's
    /// name-lookup path (the same ExerciseCatalog.exercise(id:) History/Progress/Analytics use).
    func testSetAgainstArchivedExercise_stillResolvesName() throws {
        let ex = try repo.createCustomExercise(name: "Landmine Press", dimensions: [], loadType: "barbell", loadKind: "external")
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-10", status: "finished"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: ex.id,
                              externalLoadKg: 40, reps: 8, orderIndex: 0, loadMode: LoadMode.external.rawValue))
        try ctx.save()
        try repo.archiveCustomExercise(ex)
        XCTAssertEqual(ExerciseCatalog.exercise(id: ex.id)?.name, "Landmine Press",
                       "history must render the archived exercise's name, never a placeholder")
    }

    // MARK: dimension freeze

    func testDimensionFreeze_editableAtZeroRefs_frozenAtOneOrMore_nameAlwaysEditable() throws {
        let dim = Dimension(key: "grip", label: "Grip", options: ["Wide", "Narrow"], defaultValue: "Wide")
        let ex = try repo.createCustomExercise(name: "Row", dimensions: [dim], loadType: "barbell", loadKind: "external")

        // Zero references → dimensions editable.
        XCTAssertEqual(try repo.referenceCount(forExerciseID: ex.id), 0)
        let dim2 = Dimension(key: "stance", label: "Stance", options: ["A", "B"], defaultValue: "A")
        XCTAssertNoThrow(try repo.setCustomExerciseDimensions(ex, to: [dim, dim2]))
        XCTAssertEqual(ex.dimensions.map(\.key), ["grip", "stance"])
        // Name editable at zero refs.
        XCTAssertNoThrow(try repo.renameCustomExercise(ex, to: "Bent Row"))

        // Now a set references it → one reference.
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-11", status: "finished"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: ex.id,
                              externalLoadKg: 60, reps: 5, orderIndex: 0, loadMode: LoadMode.external.rawValue))
        try ctx.save()
        XCTAssertEqual(try repo.referenceCount(forExerciseID: ex.id), 1)

        // Dimensions FROZEN; name STILL editable.
        XCTAssertThrowsError(try repo.setCustomExerciseDimensions(ex, to: [dim])) { err in
            guard case CustomExerciseError.dimensionsFrozen(let refs) = err else {
                return XCTFail("expected .dimensionsFrozen, got \(err)")
            }
            XCTAssertEqual(refs, 1)
        }
        XCTAssertNoThrow(try repo.renameCustomExercise(ex, to: "Barbell Row"))
        XCTAssertEqual(ex.name, "Barbell Row")
    }

    // MARK: delete vs archive

    func testDelete_allowedAtZeroRefs_refusedWithRefs_archiveInstead() throws {
        let a = try repo.createCustomExercise(name: "Unused", dimensions: [], loadType: "barbell", loadKind: "external")
        // Zero refs → delete allowed.
        XCTAssertNoThrow(try repo.deleteCustomExercise(a))
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomExercise>()).count, 0)

        // A referenced exercise → delete refused.
        let b = try repo.createCustomExercise(name: "Used", dimensions: [], loadType: "barbell", loadKind: "external")
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-12", status: "finished"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: b.id, variationKey: b.id,
                              externalLoadKg: 50, reps: 5, orderIndex: 0, loadMode: LoadMode.external.rawValue))
        try ctx.save()
        XCTAssertThrowsError(try repo.deleteCustomExercise(b)) { err in
            guard case CustomExerciseError.hasReferences(let n) = err else {
                return XCTFail("expected .hasReferences, got \(err)")
            }
            XCTAssertEqual(n, 1)
        }
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomExercise>()).count, 1, "refused delete leaves it")
        // Archive instead — history intact.
        XCTAssertNoThrow(try repo.archiveCustomExercise(b))
        XCTAssertTrue(b.isArchived)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSet>()).count, 1, "history preserved")
    }

    // MARK: variationKey for a custom exercise

    func testVariationKey_customWithDimensions_andZeroDim() throws {
        // With dimensions: canonical key from default attributes (sorted, lowercased, piped).
        let ex = try repo.createCustomExercise(
            name: "Hack Squat",
            dimensions: [Dimension(key: "stance", label: "Stance", options: ["Narrow", "Wide"], defaultValue: "Narrow")],
            loadType: "barbell", loadKind: "external")
        let def = try XCTUnwrap(ExerciseCatalog.exercise(id: ex.id))
        let attrs = Dictionary(uniqueKeysWithValues: def.dimensions.map { ($0.key, $0.defaultValue) })
        XCTAssertEqual(VariationKeyGenerator.key(exerciseID: ex.id, attributes: attrs), "\(ex.id)|stance=narrow")

        // Zero dimensions → bare id (matches dip's behaviour).
        let ex0 = try repo.createCustomExercise(name: "Plank Hold", dimensions: [], loadType: "bodyweight", loadKind: "externalAdded")
        XCTAssertEqual(VariationKeyGenerator.key(exerciseID: ex0.id, attributes: [:]), ex0.id)
    }

    // MARK: volume + e1RM compute for a custom exercise via loadKind

    func testCustomExercise_externalLoad_volumeAndE1RM() throws {
        let ex = try repo.createCustomExercise(name: "Belt Squat", dimensions: [], loadType: "barbell", loadKind: "external")
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-13", status: "finished", bodyweightKg: 80))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: ex.id, attributes: [:],
                              externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working",
                              loadMode: LoadMode.external.rawValue))
        try ctx.save()

        let vol = try repo.sessionVolume(sessionID: sid)
        XCTAssertEqual(vol.volumeKg, 500, accuracy: 0.001, "100kg × 5 counts for a custom external exercise")
        XCTAssertEqual(vol.excludedNonKgSetCount, 0)
        let set = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSet>()).first)
        let e = try XCTUnwrap(repo.e1RM(for: set), "e1RM computes for a custom loaded lift")
        XCTAssertEqual(e, 100 * (1 + 5.0/30.0), accuracy: 0.001)
    }

    func testCustomExercise_externalAdded_resolvesBodyweightAddedAssistedBySign() throws {
        // A custom bodyweight-plus exercise (loadKind externalAdded) — resolvedLoadMode via catalog.
        let ex = try repo.createCustomExercise(name: "Ring Dip", dimensions: [], loadType: "bodyweight", loadKind: "externalAdded")
        func mode(_ kg: Double) -> LoadMode {
            WorkoutSet(sessionID: UUID(), exerciseID: ex.id, variationKey: ex.id,
                       externalLoadKg: kg, reps: 5, orderIndex: 0).resolvedLoadMode
        }
        XCTAssertEqual(mode(0), .bodyweight)
        XCTAssertEqual(mode(15), .added)
        XCTAssertEqual(mode(-20), .assisted)
    }
}
