import XCTest
@testable import FitLog

/// Pure readiness LOGIC layer (`ReadinessLogic` + value types in `Readiness.swift`).
/// No HealthKit, no SwiftData — these exercise the median baseline, the 60d/14-day
/// floor, the four missing-data states (incl. the nil-vs-zero rule), and the
/// midnight-aware "last night" sleep-session selection with injected samples.
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class ReadinessLogicTests: XCTestCase {

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private func d(_ s: String) -> Date { fmt.date(from: s)! }

    /// asOf reference: 2026-05-01 08:00 UTC.
    private var asOf: Date { d("2026-05-01 08:00:00") }

    private func daysBefore(_ n: Int, at hour: String = "09:00:00") -> Date {
        cal.date(byAdding: .day, value: -n, to: cal.startOfDay(for: asOf))!
            .addingTimeInterval(timeOffset(hour))
    }

    private func timeOffset(_ hhmmss: String) -> TimeInterval {
        let parts = hhmmss.split(separator: ":").map { Double($0) ?? 0 }
        return parts[0] * 3600 + parts[1] * 60 + (parts.count > 2 ? parts[2] : 0)
    }

    // MARK: - median

    func testMedian_oddCount() {
        XCTAssertEqual(ReadinessLogic.median([30, 10, 20]), 20)
    }

    func testMedian_evenCount() {
        XCTAssertEqual(ReadinessLogic.median([10, 20, 30, 40]), 25)
    }

    func testMedian_empty_isNil() {
        XCTAssertNil(ReadinessLogic.median([]))
    }

    func testMedian_single() {
        XCTAssertEqual(ReadinessLogic.median([42]), 42)
    }

    // MARK: - baseline floor (14-day minimum)

    /// 13 distinct days of data → under the floor → no baseline (but value still usable elsewhere).
    func testBaseline_thirteenDays_noBaseline() {
        let history = (1...13).map { ReadingSample(value: 50, date: daysBefore($0)) }
        let result = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: cal)
        XCTAssertNil(result.baseline)
        XCTAssertEqual(result.sampleDays, 13)
    }

    /// 14 distinct days → floor met → baseline appears.
    func testBaseline_fourteenDays_baselineAppears() {
        let history = (1...14).map { ReadingSample(value: 50, date: daysBefore($0)) }
        let result = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(result.baseline, 50)
        XCTAssertEqual(result.sampleDays, 14)
    }

    /// Median over exactly 15 distinct-day values, all counted (nothing dropped silently).
    func testBaseline_medianOverAllInWindow() {
        // values 1...15 on 15 distinct days → median = 8.
        let history = (1...15).map { ReadingSample(value: Double($0), date: daysBefore($0)) }
        let result = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(result.sampleDays, 15)
        XCTAssertEqual(result.baseline, 8)
    }

    /// Samples older than the 60-day window are excluded from the baseline entirely.
    func testBaseline_excludesSamplesOutsideWindow() {
        var history = (1...20).map { ReadingSample(value: 50, date: daysBefore($0)) } // in window
        history.append(ReadingSample(value: 9999, date: daysBefore(75))) // > 60d → excluded
        let result = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(result.sampleDays, 20)
        XCTAssertEqual(result.baseline, 50) // 9999 not pulled in
    }

    // MARK: - four states

    /// State 1: value + ≥14 days of history → valueWithBaseline, baseline surfaced.
    func testState1_valueWithBaseline() {
        let history = (1...14).map { ReadingSample(value: 60, date: daysBefore($0)) }
        let latest = ReadingSample(value: 62, date: cal.startOfDay(for: asOf))
        let s = ReadinessLogic.displayState(signal: .restingHeartRate, latest: latest, history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(s.state, .valueWithBaseline)
        XCTAssertEqual(s.value, 62)
        XCTAssertEqual(s.baseline, 60)
        XCTAssertEqual(s.sampleDays, 14)
    }

    /// State 2: value present but < 14 days → valueNoBaseline, baseline nil.
    func testState2_valueNoBaselineYet() {
        let history = (1...5).map { ReadingSample(value: 60, date: daysBefore($0)) }
        let latest = ReadingSample(value: 62, date: cal.startOfDay(for: asOf))
        let s = ReadinessLogic.displayState(signal: .hrv, latest: latest, history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(s.state, .valueNoBaseline)
        XCTAssertEqual(s.value, 62)
        XCTAssertNil(s.baseline)
        XCTAssertEqual(s.sampleDays, 5)
    }

    /// State 3: no reading in the window, but history exists → noReadingLastNight.
    func testState3_noReadingLastNight() {
        let history = (1...14).map { ReadingSample(value: 60, date: daysBefore($0)) }
        let s = ReadinessLogic.displayState(signal: .hrv, latest: nil, history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(s.state, .noReadingLastNight)
        XCTAssertNil(s.value)
        XCTAssertNil(s.baseline)
        // Still reports the most recent history date so the UI can say "last: …".
        XCTAssertEqual(s.lastReadingDate, daysBefore(1))
    }

    /// State 4: no reading and NO history at all → signalUnavailable.
    func testState4_signalUnavailable() {
        let s = ReadinessLogic.displayState(signal: .bloodOxygen, latest: nil, history: [], asOf: asOf, calendar: cal)
        XCTAssertEqual(s.state, .signalUnavailable)
        XCTAssertNil(s.value)
        XCTAssertNil(s.baseline)
        XCTAssertNil(s.lastReadingDate)
        XCTAssertEqual(s.sampleDays, 0)
    }

    /// nil-vs-zero: a reading of 0 is a REAL value (present), never confused with a
    /// missing reading. 0 exercise minutes → valueWithBaseline, value == 0.
    func testNilVsZero_zeroIsARealReading() {
        let history = (1...14).map { ReadingSample(value: 20, date: daysBefore($0)) }
        let latest = ReadingSample(value: 0, date: daysBefore(1)) // yesterday, value 0
        let s = ReadinessLogic.displayState(signal: .exerciseTime, latest: latest, history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(s.state, .valueWithBaseline)
        XCTAssertEqual(s.value, 0)          // present, not nil
        XCTAssertNotEqual(s.state, .noReadingLastNight)
    }

    // MARK: - sleep "last night" window (midnight boundary)

    /// The overnight session that crosses midnight is picked (summed across the
    /// boundary) over an afternoon nap in the same window.
    func testLastNightSleep_picksOvernightAcrossMidnight() {
        let segments = [
            // afternoon nap (in window, after noon yesterday) — 1h
            SleepSegment(start: d("2026-04-30 14:00:00"), end: d("2026-04-30 15:00:00")),
            // overnight, crossing midnight, split into two samples (contiguous) — 8h total
            SleepSegment(start: d("2026-04-30 23:00:00"), end: d("2026-05-01 00:00:00")),
            SleepSegment(start: d("2026-05-01 00:00:00"), end: d("2026-05-01 07:00:00"))
        ]
        let hours = ReadinessLogic.lastNightAsleepHours(asleepSegments: segments, asOf: asOf, calendar: cal)
        XCTAssertEqual(hours ?? -1, 8.0, accuracy: 0.0001)
    }

    /// A segment before the window (before noon the previous day) is excluded.
    func testLastNightSleep_excludesBeforeWindow() {
        let segments = [
            SleepSegment(start: d("2026-04-30 09:00:00"), end: d("2026-04-30 10:00:00")), // before noon → excluded
            SleepSegment(start: d("2026-04-30 23:00:00"), end: d("2026-05-01 06:00:00"))  // 7h overnight
        ]
        let hours = ReadinessLogic.lastNightAsleepHours(asleepSegments: segments, asOf: asOf, calendar: cal)
        XCTAssertEqual(hours ?? -1, 7.0, accuracy: 0.0001)
    }

    /// No asleep segments in the window → nil (never 0).
    func testLastNightSleep_noSegments_isNil() {
        XCTAssertNil(ReadinessLogic.lastNightAsleepHours(asleepSegments: [], asOf: asOf, calendar: cal))
    }

    // MARK: - signal metadata

    func testSignalMetadata_windowsAndWatchDependence() {
        XCTAssertEqual(ReadinessSignal.sleep.window, .lastNight)
        XCTAssertEqual(ReadinessSignal.hrv.window, .lastNight)
        XCTAssertEqual(ReadinessSignal.activeEnergy.window, .yesterday)
        XCTAssertEqual(ReadinessSignal.steps.window, .yesterday)
        XCTAssertFalse(ReadinessSignal.sleep.isWatchDependent)
        XCTAssertFalse(ReadinessSignal.steps.isWatchDependent)
        XCTAssertTrue(ReadinessSignal.hrv.isWatchDependent)
        XCTAssertEqual(ReadinessSignal.allCases.count, 9)
        // front triad ordering (first three of allCases)
        XCTAssertEqual(Array(ReadinessSignal.allCases.prefix(3)), [.sleep, .hrv, .restingHeartRate])
    }

    // MARK: - latest() overnight "last night" window

    /// An overnight signal is written during sleep and buckets to the PRIOR day. A
    /// sample dated yesterday (even at midnight, as daily buckets are) must be found as
    /// "last night" — NOT missed because it isn't stamped today.
    func testLatest_lastNight_findsYesterdayOvernightSample() {
        let history = [ReadingSample(value: 34.8, date: daysBefore(1, at: "00:00:00"))]
        let latest = ReadinessLogic.latest(from: history, window: .lastNight, asOf: asOf, calendar: cal)
        XCTAssertEqual(latest?.value, 34.8)
    }

    /// A sample stamped yesterday EVENING is also found (within the 36h lookback).
    func testLatest_lastNight_findsYesterdayEveningSample() {
        let history = [ReadingSample(value: 45, date: d("2026-04-30 23:00:00"))]
        let latest = ReadinessLogic.latest(from: history, window: .lastNight, asOf: asOf, calendar: cal)
        XCTAssertEqual(latest?.value, 45)
    }

    /// A stale sample (>36h old) is NOT treated as last night → nil (caller shows
    /// "no reading last night", not a stale value).
    func testLatest_lastNight_ignoresStaleSample() {
        let history = [ReadingSample(value: 99, date: daysBefore(3))]
        XCTAssertNil(ReadinessLogic.latest(from: history, window: .lastNight, asOf: asOf, calendar: cal))
    }

    /// With several recent samples, the MOST RECENT in-window one wins.
    func testLatest_lastNight_picksMostRecent() {
        let history = [
            ReadingSample(value: 10, date: daysBefore(1, at: "00:00:00")),
            ReadingSample(value: 20, date: d("2026-05-01 02:00:00")) // early today, most recent
        ]
        let latest = ReadinessLogic.latest(from: history, window: .lastNight, asOf: asOf, calendar: cal)
        XCTAssertEqual(latest?.value, 20)
    }

    /// `.yesterday` (daily totals) picks the previous calendar day, not today.
    func testLatest_yesterday_picksPreviousCalendarDay() {
        let history = [
            ReadingSample(value: 8000, date: daysBefore(1, at: "00:00:00")), // yesterday
            ReadingSample(value: 500, date: d("2026-05-01 00:00:00"))        // today (partial)
        ]
        let latest = ReadinessLogic.latest(from: history, window: .yesterday, asOf: asOf, calendar: cal)
        XCTAssertEqual(latest?.value, 8000)
    }

    /// End-to-end: a yesterday-bucketed overnight sample + ≥14 days of history resolves
    /// to a VALUE (state 1), not the false "no reading last night" (state 3).
    func testLatest_overnightSampleSurfacesAsValue_notNoReading() {
        let history = (1...14).map { ReadingSample(value: 34.9, date: daysBefore($0, at: "00:00:00")) }
        // daysBefore(1) is yesterday's overnight bucket — the "last night" reading.
        let latest = ReadinessLogic.latest(from: history, window: .lastNight, asOf: asOf, calendar: cal)
        XCTAssertNotNil(latest)
        let s = ReadinessLogic.displayState(signal: .wristTemperature, latest: latest, history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(s.state, .valueWithBaseline)
        XCTAssertNotEqual(s.state, .noReadingLastNight)
    }
}
