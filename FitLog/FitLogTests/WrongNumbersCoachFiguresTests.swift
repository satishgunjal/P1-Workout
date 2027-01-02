import XCTest
import SwiftData
@testable import FitLog

/// Coach's weights are the screens' numbers (docs/features/agent-layer.md "Read tools"): a read tool's weight is the
/// number `UnitConversion.formatWeight` prints for the same kilograms (P3), and the total volume's difference between two
/// periods is exact, while the averages keep one decimal (P4). Everything goes through the real registry over an
/// in-memory store, with a fixed clock (2026-12-29 12:00), a Gregorian calendar in the machine's zone and an injected
/// display unit. Every set is an invented flat-barbell bench working set.
@MainActor
final class WrongNumbersCoachFiguresTests: XCTestCase {

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    // MARK: - Fixture

    /// A finished one-hour workout on `month`/`day` 2026 from 10:00, holding one bench working set; returns its id.
    @discardableResult
    private func workout(_ ctx: ModelContext, month: Int, day: Int, kg: Double, reps: Int) -> UUID {
        let start = PeriodFixture.moment(2026, month, day, 10)
        let end = start.addingTimeInterval(3600)
        let session = WorkoutSession(startedAt: start, finishedAt: end,
                                     dayKey: String(format: "2026-%02d-%02d", month, day), status: "finished",
                                     lastInteractionAt: end)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: PeriodFixture.benchKey,
                              externalLoadKg: kg, reps: reps, orderIndex: 0, setKind: "working",
                              loggedAt: start.addingTimeInterval(600), loadMode: LoadMode.external.rawValue))
        return session.id
    }

    private func call(_ ctx: ModelContext, _ tool: String, _ args: String, unit: String,
                      barWeightKg: Double = 20) async throws -> [String: Any] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 1
        let fixedNow = PeriodFixture.moment(2026, 12, 29, 12)
        let registry = AgentToolRegistry(context: ctx, now: { fixedNow }, calendar: calendar,
                                         displayUnitProvider: FixedDisplayUnitProvider(unit),
                                         barWeightProvider: FixedBarWeightProvider(barWeightKg))
        let raw = try await registry.execute(name: tool, argumentsJSON: args)
        let out = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], raw)
        XCTAssertEqual(out["status"] as? String, "data", raw)
        return out
    }

    /// The number a screen prints for `kg`: the text of `formatWeight` before the space.
    private func screenNumber(_ kg: Double, unit: String) throws -> Double {
        let text = UnitConversion.formatWeight(kg, unit: unit)
        return try XCTUnwrap(text.split(separator: " ").first.flatMap { Double($0) }, text)
    }

    // MARK: - P3 — Coach's weights are the screens'

    /// P3 — ONE NUMBER FOR ONE WEIGHT, IN EITHER UNIT. A workout of one set, 61.25 kg × 1, and a bar of 20.25 kg: the
    /// session's volume, the heaviest record and the bar weight are each the number the screens print; in kg they are
    /// 61.25, 61.25 and 20.25. PLANT: round `w(_:)` to one decimal (61.3) → RED.
    func testToolWeights_equalTheScreensNumber_kgAndLbs() async throws {
        let ctx = try PeriodFixture.makeContext()
        let id = workout(ctx, month: 12, day: 10, kg: 61.25, reps: 1)
        try ctx.save()

        for unit in ["kg", "lbs"] {
            let suffix = unit == "kg" ? "Kg" : "Lbs"
            let detail = try await call(ctx, "get_session_detail", "{\"sessionId\":\"\(id.uuidString)\"}", unit: unit)
            let volume = try XCTUnwrap(detail["volume\(suffix)"] as? Double, unit)
            XCTAssertEqual(volume, try screenNumber(61.25, unit: unit), "session volume, \(unit)")

            let all = try await call(ctx, "get_personal_records", "{}", unit: unit)
            let variation = try XCTUnwrap((all["personalRecords"] as? [[String: Any]])?.first, unit)
            let records = try XCTUnwrap(variation["records"] as? [String: Any], unit)
            let heaviest = try XCTUnwrap(records["heaviestLoad\(suffix)"] as? Double, unit)
            XCTAssertEqual(heaviest, try screenNumber(61.25, unit: unit), "heaviest record, \(unit)")

            let settings = try await call(ctx, "get_settings", "{}", unit: unit, barWeightKg: 20.25)
            let bar = try XCTUnwrap(settings["barWeight\(suffix)"] as? Double, unit)
            XCTAssertEqual(bar, try screenNumber(20.25, unit: unit), "bar weight, \(unit)")

            if unit == "kg" {
                XCTAssertEqual(volume, 61.25)
                XCTAssertEqual(heaviest, 61.25)
                XCTAssertEqual(bar, 20.25)
            }
        }
    }

    /// P3 — THE E1RM KEEPS ITS QUARTER. 100 kg × 5 is 116.67 kg, shown 116.75 — in the variation's metrics and in the
    /// best set per variation. PLANT: round `w(_:)` to one decimal (116.8) → RED.
    func testSessionDetail_e1RM_100KgTimes5_is116Point75() async throws {
        let ctx = try PeriodFixture.makeContext()
        let id = workout(ctx, month: 12, day: 10, kg: 100, reps: 5)
        try ctx.save()

        let detail = try await call(ctx, "get_session_detail", "{\"sessionId\":\"\(id.uuidString)\"}", unit: "kg")
        let variation = try XCTUnwrap((detail["variations"] as? [[String: Any]])?.first, "variations")
        XCTAssertEqual((variation["metrics"] as? [String: Any])?["e1RMKg"] as? Double, 116.75)
        let best = try XCTUnwrap((detail["bestSetsPerVariation"] as? [[String: Any]])?.first, "bestSetsPerVariation")
        XCTAssertEqual(best["e1RMKg"] as? Double, 116.75)
    }

    // MARK: - P4 — the total volume's difference

    /// P4 — THE TOTAL'S DIFFERENCE IS EXACT, THE AVERAGES KEEP ONE DECIMAL. December holds 100.25 kg × 1, November
    /// 100 kg × 1: the totals are 100.25 and 100 and differ by exactly 0.25, while the average volume reads 100.3 and
    /// its difference 0.3; the other way round the total's difference is exactly −0.25. PLANT: round the total's
    /// difference (0.3), or stop rounding the averages (100.25) → RED.
    func testTotalVolumeDifference_keepsTheQuarter_averagesKeepOneDecimal() async throws {
        let ctx = try PeriodFixture.makeContext()
        workout(ctx, month: 12, day: 10, kg: 100.25, reps: 1)
        workout(ctx, month: 11, day: 10, kg: 100, reps: 1)
        try ctx.save()

        let up = try await call(
            ctx, "get_training_summary",
            #"{"from":"2026-12-01","to":"2026-12-29","compareFrom":"2026-11-01","compareTo":"2026-11-30"}"#, unit: "kg")
        XCTAssertEqual(up["totalVolumeKg"] as? Double, 100.25)
        XCTAssertEqual((up["comparison"] as? [String: Any])?["totalVolumeKg"] as? Double, 100)
        let change = try XCTUnwrap(up["change"] as? [String: Any], "change")
        XCTAssertEqual((change["totalVolumeKg"] as? [String: Any])?["difference"] as? Double, 0.25)
        XCTAssertEqual((up["averagesPerWorkout"] as? [String: Any])?["volumeKg"] as? Double, 100.3)
        let averages = try XCTUnwrap(change["averagesPerWorkout"] as? [String: Any], "change.averagesPerWorkout")
        XCTAssertEqual((averages["volumeKg"] as? [String: Any])?["difference"] as? Double, 0.3)

        let down = try await call(
            ctx, "get_training_summary",
            #"{"from":"2026-11-01","to":"2026-11-30","compareFrom":"2026-12-01","compareTo":"2026-12-29"}"#, unit: "kg")
        let downChange = try XCTUnwrap(down["change"] as? [String: Any], "change")
        XCTAssertEqual((downChange["totalVolumeKg"] as? [String: Any])?["difference"] as? Double, -0.25)
    }
}
