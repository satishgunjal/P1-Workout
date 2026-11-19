import XCTest

/// A restore is refused while a workout is in progress (SE9, operator decision 2026-10-16) — the
/// ENTRY-POINT half, which only a UI test can see: each Settings button must ask
/// `SettingsView.restoreAllowed()` BEFORE its confirmation, file picker or download. (The service half —
/// `BackupService.restoreReplace` refusing at its very start — is unit-tested in
/// `BackupRestoreAllOrNothingTests`.)
///
/// Seeds: `-uitestSeedActiveHome` (a workout in progress) plus `-uitestSeedPreRestore` (a pre-restore
/// snapshot folder, so the "Last pre-restore backup" Undo row is tappable). Covers Restore from a File
/// and the Undo row. **Restore from iCloud is NOT covered:** its row is availability-gated on a signed-in
/// iCloud account, which the simulator doesn't have, so the button can't be reached here — its check is
/// the same `restoreAllowed()` call, and the service-level refusal still stands behind it.
///
/// Captures NO screenshot: it asserts the alert and the absence of the confirmation alert, nothing visual.
final class RestoreWorkoutInProgressUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    @MainActor
    func testRestore_workoutInProgress_eachEntryPointShowsFinishYourWorkoutFirst() throws {
        app.launchArguments = ["-uitestSeedActiveHome", "-uitestSeedPreRestore"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appears")

        let gear = app.buttons["Settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: UITestWait.nav), "the Settings button is on Today")
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: UITestWait.nav), "Settings opens")

        // 1. Restore from a File.
        assertRefused(tapping: "Restore from a File", confirmationTitle: "Restore from a File?")

        // 2. The "Last pre-restore backup" Undo row (tappable because a snapshot is seeded).
        assertRefused(tapping: "Last pre-restore backup", confirmationTitle: "Restore from Last Backup?")
    }

    /// Tap the button whose label contains `label` → "Finish Your Workout First", with its approved
    /// message and one OK; then nothing else started: no confirmation alert (none appears within 3 seconds),
    /// no file picker, no restore alert, and Settings is still showing.
    @MainActor
    private func assertRefused(tapping label: String, confirmationTitle: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: UITestWait.element), "\(label): the row exists",
                      file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(button, in: app), "\(label): the row can be tapped",
                      file: file, line: line)
        button.tap()

        let alert = app.alerts["Finish Your Workout First"]
        XCTAssertTrue(alert.waitForExistence(timeout: UITestWait.element),
                      "\(label): 'Finish Your Workout First' is shown", file: file, line: line)
        XCTAssertTrue(alert.staticTexts["Finish or discard your current workout before restoring a backup."].exists,
                      "\(label): the approved message", file: file, line: line)
        XCTAssertEqual(alert.buttons.count, 1, "\(label): a single button", file: file, line: line)
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestWait.element), "\(label): the alert closes",
                      file: file, line: line)

        XCTAssertFalse(app.alerts[confirmationTitle].waitForExistence(timeout: 3),
                       "\(label): no confirmation alert was shown", file: file, line: line)
        XCTAssertFalse(app.alerts["Restore Complete"].exists, "\(label): no restore ran", file: file, line: line)
        XCTAssertFalse(app.alerts["Restore Failed"].exists, "\(label): no restore ran", file: file, line: line)
        XCTAssertTrue(app.navigationBars["Settings"].exists,
                      "\(label): still in Settings — no file picker covering it", file: file, line: line)
    }
}
