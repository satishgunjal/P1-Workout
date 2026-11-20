import XCTest

/// Shared helpers for the data confirmations in Settings — "Restore from a File?", "Undo Last Restore?" and
/// "Delete all Coach data?" (docs/features/settings-export.md). Each is a standard alert with exactly two
/// buttons, Cancel and a red button that names the action. Used by `SettingsConfirmAlertUITests`,
/// `SettingsScreenshotTests` and `CoachDataScreenshotTests`.
extension XCTestCase {

    /// Asserts the two-button confirmation alert titled `title` and returns it: it appears within
    /// `UITestWait.element`; one of its static texts is EXACTLY `message`; it has exactly two buttons, "Cancel"
    /// and `action`; and no button is titled "Continue". Never asserts the buttons' order — the system may
    /// reorder them by role. A UI test cannot read a button's role, so the red style is not checked here.
    @MainActor
    @discardableResult
    func assertConfirmationAlert(_ title: String, message: String, action: String, in app: XCUIApplication,
                                 file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let alert = app.alerts[title]
        XCTAssertTrue(alert.waitForExistence(timeout: UITestWait.element), "'\(title)' appears as an alert",
                      file: file, line: line)
        // Compared as Swift strings: XCUITest refuses a subscript lookup by a string this long.
        let texts = alert.staticTexts.allElementsBoundByIndex.map { $0.label }
        XCTAssertTrue(texts.contains(message), "'\(title)': its message, exactly — got \(texts)",
                      file: file, line: line)
        XCTAssertEqual(alert.buttons.count, 2, "'\(title)': exactly two buttons", file: file, line: line)
        XCTAssertTrue(alert.buttons["Cancel"].exists, "'\(title)': a Cancel button", file: file, line: line)
        XCTAssertTrue(alert.buttons[action].exists, "'\(title)': the action button '\(action)'",
                      file: file, line: line)
        XCTAssertFalse(alert.buttons["Continue"].exists, "'\(title)': no button titled 'Continue'",
                       file: file, line: line)
        return alert
    }

    /// Polls until `element` IS hittable; returns whether that happened within `timeout` seconds.
    @MainActor
    func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !element.isHittable {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }

    /// Polls until `element` is NOT hittable; returns whether that happened within `timeout` seconds.
    @MainActor
    func waitUntilNotHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while element.isHittable {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }
}

/// The restore confirmations are alerts with Cancel and a red button naming the action — Restore on "Restore
/// from a File?", Undo on "Undo Last Restore?"; Cancel does nothing, and the red button runs its action.
/// "Restore from iCloud Backup?" is not covered: its row needs a signed-in iCloud account, which
/// the simulator doesn't have. "Restore from a File?" with Cancel is covered by
/// `SettingsScreenshotTests.testRestoreFromFileConfirmDark`. Captures no screenshot.
final class SettingsConfirmAlertUITests: XCTestCase {

    private let undoMessage = "Restore your data from before the last restore? Your current data is backed up first."
    private let fileMessage = "This replaces ALL current data with the backup you choose next. Your current data is "
        + "backed up first. This can't be undone from within the app."

    /// The "Undo Last Restore" row → "Undo Last Restore?". Cancel runs nothing; Undo runs the undo. The alert has
    /// no button "Restore", and no alert carries the old title "Restore from Last Backup?".
    ///
    /// The seeded snapshot is an EMPTY folder (`UITestSeed.seedPreRestoreSnapshotFolder`), so an undo run from
    /// it throws `unreadableContainer` at the payload check in `BackupService.restoreReplace` — before the
    /// safety copy and before anything is cleared — and Settings shows "Restore Failed". That is why the Cancel
    /// check looks for "Restore Failed" as well as "Restore Complete".
    @MainActor
    func testUndoLastRestoreAlert_cancelRunsNothing_undoRunsTheUndo() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitestSeedHistory", "-uitestSeedPreRestore"]
        app.launch()
        openSettings(in: app)

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Undo Last Restore")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the 'Undo Last Restore' row exists")
        XCTAssertTrue(scrollUntilHittable(row, in: app), "the 'Undo Last Restore' row can be tapped")
        row.tap()

        // Cancel: the alert closes and no restore runs.
        let alert = assertConfirmationAlert("Undo Last Restore?", message: undoMessage, action: "Undo", in: app)
        XCTAssertFalse(alert.buttons["Restore"].exists, "'Undo Last Restore?': no button titled 'Restore'")
        XCTAssertFalse(app.alerts["Restore from Last Backup?"].exists, "no alert carries the old title")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the alert")
        XCTAssertFalse(app.alerts["Restore Complete"].waitForExistence(timeout: 3), "Cancel runs no restore")
        XCTAssertFalse(app.alerts["Restore Failed"].exists, "Cancel runs no restore")
        XCTAssertTrue(app.navigationBars["Backup and Restore"].exists, "still on the Backup and Restore screen")

        // Undo: the alert closes and the undo runs — it reports a result.
        XCTAssertTrue(waitUntilHittable(row, timeout: UITestWait.element), "the row can be tapped again")
        row.tap()
        let again = assertConfirmationAlert("Undo Last Restore?", message: undoMessage, action: "Undo", in: app)
        XCTAssertFalse(again.buttons["Restore"].exists, "'Undo Last Restore?': no button titled 'Restore'")
        XCTAssertFalse(app.alerts["Restore from Last Backup?"].exists, "no alert carries the old title")
        again.buttons["Undo"].tap()
        XCTAssertTrue(again.waitForNonExistence(timeout: UITestWait.element), "Undo closes the alert")
        if !app.alerts["Restore Failed"].waitForExistence(timeout: UITestWait.element) {
            XCTAssertTrue(app.alerts["Restore Complete"].exists, "Restore runs the undo, which reports a result")
        }
    }

    /// "Restore from a File" → "Restore from a File?"; its Restore button opens the file picker, which then
    /// covers the Backup and Restore screen (the row stops being hittable).
    @MainActor
    func testRestoreFromFileAlert_restoreOpensTheFilePicker() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitestSeedHistory"]
        app.launch()
        openSettings(in: app)

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Restore from a File")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the 'Restore from a File' row exists")
        XCTAssertTrue(scrollUntilHittable(row, in: app), "the 'Restore from a File' row can be tapped")
        row.tap()

        let alert = assertConfirmationAlert("Restore from a File?", message: fileMessage, action: "Restore", in: app)
        alert.buttons["Restore"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestWait.element), "Restore closes the alert")
        sleep(1)   // let the alert's own dismissal finish
        XCTAssertTrue(waitUntilNotHittable(row, timeout: UITestWait.nav),
                      "the file picker opens over Settings, so the row can no longer be tapped")
        app.terminate()
    }

    /// Today → Settings → Backup and Restore, every step asserted.
    @MainActor
    private func openSettings(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
    }
}
