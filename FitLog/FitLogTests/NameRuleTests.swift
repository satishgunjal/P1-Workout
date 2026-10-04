import XCTest
@testable import FitLog

/// THE app-wide "same name" rule (operator decision 2026-10-02) — `NameRule`, shared by routine names
/// (`RoutineNameRule`, LOCKED #13 amended) and custom-exercise names (`CustomExerciseNameRule`). Pure: plain
/// (id, name) candidates, no store.
@MainActor
final class NameRuleTests: XCTestCase {

    private func candidates(_ names: String...) -> [NameRule.Candidate] {
        names.enumerated().map { NameRule.Candidate(id: "id\($0.offset)", name: $0.element) }
    }

    // MARK: - PLANT-AND-CATCH TARGETS (code-level)

    /// Case, space AND punctuation variants are ONE name. PLANT: key keeps punctuation (e.g. lowercase-only, or
    /// trim + collapse whitespace like the old routine rule) → RED on the hyphen/underscore/no-space variants.
    func testSameName_ignoresCaseSpacesAndPunctuation() {
        let all = candidates("Pull-up", "Push Day")
        for variant in ["Pull-up", "pull-up", "Pullup", "pull up", "PULL UP", "Pull - Up", "pull_up", "  pull.up "] {
            XCTAssertEqual(NameRule.conflict(for: variant, among: all)?.name, "Pull-up", "‘\(variant)’ is “Pull-up”")
        }
        for variant in ["Push-Day", "PushDay", "push   day", "push_day!"] {
            XCTAssertEqual(NameRule.decision(for: variant, among: all), .taken(existing: "Push Day"), "‘\(variant)’")
        }
    }

    /// A name that merely CONTAINS another is a different name. PLANT: match on "contains" / prefix → RED.
    func testContainingName_isDifferent() {
        let all = candidates("Pull-up", "Push Day")
        XCTAssertNil(NameRule.conflict(for: "Pull-up Assist Band", among: all))
        XCTAssertNil(NameRule.conflict(for: "Push Day 2", among: all))
        XCTAssertEqual(NameRule.decision(for: " Pull-up Assist Band ", among: all), .available(name: "Pull-up Assist Band"),
                       "available names come back trimmed")
    }

    /// A name with no letter or digit has NOTHING to compare — it is no name: `.empty` (Save disabled, no message),
    /// never `.available`. PLANT: drop the blank check → RED ("---" becomes available).
    func testBlankKey_isNoName() {
        let all = candidates("Push Day")
        for blank in ["", "   ", "---", "!!", " - _ . "] {
            XCTAssertTrue(NameRule.isBlank(blank), "‘\(blank)’ is blank")
            XCTAssertEqual(NameRule.decision(for: blank, among: all), .empty, "‘\(blank)’ → no name")
            XCTAssertNil(NameRule.conflict(for: blank, among: candidates("---")), "a blank name never conflicts")
        }
        XCTAssertFalse(NameRule.isBlank("A"))
        XCTAssertFalse(NameRule.isBlank("5x5"))
    }

    /// The item being renamed is excluded by id, so a case/punctuation change of its OWN name is allowed, while
    /// ANOTHER item's name is still taken. PLANT: ignore excludingID → RED.
    func testOwnID_isExcluded() {
        let all = candidates("Push Day", "Legs")
        XCTAssertEqual(NameRule.decision(for: "push-day", excludingID: "id0", among: all), .available(name: "push-day"))
        XCTAssertEqual(NameRule.decision(for: "LEGS", excludingID: "id0", among: all), .taken(existing: "Legs"))
    }

    /// "The same name" for uniqueness IS "the same name" for Coach's exercise lookup: the key is the matcher's own
    /// joined form, and every pair the rule calls the same resolves CONFIDENTLY to that exercise via the matcher's
    /// exact/joined layers. PLANT: re-implement `NameRule.key` independently (e.g. without dropping punctuation) → RED.
    func testKey_agreesWithTheExerciseMatcher() {
        let samples = ["Pull-up", "Pullup", "pull up", "Push-Day", "Bench Press", "bench-press", "Dead Lift", "Deadlift",
                       "Overhead Press", "Pull-up Assist Band", "5x5 Squat", "Leg Press"]
        for s in samples {
            XCTAssertEqual(NameRule.key(s), ExerciseMatcher.joined(s), "‘\(s)’")
        }
        let pairs = [("Pullup", "Pull-up"), ("pull up", "Pull-up"), ("bench-press", "Bench Press"), ("Dead Lift", "Deadlift")]
        for (input, name) in pairs {
            XCTAssertEqual(NameRule.key(input), NameRule.key(name), "the rule calls ‘\(input)’ and ‘\(name)’ the same")
            let match = ExerciseMatcher.match(input, in: [ExerciseMatcher.Candidate(id: "x", name: name, isArchived: false)])
            XCTAssertEqual(match, .confident(ExerciseMatcher.Candidate(id: "x", name: name, isArchived: false), via: .exact),
                           "the matcher resolves ‘\(input)’ to ‘\(name)’ the same way")
        }
    }
}
