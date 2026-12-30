import XCTest
@testable import FitLog

/// P5 — the app matches a routine's name (feature "coach-finds-things-and-talks", decision 8; agent-layer A28). PURE:
/// `AgentRoutineMatcher.match` over hand-built candidates, no store. A match that picks the first of two close names, or
/// one that matches on the shared word "day" alone, turns these RED.
final class AgentRoutineMatcherTests: XCTestCase {

    private typealias C = AgentRoutineMatcher.Candidate

    private let pushDayA = C(id: "a", name: "Push Day A")
    private let pullDay = C(id: "p", name: "Pull Day")
    private let pushDayB = C(id: "b", name: "Push Day B")

    /// "pull day" (the same name), "pullday" (the same name, joined) and "pool day" (by words: pool sounds like pull)
    /// are each confident for Pull Day.
    func testPullDay_saidThreeWays_isConfidentForPullDay() {
        for said in ["pull day", "pullday", "pool day"] {
            XCTAssertEqual(AgentRoutineMatcher.match(said, in: [pushDayA, pullDay]), .confident(pullDay),
                           "'\(said)' is not confident for Pull Day")
        }
    }

    /// "leg day" matches no routine: "leg" matches no word of either name, and the shared word "day" never matches alone.
    func testLegDay_matchesNoRoutine() {
        XCTAssertEqual(AgentRoutineMatcher.match("leg day", in: [pushDayA, pullDay]), .miss,
                       "'leg day' matched a routine on the shared word 'day'")
    }

    /// "push day" fits both "Push Day A" and "Push Day B": ambiguous with exactly both, in their order — never the first.
    func testPushDay_withTwoCloseNames_isAmbiguousWithBoth() {
        XCTAssertEqual(AgentRoutineMatcher.match("push day", in: [pushDayA, pushDayB]), .ambiguous([pushDayA, pushDayB]),
                       "'push day' did not give both close names, in order")
    }

    /// "push day b" is Push Day B's own name: confident for the second.
    func testPushDayB_isConfidentForTheSecond() {
        XCTAssertEqual(AgentRoutineMatcher.match("push day b", in: [pushDayA, pushDayB]), .confident(pushDayB))
    }

    /// A word with no letters has no Soundex code, so it never sound-matches: "day 4" matches neither "Day 2" nor
    /// "Day 3", while "day 3" is confident for Day 3.
    func testWordWithNoLetters_neverSoundMatches() {
        let day2 = C(id: "2", name: "Day 2")
        let day3 = C(id: "3", name: "Day 3")
        XCTAssertEqual(AgentRoutineMatcher.match("day 4", in: [day2, day3]), .miss,
                       "'4' sound-matched another number (an empty Soundex code counted as equal)")
        XCTAssertEqual(AgentRoutineMatcher.match("day 3", in: [day2, day3]), .confident(day3))
    }
}
