import XCTest
@testable import FitLog

/// Pure scheduling decision for the rest-done alert (`NotificationService.restDoneInterval`).
/// Notification DELIVERY (timing, sound, foreground suppression) is device-only and cannot
/// be unit-tested; only the "how many seconds / schedule-at-all?" decision is exercised here.
final class NotificationSchedulingTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A future end time → the positive seconds until it.
    func testRestDoneInterval_future_returnsPositiveInterval() {
        let endsAt = now.addingTimeInterval(120)
        let interval = NotificationService.restDoneInterval(endsAt: endsAt, now: now)
        XCTAssertEqual(interval ?? -1, 120, accuracy: 0.0001)
    }

    /// End time exactly now → nil (nothing to schedule; never a zero/negative trigger).
    func testRestDoneInterval_now_isNil() {
        XCTAssertNil(NotificationService.restDoneInterval(endsAt: now, now: now))
    }

    /// A past end time → nil (rest already over; do not schedule).
    func testRestDoneInterval_past_isNil() {
        let endsAt = now.addingTimeInterval(-30)
        XCTAssertNil(NotificationService.restDoneInterval(endsAt: endsAt, now: now))
    }
}
