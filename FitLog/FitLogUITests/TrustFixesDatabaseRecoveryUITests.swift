import XCTest

/// The "Database Recovery" alert (feature "trust-fixes", slice 1, P5; docs/features/settings-export.md "Error
/// surfacing"). It is raised by the launch arguments `-storeRecoveryOccurred YES`, which iOS reads as the app's own
/// UserDefaults flag for this launch — no store is set aside. Those arguments PIN the flag, so the alert can't go away:
/// the test never taps OK and never asserts that it closes. Dark via `-uitestDark`.
final class TrustFixesDatabaseRecoveryUITests: XCTestCase {

    let app = XCUIApplication()

    /// The whole message, typed out. Compared by reading the labels: an XCUITest subscript fails on a string over 128
    /// characters.
    private let message = "Priority One Workout couldn't open its data and started with an empty history. Your original data files are kept on this device and were not deleted. If you have a backup, you can restore it in Settings, under Backup and Restore. Contact support if you need help recovering the original files."

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// P5 — the alert says what happened and what to do, word for word, with the one button "OK"; the picture
    /// `trust-fixes-01-database-recovery-alert-dark`. PLANT: the old message, or one word changed → RED.
    @MainActor func testDatabaseRecoveryAlert_saysWhatHappened_andWhatToDo() throws {
        // The key and its value stand first, so no other argument can be read as their pair.
        app.launchArguments = ["-storeRecoveryOccurred", "YES", "-uitestDark"]
        app.launch()

        let alert = app.alerts["Database Recovery"]
        XCTAssertTrue(alert.waitForExistence(timeout: UITestWait.nav), "the Database Recovery alert shows")

        let labels = alert.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(labels.contains(message), "one of the alert's texts is the whole message — found: \(labels)")

        let buttons = alert.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(buttons, ["OK"], "exactly one button, OK")

        shot("trust-fixes-01-database-recovery-alert-dark")
    }

    // MARK: - Helpers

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
