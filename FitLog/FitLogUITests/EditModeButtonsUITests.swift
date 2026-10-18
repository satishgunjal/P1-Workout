import XCTest

/// LG13 — the logger's edit mode has THREE EQUAL buttons: Cancel · Delete · Update. Found by the gate
/// (follow-up (dd)): Cancel put its full-width frame outside its button style, so it rendered narrower than
/// the other two. This measures the three buttons on screen — a layout check, so it captures no screenshot.
final class EditModeButtonsUITests: XCTestCase {

    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        // Discard the active session this test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
    }

    @MainActor
    func testEditMode_cancelDeleteUpdate_areEqualWidth() throws {
        app.launchArguments = ["-uitestClean"]
        app.launch()

        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: UITestWait.nav) { start.tap() }
        else if resume.waitForExistence(timeout: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav), "the logger opens")

        // Log one set, then tap its row to enter edit mode.
        let weight = app.textFields.element(boundBy: 0)
        weight.doubleTap()
        weight.typeText("145")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        app.buttons["Log Set"].tap()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: UITestWait.element) { skip.tap() }
        let row = app.staticTexts["145 × 5"]
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the logged set's row")
        XCTAssertTrue(scrollUntilHittable(row, in: app), "the row can be tapped")
        row.tap()

        let update = app.buttons["Update"]
        XCTAssertTrue(update.waitForExistence(timeout: UITestWait.element), "edit mode shows Update")
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.exists, "edit mode shows Cancel")
        // The edit-mode Delete is the "Delete" button on Update's row (a set row may carry its own).
        let delete = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).allElementsBoundByIndex
            .first { abs($0.frame.midY - update.frame.midY) < 2 }
        let deleteButton = try XCTUnwrap(delete, "edit mode shows Delete beside Update")

        let widths = [cancel.frame.width, deleteButton.frame.width, update.frame.width]
        XCTAssertEqual(widths[0], widths[2], accuracy: 1, "Cancel is as wide as Update: \(widths)")
        XCTAssertEqual(widths[1], widths[2], accuracy: 1, "Delete is as wide as Update: \(widths)")
        XCTAssertEqual(cancel.frame.midY, update.frame.midY, accuracy: 2, "all three on one row")
    }
}
