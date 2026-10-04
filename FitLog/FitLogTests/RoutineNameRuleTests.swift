import XCTest
import SwiftData
@testable import FitLog

/// The routine-name uniqueness rule (LOCKED 2026-10-01, docs/features/routines.md #13; matching amended 2026-10-02 to the
/// app-wide `NameRule` — case, spaces AND punctuation ignored) — the ONE shared check the agent
/// (propose + confirm) and the routines screen all call. Pure: routines are plain `Routine` values, never inserted.
///
/// SCREEN COVERAGE, honestly: `RoutineNameSheet` itself is not unit-testable. Its Save/Create enabled state and its
/// inline message are DIRECT reads of `RoutineNameRule.decision` (`.disabled(!decision.canSave)`; the footer shows
/// `takenMessage` only for `.taken`), so these tests pin the decision the sheet renders. They do NOT prove the sheet
/// is wired to it, re-renders while typing, or that the message is visible — that needs a UI capture (Tier-1).
@MainActor
final class RoutineNameRuleTests: XCTestCase {

    private func routines(_ names: String...) -> [Routine] {
        names.enumerated().map { Routine(name: $0.element, sortOrder: $0.offset) }
    }

    // MARK: - The shared check (PLANT-AND-CATCH TARGETS)

    /// Exact, case-different and whitespace-different duplicates are all the SAME name. PLANT: drop the lowercasing →
    /// RED (case); drop the whitespace collapse → RED (internal spaces).
    func testTaken_exactCaseAndWhitespaceDuplicates() {
        let all = routines("Push Day", "Legs")
        for candidate in ["Push Day", "push day", "PUSH DAY", "  Push Day  ", "Push   Day", "\tpush\nday "] {
            XCTAssertEqual(RoutineNameRule.conflict(for: candidate, among: all)?.name, "Push Day",
                           "‘\(candidate)’ is the existing “Push Day”")
            XCTAssertEqual(RoutineNameRule.decision(for: candidate, among: all), .taken(existing: "Push Day"))
        }
    }

    /// LOCKED #13 AMENDED 2026-10-02 — routines use the app-wide `NameRule`, so PUNCTUATION and spaces no longer make a
    /// different name: "Push-Day" / "PushDay" / "push_day" are the existing "Push Day". PLANT: point `RoutineNameRule`
    /// back at the old trim+collapse+lowercase key → RED.
    func testTaken_punctuationAndSpacingVariants_amendedRule() {
        let all = routines("Push Day", "Legs")
        for candidate in ["Push-Day", "PushDay", "push_day", "Push.Day"] {
            XCTAssertEqual(RoutineNameRule.conflict(for: candidate, among: all)?.name, "Push Day", "‘\(candidate)’")
            XCTAssertEqual(RoutineNameRule.decision(for: candidate, among: all), .taken(existing: "Push Day"))
        }
    }

    /// A routine name with no letter or digit ("---") is NO name — `.empty`, never saved (2026-10-02; it used to be a
    /// valid routine name). PLANT: drop the blank check → RED.
    func testBlankName_isNoName() {
        let all = routines("Push Day")
        XCTAssertEqual(RoutineNameRule.decision(for: "---", among: all), .empty)
        XCTAssertFalse(RoutineNameRule.decision(for: "---", among: all).canSave)
    }

    /// A genuinely new name is free and comes back trimmed. PLANT: report every name as taken → RED.
    func testAvailable_newName() {
        let all = routines("Push Day", "Legs")
        XCTAssertNil(RoutineNameRule.conflict(for: "Pull Day", among: all))
        XCTAssertEqual(RoutineNameRule.decision(for: "  Pull Day ", among: all), .available(name: "Pull Day"))
        XCTAssertNil(RoutineNameRule.conflict(for: "Push Day 2", among: all), "a longer name is a different name")
    }

    /// A case-only rename of a routine's OWN name is allowed (it is the same routine); renaming to ANOTHER routine's
    /// name is not. PLANT: ignore `excludingID` → RED (own name counted as taken).
    func testRename_ownNameCaseChangeAllowed_anotherRoutinesNameTaken() {
        let all = routines("push day", "Legs")
        let pushID = all[0].id
        XCTAssertEqual(RoutineNameRule.decision(for: "Push Day", excludingID: pushID, among: all), .available(name: "Push Day"))
        XCTAssertEqual(RoutineNameRule.decision(for: "LEGS", excludingID: pushID, among: all), .taken(existing: "Legs"))
    }

    /// Pre-existing duplicates (not repaired by this build): with two routines both called "Push Day", one of them can
    /// still be renamed to a NEW name, but not to the other's name (even a case variant of it).
    func testPreExistingDuplicates_renameToNewNameStillWorks() {
        let all = routines("Push Day", "Push Day")
        XCTAssertEqual(RoutineNameRule.decision(for: "Upper A", excludingID: all[0].id, among: all), .available(name: "Upper A"))
        XCTAssertEqual(RoutineNameRule.decision(for: "push day", excludingID: all[0].id, among: all), .taken(existing: "Push Day"),
                       "the OTHER duplicate still holds the name")
    }

    // MARK: - The screen's decision (what the sheet renders)

    /// Save/Create is enabled ONLY for an available name; an empty or taken name disables it, and only a taken name
    /// carries the inline message. PLANT: make `canSave` true for `.taken` → RED.
    func testScreenDecision_saveEnabledOnlyWhenAvailable_messageOnlyWhenTaken() {
        let all = routines("Push Day")
        XCTAssertFalse(RoutineNameRule.decision(for: "   ", among: all).canSave, "empty → Save disabled")
        XCTAssertFalse(RoutineNameRule.decision(for: "push day", among: all).canSave, "taken → Save disabled")
        XCTAssertTrue(RoutineNameRule.decision(for: "Pull Day", among: all).canSave, "available → Save enabled")
        XCTAssertEqual(RoutineNameRule.decision(for: "   ", among: all), .empty, "empty shows no message")
        XCTAssertEqual(RoutineNameRule.takenMessage(existing: "Push Day"), "A routine called “Push Day” already exists.")
    }

    /// The agent refusals EXTEND the screen's sentence, so the wording is consistent everywhere. STRING-LEVEL.
    func testAgentWording_extendsTheScreenSentence() {
        let base = RoutineNameRule.takenMessage(existing: "Push Day")
        XCTAssertTrue(RoutineNameRule.agentCreateTakenMessage(existing: "Push Day").hasPrefix(base))
        XCTAssertTrue(RoutineNameRule.agentCreateTakenMessage(existing: "Push Day").contains("add exercises to it"))
        XCTAssertTrue(RoutineNameRule.agentRenameTakenMessage(existing: "Push Day").hasPrefix(base))
    }
}
