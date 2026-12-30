import XCTest
@testable import FitLog

/// P10 — THE LIMITS LIST (string-level). The first system message holds decision 14's opening line and the twelve
/// "I can't" lines of section 3 exactly, in order, once each, closing the app's-things block and standing before the
/// memory block. Every expected line is TYPED HERE as a literal — never read from `CoachLimits`.
/// PLANT: a line changed by a word, two lines swapped, or a line dropped from the list → RED.
@MainActor
final class CoachLimitsTests: XCTestCase {

    private static let heading = "WHAT YOU CANNOT DO \u{2014} when asked for one of these, say its line as one sentence, name the place, and stop: no long apology, and no workaround that does not exist."

    private static let twelve = [
        "I can't turn App Lock on or off. You can do that in Settings, under Health and Privacy.",
        "I can't restore a backup or undo a restore. You can do that in Settings, under Backup and Restore.",
        "I can't export or back up your data. You can do that in Settings, under Backup and Restore.",
        "I can't delete all Coach data or clear the conversation. You can do that in Settings, under Coach.",
        "I can't change my own spending limit. You can change it in Settings, under Coach.",
        "I can't change your units, appearance or bar weight. You can do that in Settings, under General.",
        "I can't change or delete what I remember. You can do that in Settings, under Coach. I can offer to remember something you tell me.",
        "I can't set a routine's days. You do that on the routine's own screen.",
        "I can't backdate or edit a weigh-in. I can log a new one now, or delete one.",
        "I can't change a set's exercise or variation. Delete the set and log it again.",
        "I can't record or attach a voice note. You do that in the logger.",
        "I can't connect Apple Health. You can do that in Settings, under Health and Privacy.",
    ]

    /// The whole list as it must stand in the message: the heading, then each line after "\n- ".
    private static let expectedList = heading
        + "\n- " + twelve[0] + "\n- " + twelve[1] + "\n- " + twelve[2] + "\n- " + twelve[3]
        + "\n- " + twelve[4] + "\n- " + twelve[5] + "\n- " + twelve[6] + "\n- " + twelve[7]
        + "\n- " + twelve[8] + "\n- " + twelve[9] + "\n- " + twelve[10] + "\n- " + twelve[11]

    /// The things block's last line, followed by the empty line that opens the list.
    private static let periodLine = "- Period: a span of whole days. A workout belongs to a period by its day.\n\n"

    private func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    func testLines_areSectionThreesTwelve_inOrder() {
        XCTAssertEqual(Self.twelve.count, 12, "the test's own table holds twelve lines")
        XCTAssertEqual(CoachLimits.lines, Self.twelve, "the twelve lines, character for character, in order")
        XCTAssertEqual(CoachLimits.heading, Self.heading, "the opening line, an em dash with a space each side")
    }

    func testFirstSystemMessage_holdsTheOpeningLineAndTheTwelveLines_onceEach_inOrder() {
        let m = CoachSystemPrompt.withMemory([])
        XCTAssertTrue(m.contains(Self.periodLine + Self.expectedList),
                      "the list follows the things block's last line after an empty line, every line in order")
        XCTAssertTrue(m.hasSuffix(Self.expectedList), "with no memory, the message ends with the list")
        XCTAssertFalse(m.hasSuffix("\n"), "no trailing newline")
        XCTAssertEqual(occurrences(of: Self.heading, in: m), 1, "the opening line occurs once")
        for line in Self.twelve {
            XCTAssertEqual(occurrences(of: line, in: m), 1, "once: \(line)")
        }
    }

    func testWithMemory_listStandsBeforeTheMemoryBlock() throws {
        let m = CoachSystemPrompt.withMemory(["Trains fasted in the morning."])
        XCTAssertEqual(occurrences(of: Self.expectedList, in: m), 1, "the list occurs once with memory stored")
        let list = try XCTUnwrap(m.range(of: Self.expectedList))
        let memory = try XCTUnwrap(m.range(of: "The user has stored these facts"), "the memory block's opening")
        XCTAssertTrue(list.upperBound < memory.lowerBound, "the list ends before the memory block begins")
        XCTAssertEqual(String(m[list.upperBound..<memory.lowerBound]), "\n\n",
                       "the memory block follows the list after an empty line")
        XCTAssertTrue(m.contains("Trains fasted in the morning."), "the stored fact is still there")
    }
}
