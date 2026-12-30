import XCTest
@testable import FitLog

/// P8 — THE DESCRIPTION IS WRITTEN FROM THE APP. `AgentThings.block` equals decision 12's text with {names} the
/// bundled catalog's names in sort order, {areas} built from the catalog's categories, {kinds} the four load kinds
/// with their fixed words and {limit} the variation-limit constant, then (decision 14) an empty line and the list of
/// what Coach cannot do; it holds no variation's default value.
/// PLANT: a name, an area or the limit typed by hand that differs from the app's value → RED.
@MainActor
final class AgentThingsTests: XCTestCase {

    /// The template, character for character, with the four values filled HERE from the app's own sources.
    private func expectedBlock() -> String {
        let bundled = ExerciseCatalog.bundled.sorted { $0.sortOrder < $1.sortOrder }
        let names = bundled.map { $0.name }.joined(separator: ", ")
        let areas = ["lower", "upper_push", "upper_pull"].map { area in
            let members = bundled.filter { $0.category == area }.map { $0.name }.joined(separator: ", ")
            return "\(area) (\(members))"
        }.joined(separator: ", ")
        let phrases: [String: String] = [
            "external": "a weight, logged as a total",
            "externalAdded": "bodyweight, with weight added or assistance",
            "stack": "a machine's pin position, no weight",
            "band": "a band, no weight",
        ]
        let kinds = LoadKindOption.allCases.map { "\($0.rawValue) (\(phrases[$0.rawValue] ?? "MISSING"))" }
            .joined(separator: ", ")
        let limit = "\(CustomExerciseVariationLimit.maxDimensions)"
        return """
        THE APP'S THINGS — what each word means in this app:
        - Workout: one training session. At most one is in progress; every other is finished and belongs to one day. A tool result's "session" is a workout.
        - Set: one set of one exercise in a workout: its reps and its load. A set is a working set or a warm-up; a warm-up never counts in volume, records or set counts. RIR is the reps in reserve the user logged for a set, when they logged one.
        - Exercise: built-in or custom. The built-in exercises are \(names). A custom exercise is one the user made.
        - Body area: \(areas). A custom exercise has no body area.
        - Load kind: how an exercise's load is expressed: \(kinds).
        - Variation: one combination of an exercise's choices, such as its grip or its angle. Every set belongs to exactly one variation, and figures of different variations are never added together or compared as one. A custom exercise has at most \(limit) kinds of choice.
        - Routine: a named template, a list of exercises with their variations. It holds no sets, no targets and no progression. The days it names are the days it is usually done on, never a schedule.
        - Weigh-in: one body weight the user logged in this app, with its date and time.
        - Personal record: for one variation, its best estimated one-rep max, heaviest load, best volume or most reps in a working set.
        - Unit: the user's display unit, kg or lbs. Every weight in a tool result is already in it.
        - Period: a span of whole days. A workout belongs to a period by its day.
        """
    }

    /// The list of what Coach cannot do (decision 14) that closes the block — typed here as literals, never read
    /// from `CoachLimits`: the heading, then each of the twelve lines after "\n- ".
    private func expectedLimitsList() -> String {
        let lines = [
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
        return "WHAT YOU CANNOT DO \u{2014} when asked for one of these, say its line as one sentence, name the place, and stop: no long apology, and no workaround that does not exist."
            + lines.map { "\n- " + $0 }.joined()
    }

    /// (1) The block is the template filled from the app, then an empty line and the limits list — character for
    /// character, no trailing newline.
    func testBlock_equalsTheTemplate_filledFromTheApp() throws {
        XCTAssertEqual(LoadKindOption.allCases.map { $0.rawValue }, ["external", "externalAdded", "stack", "band"],
                       "the four load kinds, in their order")
        XCTAssertEqual(AgentThings.block, expectedBlock() + "\n\n" + expectedLimitsList())
        XCTAssertFalse(AgentThings.block.hasSuffix("\n"), "no trailing newline")
        let things = try XCTUnwrap(AgentThings.block.components(separatedBy: "\n\n").first)
        XCTAssertEqual(things.components(separatedBy: "\n").count, 12, "a heading and eleven lines before the list")
        XCTAssertTrue(AgentThings.block.hasPrefix("THE APP'S THINGS \u{2014} what each word means"),
                      "an em dash with a space each side")
    }

    /// (2) Today's filled values, pinned as literals.
    func testBlock_todaysValues() {
        let b = AgentThings.block
        XCTAssertTrue(b.contains("The built-in exercises are Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip."), b)
        XCTAssertTrue(b.contains("- Body area: lower (Squat, Deadlift), upper_push (Bench Press, Overhead Press, Dip), upper_pull (Pull-up)."), b)
        XCTAssertTrue(b.contains("at most 2 kinds of choice."), b)
        XCTAssertTrue(b.contains("- Load kind: how an exercise's load is expressed: external (a weight, logged as a total), externalAdded (bodyweight, with weight added or assistance), stack (a machine's pin position, no weight), band (a band, no weight)."), b)
    }

    /// (3) No bundled dimension's default value appears in the block (case-insensitive, as a whole word).
    func testBlock_namesNoVariationDefault() {
        let lower = AgentThings.block.lowercased()
        let defaults = ExerciseCatalog.bundled.flatMap { $0.dimensions }.map { $0.defaultValue }
        XCTAssertFalse(defaults.isEmpty, "the catalog has defaults to check")
        for value in Set(defaults) {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: value.lowercased()) + "\\b"
            XCTAssertNil(lower.range(of: pattern, options: .regularExpression),
                         "the default '\(value)' must not appear in the block")
        }
    }
}
