import XCTest
import SwiftData
@testable import FitLog

/// Feature "wrong-numbers", slice 5 (P13, P14): a day's volume in `WorkoutRepository.progressSeries` weighs each set with
/// the body weight its OWN workout stored, and `ProgressUI`'s two pure functions give a series' current value and its
/// delta. The store is in memory, with the whole schema (`PeriodFixture.makeContext()`); all data is invented.
@MainActor
final class WrongNumbersProgressSeriesTests: XCTestCase {

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    // MARK: - Fixture

    private let pullUpKey = "pull_up|grip_direction=neutral|grip_width=standard"
    private let dayKey = "2026-06-10"

    /// The volume series of a fresh store holding one finished workout per entry of `bodyWeights`, inserted in that
    /// order, all on the stored day `dayKey`: the first from 09:00, the next two hours later, and so on. Each holds one
    /// working pull-up set of `pullUpKey`, load 0, mode "bodyweight", 10 reps.
    private func volumeSeries(bodyWeights: [Double?]) throws -> [(dayKey: String, value: Double)] {
        let ctx = try PeriodFixture.makeContext()
        for (index, bodyWeight) in bodyWeights.enumerated() {
            let start = PeriodFixture.moment(2026, 6, 10, 9 + 2 * index)
            let end = start.addingTimeInterval(3600)
            let session = WorkoutSession(startedAt: start, finishedAt: end, dayKey: dayKey, status: "finished",
                                         lastInteractionAt: end, bodyweightKg: bodyWeight)
            ctx.insert(session)
            ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "pull_up", variationKey: pullUpKey,
                                  attributes: ["grip_direction": "Neutral", "grip_width": "Standard"],
                                  externalLoadKg: 0, reps: 10, orderIndex: 0, setKind: "working",
                                  loggedAt: start.addingTimeInterval(600), loadMode: LoadMode.bodyweight.rawValue))
            try ctx.save()
        }
        return try WorkoutRepository(context: ctx).progressSeries(variationKey: pullUpKey, metric: .volume, range: nil)
    }

    // MARK: - P13 — each workout's own body weight

    /// P13 — EACH WORKOUT'S OWN BODY WEIGHT. Two finished workouts on one stored day, at 80 kg and 81 kg, ten
    /// bodyweight pull-ups in each: one point for that day, 800 + 810 = 1,610, whichever workout was stored first.
    /// PLANT: weigh the whole day with one workout's body weight → RED (1,600 or 1,620).
    func testVolume_twoWorkoutsOfOneDay_eachWeighedWithItsOwnBodyWeight() throws {
        let orders: [[Double?]] = [[80, 81], [81, 80]]
        for bodyWeights in orders {
            let series = try volumeSeries(bodyWeights: bodyWeights)
            XCTAssertEqual(series.count, 1, "one point for the day, \(bodyWeights)")
            let point = try XCTUnwrap(series.first, "\(bodyWeights)")
            XCTAssertEqual(point.dayKey, dayKey, "\(bodyWeights)")
            XCTAssertEqual(point.value, 1610, accuracy: 0.001, "80 × 10 + 81 × 10, \(bodyWeights)")
        }
    }

    /// P13 — A SET THAT CANNOT BE WEIGHED ADDS NOTHING. On one stored day, one workout at 80 kg and one that stored no
    /// body weight, ten bodyweight pull-ups in each: one point of 800, whichever workout was stored first. PLANT: weigh
    /// the second workout's set with the first's body weight (1,600), or drop the day when one set is unweighable → RED.
    func testVolume_aWorkoutWithoutBodyWeight_addsNothing_besideOneThatHasIt() throws {
        let orders: [[Double?]] = [[80, nil], [nil, 80]]
        for bodyWeights in orders {
            let series = try volumeSeries(bodyWeights: bodyWeights)
            XCTAssertEqual(series.count, 1, "one point for the day, \(bodyWeights)")
            let point = try XCTUnwrap(series.first, "\(bodyWeights)")
            XCTAssertEqual(point.dayKey, dayKey, "\(bodyWeights)")
            XCTAssertEqual(point.value, 800, accuracy: 0.001, "80 × 10 alone, \(bodyWeights)")
        }
    }

    // MARK: - P14 — the current value and the delta of one series

    /// P14 — THREE DAYS: the current value is the last day's, the delta the last day's minus the first day's, rising
    /// and falling. PLANT: first minus last, or the highest value as the current one → RED.
    func testCurrentValueAndDelta_threeDays() throws {
        let rising: [(dayKey: String, value: Double)] = [("2026-06-01", 100), ("2026-06-03", 130), ("2026-06-05", 120)]
        XCTAssertEqual(try XCTUnwrap(ProgressUI.currentValue(of: rising)), 120, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(ProgressUI.delta(of: rising)), 20, accuracy: 0.001)

        let falling: [(dayKey: String, value: Double)] = [("2026-06-01", 120), ("2026-06-03", 130), ("2026-06-05", 100)]
        XCTAssertEqual(try XCTUnwrap(ProgressUI.currentValue(of: falling)), 100, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(ProgressUI.delta(of: falling)), -20, accuracy: 0.001)
    }

    /// P14 — ONE DAY: the current value is that day's, and there is no delta. PLANT: a delta of 0 for one day → RED.
    func testCurrentValueAndDelta_oneDay() throws {
        let series: [(dayKey: String, value: Double)] = [("2026-06-01", 100)]
        XCTAssertEqual(try XCTUnwrap(ProgressUI.currentValue(of: series)), 100, accuracy: 0.001)
        XCTAssertNil(ProgressUI.delta(of: series), "nil, not 0")
    }

    /// P14 — AN EMPTY SERIES has no current value and no delta. PLANT: 0 for either → RED.
    func testCurrentValueAndDelta_emptySeries() {
        let series: [(dayKey: String, value: Double)] = []
        XCTAssertNil(ProgressUI.currentValue(of: series))
        XCTAssertNil(ProgressUI.delta(of: series))
    }
}
