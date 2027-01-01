import XCTest
import SwiftData
@testable import FitLog

/// The line under a disabled Log Set, Update or Add that says a band label is missing (`LoadEntryText.bandLabelReason`,
/// docs/features/load-model.md "Entering a load"; feature "trust-fixes", property P22): exactly one text for each of the
/// three actions, and nothing for a band set with a label or for any other load style. Every text is written whole here,
/// so one changed word, or two actions swapped, fails a test.
@MainActor
final class BandLabelReasonTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private let actions: [LoadEntryText.BandLabelAction] = [.log, .update, .add]

    private func reason(_ action: LoadEntryText.BandLabelAction, _ label: String,
                        style: LoadEntryStyle = .band) -> String? {
        LoadEntryText.bandLabelReason(action, style: style, label: label)
    }

    /// PLANT: change one word, or swap two cases → RED.
    func testEmptyLabel_eachActionGivesItsOwnText() {
        XCTAssertEqual(reason(.log, ""), "Enter a band label to log this set")
        XCTAssertEqual(reason(.update, ""), "Enter a band label to update this set")
        XCTAssertEqual(reason(.add, ""), "Enter a band label to add this set")
    }

    /// PLANT: test the label untrimmed, or trim spaces only and not line breaks → RED.
    func testSpacesOnlyLabel_givesTheText() {
        for label in ["   ", " \n\t "] {
            XCTAssertEqual(reason(.log, label), "Enter a band label to log this set", "label \(label.debugDescription)")
            XCTAssertEqual(reason(.update, label), "Enter a band label to update this set",
                           "label \(label.debugDescription)")
            XCTAssertEqual(reason(.add, label), "Enter a band label to add this set", "label \(label.debugDescription)")
        }
    }

    /// PLANT: give the text whatever the label → RED.
    func testBandWithALabel_givesNothing() {
        for label in ["Green", "  Green  ", "G"] {
            for action in actions {
                XCTAssertNil(reason(action, label), "\(action), label \(label.debugDescription)")
            }
        }
    }

    /// PLANT: drop the style check → RED.
    func testEveryOtherStyle_givesNothing() {
        let styles: [LoadEntryStyle] = [.bodyweight, .dumbbell, .barbell, .stack]
        for style in styles {
            for label in ["", "Green"] {
                for action in actions {
                    XCTAssertNil(reason(action, label, style: style),
                                 "\(style), \(action), label \(label.debugDescription)")
                }
            }
        }
    }

    /// The line and the disabled button of History's sheet agree. PLANT: let the function and `canSave` read the label
    /// differently (one trimmed, one not) → RED.
    func testTheLineShowsExactlyWhenTheSheetCannotSave() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "band_row", variationKey: "band_row", externalLoadKg: nil,
                             reps: 12, orderIndex: 1, loadMode: "band", bandLabel: "Green")
        var draft = FinishedWorkoutEditDraft(set: set, displayUnit: "lbs", loadKind: "band", loadType: "bodyweight")
        XCTAssertEqual(draft.style, .band)
        assertLineMatchesCanSave(draft, canSave: true)

        for (label, canSave) in [("", false), ("  ", false), ("Red", true)] {
            draft.setBandLabel(label)
            XCTAssertEqual(draft.bandLabel, label)
            assertLineMatchesCanSave(draft, canSave: canSave)
        }
    }

    private func assertLineMatchesCanSave(_ draft: FinishedWorkoutEditDraft, canSave: Bool,
                                          file: StaticString = #filePath, line: UInt = #line) {
        let label = draft.bandLabel.debugDescription
        XCTAssertEqual(draft.canSave, canSave, "canSave, label \(label)", file: file, line: line)
        for action in actions {
            let text = LoadEntryText.bandLabelReason(action, style: draft.style, label: draft.bandLabel)
            XCTAssertEqual(text != nil, !draft.canSave, "\(action), label \(label): a text exactly when the sheet can't save",
                           file: file, line: line)
        }
    }
}
