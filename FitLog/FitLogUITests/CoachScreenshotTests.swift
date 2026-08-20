import XCTest

/// Screenshot driver for the Coach surface (Phase 5.2 Build 2a — the shell).
///
/// Each state is injected with a `-uitestCoach…` launch argument. **No network is possible here**: this
/// build has no provider, no loop, and no tool call — the shell renders injected state only (LOCKED #5
/// holds trivially). Dark via `-uitestDark`.
///
/// Tabs are addressed BY LABEL through `app.tabBars.buttons[…]`, never by index — this build adds a
/// fifth slot, so any index- or position-based tab access would now land on the wrong screen. Content is
/// reached with a scroll-to-element helper, never a fixed swipe count.
final class CoachScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// Launch, then open Coach from the fifth slot.
    @MainActor private func openCoach(_ stateArg: String) {
        app.launchArguments = ["-uitestDark", stateArg]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: 5),
                      "the Coach cover is presented")
    }

    // 1) Empty state — the four starter groups, with ACT dimmed and tagged LATER.
    @MainActor func testEmptyState() throws {
        openCoach("-uitestCoachEmpty")
        XCTAssertTrue(app.staticTexts["ASK"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ACT"].exists, "ACT is shown, not hidden")
        XCTAssertTrue(app.staticTexts["LATER"].exists, "ACT carries the LATER marker")
        XCTAssertFalse(app.buttons["coachSendButton"].isEnabled, "empty field → send disabled")
        shot("coach-01-empty-state-dark")
    }

    // 2) Running — the single control shows STOP; there is no separate Cancel.
    @MainActor func testRunning() throws {
        openCoach("-uitestCoachRunning")
        XCTAssertTrue(app.otherElements["coachRunningIndicator"].waitForExistence(timeout: 5)
                      || app.staticTexts["Thinking…"].waitForExistence(timeout: 5),
                      "running state visible")
        XCTAssertEqual(app.buttons["coachSendButton"].label, "Stop",
                       "one control: it becomes Stop while a turn runs")
        XCTAssertFalse(app.buttons["Cancel"].exists, "there is no separate Cancel control")
        shot("coach-02-running-dark")
    }

    // 3) Completed — the RENDERED markdown answer (heading + bold bullets), via the shared renderer.
    @MainActor func testCompletedRendersMarkdown() throws {
        openCoach("-uitestCoachCompleted")
        XCTAssertTrue(scrollTo("best session of the window", timeout: 10), "rendered answer visible")
        XCTAssertFalse(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "###")).firstMatch.exists,
            "block markdown is rendered, not shown as literal syntax")
        shot("coach-03-completed-dark")
    }

    // 4) The fifth slot presents a COVER and does not switch tabs (L1) — asserted, not screenshotted.
    @MainActor func testCoachSlotPresentsCover_andDoesNotSwitchTabs() throws {
        app.launchArguments = ["-uitestDark", "-uitestCoachEmpty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.tabBars.buttons["History"].isSelected, "on History before opening Coach")

        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: 5))
        app.buttons["coachCloseButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["History"].isSelected,
                      "closing Coach returns to the tab the user came from — the selection never moved")
        XCTAssertFalse(app.tabBars.buttons["Coach"].isSelected, "the Coach slot is never a selected tab")
    }

    // 5) A live starter fills the field; the inert ACT starter does not.
    @MainActor func testStarters_liveFillsField_actDoesNot() throws {
        openCoach("-uitestCoachEmpty")

        app.buttons["coachStarter-ask-last-session"].tap()
        XCTAssertTrue(app.buttons["coachSendButton"].isEnabled, "a live starter fills the field")

        // Clear, then confirm ACT populates nothing.
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        if field.exists {
            field.tap()
            field.press(forDuration: 1.0)
            if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
            field.typeText(XCUIKeyboardKey.delete.rawValue)
        }

        app.buttons["coachStarter-act-log-set"].tap()
        XCTAssertTrue(app.staticTexts["Not yet"].waitForExistence(timeout: 3),
                      "the inert ACT starter explains instead of sending")
    }

    // 6) The Analytics tab is DISPLAYED as Stats (L2) and still reaches the same screen.
    @MainActor func testStatsSlotOpensAnalytics() throws {
        app.launchArguments = ["-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Stats"].exists, "the fourth slot is displayed as Stats")
        XCTAssertFalse(app.tabBars.buttons["Analytics"].exists, "the old label is gone from the tab bar")
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5),
                      "the SCREEN keeps its Analytics title — the rename is the tab label only")
    }

    // MARK: - Helpers

    @MainActor private func scrollTo(_ label: String, timeout: TimeInterval = 5, maxSwipes: Int = 12) -> Bool {
        let match = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        if match.waitForExistence(timeout: timeout) && match.isHittable { return true }
        for _ in 0..<maxSwipes {
            if match.exists && match.isHittable { return true }
            app.swipeUp()
        }
        return match.exists
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
