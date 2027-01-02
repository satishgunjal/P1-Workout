import XCTest

/// Settings refuses a custom exercise with two variations of the same name (feature "wrong-numbers", slice 6, P16;
/// docs/features/exercise-catalog.md "The Exercises screens"). On an empty store (`-uitestClean`), dark via
/// `-uitestDark`.
///
/// Picture helpers copied (not referenced) from `WrongNumbersLoggerUITests`.
final class WrongNumbersExerciseUITests: XCTestCase {

    private let app = XCUIApplication()
    private let exerciseName = "Test Row"
    private let alertTitle = "Rename a variation"
    private let alertMessage = "Two variations can't have the same name. Give each one its own name."

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        // Clear whatever a failed test may have stored, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
        XCUIDevice.shared.appearance = .light
    }

    /// P16 — THE ALERT IN SETTINGS: Save with the variations "Grip" and "grip" shows the alert, word for word with the one
    /// button OK; after OK the screen is still open with the typed name, and the list holds no new exercise. Saves
    /// `wrong-numbers-03-exercise-same-variation-name-alert-dark`. PLANT: a Save that stores the exercise, or one that
    /// shows the "Add options" alert → RED.
    @MainActor
    func testSave_twoVariationsOfOneName_showsTheAlert_andSavesNothing() throws {
        openNewExercise()

        XCTAssertTrue(poll { self.isInTheClear(self.nameField) }, "the editor's name field")
        nameField.tap()
        nameField.typeText(exerciseName)
        closeKeyboard(from: nameField)
        XCTAssertEqual(nameField.value as? String, exerciseName, "the exercise's name is typed")

        typeVariationName("Grip", into: "Variation 1 name")
        typeOption("Wide", into: "Variation 1 options")
        typeVariationName("grip", into: "Variation 2 name")
        typeOption("Narrow", into: "Variation 2 options")
        // An options field takes a return as text, so the keyboard is closed from the one-line field above it.
        reveal("Variation 2 name") { self.field("Variation 2 name") }.tap()
        closeKeyboard(from: field("Variation 2 name"))
        assertReads("grip", "Variation 2 name")

        let save = editorBar.buttons["Save"]
        XCTAssertTrue(save.isEnabled, "Save is enabled")
        save.tap()

        let alert = app.alerts[alertTitle]
        XCTAssertTrue(alert.appears(within: UITestWait.element), "the alert '\(alertTitle)' shows")
        let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(texts.contains(alertMessage), "one of the alert's texts is the whole message — found: \(texts)")
        XCTAssertEqual(alert.buttons.allElementsBoundByIndex.map(\.label), ["OK"], "exactly one button, OK")
        XCTAssertFalse(app.alerts["Add options"].exists, "not the alert for a name without options")
        settleForPicture()
        shot("wrong-numbers-03-exercise-same-variation-name-alert-dark")

        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.disappears(within: UITestWait.element), "the alert goes")
        XCTAssertTrue(editorBar.exists, "the editor is still open")
        let name = reveal("the name field", towardTop: true) { self.nameField }
        XCTAssertEqual(name.value as? String, exerciseName, "the typed name is kept")

        editorBar.buttons["Cancel"].tap()
        XCTAssertTrue(editorBar.disappears(within: UITestWait.nav), "the editor closes")
        XCTAssertTrue(app.navigationBars["Exercises"].appears(within: UITestWait.nav), "back on the list")
        XCTAssertTrue(staticText(containing: "No Custom Exercises", in: app).appears(within: UITestWait.element),
                      "no exercise was saved")
        XCTAssertFalse(staticText(containing: exerciseName, in: app).exists, "the list does not hold '\(exerciseName)'")
    }

    // MARK: - Elements

    @MainActor private var editorBar: XCUIElement { app.navigationBars["New Exercise"] }
    @MainActor private var nameField: XCUIElement { app.textFields["customExerciseNameField"] }

    /// The editor's field with the accessibility label `label`. An options field has a vertical axis, so XCUITest may show
    /// it as a text field or as a text view.
    @MainActor private func field(_ label: String) -> XCUIElement {
        let labelled = NSPredicate(format: "label == %@", label)
        let asField = app.textFields.matching(labelled).firstMatch
        return asField.exists ? asField : app.textViews.matching(labelled).firstMatch
    }

    // MARK: - Steps

    /// Today → Settings → Custom Exercises → "New Exercise" (+).
    @MainActor
    private func openNewExercise(file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        openSettingsFromToday(app, file: file, line: line)
        let row = settingsElement("settingsCustomExercisesRow", in: app)
        scrollUntilFullyVisible(row, in: app, file: file, line: line)
        row.tap()
        XCTAssertTrue(app.navigationBars["Exercises"].appears(within: UITestWait.nav), "the list opens",
                      file: file, line: line)
        let add = app.buttons["New Exercise"].firstMatch
        XCTAssertTrue(add.appears(within: UITestWait.element), "the New Exercise (+) button", file: file, line: line)
        add.tap()
        XCTAssertTrue(editorBar.appears(within: UITestWait.nav), "the editor opens", file: file, line: line)
    }

    /// Types a variation's name, closes the keyboard and checks that the field reads it.
    @MainActor
    private func typeVariationName(_ text: String, into label: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        typeOption(text, into: label, file: file, line: line)
        closeKeyboard(from: field(label), file: file, line: line)
        assertReads(text, label, file: file, line: line)
    }

    /// Brings the field on screen and types `text` into it; the keyboard stays up.
    @MainActor
    private func typeOption(_ text: String, into label: String, file: StaticString = #filePath, line: UInt = #line) {
        reveal(label, file: file, line: line) { self.field(label) }.tap()
        field(label).typeText(text)
    }

    /// The field reads `text` — the same letters, whatever the case the keyboard gave them.
    @MainActor
    private func assertReads(_ text: String, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let value = field(label).value as? String
        XCTAssertEqual(value?.lowercased(), text.lowercased(), "'\(label)' reads what was typed", file: file, line: line)
    }

    /// A return typed into the focused one-line field closes the keyboard.
    @MainActor
    private func closeKeyboard(from field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: UITestWait.element), "the keyboard closes",
                      file: file, line: line)
    }

    // MARK: - Helpers

    /// Polls `condition` every quarter second until it holds; returns whether it did within `timeout` seconds.
    @MainActor
    private func poll(_ timeout: TimeInterval = UITestWait.element, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }

    /// The part of the editor that nothing covers: under its bar, and above the keyboard — with 60 points for the row of
    /// suggestions, which the keyboard's frame may leave out — or above the window's bottom edge.
    @MainActor
    private func clearArea() -> CGRect {
        let window = app.windows.firstMatch.frame
        let top = editorBar.frame.maxY
        let keyboard = app.keyboards.firstMatch
        let bottom = keyboard.exists ? keyboard.frame.minY - 60 : window.maxY - 40
        return CGRect(x: window.minX, y: top, width: window.width, height: max(bottom - top, 0))
    }

    /// `element` is wholly in the clear area and can be tapped.
    @MainActor
    private func isInTheClear(_ element: XCUIElement) -> Bool {
        element.exists && clearArea().contains(element.frame) && element.isHittable
    }

    /// Scrolls the editor in short steps until the element can be tapped, and returns it; fails the test when it never
    /// can. A Form drops its rows that are off screen, so one that doesn't exist is looked for toward the end, or toward
    /// the top with `towardTop`.
    @MainActor
    private func reveal(_ what: String, towardTop: Bool = false, file: StaticString = #filePath, line: UInt = #line,
                        _ element: () -> XCUIElement) -> XCUIElement {
        for _ in 0..<24 {
            let target = element()
            if isInTheClear(target) { return target }
            drag(towardTop: target.exists ? target.frame.midY < clearArea().midY : towardTop)
        }
        let target = element()
        XCTAssertTrue(isInTheClear(target), "\(what) is on screen and can be tapped", file: file, line: line)
        return target
    }

    /// A drag of about 15% of the window, above the keyboard — short, so that at the top it can't pull the sheet closed.
    @MainActor
    private func drag(towardTop: Bool) {
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        if towardTop {
            upper.press(forDuration: 0.05, thenDragTo: lower)
        } else {
            lower.press(forDuration: 0.05, thenDragTo: upper)
        }
    }

    // MARK: - Pictures

    /// No keyboard, and the screen has come to rest.
    @MainActor
    private func settleForPicture(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.keyboards.count, 0, "no keyboard in the picture", file: file, line: line)
        Thread.sleep(forTimeInterval: 1)
    }

    /// A screenshot is only taken when no SYSTEM alert (SpringBoard's) is on screen, as in `CoachScreenshotTests`.
    @MainActor private func assertNoSystemAlert(before name: String) {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertFalse(alert.exists,
                       "a system alert is on screen, so '\(name)' would show it instead of the app: \(alert.exists ? alert.label : "")")
    }

    @MainActor private func shot(_ name: String) {
        assertNoSystemAlert(before: name)
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
