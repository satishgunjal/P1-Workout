import XCTest
import SwiftData
@testable import FitLog

/// Cleanup Slice 3 — the logger's per-exercise excluded-working-set COUNT that replaced the bare "*"
/// fallback flag. `WorkoutRepository.excludedWorkingSetCount` counts STACK/BAND working sets only
/// (`!resolvedLoadMode.isKgBearing`) — the SAME definition as the session-level `excludedNonKgSetCount` —
/// and drives the worded `SetFormatting.excludedVolumeNote`. The reps-only case (a kg-bearing bodyweight
/// set with no bodyweightKg) is deliberately NOT counted (it is not a stack/band exclusion; it stays the
/// volume label's "—"). The COUNT is the new logic worth protecting; the note STRING is already
/// util-tested, so these assert the count AND the count→note wiring, incl. the no-bodyweight regression.
///
/// Structured for plant-and-catch (assert the exact count so a broken count goes RED); NOT run here.
final class ExcludedWorkingSetCountTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!
    private let sid = UUID()

    override func setUpWithError() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }

    override func tearDown() {
        ctx = nil; repo = nil
        super.tearDown()
    }

    // A kg-bearing WORKING set (external, bench) — movedLoadKg != nil → NOT excluded.
    private func kgSet(_ order: Int) -> WorkoutSet {
        WorkoutSet(sessionID: sid, exerciseID: "bench_press", variationKey: "bench_press",
                   externalLoadKg: 60, reps: 5, orderIndex: order,
                   setKind: "working", loadMode: LoadMode.external.rawValue)
    }
    // A stack WORKING set — resolvedLoadMode .stack is NOT kg-bearing → movedLoadKg nil → EXCLUDED.
    private func stackSet(_ order: Int, kind: String = "working") -> WorkoutSet {
        WorkoutSet(sessionID: sid, exerciseID: "leg_press", variationKey: "leg_press",
                   reps: 10, orderIndex: order, setKind: kind,
                   loadMode: LoadMode.stack.rawValue, stackPosition: 7)
    }
    // A band WORKING set — resolvedLoadMode .band is NOT kg-bearing → EXCLUDED.
    private func bandSet(_ order: Int) -> WorkoutSet {
        WorkoutSet(sessionID: sid, exerciseID: "pushdown", variationKey: "pushdown",
                   reps: 12, orderIndex: order, setKind: "working",
                   loadMode: LoadMode.band.rawValue, bandLabel: "Green")
    }
    // A bodyweight WORKING set (pull-up, externalAdded, BW=0) — resolvedLoadMode IS kg-bearing, so it is NOT a
    // stack/band exclusion regardless of whether a bodyweight is known. Represents the reps-only-fallback case
    // (a session with no bodyweightKg): it must NOT be counted, and must NOT get a "(stack/band)" note.
    private func bodyweightSet(_ order: Int) -> WorkoutSet {
        WorkoutSet(sessionID: sid, exerciseID: "pull_up", variationKey: "pull_up",
                   externalLoadKg: 0, reps: 8, orderIndex: order,
                   setKind: "working", loadMode: LoadMode.bodyweight.rawValue)
    }

    func testExcludedCount_zero_whenAllKg_noteNil() throws {
        let sets = [kgSet(0), kgSet(1)]
        XCTAssertEqual(repo.excludedWorkingSetCount(sets), 0, "all kg → 0 excluded")
        XCTAssertNil(SetFormatting.excludedVolumeNote(repo.excludedWorkingSetCount(sets)),
                     "0 excluded → no note")
    }

    func testExcludedCount_one_stackAmongKg_singularNote() throws {
        let sets = [kgSet(0), stackSet(1), kgSet(2)]
        let n = repo.excludedWorkingSetCount(sets)
        XCTAssertEqual(n, 1, "one stack working set → 1 excluded (kg sets not counted)")
        XCTAssertEqual(SetFormatting.excludedVolumeNote(n), "1 set not counted (stack/band)")
    }

    func testExcludedCount_two_stackPlusBand_pluralNote() throws {
        let sets = [kgSet(0), stackSet(1), bandSet(2)]
        let n = repo.excludedWorkingSetCount(sets)
        XCTAssertEqual(n, 2, "one stack + one band working set → 2 excluded")
        XCTAssertEqual(SetFormatting.excludedVolumeNote(n), "2 sets not counted (stack/band)")
    }

    func testExcludedCount_warmupExcludedFromTally() throws {
        // A WARMUP stack set must NOT be counted — the count is WORKING-sets-only, matching the site filter.
        let sets = [stackSet(0, kind: "warmup"), stackSet(1)]   // one warmup stack + one working stack
        let n = repo.excludedWorkingSetCount(sets)
        XCTAssertEqual(n, 1, "only the WORKING stack set counts; the warmup stack set is not tallied")
        XCTAssertEqual(SetFormatting.excludedVolumeNote(n), "1 set not counted (stack/band)")
    }

    // REGRESSION (the ui-reviewer [F] finding): a bodyweight set with no bodyweightKg is the reps-only
    // fallback, NOT a stack/band exclusion — the OLD movedLoadKg==nil superset counted it and mislabeled it.
    func testExcludedCount_noBodyweightSet_notCounted_noStackBandNote() throws {
        let sets = [bodyweightSet(0), bodyweightSet(1)]
        let n = repo.excludedWorkingSetCount(sets)
        XCTAssertEqual(n, 0, "bodyweight sets are kg-bearing → NOT a stack/band exclusion (0), even with no bodyweightKg")
        XCTAssertNil(SetFormatting.excludedVolumeNote(n), "no bodyweight → NO “(stack/band)” note (matches History)")
    }

    func testExcludedCount_mix_stackPlusNoBodyweight_countsStackOnly() throws {
        let sets = [stackSet(0), bodyweightSet(1)]
        let n = repo.excludedWorkingSetCount(sets)
        XCTAssertEqual(n, 1, "only the stack set is a stack/band exclusion; the no-bodyweight set is not")
        XCTAssertEqual(SetFormatting.excludedVolumeNote(n), "1 set not counted (stack/band)")
    }
}
