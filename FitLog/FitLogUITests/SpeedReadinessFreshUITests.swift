import XCTest

/// The screens ask the freshness rule (docs/features/healthkit.md "Refresh."): a Health reading less than five minutes
/// old serves the Readiness detail screen and Settings, so opening them starts no second read; a tap on Refresh, and a
/// card left waiting for last night's data, still read.
///
/// `-uitestReadinessFixture` feeds SYNTHETIC values; with `-uitestReadinessHoldRefresh` the launch's first read completes
/// and every later one stays running for the rest of the launch, so ANY second read shows as the detail screen's spinner.
///
/// PLANTS: the detail screen's or Settings' request on appearing made to read always, the Refresh button's request
/// skipped, or a waiting card skipped → RED.
final class SpeedReadinessFreshUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Inside five minutes of Today's read, the detail screen shows the Refresh button and no spinner; a tap on Refresh
    /// starts a read all the same.
    @MainActor func testDetail_insideFiveMinutes_showsRefresh_andTheButtonStillReads() throws {
        let app = launch(variant: "Green", headline: "Ready to train")
        openDetail(app)
        assertNoReadStarted(app)

        app.buttons["Refresh"].tap()
        XCTAssertTrue(refreshing(app).appears(within: UITestWait.element), "the tap started a read: the spinner")
        XCTAssertTrue(app.buttons["Refresh"].disappears(within: UITestWait.element), "no Refresh button while it runs")
    }

    /// Settings opened and closed inside five minutes starts no read, so the detail screen opened after it shows no
    /// spinner.
    @MainActor func testSettingsOpenedAndClosed_thenDetail_startsNoRead() throws {
        let app = launch(variant: "Green", headline: "Ready to train")
        openSettingsFromToday(app)
        bringOnSettingsScreen(settingsElement("settingsAppleHealthRow", in: app), in: app)
        let bar = app.navigationBars["Settings"]
        bar.buttons["Done"].tap()
        XCTAssertTrue(bar.disappears(within: UITestWait.nav), "Settings closed")

        openDetail(app)
        assertNoReadStarted(app)
    }

    /// A card left waiting for last night's data is never served from memory: the detail screen shows a read running.
    @MainActor func testWaitingCard_detailReads() throws {
        let app = launch(variant: "Waiting", headline: "Waiting for last night's data")
        openDetail(app)
        XCTAssertTrue(refreshing(app).appears(within: UITestWait.element), "the waiting card reads again: the spinner")
    }

    // MARK: - Helpers

    /// Launches with the fixture `variant` and later reads held, and waits until Today's card reads `headline` — the
    /// launch's first read has ended.
    @MainActor private func launch(variant: String, headline: String, file: StaticString = #filePath,
                                   line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestReadinessVariant\(variant)",
                               "-uitestReadinessHoldRefresh", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appeared", file: file, line: line)
        let card = card(app)
        XCTAssertTrue(card.appears(within: UITestWait.element), "the readiness card", file: file, line: line)
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", headline), evaluatedWith: card)
        waitForExpectations(timeout: UITestWait.element)
        return app
    }

    @MainActor private func card(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Readiness")).firstMatch
    }

    /// The toolbar's spinner, by its accessibility label, whatever its element type.
    @MainActor private func refreshing(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Refreshing")).firstMatch
    }

    @MainActor private func openDetail(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let card = card(app)
        XCTAssertTrue(waitUntilHittable(card, timeout: UITestWait.element), "the readiness card takes taps",
                      file: file, line: line)
        card.tap()
        XCTAssertTrue(app.navigationBars["Readiness"].appears(within: UITestWait.nav), "the detail screen",
                      file: file, line: line)
    }

    /// The detail screen has the Refresh button, and no spinner appears within 3 seconds.
    @MainActor private func assertNoReadStarted(_ app: XCUIApplication, file: StaticString = #filePath,
                                                line: UInt = #line) {
        XCTAssertTrue(app.buttons["Refresh"].appears(within: UITestWait.element), "the Refresh button",
                      file: file, line: line)
        XCTAssertFalse(refreshing(app).waitForExistence(timeout: 3), "no read started: no spinner",
                       file: file, line: line)
        XCTAssertTrue(app.buttons["Refresh"].exists, "the Refresh button is still there", file: file, line: line)
    }
}
