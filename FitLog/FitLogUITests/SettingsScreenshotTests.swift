import XCTest

/// Screenshot driver for Settings sheet + dark-mode spot-check across all tabs.
final class SettingsScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        // Always start with light so dark-mode shots are deliberate.
        XCUIDevice.shared.appearance = .light
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - 1. Settings light-mode layout

    @MainActor
    func testSettingsLayout() throws {
        app.launchArguments = ["-uitestSeedHistory"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()

        // Full settings sheet
        shot("settings-01-light")
        // Committed light overview — scroll the Security card (App Lock, added 2026-08-03) into frame.
        revealSecurityCard(in: app)
        shot("settings-02-overview-light")

        // Scroll if anything is below the fold
        app.scrollViews.firstMatch.swipeUp()
        shot("settings-01b-light-scrolled")

        closeSettings()
    }

    // MARK: - 2. Appearance picker: switch to Dark, confirm, relaunch

    @MainActor
    func testDarkModePersistence() throws {
        app.launchArguments = ["-uitestSeedHistory"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()
        // Tap "Dark" in the Appearance segmented picker
        tapSegment(label: "Dark")
        sleep(1)
        shot("settings-02-dark-selected")
        // Committed dark overview — scroll the Security card (App Lock, added 2026-08-03) into frame.
        revealSecurityCard(in: app)
        shot("settings-01-overview-dark")
        closeSettings()

        // Home should now render dark
        shot("settings-02-home-dark")

        // History tab
        app.tabBars.buttons["History"].tap()
        _ = app.staticTexts["History"].waitForExistence(timeout: 3)
        shot("settings-02-history-dark")

        // Progress tab
        app.tabBars.buttons["Progress"].tap()
        _ = app.staticTexts["Progress"].waitForExistence(timeout: 3)
        shot("settings-02-progress-dark")

        // Back to Today then open a workout to spot-check the logger
        app.tabBars.buttons["Today"].tap()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
        openWorkout()
        shot("settings-02-logger-dark")
        dismissWorkout()

        // Relaunch without seed to confirm persistence. `-uitestKeepStore` is the explicit opt-out from the central
        // UI-test store reset (UITestSeed): this relaunch must see the first launch's seeded data (and the appearance
        // it just set) — the ONE kind of launch that may skip the reset. (A launch with no `-uitest…` argument is not
        // reset anyway; the flag makes the dependency explicit and keeps it working if that ever changes.)
        app.terminate()
        let app2 = XCUIApplication()
        app2.launchArguments = ["-uitestKeepStore"]
        app2.launch()
        _ = app2.staticTexts["FitLog"].waitForExistence(timeout: 5)
        shot("settings-02-home-dark-after-relaunch")

        // Reset to system for subsequent tests
        openSettingsIn(app2)
        tapSegmentIn(app2, label: "System")
        closeSettingsIn(app2)
    }

    // MARK: - 3. Light mode: Settings sheet with System/Light/Dark labels visible

    @MainActor
    func testSettingsAllTabs() throws {
        app.launchArguments = ["-uitestSeedHistory"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        // Home light
        shot("settings-03-home-light")

        // History light
        app.tabBars.buttons["History"].tap()
        _ = app.staticTexts["History"].waitForExistence(timeout: 3)
        shot("settings-03-history-light")

        // Progress light
        app.tabBars.buttons["Progress"].tap()
        _ = app.staticTexts["Progress"].waitForExistence(timeout: 3)
        shot("settings-03-progress-light")

        // Today: open logger
        app.tabBars.buttons["Today"].tap()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
        openWorkout()
        shot("settings-03-logger-light")
        dismissWorkout()
    }

    // MARK: - 4. Backup + Security cards (dark) — Phase 3 Settings additions

    /// Captures the Phase 3 Data area: the "On This Device" card — Restore-from-a-File row (B2) +
    /// "Include voice recordings" audio toggle + "Last pre-restore backup" line (B2.1) — with the
    /// Security card (Face ID App Lock, 2b) sharing the frame at the top. Dark (app-forced
    /// via `-uitestDark`); a seeded pre-restore folder makes the snapshot line show a timestamp
    /// rather than "None yet". (The Security card also appears in the refreshed overview shots, so no
    /// separate Security capture is needed — it would be a byte-dup of settings-01-overview-dark.)
    @MainActor
    func testBackupDataCardDark() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestSeedPreRestore", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()

        // Scroll the pre-restore line (the Data card's last row) into frame; from Security down the
        // sheet fits one screen, so this one shot shows Security + Restore row + audio toggle + line.
        reveal(labelContaining: "Last pre-restore backup", in: app)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Restore from a File")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Include voice recordings")).firstMatch.exists)
        shot("settings-03-data-card-dark")

        closeSettings()
    }

    // MARK: - 5. Coach Usage card (agent-layer #14 — the allowance, Phase 5.2 Build 4)

    /// The allowance in its RESTING state: under the cap, with a few seeded turns to price. Spend is
    /// seeded through the TURN ROWS — there is no stored cost to inject, since every figure on this card
    /// is computed from token counts at read time.
    ///
    /// Uses `ScreenshotVisibility`'s containment helper rather than this file's older `isHittable`
    /// `reveal`: hittability is true for a view clipped at the edge of a scroll view, which is how two
    /// committed fixtures came to show something other than what they were named for.
    @MainActor
    func testCoachUsageCardDark() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark",
                               "-uitestClearAgentTurns", "-uitestSeedAgentSpend"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()

        let headline = app.staticTexts["coachUsageHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 5), "the Coach Usage card is present")
        scrollUntilFullyVisible(headline, in: app)

        // PLAIN LANGUAGE, not raw tokens (#14): the release surface talks money and questions.
        XCTAssertTrue(headline.label.contains("used this month"), "got: \(headline.label)")
        XCTAssertFalse(headline.label.lowercased().contains("token"),
                       "raw token counts belong to the DEBUG card, not this one")
        XCTAssertTrue(app.staticTexts["coachUsageDetail"].label.contains(" · "),
                      "the middle-dot separator, per the LOCKED convention")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Monthly limit")).firstMatch.exists,
            "the cap is operator-adjustable from here, not a build constant")
        XCTAssertFalse(app.staticTexts["coachUsageAtCap"].exists, "resting state: not at the cap")

        shot("settings-07-coach-usage-dark")

        closeSettings()
    }

    // MARK: - 6. "Restore from a File?" — an alert with Cancel and a red Restore

    /// The confirmation in front of a restore that REPLACES all data: an alert titled "Restore from a File?"
    /// with its message and exactly two buttons, Cancel and Restore (shared `assertConfirmationAlert`). Cancel
    /// closes it and opens no file picker: the row stays tappable, Settings stays showing, and no restore
    /// result appears.
    @MainActor
    func testRestoreFromFileConfirmDark() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uitestSeedHistory", "-uitestSeedPreRestore", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appears")
        let gear = app.buttons["Settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: UITestWait.nav), "the Settings button is on Today")
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: UITestWait.nav), "Settings opens")

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Restore from a File")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the 'Restore from a File' row exists")
        XCTAssertTrue(scrollUntilHittable(row, in: app), "the 'Restore from a File' row can be tapped")
        row.tap()

        let alert = assertConfirmationAlert(
            "Restore from a File?",
            message: "This replaces ALL current data with the backup you choose next. Your current data is "
                + "backed up first. This can't be undone from within the app.",
            action: "Restore", in: app)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(waitUntilHittable(cancel, timeout: UITestWait.element), "the alert has settled")
        shot("settings-08-restore-confirm-dark")

        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the alert")
        XCTAssertTrue(waitUntilHittable(row, timeout: UITestWait.element), "the row can be tapped again")
        XCTAssertFalse(waitUntilNotHittable(row, timeout: 3), "no file picker covers Settings after Cancel")
        XCTAssertTrue(app.navigationBars["Settings"].exists, "still in Settings")
        XCTAssertFalse(app.alerts["Restore Complete"].exists, "Cancel runs no restore")
        XCTAssertFalse(app.alerts["Restore Failed"].exists, "Cancel runs no restore")
    }

    // MARK: - Helpers

    /// Robust reveal: swipe up until an element whose label CONTAINS `text` is hittable (label-contains
    /// + isHittable, NOT a fixed swipe count). No-op if already visible.
    @MainActor private func reveal(labelContaining text: String, in a: XCUIApplication) {
        let target = a.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        var tries = 0
        while !target.isHittable && tries < 8 {
            a.swipeUp()
            tries += 1
        }
    }

    @MainActor private func openSettings() {
        openSettingsIn(app)
    }
    @MainActor private func openSettingsIn(_ a: XCUIApplication) {
        let gear = a.buttons["Settings"]
        if gear.waitForExistence(timeout: 3) { gear.tap() }
        _ = a.staticTexts["Settings"].waitForExistence(timeout: 4)
    }

    @MainActor private func closeSettings() {
        closeSettingsIn(app)
    }
    @MainActor private func closeSettingsIn(_ a: XCUIApplication) {
        let done = a.buttons["Done"]
        if done.waitForExistence(timeout: 2) { done.tap() }
        _ = a.staticTexts["FitLog"].waitForExistence(timeout: 3)
    }

    @MainActor private func tapSegment(label: String) {
        tapSegmentIn(app, label: label)
    }
    @MainActor private func tapSegmentIn(_ a: XCUIApplication, label: String) {
        let seg = a.segmentedControls.firstMatch
        if seg.waitForExistence(timeout: 2) {
            // Try buttons within segmented controls
            let btn = seg.buttons[label]
            if btn.exists { btn.tap(); return }
        }
        // Fallback: find any button with this label
        let btn = a.buttons[label]
        if btn.waitForExistence(timeout: 2) { btn.tap() }
    }

    @MainActor private func openWorkout() {
        let fab = app.buttons["Start Workout"]
        if fab.waitForExistence(timeout: 3) { fab.tap() }
        // Wait for the logger to appear (exercise picker or set input)
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 4)
    }

    @MainActor private func dismissWorkout() {
        // Swipe down to dismiss fullScreenCover
        app.swipeDown()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
    }

    /// Scroll the Settings sheet until the Security card's "App Lock" row is on screen (robust
    /// label-contains match + hittable check — no fixed swipe count). No-op if already visible.
    /// Reveals the new Security section (Face ID app-lock toggle) so the committed overview shots
    /// show it. The Security card sits above Routines, so this is the near-top of the sheet.
    @MainActor private func revealSecurityCard(in a: XCUIApplication) {
        let target = a.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "App Lock")).firstMatch
        var tries = 0
        while !target.isHittable && tries < 6 {
            a.swipeUp()
            tries += 1
        }
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
