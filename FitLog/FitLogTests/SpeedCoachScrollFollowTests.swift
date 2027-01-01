import XCTest
@testable import FitLog

/// P7 — THE FOLLOW RULE of Coach's conversation (`CoachScrollFollow`, docs/features/coach.md "The thread"): when the
/// screen keeps the newest text in view and when it leaves the user where they are. Pure value logic: no view, no clock.
///
/// PLANTS: a rule that always follows → `testUserScrolledAway_…` RED; one that never follows again after the user
/// scrolled away → `testUserScrolledBack_…` and `testUserSentQuestion_…` RED; one that listens to the app's own moves →
/// `testAppMove_…` RED.
@MainActor
final class SpeedCoachScrollFollowTests: XCTestCase {

    /// P7 — it follows when made: each opening of Coach starts at the newest text. PLANT: starting not following → RED.
    func testFollowsWhenMade() {
        XCTAssertTrue(CoachScrollFollow().follows)
    }

    /// P7 — the user scrolled to 41 points from the end: it does not follow. PLANT: a rule that always follows, or a
    /// wider limit → RED.
    func testUserScrolledAway_to41_doesNotFollow() {
        var follow = CoachScrollFollow()
        follow.userScrolled(distanceFromEnd: 41)
        XCTAssertFalse(follow.follows)
    }

    /// P7 — at 40 points it follows, from the start and after having been away at 41. PLANT: a rule that stops at exactly
    /// 40, or never follows again → RED.
    func testUserScrolledBack_to40_follows() {
        var follow = CoachScrollFollow()
        follow.userScrolled(distanceFromEnd: 40)
        XCTAssertTrue(follow.follows, "40 points from the end still counts as the end")

        follow.userScrolled(distanceFromEnd: 41)
        XCTAssertFalse(follow.follows, "away at 41")
        follow.userScrolled(distanceFromEnd: 40)
        XCTAssertTrue(follow.follows, "and back at 40")
    }

    /// P7 — the user scrolled away and then sent a question: it follows. PLANT: a rule that never follows again after the
    /// user scrolled away → RED.
    func testUserSentQuestion_afterScrollingAway_follows() {
        var follow = CoachScrollFollow()
        follow.userScrolled(distanceFromEnd: 500)
        XCTAssertFalse(follow.follows, "away at 500")
        follow.userSentQuestion()
        XCTAssertTrue(follow.follows)
    }

    /// P7 — a move the app made itself changes nothing, to any distance, while following and while not. PLANT: an app
    /// move treated as the user's → RED.
    func testAppMove_toAnyDistance_changesNothing() {
        for distance: CGFloat in [0, 41, 5000] {
            var following = CoachScrollFollow()
            following.appScrolled(distanceFromEnd: distance)
            XCTAssertTrue(following.follows, "still following after an app move to \(distance)")

            var away = CoachScrollFollow()
            away.userScrolled(distanceFromEnd: 500)
            away.appScrolled(distanceFromEnd: distance)
            XCTAssertFalse(away.follows, "still not following after an app move to \(distance)")
        }
    }
}
