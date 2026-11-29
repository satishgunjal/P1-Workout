import XCTest
import SwiftData
@testable import FitLog

/// The set the Add Set sheet is filled from (docs/features/history.md "Editing a finished workout"; property P15 of
/// "history-edit-finished-workout"): `FinishedWorkoutEdit.lastSet(variationKey:in:)` — the set of that variation with
/// the highest `orderIndex`, whatever the array's order; nil for a variation not in the workout. Every test is
/// CODE-level; the PLANT line names the change that turns it red.
///
/// The fixture: sets built in memory (never inserted — the function reads only their values), in one finished
/// workout's session id; each set carries a distinct reps count so a wrong pick is visible in the failure.
@MainActor
final class FinishedWorkoutEditLastSetTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Fixture

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let session = UUID()

    /// A Bench Press set of `key` at `order`, with `reps` = 10 + `order` (so each set is told apart).
    private func set(_ key: String, order: Int) -> WorkoutSet {
        WorkoutSet(sessionID: session, exerciseID: "bench_press", variationKey: key, attributes: [:],
                   externalLoadKg: 60, reps: 10 + order, rir: 2, orderIndex: order, setKind: "working",
                   loadMode: "external")
    }

    private func last(_ key: String, _ sets: [WorkoutSet]) -> WorkoutSet? {
        FinishedWorkoutEdit.lastSet(variationKey: key, in: sets)
    }

    // MARK: - P15 — the card's last set

    /// Flat 1, 2 and Incline 3, 4 in `orderIndex` order: Flat gives its index-2 set, Incline its index-4 set. PLANT:
    /// take the workout's last set whatever its variation, or the variation's FIRST set → RED.
    func testFlatAndIncline_eachGivesItsOwnHighestOrderIndex() {
        let sets = [set(flat, order: 1), set(flat, order: 2), set(incline, order: 3), set(incline, order: 4)]
        XCTAssertTrue(last(flat, sets) === sets[1], "flat: the index-2 set — got \(String(describing: last(flat, sets)?.orderIndex))")
        XCTAssertEqual(last(flat, sets)?.orderIndex, 2)
        XCTAssertEqual(last(flat, sets)?.variationKey, flat)
        XCTAssertTrue(last(incline, sets) === sets[3], "incline: the index-4 set")
        XCTAssertEqual(last(incline, sets)?.orderIndex, 4)
        XCTAssertEqual(last(incline, sets)?.variationKey, incline)
    }

    /// The same sets shuffled, Flat's index-2 set first: Flat still gives the index-2 set. PLANT: take the variation's
    /// last set in ARRAY order (`.last(where:)`) → RED.
    func testShuffled_flatsIndex2First_stillGivesTheIndex2Set() {
        let flat2 = set(flat, order: 2)
        let sets = [flat2, set(incline, order: 4), set(flat, order: 1), set(incline, order: 3)]
        XCTAssertTrue(last(flat, sets) === flat2, "flat: the index-2 set — got \(String(describing: last(flat, sets)?.orderIndex))")
        XCTAssertEqual(last(flat, sets)?.orderIndex, 2)
        XCTAssertEqual(last(incline, sets)?.orderIndex, 4)
    }

    /// Flat 1, 2, 5 and Incline 3, 4: Flat gives the index-5 set (after Incline's sets). PLANT: stop at the first run of
    /// the variation's sets, or take the set before the first other variation → RED.
    func testFlatSetAfterIncline_givesIndex5() {
        let flat5 = set(flat, order: 5)
        let sets = [set(flat, order: 1), set(flat, order: 2), set(incline, order: 3), set(incline, order: 4), flat5]
        XCTAssertTrue(last(flat, sets) === flat5, "flat: the index-5 set — got \(String(describing: last(flat, sets)?.orderIndex))")
        XCTAssertEqual(last(flat, sets)?.orderIndex, 5)
        XCTAssertEqual(last(incline, sets)?.orderIndex, 4)
    }

    /// A variation not in the workout gives nil. PLANT: fall back to the workout's last set → RED.
    func testKeyNotInTheWorkout_givesNil() {
        let sets = [set(flat, order: 1), set(flat, order: 2), set(incline, order: 3), set(incline, order: 4)]
        XCTAssertNil(last("bench_press|angle=decline|equipment=barbell", sets))
        XCTAssertNil(last(flat, []))
    }
}
