import XCTest
@testable import FitLog

/// P13 of feature "coach-stops-ghost-screen-corrections" (slice 5) — the earlier-answers paragraph is in Coach's
/// instructions (decision 15; coach-scope-16).
///
/// `CoachSystemPrompt.text` holds decision 15's paragraph exactly once, character for character, as its third
/// paragraph — after the tools-first paragraph and before the arithmetic paragraph — and the prompt has
/// fifteen paragraphs. The other paragraphs are pinned in `AgentHealthPromptTests.testEveryOtherParagraph_isUnchanged`;
/// the version in `AgentLayeringTests.testPromptVersion_isCoachScope17`. String-level only: whether Coach follows the
/// paragraph is measured on the phone.
///
/// The expected paragraph is a LITERAL copy, never read from the constant, so an edit to it turns a test RED.
final class CoachPromptEarlierAnswersTests: XCTestCase {

    /// Decision 15's paragraph, character for character.
    private let earlierAnswersParagraph = #"Your earlier answers in this conversation were written from the data as it stood then, and the log may have changed since. When a tool result now differs from something you said earlier, give the current figure and carry on; do not announce a correction or apologise for it. Point out an earlier mistake only when the user would otherwise act on a wrong figure, and then in one short sentence."#

    /// PLANT: drop the paragraph, change one word of it, or paste it twice → RED.
    func testEarlierAnswersParagraph_isDecision15Exactly_once() {
        let text = CoachSystemPrompt.text
        XCTAssertTrue(text.contains(earlierAnswersParagraph), "the prompt holds decision 15's paragraph exactly")
        XCTAssertEqual(text.components(separatedBy: earlierAnswersParagraph).count - 1, 1, "…exactly once")
    }

    /// PLANT: move the paragraph to any other place, or drop or add a paragraph → RED.
    func testEarlierAnswersParagraph_isTheThirdParagraph() {
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        XCTAssertEqual(paragraphs[2], earlierAnswersParagraph, "the earlier-answers paragraph is the third")
    }

    /// RENAMED from testEarlierAnswersParagraph_standsBetweenToolsFirstAndResolveExercise (coach-scope-17): decision
    /// 21's arithmetic paragraph now stands straight after it, so the paragraph after it is the arithmetic one.
    /// PLANT: put the paragraph anywhere but between the tools-first and the arithmetic paragraphs → RED.
    func testEarlierAnswersParagraph_standsBetweenToolsFirstAndArithmetic() {
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        XCTAssertTrue(paragraphs[1].hasPrefix("When a question touches their training"),
                      "the tools-first paragraph stands before it")
        XCTAssertTrue(paragraphs[3].hasPrefix("Never do arithmetic in your head"),
                      "the arithmetic paragraph stands after it")
    }
}
