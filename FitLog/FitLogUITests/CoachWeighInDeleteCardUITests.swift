import XCTest

/// The weigh-in delete card on screen (feature "coach-figures-from-the-app", slice 8, P33). The state is injected with
/// `-uitestCoachDeleteWeighInCard`, which stores ONE weigh-in and seeds ONE pending card recorded by the real
/// `delete_weigh_in` handler, under a SCRIPTED provider via `CoachComposition` — no live API is reached. Dark via
/// `-uitestDark`. Tabs are addressed BY LABEL, never by index; content is reached with the shared scroll helpers
/// (`ScreenshotVisibility.swift`), never a fixed swipe count. The test never taps Confirm.
final class CoachWeighInDeleteCardUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// Launch with `stateArg`, then open Coach from its slot. `-uitestClearAgentTurns` on every launch, as
    /// `CoachCardsUITests` does, so the suite never depends on test order.
    @MainActor private func openCoach(_ stateArg: String) {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", stateArg]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav),
                      "the Coach cover is presented")
    }

    /// An element of any type with `identifier` — so an SF Symbol image (the card's icon) is found too.
    @MainActor private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// P33 — the weigh-in delete card: the title "Delete this weigh-in?"; its text exactly two lines, the first
    /// "{weight} · {date} · {time}" (four parts split by " · ", the weight ending " lbs" or " kg" — the date line holds
    /// one " · " of its own), the second exactly "This weigh-in will be permanently deleted. This cannot be undone.";
    /// the red trash icon (`coachWriteDestructiveIcon`) and no ordinary icon (`coachWriteIcon`); Confirm and Cancel; the
    /// whole card in frame, no system alert, and the picture `coach-32-delete-weigh-in-card-dark`. PLANT: a card drawn
    /// with the ordinary icon → RED.
    @MainActor func testDeleteWeighInCard_isRed_trashIcon_twoLines_confirmAndCancel() throws {
        openCoach("-uitestCoachDeleteWeighInCard")
        let title = app.staticTexts["Delete this weigh-in?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the weigh-in delete card shows its title")
        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        let text = summary.label
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2, "exactly two lines: \(text)")
        XCTAssertEqual(lines.last, "This weigh-in will be permanently deleted. This cannot be undone.")
        let parts = (lines.first ?? "").components(separatedBy: " · ")
        XCTAssertEqual(parts.count, 4, "weight · weekday · day · time: \(text)")
        let weight = parts.first ?? ""
        XCTAssertTrue(weight.hasSuffix(" lbs") || weight.hasSuffix(" kg"), "the weight carries its unit: \(text)")
        XCTAssertTrue(element("coachWriteDestructiveIcon").waitForExistence(timeout: UITestWait.element),
                      "the red trash icon shows")
        XCTAssertFalse(element("coachWriteIcon").exists, "no ordinary icon on a delete card")
        XCTAssertTrue(app.buttons["coachWriteConfirm"].exists, "Confirm is offered")
        XCTAssertTrue(app.buttons["coachWriteCancel"].exists, "Cancel is offered")

        // The whole card in frame: its title at the top, its buttons at the bottom.
        scrollUntilFullyVisible(app.buttons["coachWriteCancel"], in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(title, in: app), "the card's title is wholly in frame")
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteConfirm"], in: app), "Confirm is wholly in frame")
        shot("coach-32-delete-weigh-in-card-dark")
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
