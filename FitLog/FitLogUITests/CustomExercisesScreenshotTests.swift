import XCTest

/// Screenshot driver + UI smoke for the custom-exercise CRUD screens (schema v10, Build 3c). Mirrors
/// `RoutinesScreenshotTests`: Settings → the Custom Exercises row → list/empty/add/edit. Uses `-uitestDark`
/// plus (for the populated shots) `-uitestSeedCustomExercises`. Shot names match
/// `screenshots/exercises/exercises-NN-*.png`.
final class CustomExercisesScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// The Settings row in context → empty management state → add screen (load-kind options visible).
    @MainActor func testSettingsCardEmptyAndAdd() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()
        // Must actually REACH the row. An `isHittable` reveal once reported true without the target in
        // frame — a committed shot stopped at the top of Settings with the target clipped at the bottom
        // edge. `scrollUntilFullyVisible` FAILS the test rather than let the capture proceed.
        let row = customExercisesRow()
        scrollUntilFullyVisible(row, in: app)
        let text = settingsRowText("settingsCustomExercisesRow", in: app)
        XCTAssertTrue(text.contains("Custom Exercises") && text.contains("None"),
                      "the row reads Custom Exercises · None — got '\(text)'")
        shot("exercises-01-settings-card-dark")

        row.tap()
        XCTAssertTrue(app.navigationBars["Exercises"].waitForExistence(timeout: 4))
        XCTAssertTrue(elementContaining("No Custom Exercises").waitForExistence(timeout: 3),
                      "empty state must show for a new user")
        shot("exercises-02-empty-dark")

        // Add screen — the plain-language load-kind options must be visible.
        app.buttons["New Exercise"].tap()
        XCTAssertTrue(elementContaining("Barbell / plate weight").waitForExistence(timeout: 4))
        XCTAssertTrue(elementContaining("Machine stack").exists)
        shot("exercises-03-add-dark")
    }

    /// Management list with an active + archived exercise, then the FROZEN edit screen (a referenced one).
    @MainActor func testListArchivedAndFrozenEdit() throws {
        app.launchArguments = ["-uitestSeedCustomExercises", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()
        scrollUntilFullyVisible(customExercisesRow(), in: app)
        customExercisesRow().tap()
        XCTAssertTrue(app.navigationBars["Exercises"].waitForExistence(timeout: 4))
        XCTAssertTrue(elementContaining("Cable Fly").waitForExistence(timeout: 3))
        XCTAssertTrue(elementContaining("Landmine Press").exists)
        // Expand the archived section.
        let archived = elementContaining("Archived")
        if archived.waitForExistence(timeout: 3) { archived.tap() }
        _ = elementContaining("Old Machine").waitForExistence(timeout: 3)
        shot("exercises-04-list-with-archived-dark")

        // Frozen edit — Landmine Press is referenced by a seeded set.
        elementContaining("Landmine Press").tap()
        XCTAssertTrue(app.navigationBars["Edit Exercise"].waitForExistence(timeout: 4))
        XCTAssertTrue(elementContaining("can't be changed").waitForExistence(timeout: 3),
                      "frozen reason must be shown, not hidden")
        shot("exercises-05-edit-frozen-dark")
    }

    /// Unique names (operator decision 2026-10-02): typing a BUILT-IN name into the new-exercise editor shows the
    /// inline message and disables Save — the editor's wiring to `CustomExerciseNameRule`, which the unit tests cannot
    /// see. A built-in name needs no seed data. Every state is ASSERTED before the capture, so a missing message or an
    /// enabled Save fails the test rather than producing a misleading shot. (Keyboard: in a Form, a message pushed
    /// behind the keyboard drops out of the accessibility tree, so the existence check below also catches that —
    /// proven for the routine sheet by plant-and-catch 2026-10-02.)
    @MainActor func testAddExercise_builtInName_showsInlineMessage_andDisablesSave() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        scrollUntilFullyVisible(customExercisesRow(), in: app)
        customExercisesRow().tap()
        XCTAssertTrue(app.navigationBars["Exercises"].waitForExistence(timeout: UITestWait.nav))
        let add = app.buttons["New Exercise"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: UITestWait.element), "the New Exercise (+) button")
        add.tap()

        let field = app.textFields["customExerciseNameField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.nav), "the editor's name field")
        field.tap()
        field.typeText("Bench Press")

        let message = app.staticTexts["customExerciseNameTakenMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: UITestWait.element), "the inline taken-name message appears")
        XCTAssertEqual(message.label, "“Bench Press” is a built-in exercise.", "names the built-in")
        XCTAssertTrue(isFullyVisible(message, in: app), "the message is on screen, not clipped or hidden")
        let save = app.navigationBars["New Exercise"].buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: UITestWait.element), "the editor's Save button")
        XCTAssertFalse(save.isEnabled, "Save is DISABLED for a built-in name")
        shot("exercises-06-builtin-name-dark")
    }

    // MARK: - Helpers (mirror RoutinesScreenshotTests / SettingsScreenshotTests)

    @MainActor private func openSettings() {
        openSettingsFromToday(app)
    }

    /// The Settings main screen's Custom Exercises row, found by its identifier; fails the test when it's absent.
    @MainActor private func customExercisesRow() -> XCUIElement {
        let row = settingsElement("settingsCustomExercisesRow", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the Custom Exercises row")
        return row
    }

    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
