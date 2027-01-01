import Observation
import UIKit
import XCTest
@testable import FitLog

/// P16 — A NEW DAY STILL REACHES THE TAB SCREENS: the observable day the History, Progress and Stats roots read
/// (`TabRootDay`). A NotificationCenter of the test's own and a clock it sets; the dates are built in the phone's calendar,
/// because the key uses the phone's zone.
@MainActor
final class SpeedTabRootDayTests: XCTestCase {

    /// An invented day of June 2026 at `hour`.
    private func date(day: Int, hour: Int) throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour)))
    }

    /// P16 — reported on another calendar day, the day changes and its observer is told, both by the time the post returns;
    /// the clock alone changes nothing. PLANT: a day that never changes, one that does not listen to the notification, or
    /// one set later through a Task → RED.
    func testSignificantTimeChange_onAnotherDay_changesTheDay() throws {
        let evening = try date(day: 10, hour: 22)
        let nextMorning = try date(day: 11, hour: 7)
        let center = NotificationCenter()
        var now = evening
        let day = TabRootDay(center: center, now: { now })
        XCTAssertEqual(day.dayKey, DateFormatter.localDayKey(from: evening), "made on the first day")

        nonisolated(unsafe) var told = false
        withObservationTracking { _ = day.dayKey } onChange: { told = true }

        now = nextMorning
        XCTAssertEqual(day.dayKey, DateFormatter.localDayKey(from: evening), "the clock alone changes nothing")
        XCTAssertFalse(told, "nobody is told before the notification")

        center.post(name: UIApplication.significantTimeChangeNotification, object: nil)
        XCTAssertEqual(day.dayKey, DateFormatter.localDayKey(from: nextMorning), "the new day")
        XCTAssertNotEqual(day.dayKey, DateFormatter.localDayKey(from: evening), "which is another one")
        XCTAssertTrue(told, "the observer was told")
    }

    /// P16 — reported on the same calendar day, the day stays and no observer is told. PLANT: a key that holds more than the
    /// day, such as the time, or observers told at every report → RED.
    func testSignificantTimeChange_onTheSameDay_wakesNobody() throws {
        let morning = try date(day: 10, hour: 8)
        let evening = try date(day: 10, hour: 21)
        let center = NotificationCenter()
        var now = morning
        let day = TabRootDay(center: center, now: { now })
        let before = day.dayKey

        nonisolated(unsafe) var told = false
        withObservationTracking { _ = day.dayKey } onChange: { told = true }

        now = evening
        center.post(name: UIApplication.significantTimeChangeNotification, object: nil)
        XCTAssertEqual(day.dayKey, before, "the same day")
        XCTAssertFalse(told, "no observer was told")
    }
}
