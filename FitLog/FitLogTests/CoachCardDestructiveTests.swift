import XCTest
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 5 — which cards are red (P33, pure): `CoachCardLook.isDestructive(title:)`
/// answers yes for exactly the seven titles that begin "Delete" or "Discard" (the weigh-in delete card's "Delete this
/// weigh-in?" among them since feature "coach-figures-from-the-app", slice 8) and no for every other card title.
final class CoachCardDestructiveTests: XCTestCase {

    /// P33 (yes) — every title that begins "Delete" or "Discard" is red — seven titles. PLANT: a "Delete this routine?"
    /// or a "Delete this weigh-in?" that is not red → RED.
    func testIsDestructive_deleteAndDiscardTitles_areRed() {
        for title in ["Delete this set?", "Discard this workout?", "Delete this workout?",
                      "Delete this exercise from the workout?", "Delete this routine?", "Delete this exercise?",
                      "Delete this weigh-in?"] {
            XCTAssertTrue(CoachCardLook.isDestructive(title: title), "\(title) is red")
        }
    }

    /// P33 (no) — every other title of decision 29 is not red, among them "Remove this exercise?", "Clear this note?"
    /// and "Archive this exercise?". PLANT: a red "Remove this exercise?" → RED.
    func testIsDestructive_everyOtherTitle_isNotRed() {
        for title in ["Log this set?", "Log these sets?", "Update this set's RIR?", "Update this set?",
                      "Start a workout?", "Finish this workout?", "Save this note?", "Clear this note?",
                      "Log this weigh-in?", "Create this routine?", "Rename this routine?", "Reorder routines?",
                      "Add this exercise?", "Add these exercises?", "Remove this exercise?", "Reorder entries?",
                      "Create this exercise?", "Rename this exercise?", "Update exercise defaults?",
                      "Change these variations?", "Change the load type?", "Archive this exercise?",
                      "Unarchive this exercise?", "Copy this workout?"] {
            XCTAssertFalse(CoachCardLook.isDestructive(title: title), "\(title) is not red")
        }
    }
}
