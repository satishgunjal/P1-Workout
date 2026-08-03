import XCTest
@testable import FitLog

/// Compare-and-consume for the notification-tap route (`AppRouter`). A tap bumps a monotonic
/// token; the consumer reconciles it on change AND on appear, so a token bumped while the
/// consumer was UNMOUNTED is still applied on return, and one already handled is not re-applied.
/// The actual tap delivery is device-only; only the reconciliation decision/state is tested.
final class AppRouterTests: XCTestCase {

    // MARK: - Pure decision (the three cases)

    /// (1) Token bumped while the consumer was ABSENT → on return it is a NEW token → applied
    ///     (given an active session), and the marker advances to it.
    func testDecide_newTokenWhileAbsent_appliesOnReturn() {
        let d = AppRouter.decideOpenRoute(currentToken: 1, lastConsumed: 0, hasActiveSession: true)
        XCTAssertTrue(d.open)
        XCTAssertEqual(d.newLastConsumed, 1)
    }

    /// (2) Token bumped while PRESENT → applied once; a second reconcile of the SAME token is a
    ///     no-op (not doubled).
    func testDecide_sameTokenTwice_appliesOnceNotDoubled() {
        let first = AppRouter.decideOpenRoute(currentToken: 1, lastConsumed: 0, hasActiveSession: true)
        XCTAssertTrue(first.open)
        // Reconcile again with the marker now advanced to 1 → not a new token → no re-open.
        let second = AppRouter.decideOpenRoute(currentToken: 1, lastConsumed: first.newLastConsumed,
                                               hasActiveSession: true)
        XCTAssertFalse(second.open)
        XCTAssertEqual(second.newLastConsumed, 1)
    }

    /// (3) An already-consumed token → NOT re-applied on a later unrelated re-mount
    ///     (current == last consumed), and never goes backwards.
    func testDecide_alreadyConsumed_notReappliedOnRemount() {
        let d = AppRouter.decideOpenRoute(currentToken: 3, lastConsumed: 3, hasActiveSession: true)
        XCTAssertFalse(d.open)
        XCTAssertEqual(d.newLastConsumed, 3)
    }

    /// Guard preserved: a NEW token but NO active session → do not open, yet still CONSUME the
    /// token (marker advances) so a handled-but-session-less tap isn't re-evaluated later.
    func testDecide_newTokenNoActiveSession_consumesWithoutOpening() {
        let d = AppRouter.decideOpenRoute(currentToken: 2, lastConsumed: 1, hasActiveSession: false)
        XCTAssertFalse(d.open)
        XCTAssertEqual(d.newLastConsumed, 2, "the tap is consumed even with no session to open")
    }

    // MARK: - Stateful funnel on the singleton (request → consume)

    /// End-to-end via the shared router: bump (simulating a tap while absent), then reconcile on
    /// return applies once and only once.
    @MainActor
    func testConsumeOpenRoute_appliesBumpedTokenOnceViaSingleton() {
        let router = AppRouter.shared
        // Reconcile away any token left by earlier taps so this test starts from a consumed state.
        _ = router.consumeOpenRoute(hasActiveSession: false)
        XCTAssertFalse(router.consumeOpenRoute(hasActiveSession: true),
                       "no new token pending → nothing to open")

        router.requestOpenActiveWorkout()   // a tap arrives (consumer 'absent')
        XCTAssertTrue(router.consumeOpenRoute(hasActiveSession: true),
                      "new token + active session → open on return")
        XCTAssertFalse(router.consumeOpenRoute(hasActiveSession: true),
                       "same token already consumed → not re-applied")
    }
}
