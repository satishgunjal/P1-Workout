import XCTest

/// The Body Weight field on screen (docs/features/settings-export.md, "The Settings screen"): 180 typed with
/// lbs shown reads "81.8" in kg and "180" back in lbs, and Log stores 180 lbs in kilograms — the "Last logged" line
/// reads "81.8 kg" in kg and "180 lbs" in lbs, never "180 kg". Not a screenshot test.
///
/// The field is on the Body Weight screen and the Units menu on the main screen, so each unit change goes back to the
/// main screen, picks the unit from the Units row's menu, and opens Body Weight again; the typed number is held by
/// Settings across both screens.
///
/// The display unit is a UserDefault, which the UI-test launch reset leaves alone: the test records the unit the
/// Units row reads and puts it back through Settings when it ends, pass or fail, so later suites find the unit they
/// left.
final class BodyWeightFieldUITests: XCTestCase {

    let app = XCUIApplication()
    private let units = ["lbs", "kg"]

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
            pickSettingsMenuOption(unit, row: "settingsUnitsRow", among: units, in: restore)
            closeSettings(restore)
        }

        // 2. lbs shown; open Body Weight and find the field by its identifier only.
        pickSettingsMenuOption("lbs", row: "settingsUnitsRow", among: units, in: app)
        openSettingsScreen(row: "settingsBodyWeightRow", title: "Body Weight", in: app)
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
        changeUnit(to: "kg")
        XCTAssertEqual(field.value as? String, "81.8", "180 lbs reads 81.8 in kg")
        changeUnit(to: "lbs")
        XCTAssertEqual(field.value as? String, "180", "back in lbs it reads 180")
        changeUnit(to: "kg")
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
        changeUnit(to: "lbs")
        let loggedInLbs = NSPredicate(format: "label BEGINSWITH %@", "Last logged: 180 lbs · ")
        XCTAssertTrue(
            app.staticTexts.matching(loggedInLbs).firstMatch.waitForExistence(timeout: UITestWait.element),
            "Last logged reads 180 lbs"
        )

        // 9. Back to the main screen; close Settings.
        goBackToSettings(from: "Body Weight", in: app)
        closeSettings(app)
    }

    // MARK: - Helpers

    /// The unit the Units row reads — exactly one of lbs and kg (the test fails otherwise).
    @MainActor private func selectedUnit(_ a: XCUIApplication) -> String {
        settingsRowValue("settingsUnitsRow", among: units, in: a) ?? "lbs"
    }

    /// From the Body Weight screen: back to the main screen, pick `unit` from the Units row's menu (checked), and open
    /// Body Weight again.
    @MainActor private func changeUnit(to unit: String) {
        goBackToSettings(from: "Body Weight", in: app)
        pickSettingsMenuOption(unit, row: "settingsUnitsRow", among: units, in: app)
        openSettingsScreen(row: "settingsBodyWeightRow", title: "Body Weight", in: app)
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
