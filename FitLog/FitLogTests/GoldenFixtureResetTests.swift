#if DEBUG
import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for the per-case fixture-reset infra (Phase 5.3). NO API, NO network — runs in the
/// normal suite at every gate. Rules 14+15: a check confirmed only by observing green may be inert, so each
/// integrity guard is proven to FAIL on a planted violation, in this file.
final class GoldenFixtureResetTests: XCTestCase {

    /// RESET-RESETS: a mutation must actually LAND on a per-case copy (else "reset works" is vacuous), and a
    /// fresh copy afterwards must be pristine — proving the master was never touched.
    func testReset_mutationLands_thenFreshCopyIsPristine() throws {
        let master = try GoldenFixtureReset.makeMaster()
        defer { try? FileManager.default.removeItem(at: master.dir) }

        let expectedSessions = try XCTUnwrap(GoldenFixtureReset.referenceShape["WorkoutSession"])

        // A per-case copy opens pristine (reset asserts this itself).
        let a = try GoldenFixtureReset.reset(from: master.url, into: master.dir)

        // MUTATE it — delete one session — and confirm the mutation LANDED.
        let victim = try XCTUnwrap(try a.context.fetch(FetchDescriptor<WorkoutSession>()).first)
        a.context.delete(victim)
        try a.context.save()
        let afterMutation = try GoldenFixtureReset.measureShape(context: a.context)
        XCTAssertEqual(afterMutation["WorkoutSession"], expectedSessions - 1,
                       "the mutation must land — the copy's session count drops by one")
        XCTAssertNotEqual(afterMutation, GoldenFixtureReset.referenceShape, "the mutated copy is dirty")
        XCTAssertThrowsError(try GoldenFixtureReset.assertShape(context: a.context),
                             "integrity rejects the mutated copy")

        // RESET — a fresh copy of the (untouched) master is pristine again.
        let b = try GoldenFixtureReset.reset(from: master.url, into: master.dir)
        XCTAssertEqual(try GoldenFixtureReset.measureShape(context: b.context),
                       GoldenFixtureReset.referenceShape, "reset yields a pristine fixture")
        XCTAssertNoThrow(try GoldenFixtureReset.assertShape(context: b.context))
    }

    /// INTEGRITY CATCHES SHAPE MISMATCH: an EXTRA row (shape too big) is rejected, and the error names the
    /// offending entity type.
    func testIntegrity_catchesShapeMismatch_extraRow() throws {
        let master = try GoldenFixtureReset.makeMaster()
        defer { try? FileManager.default.removeItem(at: master.dir) }
        let store = try GoldenFixtureReset.reset(from: master.url, into: master.dir)

        store.context.insert(BodyweightEntry(weightKg: 70, loggedAt: Date()))
        try store.context.save()

        XCTAssertThrowsError(try GoldenFixtureReset.assertShape(context: store.context)) { error in
            XCTAssertTrue("\(error)".contains("BodyweightEntry"), "the mismatch names the offending entity")
        }
    }

    /// INTEGRITY CATCHES INCOMPLETE COPY: rows MISSING vs the reference (the observable state of a partial /
    /// non-checkpointed copy) is rejected, and the error names the offending entity type.
    func testIntegrity_catchesIncompleteCopy_missingRows() throws {
        let master = try GoldenFixtureReset.makeMaster()
        defer { try? FileManager.default.removeItem(at: master.dir) }
        let store = try GoldenFixtureReset.reset(from: master.url, into: master.dir)

        for s in try store.context.fetch(FetchDescriptor<WorkoutSet>()).prefix(5) { store.context.delete(s) }
        try store.context.save()

        XCTAssertThrowsError(try GoldenFixtureReset.assertShape(context: store.context)) { error in
            XCTAssertTrue("\(error)".contains("WorkoutSet"), "the mismatch names the offending entity")
        }
    }

    /// The master itself measures to the frozen reference shape (run-start integrity, layer a — via a fresh
    /// copy, so the master is never opened by SwiftData).
    func testMaster_matchesReferenceShape() throws {
        let master = try GoldenFixtureReset.makeMaster()
        defer { try? FileManager.default.removeItem(at: master.dir) }
        // reset() copies the master and asserts the copy's shape — a pristine master passes without throwing.
        XCTAssertNoThrow(try GoldenFixtureReset.reset(from: master.url, into: master.dir))
    }
}
#endif
