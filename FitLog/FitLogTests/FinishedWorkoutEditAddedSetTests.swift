import XCTest
import SwiftData
@testable import FitLog

/// HI9 (docs/features/history.md) — an edit never moves a finished workout in time. The pure builder of a set added to
/// a finished workout, `FinishedWorkoutEdit.addedSet` (property P2 of "history-edit-finished-workout"): the new set
/// takes its identity and its `loggedAt` from the LAST set of its own variation (the highest `orderIndex`, whatever the
/// array order), and goes last in the whole workout (`orderIndex` = the session's highest + 1), also when another
/// variation holds that highest. Every test is CODE-level; the PLANT line names the change that turns it red.
///
/// The fixture: a finished bench workout five days ago (whole seconds, relative to the real today), with two flat sets
/// (orderIndex 1 and 3) and two incline sets (orderIndex 2 and 7), handed to the builder in the order [I2, F1, I1, F2].
@MainActor
final class FinishedWorkoutEditAddedSetTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Fixture

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let flatAttributes = ["angle": "Flat", "equipment": "Barbell"]
    private let inclineAttributes = ["angle": "Incline", "equipment": "Barbell"]

    private struct Fixture {
        let ctx: ModelContext
        let session: WorkoutSession
        let f1: WorkoutSet, f2: WorkoutSet, i1: WorkoutSet, i2: WorkoutSet
        /// The workout's sets, deliberately NOT in `orderIndex` order.
        var shuffled: [WorkoutSet] { [i2, f1, i1, f2] }
    }

    /// A fresh in-memory store holding the finished workout and its four sets, saved.
    private func fixture() throws -> Fixture {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let todayStart = Calendar.current.startOfDay(for: Date())
        let day = todayStart.addingTimeInterval(-5 * 86_400)
        func at(_ hour: Int, _ minute: Int) -> Date { day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60)) }
        let session = WorkoutSession(startedAt: at(10, 0), finishedAt: at(11, 0), dayKey: "2026-11-24",
                                     status: "finished", lastInteractionAt: at(10, 55))
        ctx.insert(session)
        func makeSet(_ key: String, _ attributes: [String: String], order: Int, at time: Date, kg: Double, reps: Int,
                     rir: Int?) -> WorkoutSet {
            let s = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: key,
                               attributes: attributes, externalLoadKg: kg, reps: reps, rir: rir, orderIndex: order,
                               setKind: "working", loggedAt: time, loadMode: "external")
            ctx.insert(s)
            return s
        }
        let f1 = makeSet(flat, flatAttributes, order: 1, at: at(10, 5), kg: 60, reps: 5, rir: 2)
        let f2 = makeSet(flat, flatAttributes, order: 3, at: at(10, 15), kg: 62.5, reps: 5, rir: 1)
        let i1 = makeSet(incline, inclineAttributes, order: 2, at: at(10, 10), kg: 40, reps: 10, rir: nil)
        let i2 = makeSet(incline, inclineAttributes, order: 7, at: at(10, 25), kg: 42.5, reps: 8, rir: nil)
        try ctx.save()
        return Fixture(ctx: ctx, session: session, f1: f1, f2: f2, i1: i1, i2: i2)
    }

    /// The builder for `key` with 70 kg × 4, warm-up, RIR 3 — values that differ from every fixture set's.
    private func added(_ key: String, _ fx: Fixture) -> WorkoutSet? {
        FinishedWorkoutEdit.addedSet(variationKey: key, in: fx.shuffled, loadMode: "external", externalLoadKg: 70,
                                     stackPosition: nil, bandLabel: nil, reps: 4, setKind: "warmup", rir: 3)
    }

    // MARK: - P2

    /// PLANT: copy the identity from the session's highest set (I2) instead of the variation's last → RED.
    func testAddedSet_takesItsIdentityFromItsOwnVariationsLastSet() throws {
        let fx = try fixture()
        let new = try XCTUnwrap(added(flat, fx))
        XCTAssertEqual(new.sessionID, fx.session.id)
        XCTAssertEqual(new.exerciseID, "bench_press")
        XCTAssertEqual(new.variationKey, flat)
        XCTAssertEqual(new.attributes, flatAttributes)
        XCTAssertFalse([fx.f1.id, fx.f2.id, fx.i1.id, fx.i2.id].contains(new.id), "a new id")
    }

    /// PLANT: stamp `Date()`, or take the first matching set in the array (F1) or the session's highest (I2) → RED.
    func testAddedSet_takesTheLoggedAtOfItsVariationsLastSet() throws {
        let fx = try fixture()
        let new = try XCTUnwrap(added(flat, fx))
        XCTAssertEqual(new.loggedAt, fx.f2.loggedAt, "the flat set with the highest orderIndex (F2)")
        XCTAssertNotEqual(new.loggedAt, fx.f1.loggedAt)
        XCTAssertNotEqual(new.loggedAt, fx.i2.loggedAt)
    }

    /// PLANT: number it from its own variation's highest (3 + 1 = 4) → RED.
    func testAddedSet_goesLastInTheWholeWorkout_evenWhenAnotherVariationHoldsTheHighest() throws {
        let fx = try fixture()
        let new = try XCTUnwrap(added(flat, fx))
        XCTAssertEqual(new.orderIndex, 8, "the session's highest (I2, 7) + 1, not flat's highest + 1 (4)")
    }

    /// PLANT: copy the load, reps, kind or RIR from the last set → RED.
    func testAddedSet_carriesTheGivenLoadRepsKindAndRIR() throws {
        let fx = try fixture()
        let new = try XCTUnwrap(added(flat, fx))
        XCTAssertEqual(new.loadMode, "external")
        XCTAssertEqual(try XCTUnwrap(new.externalLoadKg), 70, accuracy: 0.0001)
        XCTAssertNil(new.stackPosition)
        XCTAssertNil(new.bandLabel)
        XCTAssertEqual(new.reps, 4)
        XCTAssertEqual(new.setKind, "warmup")
        XCTAssertEqual(new.rir, 3)
    }

    /// The mirror: an incline set copies the incline set with the highest orderIndex (I2, first in the array), never
    /// I1 (later in the array). PLANT: take the last matching set in the array → RED.
    func testAddedSet_incline_mirror() throws {
        let fx = try fixture()
        let new = try XCTUnwrap(added(incline, fx))
        XCTAssertEqual(new.sessionID, fx.session.id)
        XCTAssertEqual(new.variationKey, incline)
        XCTAssertEqual(new.attributes, inclineAttributes)
        XCTAssertEqual(new.loggedAt, fx.i2.loggedAt)
        XCTAssertNotEqual(new.loggedAt, fx.i1.loggedAt)
        XCTAssertEqual(new.orderIndex, 8)
    }

    /// A variation not in the workout gets no set. PLANT: fall back to any set of the session → RED.
    func testAddedSet_variationNotInTheWorkout_isNil() throws {
        let fx = try fixture()
        XCTAssertNil(added("bench_press|angle=decline|equipment=barbell", fx))
    }
}
