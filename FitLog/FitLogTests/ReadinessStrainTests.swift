import XCTest
@testable import FitLog

/// Phase 5.4 slice 3b — signs of strain over several nights (HK16), the pure rule in `ReadinessLogic.strain`: four
/// signals — resting heart rate UP, HRV DOWN, respiratory rate UP, wrist temperature UP — each the mean of its last 7
/// sleep days (today's and the six before), needing 4 nights with a reading (last night not required), OFF beyond 0.5 ×
/// its spread from its HK6 usual in that direction (the edge inside; HRV on ln) — and, for resting heart rate and wrist
/// temperature, a shift of at least +2 bpm / +0.2 °C (amended 2026-11-05). Strain = two or more off. A signal
/// without a baseline or without 4 nights is not counted, and never treated as off. Pure inputs, an injected clock and
/// calendar; no HealthKit.
@MainActor
final class ReadinessStrainTests: XCTestCase {

    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ s: String, _ calendar: Calendar) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)!
    }

    private var asOf: Date { date("2026-05-01 08:00:00", utc) }

    /// The start of the day `daysBack` days before `asOf`'s, in `calendar` — how every per-sleep-day and daily
    /// history point is dated.
    private func day(_ daysBack: Int, _ calendar: Calendar? = nil, asOf: Date? = nil) -> Date {
        let cal = calendar ?? utc
        let today = cal.startOfDay(for: asOf ?? self.asOf)
        return cal.date(byAdding: .day, value: -daysBack, to: today)!
    }

    /// A history: 45 background nights at `usual` (days 8 to 52 back — outside the window, inside the 60-day baseline),
    /// so the usual is exactly `usual` and the spread is the signal's floor (a MAD of 0); plus `window`, keyed by days
    /// back. A handful of window nights can't move the median or the MAD of 45 equal values.
    private func history(usual: Double, window: [Int: Double], calendar: Calendar? = nil,
                         asOf: Date? = nil) -> [ReadingSample] {
        let background = (8...52).map { ReadingSample(value: usual, date: day($0, calendar, asOf: asOf)) }
        let recent = window.map { ReadingSample(value: $0.value, date: day($0.key, calendar, asOf: asOf)) }
        return background + recent.sorted { $0.date < $1.date }
    }

    /// The same value on each of the given nights back.
    private func nights(_ daysBack: [Int], _ value: Double) -> [Int: Double] {
        Dictionary(uniqueKeysWithValues: daysBack.map { ($0, value) })
    }

    private func reading(_ signal: ReadinessSignal, _ history: [ReadingSample],
                         calendar: Calendar? = nil, asOf: Date? = nil) -> StrainSignalReading? {
        ReadinessLogic.strainReading(signal: signal, history: history, asOf: asOf ?? self.asOf,
                                     calendar: calendar ?? utc)
    }

    // MARK: - The rule's constants and its signals

    func testConstants_andTheFourSignalsWithTheirStrainDirections() {
        XCTAssertEqual(ReadinessLogic.strainWindowNights, 7)
        XCTAssertEqual(ReadinessLogic.strainMinimumNights, 4)
        XCTAssertEqual(ReadinessLogic.strainBand, 0.5)
        XCTAssertEqual(ReadinessLogic.strainMinimumSignals, 2)
        XCTAssertEqual(ReadinessLogic.strainSignals, [.restingHeartRate, .hrv, .respiratoryRate, .wristTemperature])
        XCTAssertEqual(ReadinessSignal.restingHeartRate.strainDirection, .up)
        XCTAssertEqual(ReadinessSignal.hrv.strainDirection, .down)
        XCTAssertEqual(ReadinessSignal.respiratoryRate.strainDirection, .up)
        XCTAssertEqual(ReadinessSignal.wristTemperature.strainDirection, .up)
        for signal in [ReadinessSignal.sleep, .activeEnergy, .exerciseTime, .bloodOxygen, .steps] {
            XCTAssertNil(signal.strainDirection, "\(signal) is not a strain signal")
        }
        // The strain direction is not the polarity: respiratory rate's and wrist temperature's arrows stay grey.
        XCTAssertEqual(ReadinessSignal.respiratoryRate.polarity, .eitherWay)
        XCTAssertEqual(ReadinessSignal.wristTemperature.polarity, .eitherWay)
    }

    // MARK: - The 7-night window

    /// Today's sleep day and the six before it are in; the seventh night back is out; last night is not required; a
    /// point dated after `asOf` never counts.
    func testWindow_todayAndTheSixNightsBefore_theSeventhBackIsOut() throws {
        // Four nights, the oldest six back: counted.
        let edgeIn = try XCTUnwrap(reading(.restingHeartRate, history(usual: 56, window: nights([3, 4, 5, 6], 60))))
        XCTAssertEqual(edgeIn.nights, 4)
        // The same four nights, the oldest seven back: three in the window — not counted.
        XCTAssertNil(reading(.restingHeartRate, history(usual: 56, window: nights([3, 4, 5, 7], 60))))
        // Last night not required, and last night counts when present.
        XCTAssertEqual(try XCTUnwrap(reading(.restingHeartRate,
                                             history(usual: 56, window: nights([0, 1, 2, 3], 60)))).nights, 4)
        // A point dated later today than `asOf` is not yet a reading.
        var future = history(usual: 56, window: nights([1, 2, 3], 60))
        future.append(ReadingSample(value: 60, date: asOf.addingTimeInterval(3600)))
        XCTAssertNil(reading(.restingHeartRate, future))
    }

    /// Across the end of daylight saving (America/New_York, 2026-11-01), the window is still today's sleep day and the
    /// six before it, by calendar day — never 7 × 24 hours.
    func testWindow_acrossDaylightSaving_isSevenCalendarDays() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let morning = date("2026-11-03 08:00:00", newYork)
        // Six back is Oct 28 (still daylight time): in. Seven back is Oct 27: out.
        XCTAssertEqual(day(6, newYork, asOf: morning), date("2026-10-28 00:00:00", newYork))
        let counted = try XCTUnwrap(reading(.restingHeartRate,
                                            history(usual: 56, window: nights([3, 4, 5, 6], 60), calendar: newYork,
                                                    asOf: morning),
                                            calendar: newYork, asOf: morning))
        XCTAssertEqual(counted.nights, 4)
        XCTAssertNil(reading(.restingHeartRate,
                             history(usual: 56, window: nights([3, 4, 5, 7], 60), calendar: newYork, asOf: morning),
                             calendar: newYork, asOf: morning))
    }

    /// The 6 PM boundary is the sleep day's own: a wrist-temperature sample starting at 6:00 PM seven days back belongs
    /// to the sleep day SIX back (in the window); one at 5:59 PM belongs to the sleep day seven back (out).
    func testWindow_theSixPMBoundary_throughTheSleepDayHistory() {
        func sample(_ value: Double, _ at: String) -> RawSample { RawSample(value: value, date: date(at, utc)) }
        // 45 background nights at 34.8 °C, each starting 11 PM the evening before its sleep day (days 8 to 52 back).
        let background = (8...52).map { n -> RawSample in
            RawSample(value: 34.8, date: day(n).addingTimeInterval(-3600))
        }
        // Three nights inside the window, 0.5 °C up.
        let inside = [sample(35.3, "2026-04-30 23:00:00"), sample(35.3, "2026-04-29 23:00:00"),
                      sample(35.3, "2026-04-28 23:00:00")]
        func strainReading(_ fourth: RawSample) -> StrainSignalReading? {
            let history = ReadinessLogic.sleepDayHistory(samples: background + inside + [fourth], asOf: asOf,
                                                         calendar: utc)
            return reading(.wristTemperature, history)
        }
        // Seven days back is 2026-04-24; 6 PM that day starts the sleep day of 2026-04-25, six back.
        XCTAssertEqual(strainReading(sample(35.3, "2026-04-24 18:00:00"))?.nights, 4, "6:00 PM — six back, in")
        XCTAssertNil(strainReading(sample(35.3, "2026-04-24 17:59:00")), "5:59 PM — seven back, out")
    }

    // MARK: - Four nights

    func testMinimumNights_threeAreNotCounted_fourAre() throws {
        XCTAssertNil(reading(.restingHeartRate, history(usual: 56, window: nights([1, 2, 3], 62))))
        let four = try XCTUnwrap(reading(.restingHeartRate, history(usual: 56, window: nights([1, 2, 3, 4], 62))))
        XCTAssertEqual(four.nights, 4)
        XCTAssertTrue(four.isOff)
        // Not counted is never off: three nights far off their usual give no reading at all.
        XCTAssertTrue(ReadinessLogic.strain(histories: [.restingHeartRate: history(usual: 56, window: nights([1, 2, 3], 80)),
                                                        .respiratoryRate: history(usual: 14, window: nights([1, 2, 3], 20))],
                                            asOf: asOf, calendar: utc).counted.isEmpty)
    }

    // MARK: - The band

    /// A mean exactly 0.5 × the spread from usual is INSIDE the band; just beyond it is off. Respiratory rate — which
    /// has no minimum shift, so the band alone decides — has its 0.5 br/min floor here, so 14.25 against 14 is exactly
    /// 0.5. (Resting heart rate also needs +2 bpm since 2026-11-05: `testMinimumShift_restingHeartRate_…`.)
    func testBand_exactlyHalfASpreadIsInside_justBeyondIsOff() throws {
        let edge = try XCTUnwrap(reading(.respiratoryRate, history(usual: 14, window: nights([0, 1, 2, 3], 14.25))))
        XCTAssertEqual(edge.spread, 0.5)
        XCTAssertEqual(edge.distance, 0.5)
        XCTAssertFalse(edge.isOff, "the edge is inside")
        let beyond = try XCTUnwrap(reading(.respiratoryRate, history(usual: 14, window: nights([0, 1, 2, 3], 14.3))))
        XCTAssertTrue(beyond.isOff)
    }

    // MARK: - The minimum shifts (HK16, amended 2026-11-05)

    func testMinimumShift_constants_onlyRestingHeartRateAndWristTemperature() {
        XCTAssertEqual(ReadinessLogic.strainMinimumShift(.restingHeartRate), 2.0)
        XCTAssertEqual(ReadinessLogic.strainMinimumShift(.wristTemperature), 0.2)
        for signal in ReadinessSignal.allCases where signal != .restingHeartRate && signal != .wristTemperature {
            XCTAssertNil(ReadinessLogic.strainMinimumShift(signal), "\(signal): the band alone")
        }
    }

    /// Resting heart rate counts as off only when its 7-night mean is ALSO at least +2 bpm over usual — "at least", so
    /// +2.0 counts. With 45 nights at 56 its spread is the 2 bpm floor: +1.9 is 0.95 robust SD — beyond the 0.5 band,
    /// but under +2 bpm, so not off.
    func testMinimumShift_restingHeartRate_onePointNineIsNotOff_twoIs() throws {
        let short = try XCTUnwrap(reading(.restingHeartRate, history(usual: 56, window: nights([0, 1, 2, 3], 57.9))))
        XCTAssertEqual(short.spread, 2.0)
        XCTAssertGreaterThan(short.distance, ReadinessLogic.strainBand, "beyond the band")
        XCTAssertFalse(short.isOff, "+1.9 bpm is under the +2 bpm minimum")
        let enough = try XCTUnwrap(reading(.restingHeartRate, history(usual: 56, window: nights([0, 1, 2, 3], 58.0))))
        XCTAssertEqual(enough.mean - enough.usual, 2.0, accuracy: 1e-9)
        XCTAssertTrue(enough.isOff, "+2.0 bpm counts — at least")
    }

    /// Wrist temperature counts as off only when its 7-night mean is ALSO at least +0.2 °C over usual (internal °C,
    /// never converted). With 45 nights at 34.8 its spread is the 0.1 °C floor: +0.19 is 1.9 robust SD, under +0.2.
    /// "At least" holds even where the arithmetic falls a hair short of 0.2 (34.9 − 34.7).
    func testMinimumShift_wristTemperature_pointOneNineIsNotOff_pointTwoIs() throws {
        let short = try XCTUnwrap(reading(.wristTemperature, history(usual: 34.8, window: nights([0, 1, 2, 3], 34.99))))
        XCTAssertGreaterThan(short.distance, ReadinessLogic.strainBand, "beyond the band")
        XCTAssertFalse(short.isOff, "+0.19 °C is under the +0.2 °C minimum")
        let enough = try XCTUnwrap(reading(.wristTemperature, history(usual: 34.8, window: nights([0, 1, 2, 3], 35.0))))
        XCTAssertTrue(enough.isOff, "+0.20 °C counts — at least")
        let hair = try XCTUnwrap(reading(.wristTemperature, history(usual: 34.7, window: nights([0, 1, 2, 3], 34.9))))
        XCTAssertLessThan(hair.mean - hair.usual, 0.2, "the subtraction lands just under 0.2")
        XCTAssertTrue(hair.isOff, "still +0.2 °C — at least")
    }

    /// HRV and respiratory rate have no minimum shift: a small move beyond the band still counts, as before.
    func testMinimumShift_hrvAndRespiratoryRate_unchanged() throws {
        let rr = try XCTUnwrap(reading(.respiratoryRate, history(usual: 14, window: nights([0, 1, 2, 3], 14.3))))
        XCTAssertEqual(rr.mean - rr.usual, 0.3, accuracy: 1e-9)
        XCTAssertTrue(rr.isOff, "respiratory rate +0.3 br/min, 0.6 robust SD: off")
        let hrv = try XCTUnwrap(reading(.hrv, history(usual: 50, window: nights([0, 1, 2, 3], 49))))
        XCTAssertEqual(hrv.distance, log(49.0 / 50.0) / 0.02, accuracy: 1e-9)
        XCTAssertTrue(hrv.isOff, "HRV −1 ms, about −1 robust SD on ln: off")
    }

    /// The mean, usual and spread are the HK6 ones: the 60-day median and slice 1's spread of the SAME history.
    func testReading_meanUsualAndSpread_areTheEnginesOwn() throws {
        let h = history(usual: 14.0, window: [0: 15.0, 1: 15.2, 2: 14.8, 4: 15.0])
        let r = try XCTUnwrap(reading(.respiratoryRate, h))
        XCTAssertEqual(r.mean, 15.0, accuracy: 1e-9)
        XCTAssertEqual(r.usual, try XCTUnwrap(ReadinessLogic.baseline(history: h, asOf: asOf, calendar: utc).baseline))
        XCTAssertEqual(r.spread, try XCTUnwrap(ReadinessLogic.spread(signal: .respiratoryRate, history: h, asOf: asOf,
                                                                     calendar: utc)))
        XCTAssertEqual(r.distance, (15.0 - 14.0) / 0.5, accuracy: 1e-9)
    }

    // MARK: - Each signal's worse direction

    /// Each signal is off only in its strain direction; the same move the better way never counts. HRV is on ln.
    func testDirection_eachSignalsWorseWay_aBetterMoveNeverCounts() throws {
        let days = [0, 1, 2, 3]
        let cases: [(ReadinessSignal, Double, worse: Double, better: Double)] = [
            (.restingHeartRate, 56, 60, 52),
            (.hrv, 50, 40, 62),
            (.respiratoryRate, 14, 15.5, 12.5),
            (.wristTemperature, 34.8, 35.4, 34.2)
        ]
        for (signal, usual, worse, better) in cases {
            let w = try XCTUnwrap(reading(signal, history(usual: usual, window: nights(days, worse))), "\(signal)")
            XCTAssertTrue(w.isOff, "\(signal) the worse way")
            let b = try XCTUnwrap(reading(signal, history(usual: usual, window: nights(days, better))), "\(signal)")
            XCTAssertFalse(b.isOff, "\(signal) the better way never counts")
            XCTAssertEqual(w.distance.sign, signal.strainDirection == .up ? .plus : .minus, "\(signal)")
        }
        // HRV's distance is on ln: 40 against 50 with its 0.02 floor is ln(40/50) / 0.02.
        let hrv = try XCTUnwrap(reading(.hrv, history(usual: 50, window: nights(days, 40))))
        XCTAssertEqual(hrv.distance, log(40.0 / 50.0) / 0.02, accuracy: 1e-9)
    }

    // MARK: - Not counted

    /// A strain signal with no baseline (fewer than 14 days), or no history given, is not counted — never off — and a
    /// non-strain signal's history is ignored.
    func testUncounted_noBaselineOrNoHistory_neverOff() {
        let shortHistory = (0...9).map { ReadingSample(value: 70, date: day($0)) }   // 10 days, all far up
        XCTAssertNil(reading(.restingHeartRate, shortHistory), "no baseline yet")
        let strain = ReadinessLogic.strain(histories: [
            .restingHeartRate: shortHistory,
            .respiratoryRate: history(usual: 14, window: nights([0, 1, 2, 3], 16)),
            .sleep: history(usual: 7, window: nights([0, 1, 2, 3], 3))
        ], asOf: asOf, calendar: utc)
        XCTAssertEqual(strain.counted.map(\.signal), [.respiratoryRate])
        XCTAssertFalse(strain.isStrain, "one signal off, the others not counted")
        XCTAssertEqual(ReadinessLogic.strain(histories: [:], asOf: asOf, calendar: utc), ReadinessStrain.none)
    }

    // MARK: - One, two and three signals

    func testStrain_oneSignalIsNot_twoAndThreeAre() {
        let days = [0, 1, 2, 3, 4]
        let rhrUp = history(usual: 56, window: nights(days, 60))
        let hrvDown = history(usual: 50, window: nights(days, 40))
        let rrUp = history(usual: 14, window: nights(days, 15.5))
        let rhrNormal = history(usual: 56, window: nights(days, 56))
        func check(_ histories: [ReadinessSignal: [ReadingSample]]) -> ReadinessStrain {
            ReadinessLogic.strain(histories: histories, asOf: asOf, calendar: utc)
        }
        let one = check([.restingHeartRate: rhrUp, .hrv: history(usual: 50, window: nights(days, 50))])
        XCTAssertEqual(one.offSignals.map(\.signal), [.restingHeartRate])
        XCTAssertFalse(one.isStrain)
        let two = check([.restingHeartRate: rhrUp, .hrv: hrvDown])
        XCTAssertEqual(two.offSignals.map(\.signal), [.restingHeartRate, .hrv])
        XCTAssertTrue(two.isStrain)
        let three = check([.restingHeartRate: rhrUp, .hrv: hrvDown, .respiratoryRate: rrUp])
        XCTAssertEqual(three.offSignals.map(\.signal), [.restingHeartRate, .hrv, .respiratoryRate], "the card's order")
        XCTAssertTrue(three.isStrain)
        XCTAssertFalse(check([.restingHeartRate: rhrNormal, .respiratoryRate: rrUp]).isStrain)
    }

    /// The rule is a MEAN: one extreme night among normal ones can move a signal's mean off on its own — but one
    /// signal off is never strain.
    func testOneExtremeNight_movesItsSignalsMean_butOneSignalIsNeverStrain() throws {
        let h = history(usual: 56, window: [0: 56, 1: 56, 2: 56, 3: 70])
        let r = try XCTUnwrap(reading(.restingHeartRate, h))
        XCTAssertEqual(r.mean, 59.5, accuracy: 1e-9)
        XCTAssertTrue(r.isOff)
        XCTAssertFalse(ReadinessLogic.strain(histories: [.restingHeartRate: h,
                                                         .hrv: history(usual: 50, window: nights([0, 1, 2, 3], 50))],
                                             asOf: asOf, calendar: utc).isStrain)
    }
}
