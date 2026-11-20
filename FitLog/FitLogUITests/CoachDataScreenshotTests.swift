import XCTest

/// Screenshot driver + UI test for the Coach screen's Data group — Delete All Coach Data — and its confirmation
/// (agent-layer A44). Settings → Coach → bring the Data group's header, button and footnote on screen → capture;
/// then tap Delete All Coach Data → the confirmation is an alert, "Delete all Coach data?", with its full message
/// and exactly two buttons, Cancel and Delete (the shared `assertConfirmationAlert`) → capture → Cancel. Cancel
/// deletes nothing: the Usage group's detail line ("3 questions · …", from the seed's three turns) reads the same
/// after going back to the main screen, closing Settings and reopening it on the Coach screen. The test never taps
/// Delete. `-uitestDark` for the dark-mode-first capture; `-uitestSeedAgentSpend` seeds three turns so the delete
/// target is real.
final class CoachDataScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testDeleteAllCard_andConfirm() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appears")

        openSettings()
        let usageBefore = coachUsageDetail()
        XCTAssertTrue(usageBefore.hasPrefix("3 questions · "),
                      "the seed's three turns are counted — got \(usageBefore)")

        // The Data group is the LAST group of the Coach screen, a lazy List: bring the button on screen, then its
        // footnote, with the shared Settings helper (it fails the test when an element never comes on screen).
        let deleteButton = app.buttons["deleteAllCoachDataButton"]
        bringOnSettingsScreen(deleteButton, in: app)
        let footnote = app.staticTexts.matching(NSPredicate(
            format: "label == %@",
            "Permanently deletes your Coach conversation history and any saved diagnostic runs. Your stored memory "
                + "facts, consent, and other settings are kept — delete individual facts in Coach Memory above. "
                + "This can't be undone.")).firstMatch
        bringOnSettingsScreen(footnote, in: app)
        let header = settingsElement("coachHeaderData", in: app)
        XCTAssertTrue(header.exists, "the Data header")
        XCTAssertEqual(header.label.lowercased(), "data")
        XCTAssertTrue(isOnSettingsScreen(header, in: app), "the Data header is on screen")
        XCTAssertTrue(isOnSettingsScreen(deleteButton, in: app), "Delete All Coach Data is on screen")
        XCTAssertTrue(isOnSettingsScreen(footnote, in: app), "the Data footnote, exactly, is on screen")
        shot("coach-data-01-card-dark")

        XCTAssertTrue(waitUntilHittable(deleteButton, timeout: UITestWait.element),
                      "Delete All Coach Data can be tapped")
        deleteButton.tap()
        let alert = assertConfirmationAlert(
            "Delete all Coach data?",
            message: "This permanently deletes your Coach conversation history and any saved diagnostic runs. "
                + "Your stored memory facts (delete those in Coach Memory), your consent, and your settings "
                + "are kept. It also resets this month's Coach usage figure, since that's calculated from the "
                + "deleted conversation. This can't be undone.",
            action: "Delete", in: app)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(waitUntilHittable(cancel, timeout: UITestWait.element), "the alert has settled")
        shot("coach-data-02-confirm-dark")

        // Dismiss WITHOUT deleting — never tap Delete here: a real wipe would touch UserDefaults.
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the alert")

        // Nothing was deleted. Read after reopening, not in place: the Usage group is computed when the Coach
        // screen is drawn.
        goBackToSettings(from: "Coach", in: app)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: UITestWait.element), "Settings has a Done button")
        done.tap()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "back on Today")
        openSettings()
        XCTAssertEqual(coachUsageDetail(), usageBefore, "Cancel deleted no Coach turn")
    }

    // MARK: - Helpers

    /// Today → Settings → Coach, every step asserted.
    @MainActor private func openSettings() {
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)
    }

    /// The Usage group's detail line ("N questions · $X left"); fails the test if it is absent.
    @MainActor private func coachUsageDetail() -> String {
        let detail = app.staticTexts["coachUsageDetail"]
        XCTAssertTrue(detail.waitForExistence(timeout: UITestWait.element), "the Usage detail line is present")
        return detail.label
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
