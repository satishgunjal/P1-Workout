import XCTest
@testable import FitLog

/// P10 — WHICH EXCHANGES COACH BUILDS (`CoachThreadWindow`, docs/features/coach.md "The thread"): the newest 20 when it
/// opens, the 20 before the first built one at each arrival at the top, and none leaves. Pure value logic on exchanges
/// 1, 2, 3 …: no view, no model.
///
/// PLANTS: a window of another size → `testOpening_…` RED; one that is always "the last 20", so that the oldest built
/// exchange leaves when a new one settles → `testSettledWhileOpen_…` RED; one that adds the wrong 20 → `testArrivals_…`
/// RED; an arrival counted at the first layout, or again while the list stays near the top → `testDistance_…` RED.
@MainActor
final class SpeedCoachThreadWindowTests: XCTestCase {

    /// A conversation of `count` exchanges, oldest first.
    private func thread(_ count: Int) -> [Int] { Array(0..<count).map { $0 + 1 } }

    /// Coach just opened on a conversation of `count` exchanges.
    private func opened(_ count: Int) -> CoachThreadWindow {
        var window = CoachThreadWindow()
        window.opened(count: count)
        return window
    }

    private func built(_ window: CoachThreadWindow, of count: Int) -> [Int] {
        Array(window.built(of: thread(count)))
    }

    // MARK: - At opening, and at each arrival

    /// P10 — 45 exchanges: 26 to 45 at opening, in order, and the same before Coach has said that it opened. PLANT: 19 or
    /// 21 of them, the oldest 20, or the newest first → RED.
    func testOpening_with45_buildsTheNewest20() {
        XCTAssertEqual(built(CoachThreadWindow(), of: 45), Array(26...45), "before the opening is reported")
        XCTAssertEqual(built(opened(45), of: 45), Array(26...45))
    }

    /// P10 — one arrival at the top builds 6 to 45, two build 1 to 45, a third changes nothing. PLANT: another number
    /// added, the wrong 20, or a step past the first exchange → RED.
    func testArrivals_with45_addThe20Before_backToTheFirst() {
        var window = opened(45)
        XCTAssertTrue(window.arrivedAtTop(), "the first arrival adds")
        XCTAssertEqual(built(window, of: 45), Array(6...45), "after one arrival")
        XCTAssertTrue(window.arrivedAtTop(), "the second arrival adds")
        XCTAssertEqual(built(window, of: 45), Array(1...45), "after two arrivals")

        let whole = window
        XCTAssertFalse(window.arrivedAtTop(), "nothing is earlier")
        XCTAssertEqual(window, whole, "a third arrival changes nothing")
        XCTAssertEqual(built(window, of: 45), Array(1...45), "after three arrivals")
    }

    /// P10 — 12 exchanges: all 12, and an arrival changes nothing. PLANT: a start below the first exchange → a crash.
    func testOpening_with12_buildsAll_andAnArrivalChangesNothing() {
        var window = opened(12)
        XCTAssertEqual(built(window, of: 12), Array(1...12))
        XCTAssertFalse(window.arrivedAtTop(), "nothing is earlier")
        XCTAssertEqual(built(window, of: 12), Array(1...12))
    }

    // MARK: - While Coach is open

    /// P10 — an exchange that settles while Coach is open joins at the end and none leaves: 45 and one more give 26 to
    /// 46; 12 that gain 10 give all 22. PLANT: a window that is always the last 20 → RED.
    func testSettledWhileOpen_joinsAtTheEnd_andNoneLeaves() {
        XCTAssertEqual(built(opened(45), of: 46), Array(26...46))
        XCTAssertEqual(built(opened(12), of: 22), Array(1...22))
    }

    /// P10 — each opening starts again with the newest 20, whatever the one before had built; within one opening a second
    /// report of it takes nothing away. PLANT: a window kept across openings, or a second report that fixes the start
    /// again → RED.
    func testOpenedAgain_withAFreshValue_buildsTheNewest20Again() {
        var before = opened(45)
        before.arrivedAtTop()
        before.opened(count: 45)
        XCTAssertEqual(built(before, of: 45), Array(6...45), "the same opening reported twice")

        XCTAssertEqual(built(opened(45), of: 45), Array(26...45), "a new opening")
    }

    /// P10 — a thread that became shorter never crashes, and its newest ones are built. PLANT: a start that is not held
    /// inside the thread → a crash.
    func testShorterThread_thanTheFirstBuiltPosition_doesNotCrash() {
        let window = opened(45)
        XCTAssertEqual(built(window, of: 30), Array(11...30))
        XCTAssertEqual(built(window, of: 10), Array(1...10))
        XCTAssertEqual(built(window, of: 0), [])
    }

    // MARK: - What an arrival is

    /// P10 — the very first report, at distance 0, is no arrival: the list stands at its top before Coach has moved to the
    /// end. PLANT: an arrival at every report of 300 or less → RED.
    func testDistance_0AsTheFirstReport_isNoArrival() {
        var window = opened(45)
        XCTAssertFalse(window.listMoved(distanceFromTop: 0))
        XCTAssertEqual(built(window, of: 45), Array(26...45))
    }

    /// P10 — from 3000 to 301 points is no arrival, from 3000 to 300 is one. PLANT: another limit → RED.
    func testDistance_from3000_to301IsNone_to300IsOne() {
        var window = opened(45)
        XCTAssertFalse(window.listMoved(distanceFromTop: 3000))
        XCTAssertFalse(window.listMoved(distanceFromTop: 301))
        XCTAssertEqual(built(window, of: 45), Array(26...45), "at 301")

        window = opened(45)
        XCTAssertFalse(window.listMoved(distanceFromTop: 3000))
        XCTAssertTrue(window.listMoved(distanceFromTop: 300))
        XCTAssertEqual(built(window, of: 45), Array(6...45), "at 300")
    }

    /// P10 — after an arrival, 300, 100 and 0 are no second one; away to 301 and back to 300 is the next. PLANT: an
    /// arrival at every move near the top, or only one per opening → RED.
    func testDistance_afterAnArrival_theNextOnlyOnceTheListHasBeenAway() {
        var window = opened(45)
        XCTAssertFalse(window.listMoved(distanceFromTop: 3000))
        XCTAssertTrue(window.listMoved(distanceFromTop: 300), "the first arrival")
        for distance: CGFloat in [300, 100, 0] {
            XCTAssertFalse(window.listMoved(distanceFromTop: distance), "still at the top, at \(distance)")
        }
        XCTAssertEqual(built(window, of: 45), Array(6...45), "one arrival so far")

        XCTAssertFalse(window.listMoved(distanceFromTop: 301), "away")
        XCTAssertTrue(window.listMoved(distanceFromTop: 300), "the next arrival")
        XCTAssertEqual(built(window, of: 45), Array(1...45), "two arrivals")
    }
}
