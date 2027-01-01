import XCTest
@testable import FitLog

/// P14 and P15 — the time lines of Today's two cards (`TodayElapsedText.text`, `TodayStartedAgoText.text`), as pure
/// functions of the workout's start and now. Fixed dates: no view, no clock.
@MainActor
final class SpeedTodayElapsedTests: XCTestCase {

    /// An invented start; only the distance to it matters.
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func elapsed(after seconds: TimeInterval) -> String {
        TodayElapsedText.text(startedAt: start, now: start.addingTimeInterval(seconds))
    }

    private func startedAgo(after seconds: TimeInterval) -> String {
        TodayStartedAgoText.text(startedAt: start, now: start.addingTimeInterval(seconds))
    }

    /// P14 — minutes and two-digit seconds. PLANT: a changed format (one-digit seconds, another word) → RED.
    func testElapsed_65Seconds() {
        XCTAssertEqual(elapsed(after: 65), "1:05 elapsed")
    }

    /// P14 — from one hour on, hours with two-digit minutes and seconds. PLANT: hours that are dropped, or that come one
    /// second early or late → RED.
    func testElapsed_3725Seconds_showsHours() {
        XCTAssertEqual(elapsed(after: 3725), "1:02:05 elapsed")
        XCTAssertEqual(elapsed(after: 3599), "59:59 elapsed", "the last second without hours")
        XCTAssertEqual(elapsed(after: 3600), "1:00:00 elapsed", "the first second with hours")
    }

    /// P14 — nothing has elapsed yet. PLANT: a negative time for a start that lies in the future → RED.
    func testElapsed_zeroAndAStartInTheFuture_give0() {
        XCTAssertEqual(elapsed(after: 0), "0:00 elapsed")
        XCTAssertEqual(elapsed(after: -90), "0:00 elapsed", "the start lies 90 seconds in the future")
    }

    /// P15 — the stale card's words. PLANT: changed words, or hours that are dropped → RED.
    func testStartedAgo_keepsTodaysWords() {
        XCTAssertEqual(startedAgo(after: 3 * 3600 + 5 * 60), "Started 3h 5m ago")
        XCTAssertEqual(startedAgo(after: 45 * 60), "Started 45 min ago")
        XCTAssertEqual(startedAgo(after: 60 * 60), "Started 1h 0m ago")
    }
}
