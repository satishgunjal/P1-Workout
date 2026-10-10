import XCTest
@testable import FitLog

/// Pure readiness LOGIC layer (`ReadinessLogic` + value types in `Readiness.swift`).
/// No HealthKit, no SwiftData — these exercise the median baseline, the 60d/14-day
/// floor, the four missing-data states (incl. the nil-vs-zero rule), and the 6 PM-to-6 PM
/// SLEEP DAY ("last night" and "usual", LOCKED rule amended 2026-10-10) with injected samples.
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

    // MARK: - sleep: the 6 PM-to-6 PM sleep day (LOCKED rule, amended 2026-10-10)
    //
    // asOf = 2026-05-01 08:00 UTC, so "last night" is the sleep day 2026-04-30 18:00 → 2026-05-01 18:00 (UTC
    // calendar), counted up to asOf. All timestamps are SYNTHETIC, shaped like real patterns.

    private func hours(_ segments: [SleepSegment], asOf when: Date? = nil, calendar: Calendar? = nil) -> Double? {
        ReadinessLogic.lastNightAsleepHours(asleepSegments: segments, asOf: when ?? asOf, calendar: calendar ?? cal)
    }
    private func seg(_ start: String, _ end: String) -> SleepSegment { SleepSegment(start: d(start), end: d(end)) }

    /// A night that crosses midnight, split into two samples, counts WHOLE; yesterday's afternoon nap is out
    /// because it falls before the 6 PM start. (Restated 2026-10-10 from
    /// `testLastNightSleep_picksOvernightAcrossMidnight`: the nap used to lose to the bigger session; now it is
    /// simply outside the sleep day — same data, same 8h.)
    func testLastNightSleep_crossesMidnightCountedWhole_yesterdayAfternoonNapExcluded() {
        let segments = [
            seg("2026-04-30 14:00:00", "2026-04-30 15:00:00"),   // afternoon nap yesterday — before 6 PM
            seg("2026-04-30 23:00:00", "2026-05-01 00:00:00"),   // overnight, crossing midnight (two samples)
            seg("2026-05-01 00:00:00", "2026-05-01 07:00:00")
        ]
        XCTAssertEqual(hours(segments) ?? -1, 8.0, accuracy: 0.0001)
    }

    /// Sleep before the 6 PM start of the sleep day is excluded. (Renamed 2026-10-10 from
    /// `testLastNightSleep_excludesBeforeWindow` — the window's start moved from noon to 6 PM.)
    func testLastNightSleep_excludesSleepBeforeTheSixPMStart() {
        let segments = [
            seg("2026-04-30 09:00:00", "2026-04-30 10:00:00"),   // yesterday morning → excluded
            seg("2026-04-30 23:00:00", "2026-05-01 06:00:00")    // 7h overnight
        ]
        XCTAssertEqual(hours(segments) ?? -1, 7.0, accuracy: 0.0001)
    }

    /// A BROKEN night — sleep, a 95-minute awake gap, sleep again — counts in FULL (no one-hour session split,
    /// no "largest session" pick). 2h45m + 3h50m = 6h35m.
    func testLastNightSleep_brokenNightWith95MinuteGap_countedInFull() {
        let segments = [
            seg("2026-04-30 22:30:00", "2026-05-01 01:15:00"),   // 2h45m
            seg("2026-05-01 02:50:00", "2026-05-01 06:40:00")    // 95 min awake, then 3h50m
        ]
        XCTAssertEqual(hours(segments) ?? -1, 6.0 + 35.0 / 60.0, accuracy: 0.0001)
    }

    /// A nap yesterday between noon and 6 PM is NOT part of last night.
    func testLastNightSleep_napYesterdayBetweenNoonAndSixPM_notCounted() {
        let segments = [
            seg("2026-04-30 13:00:00", "2026-04-30 14:30:00"),   // 1.5h nap, 13:00–14:30 yesterday
            seg("2026-04-30 23:00:00", "2026-05-01 07:00:00")    // 8h night
        ]
        XCTAssertEqual(hours(segments) ?? -1, 8.0, accuracy: 0.0001)
    }

    /// Sleep that STARTS after 6 PM today belongs to tomorrow's sleep day, not last night.
    func testLastNightSleep_sleepStartingAfterSixPMToday_notCounted() {
        let segments = [
            seg("2026-04-30 23:00:00", "2026-05-01 07:00:00"),   // 8h night
            seg("2026-05-01 22:00:00", "2026-05-01 23:30:00")    // tonight, after 6 PM
        ]
        XCTAssertEqual(hours(segments, asOf: d("2026-05-01 23:45:00")) ?? -1, 8.0, accuracy: 0.0001)
    }

    /// A nap TODAY before 6 PM is part of today's sleep day, so it counts.
    func testLastNightSleep_napTodayBeforeSixPM_counted() {
        let segments = [
            seg("2026-04-30 23:00:00", "2026-05-01 07:00:00"),   // 8h night
            seg("2026-05-01 14:00:00", "2026-05-01 15:00:00")    // 1h nap this afternoon
        ]
        XCTAssertEqual(hours(segments, asOf: d("2026-05-01 17:30:00")) ?? -1, 9.0, accuracy: 0.0001)
    }

    /// Overlapping samples from two sources merge into a UNION — the overlap never counts twice.
    func testLastNightSleep_overlappingSamplesFromTwoSources_unionNotSum() {
        let segments = [
            seg("2026-04-30 23:00:00", "2026-05-01 07:00:00"),   // source A: 8h
            seg("2026-04-30 23:30:00", "2026-05-01 06:30:00"),   // source B: 7h, inside A
            seg("2026-05-01 06:45:00", "2026-05-01 07:15:00")    // overlaps A's end by 15 min
        ]
        XCTAssertEqual(hours(segments) ?? -1, 8.25, accuracy: 0.0001)   // 23:00 → 07:15
    }

    /// A segment crossing a 6 PM boundary is CLIPPED: only the part inside the sleep day counts — at the start
    /// (yesterday 6 PM) and at the end (today 6 PM).
    func testLastNightSleep_segmentCrossingSixPM_clippedAtTheBoundary() {
        let atStart = [
            seg("2026-04-30 17:00:00", "2026-04-30 19:00:00"),   // 1h before 6 PM, 1h after → 1h counts
            seg("2026-04-30 23:00:00", "2026-05-01 07:00:00")    // 8h night
        ]
        XCTAssertEqual(hours(atStart) ?? -1, 9.0, accuracy: 0.0001)
        let atEnd = [
            seg("2026-04-30 23:00:00", "2026-05-01 07:00:00"),   // 8h night
            seg("2026-05-01 17:00:00", "2026-05-01 19:00:00")    // 1h before today's 6 PM counts
        ]
        XCTAssertEqual(hours(atEnd, asOf: d("2026-05-01 20:00:00")) ?? -1, 9.0, accuracy: 0.0001)
    }

    /// A sleep still in progress is clipped to NOW.
    func testLastNightSleep_inProgress_clippedToNow() {
        let segments = [seg("2026-04-30 23:00:00", "2026-05-01 09:00:00")]   // ends after asOf (08:00)
        XCTAssertEqual(hours(segments) ?? -1, 9.0, accuracy: 0.0001)
    }

    /// The sleep day follows the CALENDAR's time zone: in New York, a 17:00–17:30 local nap is before 6 PM local
    /// (though after 6 PM UTC), so it is out; the local overnight counts.
    func testLastNightSleep_followsTheCalendarsTimeZone() {
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!
        func local(_ s: String) -> Date {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd HH:mm:ss"; f.timeZone = ny.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
            return f.date(from: s)!
        }
        let segments = [
            SleepSegment(start: local("2026-04-30 17:00:00"), end: local("2026-04-30 17:30:00")),   // before 6 PM local
            SleepSegment(start: local("2026-04-30 23:00:00"), end: local("2026-05-01 07:00:00"))    // 8h local night
        ]
        XCTAssertEqual(hours(segments, asOf: local("2026-05-01 08:00:00"), calendar: ny) ?? -1, 8.0, accuracy: 0.0001)
    }

    /// The sleep day's bounds are WALL-CLOCK 6 PM, so a daylight-saving change does not shift them: in New York
    /// the sleep day for 2026-03-08 (clocks go forward) runs 6 PM → 6 PM and is 23 hours long.
    func testSleepDayBounds_wallClockSixPM_acrossDaylightSaving() {
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!
        let day = ny.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let bounds = ReadinessLogic.sleepDayBounds(forDayOf: day, calendar: ny)!
        XCTAssertEqual(ny.component(.hour, from: bounds.start), 18)
        XCTAssertEqual(ny.component(.hour, from: bounds.end), 18)
        XCTAssertEqual(bounds.duration, 23 * 3600, accuracy: 0.001)
    }

    /// Sleep only OUTSIDE today's sleep day → nil, never 0.
    func testLastNightSleep_onlySleepOutsideTheSleepDay_isNil() {
        let segments = [seg("2026-04-30 13:00:00", "2026-04-30 14:00:00")]   // yesterday afternoon only
        XCTAssertNil(hours(segments))
    }

    // MARK: - sleep: the baseline history ("usual") — the same per-sleep-day figure

    /// A night crossing midnight is attributed WHOLE to the day the user woke — never split by its segments'
    /// end dates (22:00–23:30 ends on the 28th, 23:30–06:30 on the 29th; both are the 29th's sleep day).
    func testSleepHistory_nightCrossingMidnight_attributedWholeToTheWakingDay() {
        let segments = [
            seg("2026-04-28 22:00:00", "2026-04-28 23:30:00"),
            seg("2026-04-28 23:30:00", "2026-04-29 06:30:00")
        ]
        let history = ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: cal)
        XCTAssertEqual(history.count, 1, "one night → one point")
        XCTAssertEqual(history.first?.date, d("2026-04-29 00:00:00"), "dated at the start of the waking day")
        XCTAssertEqual(history.first?.value ?? -1, 8.5, accuracy: 0.0001)
    }

    /// Days with no asleep time are SKIPPED (no 0 points); today's own night is included (up to asOf); the
    /// baseline is the median of the per-sleep-day figures.
    func testSleepHistory_skipsDaysWithoutSleep_includesToday_andBaselineIsTheMedian() {
        // 15 nights on alternate days (days 2, 4, …, 28 before today, and today): 6h, 7h, 8h repeating.
        var segments: [SleepSegment] = []
        let nightOffsets = Array(stride(from: 28, through: 2, by: -2)) + [0]
        for (i, back) in nightOffsets.enumerated() {
            let wake = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: asOf))!
            let length = Double(6 + i % 3) * 3600
            let end = wake.addingTimeInterval(7 * 3600)                 // wake at 07:00
            segments.append(SleepSegment(start: end.addingTimeInterval(-length), end: end))
        }
        let history = ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: cal)
        XCTAssertEqual(history.count, 15, "only nights with sleep make points — the gap days are skipped")
        XCTAssertFalse(history.contains { $0.value == 0 }, "never a 0 point")
        XCTAssertEqual(history.last?.date, cal.startOfDay(for: asOf), "today's night is in its own history")
        let (base, days) = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: cal)
        XCTAssertEqual(days, 15)
        XCTAssertEqual(base ?? -1, 7.0, accuracy: 0.0001)               // five each of 6, 7, 8 → median 7
    }

    /// The fetch's lower bound reaches 24 h before the first history sleep day's 6 PM start, so a sample that
    /// starts before that 6 PM but runs into it is fetched.
    func testSleepFetchStart_reachesTheMarginBeforeTheFirstSleepDay() {
        // today = 2026-05-01; first history day = 60 days earlier = 2026-03-02; its sleep day starts
        // 2026-03-01 18:00; less 24 h → 2026-02-28 18:00.
        XCTAssertEqual(ReadinessLogic.sleepFetchStart(asOf: asOf, calendar: cal), d("2026-02-28 18:00:00"))
    }

    /// No asleep segments at all → nil (never 0).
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
