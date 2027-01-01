import XCTest
@testable import FitLog

/// The freshness rule (`ReadinessFreshness`) and the table of passive requests (`ReadinessRefreshTrigger.isPassive`).
/// Invented figures, fixed dates and a fixed calendar (New York); no real clock, no HealthKit.
///
/// PLANTS: a rule that skips at exactly 5 minutes, skips a card left waiting, skips across midnight or 6 PM, or counts the
/// day from the finish instead of the read's clock → `testFinishedRead_…` RED; the same for a read running →
/// `testRunningRead_…` RED; a request that is not passive skipped → `testNotPassive_readsInEveryCase` RED; the waiting
/// question answered without its date → `testLeftCardWaiting_asOfNow` RED; pull to refresh or the Refresh button made
/// passive, or Today's appearing made not passive → `testPassiveTriggers_exactlyThree` RED.
@MainActor
final class SpeedReadinessFreshnessTests: XCTestCase {

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    /// A moment in May 2026, in New York.
    private func may(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute, second: second))!
    }

    // MARK: - The cases

    /// One situation, and the answer a PASSIVE request gets in it.
    private struct Case {
        let name: String
        var running: Date?
        var finished: ReadinessFreshness.FinishedRead?
        var waiting = false
        let now: Date
        let passive: ReadinessFreshness.Answer
    }

    private func read(clock: Date, finished: Date) -> ReadinessFreshness.FinishedRead {
        ReadinessFreshness.FinishedRead(clock: clock, finished: finished)
    }

    /// No read running.
    private var finishedCases: [Case] {
        // Began at 10:00:00 and took 20 seconds: the age counts from the finish.
        let morning = read(clock: may(12, 10, 0), finished: may(12, 10, 0, 20))
        return [
            Case(name: "one second after the finish", finished: morning, now: may(12, 10, 0, 21), passive: .skip),
            Case(name: "4 min 59 s after the finish", finished: morning, now: may(12, 10, 5, 19), passive: .skip),
            Case(name: "exactly 5 minutes after the finish", finished: morning, now: may(12, 10, 5, 20), passive: .read),
            Case(name: "5 min 1 s after the finish", finished: morning, now: may(12, 10, 5, 21), passive: .read),
            Case(name: "two hours after the finish", finished: morning, now: may(12, 12, 0, 20), passive: .read),
            Case(name: "no read finished and none running", now: may(12, 10, 0), passive: .read),
            Case(name: "the card was left waiting", finished: morning, waiting: true, now: may(12, 10, 0, 21),
                 passive: .read),
            Case(name: "midnight since the clock and the finish",
                 finished: read(clock: may(11, 23, 59, 20), finished: may(11, 23, 59, 40)),
                 now: may(12, 0, 0, 10), passive: .read),
            Case(name: "midnight between the clock and the finish",
                 finished: read(clock: may(11, 23, 59, 50), finished: may(12, 0, 0, 5)),
                 now: may(12, 0, 0, 10), passive: .read),
            Case(name: "6 PM, to the second, since the clock and the finish",
                 finished: read(clock: may(12, 17, 58, 40), finished: may(12, 17, 59)),
                 now: may(12, 18, 0), passive: .read),
            Case(name: "6 PM between the clock and the finish",
                 finished: read(clock: may(12, 17, 59, 50), finished: may(12, 18, 0, 5)),
                 now: may(12, 18, 0, 10), passive: .read),
            Case(name: "all before 6 PM",
                 finished: read(clock: may(12, 17, 57), finished: may(12, 17, 57, 20)),
                 now: may(12, 17, 59, 59), passive: .skip),
            Case(name: "all from 6 PM on",
                 finished: read(clock: may(12, 18, 0), finished: may(12, 18, 0, 20)),
                 now: may(12, 18, 2), passive: .skip)
        ]
    }

    /// A read running since `running`.
    private var runningCases: [Case] {
        let began = may(12, 10, 0)
        let earlier = read(clock: may(12, 9, 30), finished: may(12, 9, 30, 20))
        return [
            Case(name: "began one second ago, the launch's first", running: began, now: may(12, 10, 0, 1), passive: .skip),
            Case(name: "began 4 min 59 s ago", running: began, now: may(12, 10, 4, 59), passive: .skip),
            Case(name: "began 4 min 59 s ago, after an old finished read", running: began, finished: earlier,
                 now: may(12, 10, 4, 59), passive: .skip),
            Case(name: "began exactly 5 minutes ago", running: began, now: may(12, 10, 5), passive: .read),
            Case(name: "began 5 min 1 s ago", running: began, now: may(12, 10, 5, 1), passive: .read),
            Case(name: "began an hour ago", running: began, finished: earlier, now: may(12, 11, 0), passive: .read),
            Case(name: "began before midnight", running: may(11, 23, 59, 50), now: may(12, 0, 0, 10), passive: .read),
            Case(name: "began before 6 PM", running: may(12, 17, 59, 50), now: may(12, 18, 0, 10), passive: .read),
            Case(name: "began at 6 PM", running: may(12, 18, 0), now: may(12, 18, 0, 20), passive: .skip),
            Case(name: "the last finished read left the card waiting", running: began, finished: earlier, waiting: true,
                 now: may(12, 10, 0, 1), passive: .read)
        ]
    }

    private func answer(_ situation: Case, isPassive: Bool) -> ReadinessFreshness.Answer {
        ReadinessFreshness.answer(isPassive: isPassive, runningClock: situation.running,
                                  lastFinished: situation.finished, leftCardWaiting: situation.waiting,
                                  now: situation.now, calendar: calendar)
    }

    // MARK: - The rule

    func testFinishedRead_freshSameDayNotWaiting_skips_andEveryOtherCaseReads() {
        for situation in finishedCases {
            XCTAssertEqual(answer(situation, isPassive: true), situation.passive, situation.name)
        }
    }

    func testRunningRead_servesAPassiveRequest_onlyWhileFreshAndSameDay() {
        for situation in runningCases {
            XCTAssertEqual(answer(situation, isPassive: true), situation.passive, situation.name)
        }
    }

    func testNotPassive_readsInEveryCase() {
        let all = finishedCases + runningCases
        XCTAssertTrue(all.contains { $0.passive == .skip }, "the cases hold some a passive request skips")
        for situation in all {
            XCTAssertEqual(answer(situation, isPassive: false), .read, situation.name)
        }
    }

    // MARK: - The waiting question

    func testLeftCardWaiting_asOfNow() {
        // HRV with no reading last night, last read on the previous sleep day.
        let noHRV = SignalDisplayState(signal: .hrv, value: nil, unit: "ms", baseline: nil, sampleDays: 30,
                                       state: .noReadingLastNight, lastReadingDate: may(11, 0, 0))
        let sleep = SignalDisplayState(signal: .sleep, value: 7, unit: "h", baseline: 7, sampleDays: 30,
                                       state: .valueWithBaseline, lastReadingDate: may(12, 0, 0))

        func isWaiting(_ signals: [SignalDisplayState], _ now: Date) -> Bool {
            ReadinessFreshness.leavesCardWaiting(signals, asOf: now, calendar: calendar)
        }
        XCTAssertTrue(isWaiting([noHRV], may(12, 11, 59)), "before noon")
        XCTAssertFalse(isWaiting([noHRV], may(12, 12, 0)), "from noon on the same signals no longer wait")
        XCTAssertTrue(isWaiting([sleep, noHRV], may(12, 11, 59)), "one waiting signal is enough")
        XCTAssertFalse(isWaiting([sleep], may(12, 11, 59)), "a signal with a reading")
        XCTAssertFalse(isWaiting([], may(12, 11, 59)), "no signals")
    }

    // MARK: - Which requests are passive

    func testPassiveTriggers_exactlyThree() {
        XCTAssertEqual(ReadinessRefreshTrigger.allCases.filter(\.isPassive),
                       [.todayAppears, .todayForeground, .detailAppears])
        XCTAssertFalse(ReadinessRefreshTrigger.pullToRefresh.isPassive, "the user pulled Today down")
        XCTAssertFalse(ReadinessRefreshTrigger.detailRefreshButton.isPassive, "the user tapped Refresh")
        XCTAssertFalse(ReadinessRefreshTrigger.primerClosed.isPassive, "Health may just have been connected")
    }
}
