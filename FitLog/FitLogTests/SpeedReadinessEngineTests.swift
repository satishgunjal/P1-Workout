import XCTest
@testable import FitLog

/// The readiness engine: one refresh's calculation, off the main thread, with the figures of the step-by-step logic.
/// Invented figures, a fixed clock (`asOf`, 08:00) and a fixed calendar (UTC); no HealthKit.
///
/// PLANTS: `@concurrent` taken away from `ReadinessEngine.results` → `testResults_runOnceOffTheMainThread` RED; a signal
/// given another signal's samples or history, a signal left out, or strain or trends built from the wrong histories →
/// `testResults_everySignal_equalTheStepByStepLogic` RED; the needs-sleep-tracking flag dropped →
/// `testResults_samplesButNoSleep_nightSignalsNeedSleepTracking` RED.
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
            asleepSegments: asleepSegments,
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
        let spans = await ReadinessEngine.heartRateReadSpans(asleepSegments: segments, asOf: asOf, calendar: calendar)
        XCTAssertEqual(spans, ReadinessNightHeartRate.readIntervals(asleepSegments: segments, asOf: asOf,
                                                                    calendar: calendar))
        XCTAssertEqual(spans.count, nights.count)
        let noSleep = await ReadinessEngine.heartRateReadSpans(asleepSegments: [], asOf: asOf, calendar: calendar)
        XCTAssertTrue(noSleep.isEmpty)
    }
}
