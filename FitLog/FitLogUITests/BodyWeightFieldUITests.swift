import XCTest

/// The Settings Body Weight field on screen (docs/features/settings-export.md, "The Settings screen"): 180 typed with
/// lbs shown reads "81.8" in kg and "180" back in lbs, and Log stores 180 lbs in kilograms — the "Last logged" line
/// reads "81.8 kg" in kg and "180 lbs" in lbs, never "180 kg". Not a screenshot test.
///
/// The display unit is a UserDefault, which the UI-test launch reset leaves alone: the test records the unit selected
/// and puts it back through Settings when it ends, pass or fail, so later suites find the unit they left.
final class BodyWeightFieldUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTyped180Lbs_unitChangeToKg_logStores180Lbs() throws {
        // 1. Launch, open Settings, record the unit, register the teardown.
        app.launchArguments = ["-uitestDark"]
        app.launch()
        openSettings(app)
        let unit = selectedUnit(app)
        addTeardownBlock { @MainActor [self] in
            let restore = XCUIApplication()
            restore.launchArguments = ["-uitestDark"]
            restore.launch()
            openSettings(restore)
            restore.buttons[unit].tap()
            closeSettings(restore)
        }

        // 2. lbs shown; find the field by its identifier only.
        app.buttons["lbs"].tap()
        let field = app.textFields["bodyWeightField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the Body Weight field")
        if !field.isHittable { scrollUntilHittable(field, in: app) }
        XCTAssertTrue(field.isHittable, "the Body Weight field can be tapped")

        // 3. Nothing typed: Log is off.
        let log = app.buttons["Log"]
        XCTAssertTrue(log.exists, "the Log button")
        XCTAssertFalse(log.isEnabled, "Log is off while nothing is typed")

        // 4. Type 180.
        field.tap()
        field.typeText("180")
        XCTAssertEqual(field.value as? String, "180", "the field reads 180")
        XCTAssertTrue(log.isEnabled, "Log is on for 180")

        // 5. Unit changes re-show the same weight.
        app.buttons["kg"].tap()
        XCTAssertEqual(field.value as? String, "81.8", "180 lbs reads 81.8 in kg")
        app.buttons["lbs"].tap()
        XCTAssertEqual(field.value as? String, "180", "back in lbs it reads 180")
        app.buttons["kg"].tap()
        XCTAssertEqual(field.value as? String, "81.8", "kg again reads 81.8")

        // 6. Log from kg.
        let loggedInKg = NSPredicate(format: "label BEGINSWITH %@", "Last logged: 81.8 kg · ")
        let loggedLine = app.staticTexts.matching(loggedInKg).firstMatch
        XCTAssertFalse(loggedLine.exists, "no 81.8 kg weigh-in is logged yet")
        log.tap()

        // 7. The line reads 81.8 kg; the field is empty and Log is off.
        XCTAssertTrue(loggedLine.waitForExistence(timeout: UITestWait.element), "Last logged reads 81.8 kg")
        let after = (field.value as? String) ?? ""
        XCTAssertTrue(after.isEmpty || after == field.placeholderValue, "the field no longer holds a number: '\(after)'")
        XCTAssertFalse(log.isEnabled, "Log is off after logging")

        // 8. The same weigh-in reads 180 lbs in lbs — 180 lbs was logged, not 180 kg.
        app.buttons["lbs"].tap()
        let loggedInLbs = NSPredicate(format: "label BEGINSWITH %@", "Last logged: 180 lbs · ")
        XCTAssertTrue(
            app.staticTexts.matching(loggedInLbs).firstMatch.waitForExistence(timeout: UITestWait.element),
            "Last logged reads 180 lbs"
        )

        // 9. Close Settings.
        closeSettings(app)
    }

    // MARK: - Helpers

    /// The unit whose segment is selected — exactly one of lbs and kg.
    @MainActor private func selectedUnit(_ a: XCUIApplication) -> String {
        let lbs = a.buttons["lbs"], kg = a.buttons["kg"]
        XCTAssertTrue(lbs.waitForExistence(timeout: UITestWait.element), "the lbs segment")
        XCTAssertTrue(kg.exists, "the kg segment")
        XCTAssertNotEqual(lbs.isSelected, kg.isSelected, "exactly one unit is selected")
        return lbs.isSelected ? "lbs" : "kg"
    }

    @MainActor private func openSettings(_ a: XCUIApplication) {
        let gear = a.buttons["Settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: UITestWait.nav), "Today's Settings button")
        gear.tap()
        XCTAssertTrue(a.navigationBars["Settings"].waitForExistence(timeout: UITestWait.nav), "Settings opened")
        XCTAssertTrue(a.buttons["Done"].waitForExistence(timeout: UITestWait.nav), "Settings' Done button")
    }

    @MainActor private func closeSettings(_ a: XCUIApplication) {
        a.buttons["Done"].tap()
        XCTAssertTrue(a.navigationBars["Settings"].waitForNonExistence(timeout: UITestWait.nav), "Settings closed")
        XCTAssertTrue(a.buttons["Settings"].waitForExistence(timeout: UITestWait.nav), "back on Today")
    }
}
