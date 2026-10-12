import XCTest

/// Guard for the iPhone portrait lock (CLAUDE.md, LOCKED 2026-10-12).
///
/// **WHY THIS EXISTS.** While iPhone allowed landscape, the template launch test
/// (`FitLogUITestsLaunchTests`, `runsForEachTargetApplicationUIConfiguration = true`) ran once per
/// supported orientation and left its parallel test copy in LANDSCAPE. The next suite on that copy then
/// failed every safe-area check with a (0,0,874,338) rect — a landscape iPhone 17 minus the tab bar — the
/// long-running "frozen safe area" gate flake. Locking iPhone to portrait is the fix; this test fails if
/// the lock is ever removed, so the flake cannot quietly come back.
///
/// It rotates the DEVICE to landscape and asserts the APP's window stays portrait. `tearDown` ALWAYS
/// rotates back, so this test can never leave a copy sideways itself.
final class OrientationLockUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor func testAppStaysPortraitWhenTheDeviceRotates() throws {
        app.launchArguments = ["-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        let window = app.windows.firstMatch
        let before = window.frame
        XCTAssertTrue(before.width > 0 && before.width < before.height,
                      "the app starts portrait; window=\(before)")

        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertEqual(XCUIDevice.shared.orientation, .landscapeRight,
                       "the device must actually be rotated, or a portrait window proves nothing")

        // Wait out the rotation. An app that allows landscape turns its window within a second; watch for
        // the full load-tolerant wait and stop at the first landscape read. Each `.frame` read takes a
        // fresh accessibility snapshot, so the loop is self-pacing (no fixed sleep).
        let deadline = Date().addingTimeInterval(UITestWait.element)
        var last = window.frame
        while Date() < deadline {
            last = window.frame
            if last.width > last.height { break }
        }
        XCTAssertTrue(last.width > 0 && last.width < last.height,
                      "the app must stay PORTRAIT when the device rotates (iPhone is portrait-only); window=\(last)")
    }
}
