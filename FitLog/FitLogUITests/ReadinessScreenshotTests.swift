import XCTest

/// Screenshot driver for the Readiness detail screen's Sleep ⓘ (2026-10-10). The simulator has no real HealthKit
/// data, so `-uitestReadinessFixture` (simulator-only, `UITestSeed`) feeds FIXED, synthetic readiness values; the
/// connected detail screen with REAL values is the hand-captured `readiness-01` (see `screenshots/readiness/README.md`).
/// Shot names match `screenshots/readiness/readiness-NN-*.png`.
final class ReadinessScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The detail screen shows an ⓘ beside "Sleep"; tapping it opens the explanation with the approved title.
    @MainActor func testDetailSleepInfoIcon_andExplanation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")

        // The fixture makes the Today card CONNECTED, so its tap routes to the detail screen.
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Readiness")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.element), "the readiness card")
        card.tap()
        XCTAssertTrue(app.navigationBars["Readiness"].waitForExistence(timeout: UITestWait.nav), "the detail screen")

        let info = app.buttons["readinessInfoButton-sleep"]
        XCTAssertTrue(info.waitForExistence(timeout: UITestWait.element), "the Sleep ⓘ on the detail screen")
        XCTAssertEqual(info.label, "How FitLog counts sleep", "the ⓘ's accessibility label")
        shot("readiness-02-detail-sleep-info-icon-dark", app)

        info.tap()
        XCTAssertTrue(app.staticTexts["How FitLog counts sleep"].waitForExistence(timeout: UITestWait.nav),
                      "the explanation opened with its approved title")
        XCTAssertTrue(app.buttons["Done"].exists, "the explanation can be dismissed")
        sleep(1)   // let the sheet settle at its detent
        shot("readiness-03-sleep-info-explanation-dark", app)
    }

    @MainActor private func shot(_ name: String, _ app: XCUIApplication) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
