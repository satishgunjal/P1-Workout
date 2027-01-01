import XCTest
@testable import FitLog

/// The readiness engine: one refresh's calculation, off the main thread, with the figures of the step-by-step logic.
/// Invented figures, a fixed clock (`asOf`, 08:00) and a fixed calendar (UTC); no HealthKit.
///
/// PLANTS: `@concurrent` taken away from `ReadinessEngine.results` → `testResults_runOnceOffTheMainThread` RED; a signal
/// given another signal's samples or history, a signal left out, or strain or trends built from the wrong histories →
/// `testResults_everySignal_equalTheStepByStepLogic` RED; the needs-sleep-tracking flag dropped →
/// `testResults_samplesButNoSleep_nightSignalsNeedSleepTracking` RED; a night given another day's asleep stretches, a
/// night's samples cut one too early or one too late, or samples not put in date order →
/// `testNights_awkwardNights_equalTheLogicAndTheHandFigures` RED (its figures worked out by hand: the logic functions share
/// the engine's helpers, so they would move with it); a heart-rate read span that starts late, ends early, is missing or
/// is split at an awake gap → `testNights_heartRateReadSpans_equalReadIntervalsAndTheHandSpans` RED; `results` not taking
/// last night's figures from the nights it is given → `testResults_awkwardNights_lastNightsValues` RED.
@MainActor
final class SpeedReadinessEngineTests: XCTestCase {

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// 2026-05-01 08:00 UTC.
    private var asOf: Date { calendar.date(from: DateComponents(year: 2026, month: 5, day: 1, hour: 8))! }

    // MARK: - The input

    /// Last night (0) and the 30 nights before it.
    private let nights = 0...30

    /// The start of the day `back` days before `asOf`'s.
    private func day(_ back: Int) -> Date {
        calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: asOf))!
    }

    /// `hours` after the start of that day — negative for the evening before it. UTC has no daylight saving.
    private func at(_ back: Int, _ hours: Double) -> Date { day(back).addingTimeInterval(hours * 3600) }

    /// `usual`, a step above it and a step below it, in turn.
    private func around(_ usual: Double, step: Double, _ back: Int) -> Double { usual + [0, step, -step][back % 3] }

    /// The last seven nights' own values (last night first), and the nights before them around the usual.
    private func shifted(_ recent: [Double], usual: Double, step: Double, _ back: Int) -> Double {
        back < recent.count ? recent[back] : around(usual, step: step, back)
    }

    /// Asleep 23:00–03:00 and again from 03:30: 6 h 15 min last night, around 7 h before.
    private func sleepSegments() -> [SleepSegment] {
        nights.flatMap { back -> [SleepSegment] in
            let hours = back == 0 ? 6.25 : around(7, step: 0.25, back)
            return [SleepSegment(start: at(back, -1), end: at(back, 3)),
                    SleepSegment(start: at(back, 3.5), end: at(back, 3.5 + hours - 4))]
        }
    }

    /// A night signal's raw samples: two while asleep whose mean is the night's value, and one the evening before, awake
    /// (20:00), that counts for no night.
    private func nightSamples(offset: Double, _ value: (Int) -> Double) -> [RawSample] {
        nights.flatMap { back -> [RawSample] in
            let night = value(back)
            return [RawSample(value: night + 5 * offset, date: at(back, -4)),
                    RawSample(value: night - offset, date: at(back, 0.5)),
                    RawSample(value: night + offset, date: at(back, 4.5))]
        }
    }

    /// Heart rate: six readings 5 minutes apart from 01:00 at the night's value — its calm half hour — and six from
    /// 04:00, 12 bpm higher.
    private func heartRateSamples(_ value: (Int) -> Double) -> [RawSample] {
        nights.flatMap { back -> [RawSample] in
            let calm = sixReadings(of: value(back), from: at(back, 1))
            return calm + sixReadings(of: value(back) + 12, from: at(back, 4))
        }
    }

    private func sixReadings(of value: Double, from start: Date) -> [RawSample] {
        (0..<6).map { RawSample(value: value, date: start.addingTimeInterval(Double($0) * 300)) }
    }

    /// A load signal's daily values: today's partial figure (never the current reading), yesterday's, and the days before
    /// around the usual.
    private func dailyValues(today: Double, yesterday: Double, usual: Double, step: Double) -> [ReadingSample] {
        nights.map { back -> ReadingSample in
            switch back {
            case 0:  return ReadingSample(value: today, date: day(0))
            case 1:  return ReadingSample(value: yesterday, date: day(1))
            default: return ReadingSample(value: around(usual, step: step, back), date: day(back))
            }
        }
    }

    /// One refresh's reads, all nine signals with a reading and a baseline, no two signals' figures alike. The last seven
    /// nights of resting heart rate, respiratory rate and wrist temperature are up, and of HRV down.
    private func makeReads(asleepSegments: [SleepSegment]) -> ReadinessReads {
        ReadinessReads(
            nights: ReadinessNights(asleepSegments: asleepSegments, asOf: asOf, calendar: calendar),
            hrv: nightSamples(offset: 1) { self.shifted([63, 64, 65, 64, 63, 64, 65], usual: 72, step: 2, $0) },
            respiratoryRate: nightSamples(offset: 0.25) {
                self.shifted([16.5, 16.25, 16, 16.25, 16.5, 16, 16.25], usual: 14, step: 0.25, $0)
            },
            bloodOxygen: nightSamples(offset: 0.5) { $0 == 0 ? 95.25 : self.around(97, step: 0.5, $0) },
            // One sample per night at 22:30, before the first asleep segment: it counts by sleep day, not while asleep.
            wristTemperature: nights.map {
                RawSample(value: shifted([35.5, 35.25, 35.5, 35.25, 35, 35.25, 35.5], usual: 34.5, step: 0.25, $0),
                          date: at($0, -1.5))
            },
            heartRate: heartRateSamples {
                self.shifted([60, 59.5, 59, 58.5, 58, 57.5, 57], usual: 52, step: 1, $0)
            },
            activeEnergy: dailyValues(today: 130, yesterday: 620, usual: 500, step: 20),
            exerciseTime: dailyValues(today: 4, yesterday: 29, usual: 24, step: 2),
            steps: dailyValues(today: 900, yesterday: 9100, usual: 8000, step: 400)
        )
    }

    // MARK: - Off the main thread

    /// Notes each call, and whether it came on the main thread. Thread-safe.
    private final class CallRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [Bool] = []

        func note() {
            lock.lock(); defer { lock.unlock() }
            calls.append(Thread.isMainThread)
        }

        /// One entry per call: true where it came on the main thread.
        var onMainThread: [Bool] {
            lock.lock(); defer { lock.unlock() }
            return calls
        }
    }

    /// Whether this test runs on the main thread — asked from a synchronous function (`Thread.isMainThread` isn't
    /// available in an async one).
    private func isOnMainThread() -> Bool { Thread.isMainThread }

    /// Asked from the main actor, the calculation runs once, and not on the main thread.
    func testResults_runOnceOffTheMainThread() async {
        let recorder = CallRecorder()
        let onMain = isOnMainThread()
        XCTAssertTrue(onMain, "the test itself must start on the main thread, or it proves nothing")
        let results = await ReadinessEngine.results(from: makeReads(asleepSegments: sleepSegments()), asOf: asOf,
                                                    calendar: calendar, onCalculate: { recorder.note() })
        XCTAssertEqual(results.signals.count, ReadinessSignal.allCases.count)
        XCTAssertEqual(recorder.onMainThread, [false], "called once, off the main thread")
    }

    // MARK: - The same figures

    /// One signal's display state and deviation from its history, step by step from the logic.
    private func stepByStep(_ signal: ReadinessSignal, _ history: [ReadingSample],
                            needsSleepTracking: Bool = false) -> (state: SignalDisplayState, deviation: SignalDeviation) {
        let latest = ReadinessLogic.currentReading(for: signal, history: history, asOf: asOf, calendar: calendar)
        let state = ReadinessLogic.displayState(signal: signal, latest: latest, history: history, asOf: asOf,
                                                calendar: calendar, needsSleepTracking: needsSleepTracking)
        return (state, ReadinessLogic.deviation(from: state, history: history, asOf: asOf, calendar: calendar))
    }

    /// Every signal's state and deviation, strain and the trends equal the step-by-step logic's, each signal from its own
    /// samples — and each current value and usual is the one worked out by hand from the input.
    func testResults_everySignal_equalTheStepByStepLogic() async throws {
        let segments = sleepSegments()
        let reads = makeReads(asleepSegments: segments)
        let results = await ReadinessEngine.results(from: reads, asOf: asOf, calendar: calendar)

        // Each signal's history, from its OWN samples.
        let sleep = ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: calendar)
        let hrv = ReadinessLogic.nightHistory(samples: reads.hrv, asleepSegments: segments, asOf: asOf, calendar: calendar)
        let resting = ReadinessNightHeartRate.history(samples: reads.heartRate, asleepSegments: segments, asOf: asOf,
                                                      calendar: calendar)
        let respiratory = ReadinessLogic.nightHistory(samples: reads.respiratoryRate, asleepSegments: segments, asOf: asOf,
                                                      calendar: calendar)
        let wrist = ReadinessLogic.sleepDayHistory(samples: reads.wristTemperature, asOf: asOf, calendar: calendar)
        let oxygen = ReadinessLogic.nightHistory(samples: reads.bloodOxygen, asleepSegments: segments, asOf: asOf,
                                                 calendar: calendar)
        let expected: [ReadinessSignal: (state: SignalDisplayState, deviation: SignalDeviation)] = [
            .sleep: stepByStep(.sleep, sleep),
            .hrv: stepByStep(.hrv, hrv),
            .restingHeartRate: stepByStep(.restingHeartRate, resting),
            .respiratoryRate: stepByStep(.respiratoryRate, respiratory),
            .wristTemperature: stepByStep(.wristTemperature, wrist),
            .activeEnergy: stepByStep(.activeEnergy, reads.activeEnergy),
            .exerciseTime: stepByStep(.exerciseTime, reads.exerciseTime),
            .bloodOxygen: stepByStep(.bloodOxygen, oxygen),
            .steps: stepByStep(.steps, reads.steps)
        ]
        // By hand: last night's (or yesterday's) figure, and the middle of the 31 values.
        let byHand: [ReadinessSignal: (value: Double, usual: Double)] = [
            .sleep: (6.25, 7),
            .hrv: (63, 72),
            .restingHeartRate: (60, 52),
            .respiratoryRate: (16.5, 14),
            .wristTemperature: (35.5, 34.5),
            .activeEnergy: (620, 500),
            .exerciseTime: (29, 24),
            .bloodOxygen: (95.25, 97),
            .steps: (9100, 8000)
        ]

        guard results.signals.map(\.signal) == ReadinessSignal.allCases,
              results.deviations.map(\.signal) == ReadinessSignal.allCases else {
            return XCTFail("not one state and one deviation per signal, in order: \(results.signals.map(\.signal)), "
                           + "\(results.deviations.map(\.signal))")
        }
        for (index, signal) in ReadinessSignal.allCases.enumerated() {
            let state = results.signals[index]
            let deviation = results.deviations[index]
            let logic = try XCTUnwrap(expected[signal], "\(signal)")
            let hand = try XCTUnwrap(byHand[signal], "\(signal)")
            XCTAssertEqual(state, logic.state, "\(signal): display state")
            XCTAssertEqual(deviation, logic.deviation, "\(signal): deviation")
            // The input is meaningful, and the figures are the input's.
            XCTAssertEqual(state.state, .valueWithBaseline, "\(signal)")
            XCTAssertEqual(deviation.status, .measured, "\(signal)")
            XCTAssertEqual(try XCTUnwrap(state.value, "\(signal)"), hand.value, accuracy: 1e-9, "\(signal): value")
            XCTAssertEqual(try XCTUnwrap(state.baseline, "\(signal)"), hand.usual, accuracy: 1e-9, "\(signal): usual")
        }

        let strainHistories: [ReadinessSignal: [ReadingSample]] = [
            .restingHeartRate: resting, .hrv: hrv, .respiratoryRate: respiratory, .wristTemperature: wrist
        ]
        XCTAssertEqual(results.strain, ReadinessLogic.strain(histories: strainHistories, asOf: asOf, calendar: calendar))
        XCTAssertEqual(results.strain.counted.map(\.signal),
                       [.restingHeartRate, .hrv, .respiratoryRate, .wristTemperature])
        XCTAssertEqual(results.strain.offSignals.count, 4, "every strain signal is shifted far enough to be off")
        XCTAssertTrue(results.strain.isStrain)

        XCTAssertEqual(results.trends, ReadinessRubric.trends(hrv: hrv, restingHeartRate: resting, asOf: asOf,
                                                              calendar: calendar))
        XCTAssertNotNil(results.trends.hrvWeek)
        XCTAssertNotNil(results.trends.restingHeartRateRise)
    }

    /// The same samples with no sleep tracked: the night signals say they need sleep tracking; sleep and resting heart
    /// rate are unavailable with their own copy; wrist temperature and the load signals keep their values.
    func testResults_samplesButNoSleep_nightSignalsNeedSleepTracking() async throws {
        let results = await ReadinessEngine.results(from: makeReads(asleepSegments: []), asOf: asOf, calendar: calendar)
        func state(_ signal: ReadinessSignal) throws -> SignalDisplayState {
            try XCTUnwrap(results.signals.first { $0.signal == signal }, "\(signal)")
        }

        for signal in [ReadinessSignal.hrv, .respiratoryRate, .bloodOxygen] {
            let display = try state(signal)
            XCTAssertEqual(display.state, .signalUnavailable, "\(signal)")
            XCTAssertTrue(display.needsSleepTracking, "\(signal)")
            XCTAssertEqual(display.unavailableCopy, ReadinessSignal.needsSleepTrackingCopy, "\(signal)")
        }
        for signal in [ReadinessSignal.sleep, .restingHeartRate] {
            let display = try state(signal)
            XCTAssertEqual(display.state, .signalUnavailable, "\(signal)")
            XCTAssertFalse(display.needsSleepTracking, "\(signal)")
        }
        let stillRead: [(signal: ReadinessSignal, value: Double)] = [
            (.wristTemperature, 35.5), (.activeEnergy, 620), (.exerciseTime, 29), (.steps, 9100)
        ]
        for (signal, value) in stillRead {
            let display = try state(signal)
            XCTAssertEqual(display.state, .valueWithBaseline, "\(signal)")
            XCTAssertEqual(try XCTUnwrap(display.value, "\(signal)"), value, accuracy: 1e-9, "\(signal)")
        }
    }

    // MARK: - The heart-rate read spans

    /// The spans the heart-rate read is bounded to are `readIntervals`' — one per night here — and none without sleep.
    func testHeartRateReadSpans_equalReadIntervals() async {
        let segments = sleepSegments()
        let spans = await ReadinessEngine.nights(asleepSegments: segments, asOf: asOf, calendar: calendar)
            .heartRateReadSpans
        XCTAssertEqual(spans, ReadinessNightHeartRate.readIntervals(asleepSegments: segments, asOf: asOf,
                                                                    calendar: calendar))
        XCTAssertEqual(spans.count, nights.count)
        let noSleep = await ReadinessEngine.nights(asleepSegments: [], asOf: asOf, calendar: calendar)
            .heartRateReadSpans
        XCTAssertTrue(noSleep.isEmpty)
    }

    // MARK: - Shared nights, the same night figures (P3)

    /// A fixed order that is neither sorted nor reversed: the second of every three backwards, then the first of every
    /// three, then the third.
    private func mixed<Element>(_ items: [Element]) -> [Element] {
        func pile(_ remainder: Int) -> [Element] {
            items.indices.filter { $0 % 3 == remainder }.map { items[$0] }
        }
        return Array(pile(1).reversed()) + pile(0) + pile(2)
    }

    private func asleep(_ back: Int, _ from: Double, _ to: Double) -> SleepSegment {
        SleepSegment(start: at(back, from), end: at(back, to))
    }

    /// The awkward nights' asleep segments. Nights 6 to 59 back, 6 included, hold no sleep.
    private func awkwardSegments() -> [SleepSegment] {
        let segments: [SleepSegment] = [
            asleep(61, -1, 6),                                                  // one day too old
            asleep(60, -1, 6),                                                  // the oldest history day
            asleep(5, -1, 6),                                                   // a night with no sample
            asleep(4, 17, 19),                                                  // a nap across 6 PM: an hour each side
            asleep(3, -0.5, 5.5),
            asleep(2, 0.5, 6.5),
            asleep(1, -2, 2), asleep(1, 1, 5), asleep(1, 1.5, 1.75),            // two sources, and one inside both
            asleep(1, 5.5, 7),                                                  // after an awake half hour
            asleep(0, -1, 9)                                                    // cut short at 08:00 by `asOf`
        ]
        return mixed(segments)
    }

    /// A night signal's samples over the awkward nights: HRV's figures, each put through `convert`.
    private func awkwardNightSamples(_ convert: (Double) -> Double) -> [RawSample] {
        let samples: [(back: Int, hours: Double, hrv: Double)] = [
            (61, 1, 99),                                                        // too old
            (60, 1, 44),
            (6, 3, 90),                                                         // no sleep that night
            (4, 17.5, 70),
            (4, 18, 80),                                                        // exactly at 6 PM: night 3's
            (3, 4, 62),
            (2, 3, 45),
            (1, -2, 40),                                                        // exactly at a stretch's start
            (1, 1.5, 50),
            (1, 5, 500),                                                        // exactly at its end
            (1, 5.25, 500),                                                     // awake
            (1, 5.5, 60),                                                       // exactly at the next one's start
            (1, 7, 500),                                                        // exactly at its end
            (0, -1, 50),                                                        // exactly at the start
            (0, 7.5, 60),
            (0, 8, 200)                                                         // exactly at the cut end
        ]
        return mixed(samples.map { RawSample(value: convert($0.hrv), date: at($0.back, $0.hours)) })
    }

    private func fiveReadings(of value: Double, from start: Date) -> [RawSample] {
        Array(sixReadings(of: value, from: start).prefix(5))
    }

    /// Heart rate over the awkward nights. Two windows hold exactly five readings, so a night that loses its first
    /// (night 1) or its last (night 2) loses the window.
    private func awkwardHeartRate() -> [RawSample] {
        var samples: [RawSample] = []
        samples += sixReadings(of: 35, from: at(61, 1))                         // too old
        samples += sixReadings(of: 55, from: at(60, 1))
        samples += sixReadings(of: 40, from: at(6, 3))                          // no sleep that night
        samples += sixReadings(of: 60, from: at(2, 3))
        samples += sixReadings(of: 48, from: at(2, 6)).prefix(4)                // 06:00 to 06:15, and 06:29
        samples.append(RawSample(value: 48, date: at(2, 6).addingTimeInterval(29 * 60)))
        samples.append(RawSample(value: 30, date: at(2, 6.5)))                  // exactly at the end
        samples += fiveReadings(of: 50, from: at(1, -2))                        // from exactly the start
        samples += sixReadings(of: 60, from: at(1, -1))
        samples += fiveReadings(of: 30, from: at(1, 5).addingTimeInterval(300)) // 05:05 to 05:25, awake
        samples += fiveReadings(of: 52, from: at(0, 7.5))
        samples += fiveReadings(of: 30, from: at(0, 8))                         // from exactly the cut end
        return mixed(samples)
    }

    /// Hand-made history points, oldest first, each dated at its waking day.
    private func points(_ figures: [(back: Int, value: Double)]) -> [ReadingSample] {
        figures.map { ReadingSample(value: $0.value, date: day($0.back)) }
    }

    /// How many days before `asOf`'s a date lies — a failure's name for the day.
    private func back(_ date: Date) -> Int {
        calendar.dateComponents([.day], from: date, to: day(0)).day ?? -1
    }

    /// The same days in the same order, and each day's value to within 1e-9.
    private func assertSame(_ history: [ReadingSample], _ expected: [ReadingSample], _ what: String,
                            line: UInt = #line) {
        guard history.map(\.date) == expected.map(\.date) else {
            return XCTFail("\(what): nights back \(history.map { back($0.date) }), expected "
                           + "\(expected.map { back($0.date) })", line: line)
        }
        for (point, other) in zip(history, expected) {
            XCTAssertEqual(point.value, other.value, accuracy: 1e-9, "\(what), night \(back(point.date)) back", line: line)
        }
    }

    /// One signal's history against the hand-made one, the logic's own, and the single-day function on every history
    /// sleep day (nil where the history has no point).
    private func check(_ signal: ReadinessSignal, _ history: [ReadingSample], hand: [ReadingSample],
                       logic: [ReadingSample], line: UInt = #line, singleDay: (Date) -> Double?) {
        assertSame(history, hand, "\(signal) against the hand figures", line: line)
        assertSame(history, logic, "\(signal) against the logic alone", line: line)
        for sleepDay in ReadinessLogic.historySleepDays(asOf: asOf, calendar: calendar) {
            let point = history.first { $0.date == sleepDay }?.value
            let single = singleDay(sleepDay)
            if let point, let single {
                XCTAssertEqual(point, single, accuracy: 1e-9, "\(signal), night \(back(sleepDay)) back, on its own",
                               line: line)
            } else {
                XCTAssertTrue(point == nil && single == nil,
                              "\(signal), night \(back(sleepDay)) back: \(String(describing: point)) in the history, "
                              + "\(String(describing: single)) on its own", line: line)
            }
        }
    }

    /// Nights with a sample exactly at a stretch's start and end, two overlapping sources, an awake gap, a nap across the
    /// 6 PM boundary, a night cut short by `asOf`, one with no sample, samples with no sleep, and both sides of the history's
    /// oldest day: every night history holds the figures worked out by hand, the logic's own and the single-day functions'.
    func testNights_awkwardNights_equalTheLogicAndTheHandFigures() async {
        let segments = awkwardSegments()
        let hrv = awkwardNightSamples { $0 }
        let respiratory = awkwardNightSamples { $0 / 4 }
        let oxygen = awkwardNightSamples { $0 / 10 + 90 }
        let heartRate = awkwardHeartRate()
        let nights = await ReadinessEngine.nights(asleepSegments: segments, asOf: asOf, calendar: calendar)

        check(.sleep, nights.sleepHistory(),
              hand: points([(60, 7), (5, 7), (4, 1), (3, 7), (2, 6), (1, 8.5), (0, 9)]),
              logic: ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: calendar)) {
            ReadinessLogic.sleepDayAsleepHours(segments, day: $0, asOf: asOf, calendar: calendar)
        }
        check(.hrv, nights.meanHistory(of: hrv),
              hand: points([(60, 44), (4, 70), (3, 71), (2, 45), (1, 50), (0, 55)]),
              logic: ReadinessLogic.nightHistory(samples: hrv, asleepSegments: segments, asOf: asOf, calendar: calendar)) {
            ReadinessLogic.nightValue(samples: hrv, asleepSegments: segments, day: $0, asOf: asOf, calendar: calendar)
        }
        check(.respiratoryRate, nights.meanHistory(of: respiratory),
              hand: points([(60, 11), (4, 17.5), (3, 17.75), (2, 11.25), (1, 12.5), (0, 13.75)]),
              logic: ReadinessLogic.nightHistory(samples: respiratory, asleepSegments: segments, asOf: asOf,
                                                 calendar: calendar)) {
            ReadinessLogic.nightValue(samples: respiratory, asleepSegments: segments, day: $0, asOf: asOf,
                                      calendar: calendar)
        }
        check(.bloodOxygen, nights.meanHistory(of: oxygen),
              hand: points([(60, 94.4), (4, 97), (3, 97.1), (2, 94.5), (1, 95), (0, 95.5)]),
              logic: ReadinessLogic.nightHistory(samples: oxygen, asleepSegments: segments, asOf: asOf,
                                                 calendar: calendar)) {
            ReadinessLogic.nightValue(samples: oxygen, asleepSegments: segments, day: $0, asOf: asOf, calendar: calendar)
        }
        check(.restingHeartRate, nights.restingHeartRateHistory(of: heartRate),
              hand: points([(60, 55), (2, 48), (1, 50), (0, 52)]),
              logic: ReadinessNightHeartRate.history(samples: heartRate, asleepSegments: segments, asOf: asOf,
                                                     calendar: calendar)) {
            ReadinessNightHeartRate.nightValue(samples: heartRate, asleepSegments: segments, day: $0, asOf: asOf,
                                               calendar: calendar)
        }
    }

    /// The same nights' read spans: `readIntervals`', and the ones worked out by hand — one per night with sleep, awake
    /// gaps inside, cut at 6 PM and at `asOf`.
    func testNights_heartRateReadSpans_equalReadIntervalsAndTheHandSpans() async {
        let segments = awkwardSegments()
        let spans = await ReadinessEngine.nights(asleepSegments: segments, asOf: asOf, calendar: calendar)
            .heartRateReadSpans
        XCTAssertEqual(spans, ReadinessNightHeartRate.readIntervals(asleepSegments: segments, asOf: asOf,
                                                                    calendar: calendar))
        let hand: [DateInterval] = [
            DateInterval(start: at(60, -1), end: at(60, 6)),
            DateInterval(start: at(5, -1), end: at(5, 6)),
            DateInterval(start: at(4, 17), end: at(4, 18)),
            DateInterval(start: at(3, -6), end: at(3, 5.5)),
            DateInterval(start: at(2, 0.5), end: at(2, 6.5)),
            DateInterval(start: at(1, -2), end: at(1, 7)),
            DateInterval(start: at(0, -1), end: at(0, 8))
        ]
        XCTAssertEqual(spans, hand)
    }

    /// The same input through the whole calculation: last night's five figures are night 0's.
    func testResults_awkwardNights_lastNightsValues() async throws {
        let nights = await ReadinessEngine.nights(asleepSegments: awkwardSegments(), asOf: asOf, calendar: calendar)
        let reads = ReadinessReads(
            nights: nights,
            hrv: awkwardNightSamples { $0 },
            respiratoryRate: awkwardNightSamples { $0 / 4 },
            bloodOxygen: awkwardNightSamples { $0 / 10 + 90 },
            wristTemperature: [],
            heartRate: awkwardHeartRate(),
            activeEnergy: [], exerciseTime: [], steps: []
        )
        let results = await ReadinessEngine.results(from: reads, asOf: asOf, calendar: calendar)
        let lastNight: [(signal: ReadinessSignal, value: Double)] = [
            (.sleep, 9), (.hrv, 55), (.restingHeartRate, 52), (.respiratoryRate, 13.75), (.bloodOxygen, 95.5)
        ]
        for (signal, value) in lastNight {
            let display = try XCTUnwrap(results.signals.first { $0.signal == signal }, "\(signal)")
            XCTAssertEqual(try XCTUnwrap(display.value, "\(signal)"), value, accuracy: 1e-9, "\(signal)")
        }
    }
}
