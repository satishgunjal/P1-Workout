import XCTest
import SwiftData
@testable import FitLog

/// Custom-exercise names are UNIQUE (operator decision 2026-10-02, reversing the B3 "duplicates allowed" rule):
/// `CustomExerciseNameRule` — the ONE custom-exercise caller of the shared `NameRule`, used by Coach (propose + confirm)
/// and the custom-exercise screen. Pure over plain `CustomExercise` values (never inserted) + the bundled catalog.
///
/// SCREEN COVERAGE, honestly: `CustomExerciseEditView` reads `decision(...)` directly (`.disabled(!canSave)`, the
/// footer shows `message`), so these tests pin what it renders; that the editor is WIRED to it is proven by the UI
/// test `CustomExercisesScreenshotTests.testAddExercise_builtInName_showsInlineMessage_andDisablesSave`.
@MainActor
final class CustomExerciseNameRuleTests: XCTestCase {

    private func custom(_ name: String, archived: Bool = false) -> CustomExercise {
        CustomExercise(name: name, dimensionsJSON: "[]", loadType: "barbell", loadKind: "external",
                       archivedAt: archived ? Date(timeIntervalSince1970: 1_800_000_000) : nil)
    }

    // MARK: - What counts as taken (PLANT-AND-CATCH TARGETS, code-level)

    /// Another ACTIVE custom exercise holds the name, in any case/spacing/punctuation. PLANT: drop customs from the
    /// holders → RED.
    func testTaken_activeCustomDuplicate() {
        let row = custom("Barbell Row")
        for candidate in ["Barbell Row", "barbell row", "Barbell-Row", "BarbellRow"] {
            XCTAssertEqual(CustomExerciseNameRule.clash(for: candidate, customs: [row]),
                           .custom(id: row.id, name: "Barbell Row", isArchived: false), "‘\(candidate)’")
        }
    }

    /// An ARCHIVED custom exercise's name still counts (operator decision 2). PLANT: filter archived out of the
    /// holders → RED.
    func testTaken_archivedCustomDuplicate() {
        let old = custom("Old Machine", archived: true)
        XCTAssertEqual(CustomExerciseNameRule.clash(for: "old-machine", customs: [old]),
                       .custom(id: old.id, name: "Old Machine", isArchived: true))
    }

    /// The six BUILT-IN names are reserved, including variants (operator decision 3). PLANT: drop the built-ins from
    /// the holders → RED.
    func testTaken_builtInNames_includingVariants() {
        let cases: [(String, String, String)] = [
            ("Pullup", "pull_up", "Pull-up"), ("pull up", "pull_up", "Pull-up"), ("bench press", "bench_press", "Bench Press"),
            ("BENCH-PRESS", "bench_press", "Bench Press"), ("Dead Lift", "deadlift", "Deadlift"),
            ("overhead press", "overhead_press", "Overhead Press"), ("squat", "squat", "Squat"), ("DIP", "dip", "Dip"),
        ]
        for (input, id, name) in cases {
            XCTAssertEqual(CustomExerciseNameRule.clash(for: input, customs: []), .builtIn(id: id, name: name), "‘\(input)’")
        }
    }

    /// A name that merely CONTAINS a built-in word is a different exercise — allowed. PLANT: match on contains → RED.
    func testContainsBuiltInWord_isAllowed() {
        for name in ["Pull-up Assist Band", "Leg Press", "Dip Belt Squat", "Bench Press Machine"] {
            XCTAssertNil(CustomExerciseNameRule.clash(for: name, customs: []), "‘\(name)’ is a different exercise")
        }
    }

    /// Rename excludes the exercise's OWN id (the editor renames on every save), but not anyone else's. PLANT: ignore
    /// excludingID → RED (its own name refused).
    func testRename_excludesOwnID_notOthers() {
        let row = custom("Barbell Row"), leg = custom("Leg Press")
        XCTAssertNil(CustomExerciseNameRule.clash(for: "BARBELL-ROW", excludingID: row.id, customs: [row, leg]))
        XCTAssertEqual(CustomExerciseNameRule.clash(for: "leg press", excludingID: row.id, customs: [row, leg]),
                       .custom(id: leg.id, name: "Leg Press", isArchived: false))
        XCTAssertEqual(CustomExerciseNameRule.clash(for: "Squat", excludingID: row.id, customs: [row, leg]),
                       .builtIn(id: "squat", name: "Squat"), "excluding its own id never frees a built-in name")
    }

    /// Unarchive is refused when the archived exercise's name is now held by ANOTHER exercise (or a built-in); an
    /// unclashing or already-active exercise is fine. PLANT: make unarchiveClash always nil → RED.
    func testUnarchive_refusedOnClash() {
        let archivedRow = custom("Row", archived: true)
        let activeRow = custom("row")
        XCTAssertEqual(CustomExerciseNameRule.unarchiveClash(for: archivedRow, customs: [archivedRow, activeRow]),
                       .custom(id: activeRow.id, name: "row", isArchived: false))
        XCTAssertNil(CustomExerciseNameRule.unarchiveClash(for: archivedRow, customs: [archivedRow]), "no clash → allowed")
        XCTAssertNil(CustomExerciseNameRule.unarchiveClash(for: activeRow, customs: [archivedRow, activeRow]),
                     "an ACTIVE exercise is not being unarchived")
        let legacyBench = custom("Bench Press", archived: true)   // pre-rule data (restore / old build)
        XCTAssertEqual(CustomExerciseNameRule.unarchiveClash(for: legacyBench, customs: [legacyBench]),
                       .builtIn(id: "bench_press", name: "Bench Press"))
    }

    // MARK: - The screen's decision (what the editor renders)

    /// Save is enabled ONLY for an available name; a taken or built-in name disables it AND carries the message; a
    /// blank name ("", "---") disables it with NO message; editing an exercise excludes its own name. PLANT: make
    /// `canSave` true for `.taken` → RED.
    func testScreenDecision_saveEnabledOnlyWhenAvailable_messageOnlyWhenTaken() {
        let row = custom("Barbell Row")
        let bench = CustomExerciseNameRule.decision(for: "Bench Press", customs: [row])
        XCTAssertEqual(bench, .taken(.builtIn(id: "bench_press", name: "Bench Press")))
        XCTAssertFalse(bench.canSave, "built-in → Save disabled")
        XCTAssertEqual(bench.message, "“Bench Press” is a built-in exercise.")
        XCTAssertFalse(CustomExerciseNameRule.decision(for: "barbell row", customs: [row]).canSave, "taken → disabled")
        XCTAssertEqual(CustomExerciseNameRule.decision(for: " Cable Row ", customs: [row]), .available(name: "Cable Row"))
        XCTAssertEqual(CustomExerciseNameRule.decision(for: "Barbell Row", excludingID: row.id, customs: [row]),
                       .available(name: "Barbell Row"), "editing: its own unchanged name saves")
        for blank in ["", "  ", "---"] {
            let d = CustomExerciseNameRule.decision(for: blank, customs: [row])
            XCTAssertEqual(d, .empty, "‘\(blank)’")
            XCTAssertNil(d.message, "a blank name shows no message")
        }
    }

    // MARK: - Wording (STRING-LEVEL — not a plant target)

    /// Coach's refusals EXTEND the screen's sentence; the unarchive refusal names what to rename first.
    func testWording_agentExtendsTheScreenSentence_unarchiveSaysWhatToRename() {
        let active = CustomExerciseNameRule.Holder.custom(id: "c1", name: "Row", isArchived: false)
        let archived = CustomExerciseNameRule.Holder.custom(id: "c2", name: "Row", isArchived: true)
        let builtIn = CustomExerciseNameRule.Holder.builtIn(id: "squat", name: "Squat")
        XCTAssertEqual(CustomExerciseNameRule.takenMessage(active), "An exercise called “Row” already exists.")
        XCTAssertEqual(CustomExerciseNameRule.takenMessage(archived), "An archived exercise is already called “Row”.")
        for h in [active, archived, builtIn] {
            XCTAssertTrue(CustomExerciseNameRule.agentCreateTakenMessage(h).hasPrefix(CustomExerciseNameRule.takenMessage(h)))
            XCTAssertTrue(CustomExerciseNameRule.agentRenameTakenMessage(h).hasPrefix(CustomExerciseNameRule.takenMessage(h)))
        }
        XCTAssertTrue(CustomExerciseNameRule.agentCreateTakenMessage(archived).contains("unarchive it"))
        XCTAssertTrue(CustomExerciseNameRule.unarchiveRefusedMessage(exerciseName: "Row", holder: active)
            .contains("Rename that exercise first, then unarchive this one."))
        XCTAssertTrue(CustomExerciseNameRule.unarchiveRefusedMessage(exerciseName: "Squat", holder: builtIn)
            .contains("Rename this exercise first, then unarchive it."))
    }
}
