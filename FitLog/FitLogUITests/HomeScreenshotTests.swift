import XCTest

/// Screenshot driver for the Today (Home) screen — Phase 2b close.
///
/// Reuses the EXISTING home seeds (`-uitestSeedActiveHome` / `-uitestClean` /
/// `-uitestSeedStaleHome` / `-uitestSeedHistory`) + `-uitestDark` for dark-first capture — no
/// new seed infra. Shot names match the committed `screenshots/home/home-0N-*.png` files 1:1 so
/// `scripts/regen-screenshots.sh` maps them by identity.
///
/// The readiness card's CONNECTED triad needs real HealthKit values a simulator can't produce, so
/// it is deliberately NOT captured here — these shots show the honest non-connected Today.
final class HomeScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testHomeActive() throws {
        captureHome(seed: "-uitestSeedActiveHome", name: "home-01-active")
    }

    @MainActor func testHomeEmpty() throws {
        captureHome(seed: "-uitestClean", name: "home-02-empty")
    }

    @MainActor func testHomeStale() throws {
        captureHome(seed: "-uitestSeedStaleHome", name: "home-03-stale")
    }

    @MainActor func testHomeWithData() throws {
        captureHome(seed: "-uitestSeedHistory", name: "home-04-with-data")
    }

    // MARK: - Helper

    @MainActor private func captureHome(seed: String, name: String) {
        let app = XCUIApplication()
        app.launchArguments = [seed, "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5),
                      "Today screen did not appear for \(name)")
        // Let the readiness card's async refresh + any streak/animation settle.
        sleep(1)
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
