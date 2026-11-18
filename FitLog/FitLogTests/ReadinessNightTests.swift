import XCTest
import Observation
@testable import FitLog

/// Phase 5.4 slice 2a — the night values, the current reading, wrist temperature by sleep day, the state-4 copy,
/// "waiting", the arrow tint and the refresh guard. Pure inputs, an injected clock (`asOf`) and calendar; no
/// HealthKit. HRV, respiratory rate and blood oxygen: a night's value is the mean of the raw samples inside that
/// sleep day's asleep union; resting heart rate is the night-time measure (F3, `ReadinessNightHeartRateTests`), dated at
/// the waking day like them; "last night" is always the
/// current sleep day, never yesterday's figure.
@MainActor
final class ReadinessNightTests: XCTestCase {

    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private let newYork: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    private func date(_ s: String, _ calendar: Calendar) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)!
    }

    private func u(_ s: String) -> Date { date(s, utc) }
    private func seg(_ a: String, _ b: String) -> SleepSegment { SleepSegment(start: u(a), end: u(b)) }
    private func raw(_ value: Double, _ at: String) -> RawSample { RawSample(value: value, date: u(at)) }

    // MARK: - The asleep union

    /// Only samples taken WHILE ASLEEP count: one in the evening before sleep, one in an awake gap mid-night and one
    /// after waking are all outside the union; the two inside it are averaged.
    func testNightValue_samplesInsideTheAsleepUnionCount_outsideDoNot() throws {
        let segments = [seg("2026-04-30 23:00:00", "2026-05-01 03:00:00"),     // asleep
                        seg("2026-05-01 04:00:00", "2026-05-01 07:00:00")]     // asleep again after an awake hour
        let samples = [raw(300, "2026-04-30 20:00:00"),   // evening, awake — inside the sleep day, outside the union
                       raw(50, "2026-05-01 01:00:00"),    // asleep
                       raw(100, "2026-05-01 03:30:00"),   // the awake gap
                       raw(60, "2026-05-01 05:00:00"),    // asleep
                       raw(200, "2026-05-01 08:00:00")]   // after waking
        let value = try XCTUnwrap(ReadinessLogic.nightValue(samples: samples, asleepSegments: segments,
                                                            day: u("2026-05-01 00:00:00"),
                                                            asOf: u("2026-05-01 09:00:00"), calendar: utc))
        XCTAssertEqual(value, 55, accuracy: 0.0001)
    }

    /// A union interval holds its start but not its end.
    func testNightValue_theUnionHoldsItsStart_notItsEnd() throws {
        let segments = [seg("2026-04-30 23:00:00", "2026-05-01 03:00:00")]
        let samples = [raw(40, "2026-04-30 23:00:00"), raw(90, "2026-05-01 03:00:00")]
        let value = try XCTUnwrap(ReadinessLogic.nightValue(samples: samples, asleepSegments: segments,
                                                            day: u("2026-05-01 00:00:00"),
                                                            asOf: u("2026-05-01 09:00:00"), calendar: utc))
        XCTAssertEqual(value, 40, accuracy: 0.0001)
    }

    /// A sleep day with NO sleep tracked has no reading, even with samples in it — nil, never 0 — and the history
    /// skips it.
    func testNightValue_aNightWithNoSleepTracked_hasNoReading() {
        let segments = [seg("2026-04-30 23:00:00", "2026-05-01 06:00:00")]      // only last night was tracked
        let samples = [raw(45, "2026-04-30 02:00:00"),                           // the night before: no sleep tracked
                       raw(52, "2026-05-01 02:00:00")]
        let asOf = u("2026-05-01 09:00:00")
        XCTAssertNil(ReadinessLogic.nightValue(samples: samples, asleepSegments: segments,
                                               day: u("2026-04-30 00:00:00"), asOf: asOf, calendar: utc))
        let history = ReadinessLogic.nightHistory(samples: samples, asleepSegments: segments, asOf: asOf, calendar: utc)
        XCTAssertEqual(history, [ReadingSample(value: 52, date: u("2026-05-01 00:00:00"))])
    }

    /// Sleep tracked, but no sample inside the union → no reading.
    func testNightValue_sleepButNoSampleWhileAsleep_hasNoReading() {
        let segments = [seg("2026-04-30 23:00:00", "2026-05-01 06:00:00")]
        let samples = [raw(70, "2026-05-01 07:30:00")]
        XCTAssertNil(ReadinessLogic.nightValue(samples: samples, asleepSegments: segments,
                                               day: u("2026-05-01 00:00:00"),
                                               asOf: u("2026-05-01 09:00:00"), calendar: utc))
    }

    // MARK: - The sleep-day dating

    /// Each night is ONE point, dated at the start of the day the user woke, as `sleepHistory` dates sleep — across a
    /// daylight-saving change too: in New York the night into 2026-03-08 (clocks go forward at 2 AM) is the 8th's.
    func testNightHistory_datedAtTheWakingDay_acrossDaylightSaving() {
        let ny = newYork
        let segments = [SleepSegment(start: date("2026-03-07 23:00:00", ny), end: date("2026-03-08 07:00:00", ny)),
                        SleepSegment(start: date("2026-03-08 23:00:00", ny), end: date("2026-03-09 06:00:00", ny))]
        let samples = [RawSample(value: 70, date: date("2026-03-07 23:30:00", ny)),   // before midnight, same night
                       RawSample(value: 74, date: date("2026-03-08 04:00:00", ny)),
                       RawSample(value: 80, date: date("2026-03-09 01:00:00", ny))]
        let asOf = date("2026-03-09 08:00:00", ny)
        let history = ReadinessLogic.nightHistory(samples: samples, asleepSegments: segments, asOf: asOf, calendar: ny)
        XCTAssertEqual(history, [ReadingSample(value: 72, date: ny.startOfDay(for: date("2026-03-08 12:00:00", ny))),
                                 ReadingSample(value: 80, date: ny.startOfDay(for: date("2026-03-09 12:00:00", ny)))])
        XCTAssertEqual(history.map(\.date),
                       ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: ny).map(\.date))
        XCTAssertEqual(ReadinessLogic.currentReading(for: .hrv, history: history, asOf: asOf, calendar: ny)?.value, 80)
    }

    // MARK: - "Last night" is the current sleep day

    /// Before the Watch syncs: last night's sleep is in, but no HRV, respiratory-rate or blood-oxygen sample yet.
    /// "Last night" is NOT yesterday's value, though yesterday's point is under 36 hours old — no reading, state 3.
    func testCurrentReading_beforeTheWatchSyncs_isNotYesterdaysValue() {
        let asOf = u("2026-05-01 07:00:00")
        let yesterdayOnly = [ReadingSample(value: 48, date: u("2026-04-30 00:00:00"))]   // 31 hours before asOf
        for signal in [ReadinessSignal.sleep, .hrv, .respiratoryRate, .bloodOxygen] {
            XCTAssertNil(ReadinessLogic.currentReading(for: signal, history: yesterdayOnly, asOf: asOf, calendar: utc),
                         "\(signal) read yesterday's value as last night")
            let display = ReadinessLogic.displayState(signal: signal, latest: nil, history: yesterdayOnly,
                                                      asOf: asOf, calendar: utc)
            XCTAssertEqual(display.state, .noReadingLastNight)
        }
    }

    /// End to end from raw samples: the previous night has HRV, last night has sleep but no HRV yet → no current
    /// reading, and it is WAITING before noon.
    func testNightValues_lastNightNotSyncedYet_noReading_andWaiting() {
        let segments = [seg("2026-04-29 23:00:00", "2026-04-30 06:00:00"),
                        seg("2026-04-30 23:00:00", "2026-05-01 06:00:00")]
        let samples = [raw(45, "2026-04-30 03:00:00")]
        let asOf = u("2026-05-01 07:00:00")
        let history = ReadinessLogic.nightHistory(samples: samples, asleepSegments: segments, asOf: asOf, calendar: utc)
        XCTAssertEqual(history, [ReadingSample(value: 45, date: u("2026-04-30 00:00:00"))])
        let latest = ReadinessLogic.currentReading(for: .hrv, history: history, asOf: asOf, calendar: utc)
        XCTAssertNil(latest)
        let display = ReadinessLogic.displayState(signal: .hrv, latest: latest, history: history, asOf: asOf, calendar: utc)
        XCTAssertEqual(display.state, .noReadingLastNight)
        XCTAssertTrue(ReadinessLogic.isWaiting(display, asOf: asOf, calendar: utc))
    }

    /// Sleep's current reading is the same figure as `lastNightAsleepHours`.
    func testCurrentReading_sleep_equalsLastNightAsleepHours() throws {
        let segments = [seg("2026-04-30 23:00:00", "2026-05-01 06:30:00")]
        let asOf = u("2026-05-01 08:00:00")
        let history = ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: utc)
        let current = try XCTUnwrap(ReadinessLogic.currentReading(for: .sleep, history: history, asOf: asOf, calendar: utc))
        let lastNight = try XCTUnwrap(ReadinessLogic.lastNightAsleepHours(asleepSegments: segments, asOf: asOf, calendar: utc))
        XCTAssertEqual(current.value, lastNight, accuracy: 0.0001)
        XCTAssertEqual(current.date, u("2026-05-01 00:00:00"))
    }

    /// Resting heart rate (the night-time measure, F3): today's sleep day's point only, dated at the waking day — with
    /// only the prior night's, none.
    func testCurrentReading_restingHeartRate_usesOnlyTodaysSleepDay() {
        let asOf = u("2026-05-01 08:00:00")
        let both = [ReadingSample(value: 58, date: u("2026-04-30 00:00:00")),
                    ReadingSample(value: 55, date: u("2026-05-01 00:00:00"))]
        XCTAssertEqual(ReadinessLogic.currentReading(for: .restingHeartRate, history: both, asOf: asOf, calendar: utc)?.value, 55)
        XCTAssertNil(ReadinessLogic.currentReading(for: .restingHeartRate, history: Array(both.prefix(1)),
                                                   asOf: asOf, calendar: utc))
    }

    /// Wrist temperature is dated by SLEEP DAY, like the night signals: a sample counts for the 6 PM-to-6 PM sleep day
    /// its start lies in (the day holds its start, not its end), dated at the waking day. "Last night" is today's sleep
    /// day only — the PRIOR night's value never shows as last night, however recent (no 36-hour lookback).
    func testCurrentReading_wristTemperature_bySleepDay_thePriorNightNeverShowsAsLastNight() throws {
        let asOf = u("2026-05-01 08:00:00")
        let priorNight = [raw(34.6, "2026-04-29 23:30:00")]                     // sleep day Apr 30
        let priorHistory = ReadinessLogic.sleepDayHistory(samples: priorNight, asOf: asOf, calendar: utc)
        XCTAssertEqual(priorHistory, [ReadingSample(value: 34.6, date: u("2026-04-30 00:00:00"))])
        XCTAssertNil(ReadinessLogic.currentReading(for: .wristTemperature, history: priorHistory, asOf: asOf, calendar: utc),
                     "the prior night showed as last night")
        // The prior night's point, 32 hours old, is still never "last night".
        let yesterdayPoint = [ReadingSample(value: 34.6, date: u("2026-04-30 00:00:00"))]
        XCTAssertNil(ReadinessLogic.currentReading(for: .wristTemperature, history: yesterdayPoint, asOf: asOf, calendar: utc))
        let display = ReadinessLogic.displayState(signal: .wristTemperature, latest: nil, history: yesterdayPoint,
                                                  asOf: asOf, calendar: utc)
        XCTAssertEqual(display.state, .noReadingLastNight)

        // Last night: a session starting before midnight and one after it both land in today's sleep day; 6 PM is
        // the boundary (17:59 is the prior sleep day, 18:00 today's).
        let nights = priorNight + [raw(34.8, "2026-04-30 17:59:00"), raw(34.9, "2026-04-30 18:00:00"),
                                   raw(35.1, "2026-05-01 00:20:00")]
        let history = ReadinessLogic.sleepDayHistory(samples: nights, asOf: asOf, calendar: utc)
        XCTAssertEqual(history.map(\.date), [u("2026-04-30 00:00:00"), u("2026-05-01 00:00:00")])
        XCTAssertEqual(try XCTUnwrap(history.first).value, (34.6 + 34.8) / 2, accuracy: 0.0001)
        let current = try XCTUnwrap(ReadinessLogic.currentReading(for: .wristTemperature, history: history,
                                                                  asOf: asOf, calendar: utc))
        XCTAssertEqual(current.value, (34.9 + 35.1) / 2, accuracy: 0.0001)
        XCTAssertEqual(current.date, u("2026-05-01 00:00:00"))
        // A sample after now isn't part of last night yet.
        XCTAssertTrue(ReadinessLogic.sleepDayHistory(samples: [raw(35.0, "2026-05-01 09:00:00")], asOf: asOf,
                                                     calendar: utc).isEmpty)
    }

    /// The load signals read yesterday — the previous calendar day, never today's partial figure.
    func testCurrentReading_loadSignals_readYesterday() {
        let asOf = u("2026-05-01 08:00:00")
        let steps = [ReadingSample(value: 8000, date: u("2026-04-30 00:00:00")),
                     ReadingSample(value: 500, date: u("2026-05-01 00:00:00"))]         // today, partial
        XCTAssertEqual(ReadinessLogic.currentReading(for: .steps, history: steps, asOf: asOf, calendar: utc)?.value, 8000)
    }

    // MARK: - The state-4 copy

    /// A night signal with readings but NO sleep tracked in its 60-day history is state 4 with the approved copy,
    /// "Needs sleep tracking on Apple Watch and Sleep on in Settings".
    func testUnavailableCopy_nightSignalWithReadingsButNoSleep_needsSleepTracking() {
        let asOf = u("2026-05-01 08:00:00")
        let samples = [raw(50, "2026-04-30 02:00:00"), raw(52, "2026-04-20 03:00:00")]
        for signal in [ReadinessSignal.hrv, .respiratoryRate, .bloodOxygen] {
            let history = ReadinessLogic.nightHistory(samples: samples, asleepSegments: [], asOf: asOf, calendar: utc)
            let needs = ReadinessLogic.needsSleepTracking(signal: signal, samples: samples, asleepSegments: [],
                                                          asOf: asOf, calendar: utc)
            XCTAssertTrue(needs, "\(signal)")
            let display = ReadinessLogic.displayState(
                signal: signal,
                latest: ReadinessLogic.currentReading(for: signal, history: history, asOf: asOf, calendar: utc),
                history: history, asOf: asOf, calendar: utc, needsSleepTracking: needs)
            XCTAssertEqual(display.state, .signalUnavailable, "\(signal)")
            XCTAssertEqual(display.unavailableCopy, "Needs sleep tracking on Apple Watch and Sleep on in Settings",
                           "\(signal)")
        }
    }

    /// Every other state-4 case keeps its current copy: a night signal with no readings, or with sleep tracked (but no
    /// sample while asleep), or with readings only outside the 60 days; and every other signal, even with no sleep.
    func testUnavailableCopy_everyOtherStateFourCase_keepsItsCurrentCopy() {
        let asOf = u("2026-05-01 08:00:00")
        let samples = [raw(50, "2026-04-30 12:00:00")]                            // in the afternoon, awake
        let sleep = [seg("2026-04-30 23:00:00", "2026-05-01 06:00:00")]
        let old = [raw(50, "2026-02-01 02:00:00")]                                // older than the 60 days
        func copy(_ signal: ReadinessSignal, _ samples: [RawSample], _ segments: [SleepSegment]) -> SignalDisplayState {
            let history = ReadinessLogic.nightHistory(samples: samples, asleepSegments: segments, asOf: asOf, calendar: utc)
            return ReadinessLogic.displayState(
                signal: signal, latest: nil, history: history, asOf: asOf, calendar: utc,
                needsSleepTracking: ReadinessLogic.needsSleepTracking(signal: signal, samples: samples,
                                                                      asleepSegments: segments, asOf: asOf, calendar: utc))
        }
        let current = "No data. Needs Apple Watch and this type on in Settings > Health."
        for signal in [ReadinessSignal.hrv, .respiratoryRate, .bloodOxygen] {
            for (raws, segments) in [([RawSample](), [SleepSegment]()), (samples, sleep), (old, [])] {
                let display = copy(signal, raws, segments)
                XCTAssertEqual(display.state, .signalUnavailable, "\(signal)")
                XCTAssertFalse(display.needsSleepTracking, "\(signal)")
                XCTAssertEqual(display.unavailableCopy, current, "\(signal)")
            }
        }
        for signal in [ReadinessSignal.restingHeartRate, .wristTemperature, .activeEnergy] {
            XCTAssertFalse(ReadinessLogic.needsSleepTracking(signal: signal, samples: samples, asleepSegments: [],
                                                             asOf: asOf, calendar: utc), "\(signal)")
            XCTAssertEqual(copy(signal, samples, []).unavailableCopy, current, "\(signal)")
        }
        XCTAssertEqual(copy(.sleep, [], []).unavailableCopy,
                       "No sleep data yet. Track sleep with Apple Watch or bedtime on iPhone.")
        XCTAssertEqual(copy(.steps, [], []).unavailableCopy, "No step data yet.")
        // The flag is kept only in state 4: with a reading, it never shows.
        let withReading = ReadinessLogic.displayState(
            signal: .hrv, latest: ReadingSample(value: 50, date: u("2026-05-01 00:00:00")),
            history: [ReadingSample(value: 50, date: u("2026-05-01 00:00:00"))], asOf: asOf, calendar: utc,
            needsSleepTracking: true)
        XCTAssertFalse(withReading.needsSleepTracking)
    }

    // MARK: - Waiting

    private func state3(_ signal: ReadinessSignal, lastReading: Date) -> SignalDisplayState {
        SignalDisplayState(signal: signal, value: nil, unit: signal.unit, baseline: nil, sampleDays: 20,
                           state: .noReadingLastNight, lastReadingDate: lastReading)
    }

    /// Before noon, with the latest reading from the previous sleep day → waiting; at or after noon → not; in the
    /// calendar's own time zone. Sleep and HRV only: resting heart rate never waits (F3,
    /// `ReadinessNightHeartRateTests.testRestingHeartRate_neverWaits`).
    func testIsWaiting_beforeNoonVersusAfter() {
        let ny = newYork
        let yesterday = ny.startOfDay(for: date("2026-04-30 12:00:00", ny))
        for signal in [ReadinessSignal.sleep, .hrv] {
            let display = state3(signal, lastReading: yesterday)
            XCTAssertTrue(ReadinessLogic.isWaiting(display, asOf: date("2026-05-01 06:00:00", ny), calendar: ny))
            XCTAssertTrue(ReadinessLogic.isWaiting(display, asOf: date("2026-05-01 11:59:00", ny), calendar: ny))
            XCTAssertFalse(ReadinessLogic.isWaiting(display, asOf: date("2026-05-01 12:00:00", ny), calendar: ny))
            XCTAssertFalse(ReadinessLogic.isWaiting(display, asOf: date("2026-05-01 20:00:00", ny), calendar: ny))
        }
        // 11:00 in New York is 15:00 UTC — the local hour decides, not UTC's.
        XCTAssertTrue(ReadinessLogic.isWaiting(state3(.hrv, lastReading: yesterday),
                                               asOf: date("2026-05-01 11:00:00", ny), calendar: ny))
    }

    /// Older data than the previous sleep day → "no reading last night", not waiting; so is a signal outside the
    /// core three, and any signal that has a reading or no history at all.
    func testIsWaiting_previousDayVersusOlderData_andOnlyTheCoreSignalsInState3() {
        let asOf = u("2026-05-01 08:00:00")
        XCTAssertTrue(ReadinessLogic.isWaiting(state3(.hrv, lastReading: u("2026-04-30 00:00:00")), asOf: asOf, calendar: utc))
        XCTAssertFalse(ReadinessLogic.isWaiting(state3(.hrv, lastReading: u("2026-04-29 00:00:00")), asOf: asOf, calendar: utc))
        for signal in [ReadinessSignal.respiratoryRate, .bloodOxygen, .wristTemperature, .steps] {
            XCTAssertFalse(ReadinessLogic.isWaiting(state3(signal, lastReading: u("2026-04-30 00:00:00")),
                                                    asOf: asOf, calendar: utc), "\(signal)")
        }
        let withReading = SignalDisplayState(signal: .hrv, value: 50, unit: "ms", baseline: nil, sampleDays: 3,
                                             state: .valueNoBaseline, lastReadingDate: u("2026-04-30 00:00:00"))
        XCTAssertFalse(ReadinessLogic.isWaiting(withReading, asOf: asOf, calendar: utc))
        let unavailable = SignalDisplayState(signal: .sleep, value: nil, unit: "h", baseline: nil, sampleDays: 0,
                                             state: .signalUnavailable, lastReadingDate: nil)
        XCTAssertFalse(ReadinessLogic.isWaiting(unavailable, asOf: asOf, calendar: utc))
    }

    // MARK: - The arrow tint follows the engine

    private func measured(_ signal: ReadinessSignal, distance: Double) -> SignalDeviation {
        SignalDeviation(signal: signal, status: .measured, value: 1, baseline: 1, spread: 1, delta: 0,
                        percentOfUsual: 100, distance: distance)
    }

    /// A measured deviation with its own reading and usual — for the core signals' "counts" rule.
    private func measured(_ signal: ReadinessSignal, value: Double, usual: Double, distance: Double) -> SignalDeviation {
        SignalDeviation(signal: signal, status: .measured, value: value, baseline: usual, spread: 1, delta: value - usual,
                        percentOfUsual: value / usual * 100, distance: distance)
    }

    /// Every polarity, inside and beyond the 1.0 band. Blood oxygen keeps the band rule both ways. Sleep, HRV and resting
    /// heart rate are tinted the BETTER way beyond the band, as before, but the WORSE way only when that night counts
    /// (HK15 as amended 2026-11-08) — beyond the band alone is grey (here the reading equals its usual, so nothing
    /// counts). Either way and contextual signals are never tinted.
    func testArrowTint_everyPolarity_insideAndBeyondTheBand() {
        // lower is worse, the band rule — blood oxygen
        XCTAssertEqual(ReadinessArrowTint.of(measured(.bloodOxygen, distance: -1.5)), .worse)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.bloodOxygen, distance: 1.5)), .better)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.bloodOxygen, distance: -0.5)), .neutral)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.bloodOxygen, distance: 0.5)), .neutral)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.bloodOxygen, distance: -ReadinessLogic.singleDayDeviationBand)), .neutral)
        // lower is worse, the counts rule — sleep, HRV
        for signal in [ReadinessSignal.sleep, .hrv] {
            XCTAssertEqual(ReadinessArrowTint.of(measured(signal, distance: -1.5)), .neutral, "\(signal): not counting")
            XCTAssertEqual(ReadinessArrowTint.of(measured(signal, distance: 1.5)), .better, "\(signal)")
            XCTAssertEqual(ReadinessArrowTint.of(measured(signal, distance: -0.5)), .neutral, "\(signal)")
            XCTAssertEqual(ReadinessArrowTint.of(measured(signal, distance: 0.5)), .neutral, "\(signal)")
        }
        // higher is worse, the counts rule — resting heart rate
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, distance: 1.5)), .neutral, "not counting")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, distance: -1.5)), .better)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, distance: 0.9)), .neutral)
        // the band's edge is inside it
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, distance: -ReadinessLogic.singleDayDeviationBand)), .neutral)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.sleep, distance: ReadinessLogic.singleDayDeviationBand)), .neutral)
        // either way and contextual — never tinted, however far
        for signal in [ReadinessSignal.respiratoryRate, .wristTemperature, .activeEnergy, .exerciseTime, .steps] {
            XCTAssertEqual(ReadinessArrowTint.of(measured(signal, distance: 3)), .neutral, "\(signal)")
            XCTAssertEqual(ReadinessArrowTint.of(measured(signal, distance: -3)), .neutral, "\(signal)")
        }
    }

    /// Sleep, HRV and resting heart rate turn orange ONLY when the night counts — resting heart rate +5 bpm (not +3),
    /// HRV 20% below (not 18%), sleep 90 minutes under (not 84) — whatever the band says: far beyond it and not counting
    /// is grey, inside it and counting is orange.
    func testArrowTint_coreSignals_worseOnlyWhenTheNightCounts() {
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, value: 58, usual: 55, distance: 1.5)), .neutral,
                       "+3 bpm: a note, not tinted")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, value: 60, usual: 55, distance: 2.5)), .worse,
                       "+5 bpm: Up, tinted")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, value: 60, usual: 55, distance: 0.5)), .worse,
                       "+5 bpm inside the band: still tinted")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, value: 66, usual: 55, distance: 4)), .worse,
                       "+11 bpm: Well up")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.hrv, value: 41, usual: 50, distance: -2)), .neutral, "18% below")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.hrv, value: 40, usual: 50, distance: -0.5)), .worse, "20% below")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.sleep, value: 6.1, usual: 7.5, distance: -3)), .neutral, "84 min")
        XCTAssertEqual(ReadinessArrowTint.of(measured(.sleep, value: 6.0, usual: 7.5, distance: -0.5)), .worse, "90 min")
        // The better way keeps the band rule.
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, value: 50, usual: 55, distance: -2.5)), .better)
        XCTAssertEqual(ReadinessArrowTint.of(measured(.restingHeartRate, value: 50, usual: 55, distance: -0.5)), .neutral)
    }

    /// No measured deviation → neutral, whatever the polarity.
    func testArrowTint_unmeasured_isNeutral() {
        let statuses: [SignalDeviation.Status] = [.noBaseline(sampleDays: 5), .noReading, .unavailable, .noSpread]
        for status in statuses {
            let deviation = SignalDeviation(signal: .sleep, status: status, value: nil, baseline: nil, spread: nil,
                                            delta: nil, percentOfUsual: nil, distance: nil)
            XCTAssertEqual(ReadinessArrowTint.of(deviation), .neutral, "\(status)")
        }
    }

    // MARK: - The refresh guard

    @MainActor
    private final class Probe {
        var runs: [(label: String, asOf: Date)] = []
        var release: CheckedContinuation<Void, Never>?
        var now = Date(timeIntervalSince1970: 0)
    }

    /// A call made while a run is in flight is QUEUED, not dropped: it returns at once, and once the run ends its
    /// work runs ONCE, with the LATER clock — the overnight-suspended refresh can't leave yesterday's `asOf` standing.
    /// Several calls during one run coalesce into that one re-run (the latest call's work), and the gate reopens after.
    func testRefreshGate_aCallDuringARun_isQueued_andRunsOnceAfter_withTheLaterAsOf() async {
        let probe = Probe()
        let evening = Date(timeIntervalSince1970: 1_000_000)
        let morning = evening.addingTimeInterval(10 * 3600)
        probe.now = evening
        let gate = RefreshGate(now: { probe.now })
        let first = Task {
            await gate.run { asOf in
                probe.runs.append(("first", asOf))
                await withCheckedContinuation { probe.release = $0 }
            }
        }
        var spins = 0
        while probe.release == nil && spins < 10_000 { await Task.yield(); spins += 1 }
        guard let release = probe.release else { return XCTFail("the first run never started") }
        XCTAssertTrue(gate.isRunning)

        probe.now = morning                                      // the clock moves on while the first run is suspended
        let second = await gate.run { probe.runs.append(("second", $0)) }
        let third = await gate.run { probe.runs.append(("third", $0)) }
        XCTAssertFalse(second, "a call during a run ran at once")
        XCTAssertFalse(third, "a call during a run ran at once")
        XCTAssertEqual(probe.runs.map(\.label), ["first"], "queued work ran before the run in flight ended")

        release.resume()
        let firstRan = await first.value
        XCTAssertTrue(firstRan)
        XCTAssertEqual(probe.runs.map(\.label), ["first", "third"], "the queued call's work didn't run exactly once")
        XCTAssertEqual(probe.runs.first?.asOf, evening)
        XCTAssertEqual(probe.runs.last?.asOf, morning, "the re-run used the stale clock")
        XCTAssertFalse(gate.isRunning)

        let fourth = await gate.run { probe.runs.append(("fourth", $0)) }
        XCTAssertTrue(fourth)
        XCTAssertEqual(probe.runs.map(\.label), ["first", "third", "fourth"])
    }

    /// Operations the test holds open: each appends its label, then suspends on a continuation the test resumes.
    /// `abandon` fails the test and releases everything — every held operation resumed, and any later one let through
    /// without holding — so a defect ends the test RED instead of hanging it.
    @MainActor
    private final class HeldOperations {
        private(set) var labels: [String] = []
        private var held: [String: CheckedContinuation<Void, Never>] = [:]
        private var released = false

        func operation(_ label: String) -> RefreshGate.Operation {
            { _ in
                self.labels.append(label)
                guard !self.released else { return }
                await withCheckedContinuation { self.held[label] = $0 }
            }
        }

        /// Yields until `label`'s operation is held, a bounded number of times; true once it is.
        func waitUntilHeld(_ label: String) async -> Bool {
            var spins = 0
            while held[label] == nil && spins < 10_000 { await Task.yield(); spins += 1 }
            return held[label] != nil
        }

        func resume(_ label: String) {
            held.removeValue(forKey: label)?.resume()
        }

        func abandon(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTFail(message, file: file, line: line)
            released = true
            let continuations = held.values
            held.removeAll()
            continuations.forEach { $0.resume() }
        }
    }

    /// The gate reports a refresh running from the moment its first operation starts until it has finished every
    /// queued re-run — two of them here, the second queued during the first — and none before or after. What the
    /// Readiness detail screen's toolbar reads (`HealthKitManager.isRefreshing`).
    func testRefreshGate_reportsRunning_fromTheFirstOperationThroughEveryQueuedRerun() async {
        let ops = HeldOperations()
        let gate = RefreshGate()
        // Step 1.
        XCTAssertFalse(gate.isRunning, "step 1: running before any call")

        // Step 2: the first operation starts and is held.
        let first = Task { await gate.run(ops.operation("first")) }
        guard await ops.waitUntilHeld("first") else { return ops.abandon("step 2: the first operation never started") }
        guard gate.isRunning else { return ops.abandon("step 2: not running while the first operation is held") }

        // Step 3: a call during the run is queued.
        let secondRanAtOnce = await gate.run(ops.operation("second"))
        XCTAssertFalse(secondRanAtOnce, "step 3: the second call ran at once")
        XCTAssertEqual(ops.labels, ["first"], "step 3: the second operation started before the first ended")
        guard gate.isRunning else { return ops.abandon("step 3: not running after a call was queued") }

        // Step 4: the first ends; the queued re-run starts and is held.
        ops.resume("first")
        guard await ops.waitUntilHeld("second") else { return ops.abandon("step 4: the queued re-run never started") }
        guard gate.isRunning else { return ops.abandon("step 4: not running during the first queued re-run") }

        // Step 5: a call during that re-run is queued; the second ends; the next re-run starts and is held.
        let thirdRanAtOnce = await gate.run(ops.operation("third"))
        XCTAssertFalse(thirdRanAtOnce, "step 5: the third call ran at once")
        ops.resume("second")
        guard await ops.waitUntilHeld("third") else { return ops.abandon("step 5: the second queued re-run never started") }
        guard gate.isRunning else { return ops.abandon("step 5: not running during the second queued re-run") }

        // Step 6: the last re-run ends; nothing is left, so the gate reports none running.
        ops.resume("third")
        let firstRan = await first.value
        XCTAssertTrue(firstRan, "step 6: the first call didn't run to the end")
        XCTAssertFalse(gate.isRunning, "step 6: still running after every queued re-run ended")
        XCTAssertEqual(ops.labels, ["first", "second", "third"], "step 6: the operations' order")
    }

    /// The gate's running state is observable: a change to it reaches an observer, so a view reading it — the detail
    /// screen's toolbar, through `HealthKitManager.isRefreshing` — updates by itself.
    func testRefreshGate_runningState_isObservable() async {
        let gate = RefreshGate()
        let changed = expectation(description: "a change to isRunning reached the observer")
        withObservationTracking { _ = gate.isRunning } onChange: { changed.fulfill() }
        await gate.run { _ in }
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertFalse(gate.isRunning)
    }

    // MARK: - The fixture ((hj))

    #if DEBUG && targetEnvironment(simulator)
    /// The readiness fixture's (green variant's) deviations come out of the logic, so its arrows are real: sleep and resting heart
    /// rate beyond the band (better), HRV and blood oxygen within it, respiratory rate either way — all neutral —
    /// and wrist temperature the one "no reading".
    func testReadinessFixture_deviationsComeFromTheLogic() throws {
        let asOf = u("2026-05-01 08:00:00")
        let fixture = UITestSeed.readinessFixture(asOf: asOf, calendar: utc, variant: .green)
        XCTAssertEqual(fixture.signals.map(\.signal), ReadinessSignal.allCases)
        XCTAssertEqual(fixture.deviations.map(\.signal), ReadinessSignal.allCases)
        func dev(_ s: ReadinessSignal) throws -> SignalDeviation { try XCTUnwrap(fixture.deviations.first { $0.signal == s }) }
        func show(_ s: ReadinessSignal) throws -> SignalDisplayState { try XCTUnwrap(fixture.signals.first { $0.signal == s }) }

        for signal in ReadinessSignal.allCases where signal != .wristTemperature {
            XCTAssertEqual(try show(signal).state, .valueWithBaseline, "\(signal)")
            XCTAssertEqual(try dev(signal).status, .measured, "\(signal)")
        }
        XCTAssertEqual(try show(.wristTemperature).state, .noReadingLastNight)
        XCTAssertEqual(try dev(.wristTemperature).status, .noReading)

        XCTAssertEqual(try XCTUnwrap(show(.sleep).baseline), 6.9, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(show(.hrv).baseline), 58, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(show(.restingHeartRate).baseline), 56, accuracy: 0.0001)

        XCTAssertEqual(try ReadinessArrowTint.of(dev(.sleep)), .better)
        XCTAssertEqual(try ReadinessArrowTint.of(dev(.restingHeartRate)), .better)
        XCTAssertEqual(try ReadinessArrowTint.of(dev(.hrv)), .neutral)
        XCTAssertEqual(try ReadinessArrowTint.of(dev(.bloodOxygen)), .neutral)
        XCTAssertEqual(try ReadinessArrowTint.of(dev(.respiratoryRate)), .neutral)
    }
    #endif
}
