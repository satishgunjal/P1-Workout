import XCTest
import SwiftData
import HealthKit
@testable import FitLog

/// Phase 5.4 slice 2, F3 (2026-11-08) — the night-time resting heart rate (HK14 as amended): the lowest 30-minute
/// average of the heart-rate readings within one stretch of sleep, at least 5 readings; the bounded read; the heart-rate
/// permission flag; resting heart rate never waiting; rule version 4; every user-started refresh writing the day's
/// record; and the strings F3 added. Pure inputs, an injected clock and calendar; no live Health store.
///
/// PLANTS: the mean of all windows → `testLowestWindow_wins` RED; a window of 4 → `testWindow_fourSamplesVersusFive`
/// RED; a window across an awake gap → `testWindow_neverCrossesAnAwakeGap` RED; a read span per stretch, or the measure
/// counting a span's awake gap → `testReadIntervals_onePerSleepDay_theSixtyOneDayWindow` /
/// `testSampleInAnAwakeGap_isInsideTheReadSpan_butNeverCounts` RED; resting heart rate waiting →
/// `testRestingHeartRate_neverWaits` RED; rule version 3 → `testRuleVersion_four` RED; the asked bit ignored →
/// `testPermissionFlag_onlyWithTheAskedBit_andShouldRequest` RED; a dismissal not lasting the session →
/// `testPermissionFlag_clearForTheSessionAfterADismissal_backOnAFreshLaunch` RED; the detail button not writing →
/// `testUserStartedRefresh_writesTheRecord_thePassiveOneDoesNot` RED.
@MainActor
final class ReadinessNightHeartRateTests: XCTestCase {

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

    private func stretch(_ start: String, _ end: String) -> DateInterval { DateInterval(start: u(start), end: u(end)) }

    /// `count` readings of `value`, `every` minutes apart, from `start`.
    private func run(_ start: Date, every minutes: Double, count: Int, value: Double) -> [RawSample] {
        (0..<count).map { RawSample(value: value, date: start.addingTimeInterval(Double($0) * minutes * 60)) }
    }

    private func at(_ time: String, _ value: Double) -> RawSample { RawSample(value: value, date: u(time)) }

    // MARK: - The measure

    /// The LOWEST 30-minute average wins — not the mean of the windows, nor of the night.
    func testLowestWindow_wins() throws {
        let night = stretch("2026-05-01 00:00:00", "2026-05-01 03:00:00")
        let samples = run(u("2026-05-01 00:00:00"), every: 5, count: 12, value: 60)     // 00:00–00:55
            + run(u("2026-05-01 01:00:00"), every: 5, count: 6, value: 50)              // 01:00–01:25: the calm half hour
            + run(u("2026-05-01 01:30:00"), every: 5, count: 18, value: 60)             // 01:30–02:55
        let value = try XCTUnwrap(ReadinessNightHeartRate.lowestWindowMean(samples: samples, stretches: [night]))
        XCTAssertEqual(value, 50, accuracy: 1e-9, "the window 01:00–01:30 holds only the 50s")
        XCTAssertEqual(ReadinessNightHeartRate.windowLength, 30 * 60)
        XCTAssertEqual(ReadinessNightHeartRate.minimumSamples, 5)
    }

    /// A window needs at least 5 readings: 4 give no reading, the fifth makes one.
    func testWindow_fourSamplesVersusFive() throws {
        let night = stretch("2026-05-01 00:00:00", "2026-05-01 01:00:00")
        let four = [at("2026-05-01 00:00:00", 50), at("2026-05-01 00:07:00", 52), at("2026-05-01 00:14:00", 54),
                    at("2026-05-01 00:21:00", 56)]
        XCTAssertNil(ReadinessNightHeartRate.lowestWindowMean(samples: four, stretches: [night]), "4 readings: none")
        let five = four + [at("2026-05-01 00:28:00", 58)]
        let value = try XCTUnwrap(ReadinessNightHeartRate.lowestWindowMean(samples: five, stretches: [night]))
        XCTAssertEqual(value, 54, accuracy: 1e-9, "the one window with 5: (50+52+54+56+58)/5")
    }

    /// A window never crosses an awake gap: it must end inside its own stretch, and a reading in the gap never counts.
    func testWindow_neverCrossesAnAwakeGap() {
        let first = stretch("2026-05-01 00:00:00", "2026-05-01 00:20:00")
        let second = stretch("2026-05-01 00:25:00", "2026-05-01 01:00:00")
        let samples = [at("2026-05-01 00:00:00", 50), at("2026-05-01 00:05:00", 50), at("2026-05-01 00:10:00", 50),
                       at("2026-05-01 00:22:00", 40),                                   // awake: never counted
                       at("2026-05-01 00:25:00", 50), at("2026-05-01 00:28:00", 50)]
        XCTAssertNil(ReadinessNightHeartRate.lowestWindowMean(samples: samples, stretches: [first, second]),
                     "only a window across the gap would hold 5 readings")
    }

    /// A stretch shorter than 30 minutes has no valid window, however many readings; one of exactly 30 minutes has one.
    func testStretchUnderThirtyMinutes_givesNone() throws {
        let short = stretch("2026-05-01 00:00:00", "2026-05-01 00:29:00")
        let samples = run(u("2026-05-01 00:00:00"), every: 2, count: 14, value: 50)       // 00:00–00:26
        XCTAssertNil(ReadinessNightHeartRate.lowestWindowMean(samples: samples, stretches: [short]))
        let exact = stretch("2026-05-01 00:00:00", "2026-05-01 00:30:00")
        let value = try XCTUnwrap(ReadinessNightHeartRate.lowestWindowMean(samples: samples, stretches: [exact]),
                                  "t + 30 min may equal the stretch's end")
        XCTAssertEqual(value, 50, accuracy: 1e-9)
    }

    /// A stretch holds its start, not its end: a reading at the start counts (without it, 4 — no reading); one at the
    /// end never does.
    func testSampleAtTheStretchStartCounts_atItsEndDoesNot() throws {
        let night = stretch("2026-05-01 00:00:00", "2026-05-01 00:30:00")
        let samples = [at("2026-05-01 00:00:00", 40), at("2026-05-01 00:05:00", 60), at("2026-05-01 00:10:00", 60),
                       at("2026-05-01 00:15:00", 60), at("2026-05-01 00:20:00", 60),
                       at("2026-05-01 00:30:00", 0)]                                    // at the end: outside
        let value = try XCTUnwrap(ReadinessNightHeartRate.lowestWindowMean(samples: samples, stretches: [night]))
        XCTAssertEqual(value, 56, accuracy: 1e-9, "(40 + 4 × 60) / 5 — the start's reading in, the end's out")
        XCTAssertNil(ReadinessNightHeartRate.lowestWindowMean(samples: Array(samples.dropFirst()), stretches: [night]),
                     "without the start's reading, 4 remain")
    }

    /// The night value reads the sleep day's asleep union — the SAME stretches sleep counts — and the history is dated
    /// at the waking day, one point per night, across a daylight-saving change (New York, 2026-03-08), with today's
    /// point "last night".
    func testHistory_datedAtTheWakingDay_acrossDaylightSaving() throws {
        let ny = newYork
        let segments = [SleepSegment(start: date("2026-03-06 23:00:00", ny), end: date("2026-03-07 06:00:00", ny)),
                        SleepSegment(start: date("2026-03-07 23:00:00", ny), end: date("2026-03-08 07:00:00", ny))]
        let samples = run(date("2026-03-07 03:00:00", ny), every: 5, count: 8, value: 52)
            + run(date("2026-03-08 04:00:00", ny), every: 5, count: 8, value: 49)
        let asOf = date("2026-03-08 09:00:00", ny)
        let history = ReadinessNightHeartRate.history(samples: samples, asleepSegments: segments, asOf: asOf, calendar: ny)
        XCTAssertEqual(history.map(\.date), [ny.startOfDay(for: date("2026-03-07 12:00:00", ny)),
                                             ny.startOfDay(for: date("2026-03-08 12:00:00", ny))])
        XCTAssertEqual(history.map(\.value), [52, 49])
        let lastNight = try XCTUnwrap(ReadinessLogic.currentReading(for: .restingHeartRate, history: history,
                                                                    asOf: asOf, calendar: ny))
        XCTAssertEqual(lastNight.value, 49, "last night is today's sleep day, the waking day of the change")
    }

    /// No sleep tracked, or no heart rate while asleep → no reading (nil, never 0), and no history point.
    func testNoSleepOrNoSamples_givesNil() {
        let day = u("2026-05-01 00:00:00")
        let asOf = u("2026-05-01 08:00:00")
        let samples = run(u("2026-05-01 01:00:00"), every: 5, count: 10, value: 50)
        XCTAssertNil(ReadinessNightHeartRate.nightValue(samples: samples, asleepSegments: [], day: day, asOf: asOf,
                                                        calendar: utc), "no sleep tracked")
        let segments = [SleepSegment(start: u("2026-04-30 23:00:00"), end: u("2026-05-01 06:00:00"))]
        XCTAssertNil(ReadinessNightHeartRate.nightValue(samples: [], asleepSegments: segments, day: day, asOf: asOf,
                                                        calendar: utc), "no heart rate while asleep")
        XCTAssertTrue(ReadinessNightHeartRate.history(samples: [], asleepSegments: segments, asOf: asOf, calendar: utc)
            .isEmpty)
        XCTAssertTrue(ReadinessNightHeartRate.history(samples: samples, asleepSegments: [], asOf: asOf, calendar: utc)
            .isEmpty)
    }

    // MARK: - The bounded read

    /// The read's spans: ONE per sleep day that holds sleep, from its asleep union's first start to its last end — so a
    /// night split by an awake gap is one span, not two — over the 61 sleep days of the history window (today's clipped
    /// to now), oldest first; a night before the window is not read.
    func testReadIntervals_onePerSleepDay_theSixtyOneDayWindow() {
        let asOf = u("2026-05-01 08:00:00")
        let segments = readSegments(asOf: asOf)
        let intervals = ReadinessNightHeartRate.readIntervals(asleepSegments: segments, asOf: asOf, calendar: utc)
        XCTAssertEqual(intervals, [
            DateInterval(start: daysBack(61, "23:00", asOf), end: daysBack(60, "06:00", asOf)),
            DateInterval(start: daysBack(1, "23:00", asOf), end: asOf)   // both stretches, the gap inside; clipped to now
        ])
        XCTAssertEqual(ReadinessLogic.historySleepDays(asOf: asOf, calendar: utc).count, 61, "the 61-day window")
        XCTAssertTrue(ReadinessNightHeartRate.readIntervals(asleepSegments: [], asOf: asOf, calendar: utc).isEmpty,
                      "no sleep: nothing to read")
    }

    /// A reading in an awake gap lies INSIDE the night's read span, so it is read — but the measure assigns samples to
    /// stretches, so it never counts: six calm readings in the gap don't lower the night.
    func testSampleInAnAwakeGap_isInsideTheReadSpan_butNeverCounts() throws {
        let asOf = u("2026-05-01 08:00:00")
        let segments = readSegments(asOf: asOf)
        let stretchOne = run(daysBack(0, "00:00", asOf), every: 5, count: 8, value: 60)       // 00:00–00:35, asleep
        let gap = run(daysBack(0, "02:01", asOf), every: 3, count: 6, value: 30)              // 02:01–02:16, awake
        let span = try XCTUnwrap(ReadinessNightHeartRate.readIntervals(asleepSegments: segments, asOf: asOf,
                                                                       calendar: utc).last)
        XCTAssertTrue(gap.allSatisfy { span.start <= $0.date && $0.date < span.end }, "the gap's readings are read")
        let value = try XCTUnwrap(ReadinessNightHeartRate.nightValue(samples: stretchOne + gap, asleepSegments: segments,
                                                                     day: asOf, asOf: asOf, calendar: utc))
        XCTAssertEqual(value, 60, accuracy: 1e-9, "the awake readings never count")
    }

    /// The start of the day `n` days before `asOf`'s, plus a wall-clock "HH:mm" (UTC).
    private func daysBack(_ n: Int, _ time: String, _ asOf: Date) -> Date {
        let parts = time.split(separator: ":").map { Double($0)! }
        return utc.date(byAdding: .day, value: -n, to: utc.startOfDay(for: asOf))!
            .addingTimeInterval(parts[0] * 3600 + parts[1] * 60)
    }

    /// A night before the window, the window's first night, and last night split by an awake gap (02:00–02:20).
    private func readSegments(asOf: Date) -> [SleepSegment] {
        [SleepSegment(start: daysBack(62, "23:00", asOf), end: daysBack(61, "06:00", asOf)),   // sleep day −61: outside
         SleepSegment(start: daysBack(61, "23:00", asOf), end: daysBack(60, "06:00", asOf)),   // sleep day −60: the first in
         SleepSegment(start: daysBack(1, "23:00", asOf), end: daysBack(0, "02:00", asOf)),     // last night, stretch one
         SleepSegment(start: daysBack(0, "02:20", asOf), end: daysBack(0, "09:00", asOf))]     // awake gap, then stretch two
    }

    /// Heart rate is in the read set directly (not a signal row); Apple's daily resting heart rate is no longer read.
    func testReadTypes_holdHeartRate_notApplesRestingHeartRate() {
        let types = HealthKitManager.makeReadTypes()
        XCTAssertTrue(types.contains(HKQuantityType(.heartRate)))
        XCTAssertFalse(types.contains(HKQuantityType(.restingHeartRate)))
        XCTAssertNil(HealthKitManager.quantityIdentifiers[.restingHeartRate], "resting heart rate is not read as itself")
    }

    // MARK: - The permission flag

    /// The status mapping: the card asks for heart rate only for a user already asked for Health whom iOS says should
    /// be asked again — `.shouldRequest` with the asked bit sets it; `.unnecessary`, `.unknown` or the bit false never.
    func testPermissionFlag_onlyWithTheAskedBit_andShouldRequest() {
        XCTAssertTrue(ReadinessHeartRatePermission.needsPermission(hasRequested: true, status: .shouldRequest))
        XCTAssertFalse(ReadinessHeartRatePermission.needsPermission(hasRequested: false, status: .shouldRequest),
                       "never asked: the first connect, not this line")
        for status in [HealthAuthorizationRequestStatus.unnecessary, .unknown] {
            XCTAssertFalse(ReadinessHeartRatePermission.needsPermission(hasRequested: true, status: status))
            XCTAssertFalse(ReadinessHeartRatePermission.needsPermission(hasRequested: false, status: status))
        }
        var session = ReadinessHeartRatePermissionSession()
        session.update(hasRequested: true, status: .shouldRequest)
        XCTAssertTrue(session.needsPermission, "a session follows the mapping until the primer is dismissed")
        session.update(hasRequested: true, status: .unnecessary)
        XCTAssertFalse(session.needsPermission)
        session.update(hasRequested: false, status: .shouldRequest)
        XCTAssertFalse(session.needsPermission)
    }

    /// Dismissing the primer — by any route; the session can't tell them apart — clears the flag for the REST of the
    /// session: later refreshes, iOS still saying `.shouldRequest`, never set it again, so the card reaches the detail
    /// screen. A fresh launch (a new session, as `HealthKitManager` starts one in memory) sets it again while the status
    /// is still `.shouldRequest`.
    func testPermissionFlag_clearForTheSessionAfterADismissal_backOnAFreshLaunch() {
        var session = ReadinessHeartRatePermissionSession()
        session.update(hasRequested: true, status: .shouldRequest)
        XCTAssertTrue(session.needsPermission)
        session.dismissPrimer()
        XCTAssertFalse(session.needsPermission, "dismissed: clear at once")
        for _ in 0..<3 {
            session.update(hasRequested: true, status: .shouldRequest)
            XCTAssertFalse(session.needsPermission, "a refresh in the same session never sets it again")
        }
        var nextLaunch = ReadinessHeartRatePermissionSession()
        XCTAssertFalse(nextLaunch.needsPermission, "nothing carried over: in memory only")
        nextLaunch.update(hasRequested: true, status: .shouldRequest)
        XCTAssertTrue(nextLaunch.needsPermission, "a later launch asks again while iOS still says .shouldRequest")
        nextLaunch.update(hasRequested: true, status: .unnecessary)
        XCTAssertFalse(nextLaunch.needsPermission, "once asked, never again")
    }

    // MARK: - Waiting and the rule version

    /// Resting heart rate never waits: last read the previous sleep day, before noon, it is "no reading last night".
    func testRestingHeartRate_neverWaits() {
        XCTAssertEqual(ReadinessLogic.waitingSignals, [.sleep, .hrv])
        let display = SignalDisplayState(signal: .restingHeartRate, value: nil, unit: "bpm", baseline: nil,
                                         sampleDays: 20, state: .noReadingLastNight,
                                         lastReadingDate: u("2026-04-30 00:00:00"))
        XCTAssertFalse(ReadinessLogic.isWaiting(display, asOf: u("2026-05-01 07:00:00"), calendar: utc))
        let hrv = SignalDisplayState(signal: .hrv, value: nil, unit: "ms", baseline: nil, sampleDays: 20,
                                     state: .noReadingLastNight, lastReadingDate: u("2026-04-30 00:00:00"))
        XCTAssertTrue(ReadinessLogic.isWaiting(hrv, asOf: u("2026-05-01 07:00:00"), calendar: utc), "HRV still waits")
    }

    func testRuleVersion_four() {
        XCTAssertEqual(ReadinessRecordCoding.ruleVersion, 4, "4: the night-time resting heart rate (F3, 2026-11-08)")
    }

    // MARK: - Refresh writes the record

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// Every refresh the user starts — Today's pull-to-refresh and the detail screen's Refresh button — writes the day's
    /// record through the one writer, AFTER the refresh, as of its time; Today's own refreshes write too; the detail
    /// screen's passive refresh on appearing never does.
    func testUserStartedRefresh_writesTheRecord_thePassiveOneDoesNot() async throws {
        XCTAssertEqual(ReadinessRefreshTrigger.allCases.filter(\.isUserStarted), [.pullToRefresh, .detailRefreshButton])
        for trigger in ReadinessRefreshTrigger.allCases where trigger.isUserStarted {
            XCTAssertTrue(trigger.writesRecord, "\(trigger) is user-started and must write")
        }
        XCTAssertEqual(ReadinessRefreshTrigger.allCases.filter { !$0.writesRecord }, [.detailAppears])

        for trigger in ReadinessRefreshTrigger.allCases {
            let container = try makeContainer()
            let store = ReadinessHistoryStore(container: container)
            var refreshedAt: Date?
            let outcome = await ReadinessRefresh.run(
                trigger,
                refresh: { refreshedAt = self.u("2026-05-01 07:42:00") },
                inputs: {
                    ReadinessCardInputs(signals: [], deviations: [], strain: .none, trends: .none,
                                        accessState: .connected, lastRefreshed: refreshedAt)
                },
                trainingLoad: nil, store: store, calendar: utc)
            let records = try ModelContext(container).fetch(FetchDescriptor<ReadinessDay>())
            XCTAssertNotNil(refreshedAt, "\(trigger): the refresh ran")
            if trigger.writesRecord {
                XCTAssertEqual(outcome, .written, "\(trigger)")
                XCTAssertEqual(records.count, 1, "\(trigger)")
                XCTAssertEqual(records.first?.recordedAt, u("2026-05-01 07:42:00"), "as of the refresh just made")
                XCTAssertEqual(records.first?.ruleVersion, 4)
            } else {
                XCTAssertNil(outcome, "\(trigger)")
                XCTAssertTrue(records.isEmpty, "\(trigger) wrote a record")
            }
        }
    }

    // MARK: - The strings F3 added (operator-approved 2026-11-08)

    func testApprovedStrings_rowLabel_readAt_andAllowHeartRate() {
        XCTAssertEqual(ReadinessSignal.restingHeartRate.displayName, "Resting Heart Rate (asleep)")
        let morning = u("2026-05-01 07:42:00")
        // The locale's short time style: en_US puts a narrow no-break space (U+202F) before "AM".
        XCTAssertEqual(ReadinessFormat.readAt(morning, locale: Locale(identifier: "en_US"), timeZone: utc.timeZone),
                       "Read at 7:42\u{202F}AM")
        XCTAssertEqual(ReadinessFormat.readAt(morning, locale: Locale(identifier: "en_GB"), timeZone: utc.timeZone),
                       "Read at 07:42")
        XCTAssertNil(ReadinessFormat.readAt(nil), "nothing without a completed refresh")
        XCTAssertEqual(HealthCopy.allowHeartRate, "Allow heart rate for your morning reading")
    }
}
