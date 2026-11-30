import XCTest

/// The Settings Bar Weight field on screen (docs/features/settings-export.md, "The Settings screen"): a typed bar is
/// saved by Done and by swiping the sheet down, a unit change shows the same bar in the new unit, and the empty
/// field's hint is "45" in lbs and "20" in kg. Opening and closing Settings without typing saves nothing, so every
/// save checked here follows a bar typed by the test. Not a screenshot test.
///
/// The unit and bar weight are UserDefaults, which the UI-test launch reset leaves alone. Each test first records the
/// unit the Units row reads and the text the field shows, and puts both back through Settings itself when it ends,
/// pass or fail, so later suites run with the unit and bar they found. A unit is changed by picking it from the
/// Units row's menu, on the same main screen as the field.
final class BarWeightUnitFlipUITests: XCTestCase {

    let app = XCUIApplication()
    private let units = ["lbs", "kg"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Typed bars are saved by Done, and a unit change shows the same bar: 35 lbs reads "16" in kg and "35" again in
    /// lbs. The first typed bar, 45, differs from the second, 35, so a Done that saved nothing would fail at least one
    /// of the two reopens that read them back.
    @MainActor
    func testTypedBar_doneSavesIt_andAUnitChangeShowsTheSameBar() throws {
        launchAndRecord()

        openSettings(app)
        pickUnit("lbs", app)
        enter("45", into: barField(app))
        closeSettings(app)

        openSettings(app)
        XCTAssertEqual(barField(app).value as? String, "45", "Done saved the typed 45 lbs")
        enter("35", into: barField(app))
        closeSettings(app)

        openSettings(app)
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "lbs", "the unit stayed lbs")
        XCTAssertEqual(barField(app).value as? String, "35", "Done saved the typed 35 lbs")
        pickUnit("kg", app)
        XCTAssertEqual(barField(app).value as? String, "16", "35 lbs reads 16 in kg")
        closeSettings(app)

        openSettings(app)
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "kg", "the unit stayed kg")
        XCTAssertEqual(barField(app).value as? String, "16", "still 35 lbs, read in kg")
        pickUnit("lbs", app)
        XCTAssertEqual(barField(app).value as? String, "35", "back in lbs it reads 35, not 35.5")
        closeSettings(app)
    }

    /// A typed bar is saved when Settings is swiped down, without Done. The typed bar differs from the one shown, so a
    /// swipe that saved nothing would fail the reopen.
    @MainActor
    func testTypedBar_swipingSettingsDownSavesIt() throws {
        launchAndRecord()

        openSettings(app)
        pickUnit("lbs", app)
        let shown = (barField(app).value as? String) ?? ""
        let typed = shown == "35" ? "45" : "35"
        XCTAssertNotEqual(typed, shown, "the typed bar differs from the one shown")
        enter(typed, into: barField(app))
        swipeSettingsDown(app)

        openSettings(app)
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "lbs", "the unit stayed lbs")
        XCTAssertEqual(barField(app).value as? String, typed, "swiping Settings down saved the typed bar")
        closeSettings(app)
    }

    /// The empty field's hint is "45" in lbs and "20" in kg; a unit change leaves the empty entry as typed, and Done
    /// saves nothing from it.
    @MainActor
    func testEmptyBarField_hintIs45InLbs_and20InKg() throws {
        launchAndRecord()

        openSettings(app)
        pickUnit("kg", app)
        let savedInKg = (barField(app).value as? String) ?? ""
        pickUnit("lbs", app)
        clear(barField(app))
        XCTAssertEqual(barField(app).placeholderValue, "45", "the hint in lbs")
        pickUnit("kg", app)
        XCTAssertEqual(barField(app).placeholderValue, "20", "the hint in kg — the empty entry was left as typed")
        closeSettings(app)

        openSettings(app)
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "kg", "the unit stayed kg")
        XCTAssertEqual(barField(app).value as? String, savedInKg, "the empty entry saved nothing")
        closeSettings(app)
    }

    // MARK: - Helpers

    /// Launches the app, records the unit the Units row reads and the text the bar field shows, closes Settings with
    /// Done, and registers a teardown that puts that unit and bar back through Settings.
    @MainActor private func launchAndRecord() {
        app.launchArguments = ["-uitestDark"]
        app.launch()
        openSettings(app)
        let unit = selectedUnit(app)
        let bar = (barField(app).value as? String) ?? ""
        closeSettings(app)
        addTeardownBlock { @MainActor [self] in
            let restore = XCUIApplication()
            restore.launchArguments = ["-uitestDark"]
            restore.launch()
            openSettings(restore)
            pickUnit(unit, restore)
            if barField(restore).value as? String != bar { enter(bar, into: barField(restore)) }
            closeSettings(restore)
        }
    }

    /// The unit the Units row reads — exactly one of lbs and kg (the test fails otherwise).
    @MainActor private func selectedUnit(_ a: XCUIApplication) -> String {
        settingsRowValue("settingsUnitsRow", among: units, in: a) ?? "lbs"
    }

    /// Picks `unit` from the Units row's menu and checks the row then reads it. When the pick changed the unit, it also
    /// checks the Bar Weight field then shows something else (its text or its hint): the row reads the new unit first,
    /// and the field follows one screen update later (`.onChange(of: displayUnit)`), so a read straight after could
    /// still see the old unit.
    @MainActor private func pickUnit(_ unit: String, _ a: XCUIApplication) {
        let field = a.textFields["barWeightField"]
        let before = selectedUnit(a) == unit ? nil : shown(field)
        pickSettingsMenuOption(unit, row: "settingsUnitsRow", among: units, in: a)
        guard let before else { return }
        let followed = settingsPoll(timeout: UITestWait.element) { field.exists && shown(field) != before }
        let now = field.exists ? shown(field) : (value: nil, hint: nil)
        XCTAssertTrue(followed, "the Bar Weight field followed the pick of '\(unit)' — it still shows "
                      + "'\(now.value ?? "")' (hint '\(now.hint ?? "")')")
    }

    /// What the Bar Weight field shows: its value and its hint.
    @MainActor private func shown(_ field: XCUIElement) -> (value: String?, hint: String?) {
        (field.value as? String, field.placeholderValue)
    }

    /// The Bar Weight field, found by its identifier only, scrolled until it can be tapped.
    @MainActor private func barField(_ a: XCUIApplication) -> XCUIElement {
        let field = a.textFields["barWeightField"]
        XCTAssertTrue(field.appears(within: UITestWait.element), "the Bar Weight field")
        if !field.isHittable { scrollUntilHittable(field, in: a) }
        return field
    }

    /// Replaces the field's text with `text` and checks the field reads it.
    @MainActor private func enter(_ text: String, into field: XCUIElement) {
        clear(field)
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text, "the field reads '\(text)'")
    }

    /// Deletes the field's characters. An empty field reports its hint as its value: extra deletes are harmless.
    @MainActor private func clear(_ field: XCUIElement) {
        // Tap at the trailing edge (the text is right-aligned), so the cursor lands after the last character.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
    }

    @MainActor private func openSettings(_ a: XCUIApplication) {
        let gear = a.buttons["Settings"]
        XCTAssertTrue(gear.appears(within: UITestWait.nav), "Today's Settings button")
        gear.tap()
        XCTAssertTrue(a.navigationBars["Settings"].appears(within: UITestWait.nav), "Settings opened")
        XCTAssertTrue(a.buttons["Done"].appears(within: UITestWait.nav), "Settings' Done button")
    }

    @MainActor private func closeSettings(_ a: XCUIApplication) {
        a.buttons["Done"].tap()
        XCTAssertTrue(a.navigationBars["Settings"].disappears(within: UITestWait.nav), "Settings closed")
        XCTAssertTrue(a.buttons["Settings"].appears(within: UITestWait.nav), "back on Today")
    }

    /// Closes Settings by dragging the sheet down from its navigation bar — never Done — and fails the test unless
    /// Settings closed.
    @MainActor private func swipeSettingsDown(_ a: XCUIApplication) {
        let bar = a.navigationBars["Settings"]
        XCTAssertTrue(bar.appears(within: UITestWait.nav), "Settings is open")
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(bar.disappears(within: UITestWait.nav), "swiping down closed Settings")
        XCTAssertTrue(a.buttons["Settings"].appears(within: UITestWait.nav), "back on Today")
    }
}
