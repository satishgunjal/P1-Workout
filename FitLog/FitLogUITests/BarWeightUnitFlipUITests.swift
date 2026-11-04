import XCTest

/// The Settings bar-weight field follows a display-unit flip (docs/features/settings-export.md, "The Settings
/// screen"): with 45 lbs saved, flipping Weight Unit to kg shows "20.5", and Done saves 20.5 kg — never "45" read
/// as kg. Not a screenshot test.
///
/// The unit and bar weight are UserDefaults, which the UI-test launch reset leaves alone, so the test sets them
/// through Settings itself first — lbs, 45 — and puts them back the same way when it ends, pass or fail, so later
/// suites still run in lbs with the default bar.
final class BarWeightUnitFlipUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testUnitFlip_barWeightFieldFollows_andDoneSavesTheShownValue() throws {
        app.launchArguments = ["-uitestDark"]
        app.launch()
        addTeardownBlock { @MainActor [self] in
            let restore = XCUIApplication()
            restore.launchArguments = ["-uitestDark"]
            restore.launch()
            setUnitAndBar(in: restore, unit: "lbs", bar: "45")
        }

        // 1) Start from lbs with 45 saved (20.41 kg, the default bar).
        setUnitAndBar(in: app, unit: "lbs", bar: "45")

        // 2) Flip to kg: the field shows the same bar in kg.
        openSettings(app)
        XCTAssertEqual(barField(app).value as? String, "45", "the saved bar reads 45 in lbs")
        app.buttons["kg"].tap()
        XCTAssertEqual(barField(app).value as? String, "20.5", "after the flip the field reads the bar in kg")

        // 3) Done saves what is shown, in kg; reopening reads it back unchanged.
        closeSettings(app)
        openSettings(app)
        XCTAssertTrue(app.buttons["kg"].isSelected, "the unit stayed kg")
        XCTAssertEqual(barField(app).value as? String, "20.5", "Done saved 20.5 kg, not 45 kg")
        closeSettings(app)
    }

    // MARK: - Helpers

    /// The bar-weight field — the one whose placeholder is "20.41".
    @MainActor private func barField(_ a: XCUIApplication) -> XCUIElement {
        let field = a.textFields.matching(NSPredicate(format: "placeholderValue == %@", "20.41")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the Bar Weight field")
        if !field.isHittable { scrollUntilHittable(field, in: a) }
        return field
    }

    /// Opens Settings, picks `unit`, types `bar` into the bar-weight field, and taps Done.
    @MainActor private func setUnitAndBar(in a: XCUIApplication, unit: String, bar: String) {
        openSettings(a)
        a.buttons[unit].tap()
        let field = barField(a)
        // Tap at the trailing edge (the text is right-aligned), so the cursor lands after the last character.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let current = (field.value as? String) ?? ""   // an empty field reports its placeholder: extra deletes are harmless
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + bar)
        XCTAssertEqual(field.value as? String, bar, "the field reads '\(bar)' before Done")
        closeSettings(a)
    }

    @MainActor private func openSettings(_ a: XCUIApplication) {
        let gear = a.buttons["Settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: UITestWait.nav), "Today's Settings button")
        gear.tap()
        XCTAssertTrue(a.buttons["Done"].waitForExistence(timeout: UITestWait.nav), "Settings opened")
    }

    @MainActor private func closeSettings(_ a: XCUIApplication) {
        a.buttons["Done"].tap()
        XCTAssertTrue(a.buttons["Settings"].waitForExistence(timeout: UITestWait.nav), "Settings closed")
    }
}
