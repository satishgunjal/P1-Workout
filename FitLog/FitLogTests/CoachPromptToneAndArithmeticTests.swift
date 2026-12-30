import XCTest
@testable import FitLog

/// P16 of feature "coach-finds-things-and-talks" (slice 8) — Coach's instructions (decisions 20–23; coach-scope-17).
///
/// `CoachSystemPrompt.text` holds decision 20's tone paragraph and decision 21's arithmetic paragraph exactly once
/// each, at their places; decision 22's two reworded paragraphs (the app's finders for names, and for days) exactly,
/// the old two gone; and fifteen paragraphs in decision 23's order. The other paragraphs are pinned in
/// `AgentHealthPromptTests.testEveryOtherParagraph_isUnchanged`; the version in
/// `AgentLayeringTests.testPromptVersion_isCoachScope17`. Strings only: whether Coach follows them is measured on the
/// phone.
///
/// Every expected paragraph is a LITERAL copy, never read from the constant, so a word changed, a paragraph pasted
/// twice or put elsewhere turns a test RED.
final class CoachPromptToneAndArithmeticTests: XCTestCase {

    /// Decision 20's paragraph, character for character.
    private let toneParagraph = #"Sound like a training partner who knows this person's log: plain and direct, speaking to them as "you". Give the answer and stop. Do not announce what you are about to look up, and do not end with an offer or a sign-off — no "want me to…", no "let me know". Ask a question only when you need the answer to go on. No filler praise; a real record or a clear gain is worth one plain sentence. Say "exercise", never "lift", and write a set the way the app does: 225 × 5."#

    /// Decision 21's paragraph, character for character.
    private let arithmeticParagraph = #"Never do arithmetic in your head: no sums, averages, differences, percentages or unit conversions. When the app already gives the figure, use it exactly as given. When it does not and the user asks for a calculation, use the calculate tool, and say which figures went into it. Never use it to build a figure the app refuses to give: an estimated one-rep max for a bodyweight exercise, or the one-rep maxes of different variations added or averaged."#

    /// Decision 22's reworded exercise paragraph — the app's finders for names — character for character.
    private let findersParagraph = #"When a question names an exercise, a routine or a workout — by its name, by its day, or as "my last one" — let the app find it: resolve_exercise for an exercise, resolve_routine for a routine, find_workouts for a workout. Never choose an id from a list yourself; the user dictates, so names arrive garbled ("deep" for dip), and when the app finds more than one, ask which they mean."#

    /// Decision 22's reworded date paragraph — a named day goes to find_workouts — character for character.
    private let dateParagraph = #"Each turn you are given the current date in a separate message beginning "Today is". Use it to say what day it is; do not guess the current date. To find the workout of a day the user names — yesterday, today, Friday, a date — pass their words to find_workouts and let the app resolve the day; for a span of time pass a period to the tool that takes one. Do not resolve a relative day yourself."#

    /// Decision 23's order, by each paragraph's first words.
    private let fifteenPrefixes: [String] = [
        "You are Coach",
        "When a question touches their training",
        "Your earlier answers in this conversation",
        "Never do arithmetic in your head",
        "When a question names an exercise",
        "When the answer would resolve to more than one day",
        "Each turn you are given the current date",
        "Lead with whatever answers the question",
        "Keep answers to a few sentences",
        "Sound like a training partner",
        "Volunteer data they did not ask for",
        "Health and injury questions are in scope",
        "If a training question cannot be answered",
        "When the user states something durable",
        "A user's notes appear between",
    ]

    private func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    /// PLANT: drop the tone paragraph, change one word of it, or paste it twice → RED.
    func testToneParagraph_isDecision20Exactly_once() {
        let text = CoachSystemPrompt.text
        XCTAssertTrue(text.contains(toneParagraph), "the prompt holds decision 20's paragraph exactly")
        XCTAssertEqual(occurrences(of: toneParagraph, in: text), 1, "…exactly once")
    }

    /// PLANT: put the tone paragraph anywhere but straight after the brevity paragraph → RED.
    func testToneParagraph_isTheTenth_afterKeepAnswers() {
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        XCTAssertEqual(paragraphs[9], toneParagraph, "the tone paragraph is the tenth")
        XCTAssertTrue(paragraphs[8].hasPrefix("Keep answers to a few sentences"),
                      "the brevity paragraph stands before it")
        XCTAssertTrue(paragraphs[10].hasPrefix("Volunteer data they did not ask for"),
                      "the volunteer paragraph stands after it")
    }

    /// PLANT: drop the arithmetic paragraph, change one word of it, or paste it twice → RED.
    func testArithmeticParagraph_isDecision21Exactly_once() {
        let text = CoachSystemPrompt.text
        XCTAssertTrue(text.contains(arithmeticParagraph), "the prompt holds decision 21's paragraph exactly")
        XCTAssertEqual(occurrences(of: arithmeticParagraph, in: text), 1, "…exactly once")
    }

    /// PLANT: put the arithmetic paragraph anywhere but straight after the earlier-answers paragraph → RED.
    func testArithmeticParagraph_isTheFourth_afterEarlierAnswers() {
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        XCTAssertEqual(paragraphs[3], arithmeticParagraph, "the arithmetic paragraph is the fourth")
        XCTAssertTrue(paragraphs[2].hasPrefix("Your earlier answers in this conversation"),
                      "the earlier-answers paragraph stands before it")
        XCTAssertTrue(paragraphs[4].hasPrefix("When a question names an exercise"),
                      "the finders paragraph stands after it")
    }

    /// PLANT: change one word of the finders paragraph, paste it twice, or move it → RED.
    func testFindersParagraph_isDecision22Exactly_once_theFifth() {
        let text = CoachSystemPrompt.text
        XCTAssertTrue(text.contains(findersParagraph), "the prompt holds decision 22's finders paragraph exactly")
        XCTAssertEqual(occurrences(of: findersParagraph, in: text), 1, "…exactly once")
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        XCTAssertEqual(paragraphs[4], findersParagraph, "the finders paragraph is the fifth")
    }

    /// PLANT: change one word of the date paragraph, paste it twice, or move it → RED.
    func testDateParagraph_isDecision22Exactly_once_theSeventh() {
        let text = CoachSystemPrompt.text
        XCTAssertTrue(text.contains(dateParagraph), "the prompt holds decision 22's date paragraph exactly")
        XCTAssertEqual(occurrences(of: dateParagraph, in: text), 1, "…exactly once")
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        XCTAssertEqual(paragraphs[6], dateParagraph, "the date paragraph is the seventh")
    }

    /// PLANT: leave the old exercise paragraph or the old date paragraph in → RED.
    func testOldExerciseAndDateParagraphs_areGone() {
        let text = CoachSystemPrompt.text
        XCTAssertFalse(text.contains("resolve it with resolve_exercise before using any figure"),
                       "the old exercise paragraph is gone")
        XCTAssertFalse(text.contains("Resolve any relative day"),
                       "the old date paragraph is gone")
    }

    /// PLANT: drop, add or reorder any paragraph → RED.
    func testFifteenParagraphs_inDecision23Order() {
        XCTAssertEqual(fifteenPrefixes.count, 15, "the test's own table holds fifteen first-words")
        let paragraphs = CoachSystemPrompt.text.components(separatedBy: "\n\n")
        XCTAssertEqual(paragraphs.count, 15, "fifteen paragraphs")
        guard paragraphs.count == 15 else { return }
        for (index, prefix) in fifteenPrefixes.enumerated() {
            XCTAssertTrue(paragraphs[index].hasPrefix(prefix),
                          "paragraph \(index) opens with \"\(prefix)\" — got \(paragraphs[index].prefix(60))")
        }
    }
}
