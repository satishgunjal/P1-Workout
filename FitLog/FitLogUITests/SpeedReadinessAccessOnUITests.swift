import XCTest

/// Health access turned on in iOS Settings (docs/features/healthkit.md "Refresh."): a last read that left access off is
/// never served from memory, so coming back to the app reads Health at once, well inside five minutes — the readiness card
/// and Settings' Apple Health row no longer say that access is off.
///
/// `-uitestReadinessFixture` feeds SYNTHETIC values; with `-uitestReadinessAccessOffUntilBackground` every read finds
/// nothing until the app has been in the background once, as if access were turned on meanwhile.
///
/// PLANTS: a reading with access off served like any other (`ReadinessFreshness.answer` without `leftAccessOff`, or
/// `HealthKitManager.freshnessAnswer` not passing it), or Today not asking when it returns to the foreground → both RED.
final class SpeedReadinessAccessOnUITests: XCTestCase {

    private let healthRow = "settingsAppleHealthRow"
    /// Every value the Apple Health row can have.
    private let healthValues = ["Connected", "Not Connected", "Off", "Unavailable", "Reading\u{2026}"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Back on Today, the card shows the verdict with no pull and no tap; Settings then reads Connected.
    @MainActor func testBackOnToday_theCardReadsHealthAgain() throws {
        let app = launch()
        openSettingsFromToday(app)
        assertHealthRow(reads: "Off", in: app)
        let bar = app.navigationBars["Settings"]
        bar.buttons["Done"].tap()
        XCTAssertTrue(bar.disappears(within: UITestWait.nav), "Settings closed")

        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Readiness")).firstMatch
        XCTAssertTrue(card.appears(within: UITestWait.element), "the readiness card")
        XCTAssertFalse((card.value as? String ?? "").hasPrefix("Ready to train"), "no verdict while access is off")

        leaveAndComeBack(app)
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "Ready to train"), evaluatedWith: card)
        waitForExpectations(timeout: UITestWait.element)

        openSettingsFromToday(app)
        assertHealthRow(reads: "Connected", in: app)
    }

    /// Back with Settings still open, its row comes to read Connected by itself.
    @MainActor func testBackWithSettingsOpen_theRowReadsConnected() throws {
        let app = launch()
        openSettingsFromToday(app)
        assertHealthRow(reads: "Off", in: app)

        leaveAndComeBack(app)
        XCTAssertTrue(app.navigationBars["Settings"].appears(within: UITestWait.nav), "Settings is still open")
        assertHealthRow(reads: "Connected", in: app)
    }

    // MARK: - Helpers

    @MainActor private func launch(file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestReadinessVariantGreen",
                               "-uitestReadinessAccessOffUntilBackground", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appeared", file: file, line: line)
        return app
    }

    /// Brings the Apple Health row on screen and waits until it reads `expected`.
    @MainActor private func assertHealthRow(reads expected: String, in app: XCUIApplication,
                                            file: StaticString = #filePath, line: UInt = #line) {
        bringOnSettingsScreen(settingsElement(healthRow, in: app), in: app, file: file, line: line)
        let reached = settingsPoll(timeout: UITestWait.element) {
            currentSettingsRowValue(healthRow, among: healthValues, in: app) == expected
        }
        XCTAssertTrue(reached, "the Apple Health row should read '\(expected)' — it reads "
                      + "'\(settingsRowText(healthRow, in: app))'", file: file, line: line)
    }

    /// Presses Home; waits until the app is really in the background (the fixture's switch depends on it), then comes back
    /// to the app. The wait is XCTest's own, which keeps the run loop going while `app.state` changes — `settingsPoll`
    /// sleeps on the main thread.
    @MainActor private func leaveAndComeBack(_ app: XCUIApplication, file: StaticString = #filePath,
                                             line: UInt = #line) {
        XCUIDevice.shared.press(.home)
        let inBackground = NSPredicate { _, _ in
            MainActor.assumeIsolated {
                app.state == .runningBackground || app.state == .runningBackgroundSuspended
            }
        }
        let left = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: inBackground, object: nil)],
                                    timeout: UITestWait.nav)
        XCTAssertEqual(left, .completed, "the app went to the background — its state's raw value is "
                       + "\(app.state.rawValue)", file: file, line: line)

        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: UITestWait.nav), "the app is back",
                      file: file, line: line)
    }
}
