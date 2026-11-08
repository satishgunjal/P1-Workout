import XCTest
@testable import FitLog

/// Phase 5.4 slice 1 — each signal's DEVIATION from its usual (`ReadinessLogic.spread` / `deviation(from:…)`,
/// HK6 as amended 2026-10-25): the robust spread (MAD × 1.4826) over the SAME in-window days and 14-day floor as the
/// baseline, its per-signal floor, HRV on the log scale, the polarity of every signal, and a deviation measured ONLY
/// in display state 1. Pure inputs, a fixed UTC calendar and a fixed asOf; no HealthKit.
/// `@MainActor`: the readiness value types are main-actor-isolated (see `ReadinessLogicTests`).
@MainActor
final class ReadinessDeviationTests: XCTestCase {

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// asOf reference: 2026-05-01 08:00 UTC.
    private let asOf = Date(timeIntervalSince1970: 1_777_622_400)

    private func daysBefore(_ n: Int) -> Date {
        cal.date(byAdding: .day, value: -n, to: cal.startOfDay(for: asOf))!.addingTimeInterval(9 * 3600)
    }

    private func history(_ values: [Double]) -> [ReadingSample] {
        values.enumerated().map { ReadingSample(value: $1, date: daysBefore($0 + 1)) }
    }

    private func deviation(_ signal: ReadinessSignal, latest: Double?, history: [ReadingSample]) -> SignalDeviation {
        let display = ReadinessLogic.displayState(
            signal: signal,
            latest: latest.map { ReadingSample(value: $0, date: cal.startOfDay(for: asOf)) },
            history: history, asOf: asOf, calendar: cal)
        return ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: cal)
    }

    // MARK: - the four states

    /// State 1 → measured: resting HR with a median of 60 and a MAD of 2 → spread 2.9652, above its 2 bpm floor (a MAD
    /// of 1, 1.4826, would now sit under the floor — `testRestingHeartRate_spreadFloor_twoBpm`); 63 bpm is +3 bpm,
    /// 105 %, +1.01 robust SD.
    func testDeviation_state1_isMeasured_withEveryFigure() {
        let h = history([56, 58, 60, 60, 60, 62, 64, 56, 58, 60, 60, 60, 62, 64])
        let dev = deviation(.restingHeartRate, latest: 63, history: h)
        XCTAssertEqual(dev.status, .measured)
        XCTAssertEqual(dev.value, 63)
        XCTAssertEqual(dev.baseline, 60)
        XCTAssertEqual(dev.spread!, 2 * 1.4826, accuracy: 1e-9)
        XCTAssertEqual(dev.delta, 3)
        XCTAssertEqual(dev.percentOfUsual!, 105, accuracy: 1e-9)
        XCTAssertEqual(dev.distance!, 3 / (2 * 1.4826), accuracy: 1e-9)
        XCTAssertEqual(dev.polarity, .higherIsWorse)
    }

    /// State 2 → noBaseline, carrying the day count; no number at all.
    func testDeviation_state2_noBaseline_carriesTheSampleDays_andNoNumbers() {
        let dev = deviation(.hrv, latest: 50, history: history(Array(repeating: 50, count: 13)))
        XCTAssertEqual(dev.status, .noBaseline(sampleDays: 13))
        XCTAssertNil(dev.value)
        XCTAssertNil(dev.baseline)
        XCTAssertNil(dev.spread)
        XCTAssertNil(dev.distance)
    }

    /// State 3 → noReading.
    func testDeviation_state3_noReading() {
        let dev = deviation(.hrv, latest: nil, history: history(Array(repeating: 50, count: 20)))
        XCTAssertEqual(dev.status, .noReading)
        XCTAssertNil(dev.distance)
    }

    /// State 4 → unavailable.
    func testDeviation_state4_unavailable() {
        let dev = deviation(.bloodOxygen, latest: nil, history: [])
        XCTAssertEqual(dev.status, .unavailable)
        XCTAssertNil(dev.distance)
    }

    /// The deviation follows the display state it is built on, for every state.
    func testDeviation_agreesWithItsDisplayState() {
        let cases: [(Double?, [ReadingSample], ReadinessDataState)] = [
            (62, history(Array(repeating: 60, count: 14)), .valueWithBaseline),
            (62, history(Array(repeating: 60, count: 5)), .valueNoBaseline),
            (nil, history(Array(repeating: 60, count: 14)), .noReadingLastNight),
            (nil, [], .signalUnavailable),
        ]
        for (latest, h, expected) in cases {
            let display = ReadinessLogic.displayState(
                signal: .restingHeartRate,
                latest: latest.map { ReadingSample(value: $0, date: cal.startOfDay(for: asOf)) },
                history: h, asOf: asOf, calendar: cal)
            XCTAssertEqual(display.state, expected)
            let dev = ReadinessLogic.deviation(from: display, history: h, asOf: asOf, calendar: cal)
            XCTAssertEqual(dev.status == .measured, expected == .valueWithBaseline, "\(expected)")
            if dev.status == .measured {
                XCTAssertEqual(dev.value, display.value)
                XCTAssertEqual(dev.baseline, display.baseline)
            }
        }
    }

    // MARK: - the spread

    /// The spread floor: blood oxygen at 98 % on every day has a MAD of 0, so the spread is the 0.5 % floor and 97 %
    /// is a finite −2 robust SD — never an endless distance, never noSpread.
    func testSpreadFloor_bloodOxygenWithAMADOfZero_usesTheHalfPercentFloor() {
        let h = history(Array(repeating: 98, count: 20))
        XCTAssertEqual(ReadinessLogic.medianAbsoluteDeviation(h.map(\.value)), 0)
        let dev = deviation(.bloodOxygen, latest: 97, history: h)
        XCTAssertEqual(dev.status, .measured)
        XCTAssertEqual(dev.spread, 0.5)
        XCTAssertEqual(dev.distance!, -2, accuracy: 1e-9)
        XCTAssertEqual(dev.delta, -1)
    }

    /// Resting heart rate's spread floor is 2 bpm (raised from 1, 2026-11-05): Apple writes it in whole bpm, and after
    /// a steady stretch its MAD-spread falls to ~1.48 bpm (a MAD of 1) — raised to the floor. The verdict no longer reads
    /// the spread (HK15 as amended 2026-11-08): on the same history it judges whole bpm against the usual of 60 — +2 is
    /// Normal, +3 a note only, +5 the first that counts (at 1.5 and 2.5 robust SD; the old rule flagged +3).
    func testRestingHeartRate_spreadFloor_twoBpm_andTheVerdictReadsWholeBpm() {
        let h = history([58, 59, 60, 60, 60, 61, 62, 58, 59, 60, 60, 60, 61, 62])
        XCTAssertEqual(ReadinessLogic.medianAbsoluteDeviation(h.map(\.value)), 1)
        XCTAssertEqual(ReadinessLogic.spread(signal: .restingHeartRate, history: h, asOf: asOf, calendar: cal), 2,
                       "a 1.48 bpm MAD-spread is raised to the 2 bpm floor")

        func assessment(restingHeartRate latest: Double) -> ReadinessAssessment {
            let cores: [(ReadinessSignal, Double, [ReadingSample])] = [
                (.sleep, 7.0, history(Array(repeating: 7.0, count: 14))),
                (.hrv, 50, history(Array(repeating: 50, count: 14))),
                (.restingHeartRate, latest, h),
            ]
            var signals: [SignalDisplayState] = []
            var deviations: [SignalDeviation] = []
            for (signal, value, history) in cores {
                let display = ReadinessLogic.displayState(
                    signal: signal, latest: ReadingSample(value: value, date: cal.startOfDay(for: asOf)),
                    history: history, asOf: asOf, calendar: cal)
                signals.append(display)
                deviations.append(ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: cal))
            }
            return ReadinessVerdictLogic.assess(signals: signals, deviations: deviations, trainingLoad: nil,
                                                asOf: asOf, calendar: cal)
        }

        let plusTwo = assessment(restingHeartRate: 62)
        XCTAssertTrue(plusTwo.flags.isEmpty, "+2 bpm: Normal")
        XCTAssertTrue(plusTwo.notes.isEmpty)
        XCTAssertEqual(plusTwo.outcome, .verdict(.readyToTrain))
        let plusThree = assessment(restingHeartRate: 63)
        XCTAssertTrue(plusThree.flags.isEmpty, "+3 bpm: never a reason")
        XCTAssertEqual(plusThree.notes.map(\.reason), [.restingHeartRateSlightlyUp], "+3 bpm: a note")
        XCTAssertEqual(plusThree.outcome, .verdict(.readyToTrain))
        let plusFive = assessment(restingHeartRate: 65)
        XCTAssertEqual(plusFive.flags.map(\.reason), [.restingHeartRateUp], "+5 bpm counts")
        XCTAssertEqual(plusFive.outcome, .verdict(.takeItEasier))
    }

    /// Every signal's floor, at its measurement resolution.
    func testSpreadFloors_perSignal() {
        let floors: [ReadinessSignal: Double] = [
            .sleep: 1.0 / 60.0, .hrv: 0.02, .restingHeartRate: 2, .respiratoryRate: 0.5, .wristTemperature: 0.1,
            .activeEnergy: 1, .exerciseTime: 1, .bloodOxygen: 0.5, .steps: 1,
        ]
        for signal in ReadinessSignal.allCases {
            XCTAssertEqual(signal.spreadFloor, floors[signal], "\(signal)")
            XCTAssertGreaterThan(signal.spreadFloor, 0, "\(signal)")
        }
    }

    /// The spread uses the SAME window and floor as the baseline. In the window: 14 days alternating 58 / 62 bpm —
    /// median 60, MAD 2, spread 2.9652. Outside it (61–90 days back): 30 days at exactly 60, which WOULD pull the MAD
    /// to 0 (the 2 bpm floor) if the window were ignored. And 13 in-window days plus 30 older ones → no spread, since
    /// the 14-day floor counts in-window days only.
    func testSpread_sharesTheBaselineWindowAndFloor() {
        let inWindow = (1...14).map { ReadingSample(value: $0 % 2 == 0 ? 58 : 62, date: daysBefore($0)) }
        let older = (61...90).map { ReadingSample(value: 60, date: daysBefore($0)) }
        XCTAssertEqual(ReadinessLogic.medianAbsoluteDeviation((inWindow + older).map(\.value)), 0,
                       "ignoring the window would change the MAD")

        let spread = ReadinessLogic.spread(signal: .restingHeartRate, history: inWindow + older, asOf: asOf, calendar: cal)
        XCTAssertEqual(spread!, 2 * 1.4826, accuracy: 1e-9)
        XCTAssertEqual(ReadinessLogic.baseline(history: inWindow + older, asOf: asOf, calendar: cal).baseline, 60)

        let thirteen = Array(inWindow.prefix(13))
        XCTAssertNil(ReadinessLogic.spread(signal: .restingHeartRate, history: thirteen + older, asOf: asOf, calendar: cal),
                     "older days never count toward the 14-day floor")
    }

    /// A 0 is a real reading (HK12): 0 exercise minutes against a usual of 20 is measured, −20 min, 0 %.
    func testDeviation_zeroReading_isMeasured_neverMissing() {
        let dev = deviation(.exerciseTime, latest: 0, history: history(Array(repeating: 20, count: 14)))
        XCTAssertEqual(dev.status, .measured)
        XCTAssertEqual(dev.value, 0)
        XCTAssertEqual(dev.delta, -20)
        XCTAssertEqual(dev.percentOfUsual, 0)
        XCTAssertEqual(dev.spread, 1)                     // MAD 0 → the 1-minute floor
        XCTAssertEqual(dev.distance!, -20, accuracy: 1e-9)
    }

    /// HRV: the spread and distance on ln(value); the median (the baseline) unchanged. Seven days at 40 ms and seven
    /// at 60 ms: the baseline is 50 ms, the log-scale MAD is ln(1.5) / 2, and 40 ms sits (ln 40 − ln 50) ÷ spread
    /// away — not the raw-scale −10 ÷ 14.826.
    func testHRV_spreadOnTheLogScale_medianUnchanged() {
        let h = history(Array(repeating: 40, count: 7) + Array(repeating: 60, count: 7))
        let dev = deviation(.hrv, latest: 40, history: h)
        let logSpread = log(1.5) / 2 * 1.4826
        XCTAssertEqual(dev.status, .measured)
        XCTAssertEqual(dev.baseline, 50)
        XCTAssertEqual(dev.spread!, logSpread, accuracy: 1e-9)
        XCTAssertEqual(dev.distance!, (log(40) - log(50)) / logSpread, accuracy: 1e-9)
        XCTAssertEqual(dev.delta, -10)
        XCTAssertTrue(ReadinessSignal.hrv.spreadUsesLogScale)
        XCTAssertFalse(ReadinessSignal.allCases.filter { $0 != .hrv }.contains { $0.spreadUsesLogScale })
    }

    /// A non-finite reading can't give a finite distance → noSpread, with no numbers.
    func testDeviation_nonFiniteReading_isNoSpread() {
        let dev = deviation(.steps, latest: .infinity, history: history(Array(repeating: 8000, count: 14)))
        XCTAssertEqual(dev.status, .noSpread)
        XCTAssertNil(dev.distance)
        XCTAssertNil(dev.value)
    }

    /// Percent of usual is left out for wrist temperature (°C has no true zero).
    func testPercentOfUsual_nilForWristTemperature() {
        let dev = deviation(.wristTemperature, latest: 34.6, history: history(Array(repeating: 34.4, count: 14)))
        XCTAssertEqual(dev.status, .measured)
        XCTAssertNil(dev.percentOfUsual)
        XCTAssertEqual(dev.delta!, 0.2, accuracy: 1e-9)
        XCTAssertEqual(dev.spread, 0.1)
    }

    /// Today's reading stays inside its own baseline, as in `displayState`: a history that includes today's sample
    /// moves the median and the spread.
    func testTodaysReading_isPartOfItsOwnBaseline() {
        var h = history(Array(repeating: 60, count: 13))
        h.append(ReadingSample(value: 70, date: cal.startOfDay(for: asOf)))
        let dev = deviation(.restingHeartRate, latest: 70, history: h)
        XCTAssertEqual(dev.status, .measured)
        XCTAssertEqual(dev.baseline, 60)                  // 14 days now — the floor is met only with today
    }

    // MARK: - polarity and the band

    /// Every signal's polarity.
    func testPolarity_everySignal() {
        let expected: [ReadinessSignal: ReadinessPolarity] = [
            .sleep: .lowerIsWorse, .hrv: .lowerIsWorse, .bloodOxygen: .lowerIsWorse,
            .restingHeartRate: .higherIsWorse,
            .respiratoryRate: .eitherWay, .wristTemperature: .eitherWay,
            .activeEnergy: .contextual, .exerciseTime: .contextual, .steps: .contextual,
        ]
        XCTAssertEqual(expected.count, ReadinessSignal.allCases.count)
        for signal in ReadinessSignal.allCases {
            XCTAssertEqual(signal.polarity, expected[signal], "\(signal)")
        }
    }

    /// The single-day band is ONE named constant: 1.0 robust SD; the MAD factor is 1.4826.
    func testConstants_bandAndMADFactor() {
        XCTAssertEqual(ReadinessLogic.singleDayDeviationBand, 1.0)
        XCTAssertEqual(ReadinessLogic.madToStandardDeviation, 1.4826)
    }
}
