import XCTest
@testable import FitLog

/// Pure decision for the foreground rest-end cue (`RestCue.shouldFire`). The haptic and the
/// card pulse are device-only; only the "fire now / already fired?" decision is tested.
final class RestCueTests: XCTestCase {

    private let endsAt = Date(timeIntervalSince1970: 1_800_000_000)
    private var laterEndsAt: Date { endsAt.addingTimeInterval(15) } // e.g. after +15s adjust

    /// Reaches 0 for a rest period we haven't fired for yet → fire.
    func testFires_atZero_whenNotYetFired() {
        XCTAssertTrue(RestCue.shouldFire(remaining: 0, restEndsAt: endsAt, firedFor: nil))
    }

    /// Still counting down (> 0) → do not fire.
    func testDoesNotFire_whileCountingDown() {
        XCTAssertFalse(RestCue.shouldFire(remaining: 5, restEndsAt: endsAt, firedFor: nil))
    }

    /// No rest period (restEndsAt nil) → never fire, even at 0.
    func testDoesNotFire_whenNoRestPeriod() {
        XCTAssertFalse(RestCue.shouldFire(remaining: 0, restEndsAt: nil, firedFor: nil))
    }

    /// Already fired for THIS restEndsAt → do not fire again (idempotent across re-renders).
    func testDoesNotRefire_forSameRestEndsAt() {
        XCTAssertFalse(RestCue.shouldFire(remaining: 0, restEndsAt: endsAt, firedFor: endsAt))
    }

    /// A NEW/adjusted restEndsAt re-arms the cue even if we fired for the old one.
    func testRefires_forNewRestEndsAt_afterAdjust() {
        XCTAssertTrue(RestCue.shouldFire(remaining: 0, restEndsAt: laterEndsAt, firedFor: endsAt))
    }
}
