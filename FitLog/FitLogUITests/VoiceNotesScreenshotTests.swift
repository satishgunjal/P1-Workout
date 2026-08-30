import XCTest

/// Screenshot driver for the voice-note playback control on the session-detail screen.
/// Seeds a finished session whose per-variation note carries audio (`-uitestSeedVoiceNote`) so
/// `NotePlaybackControl` renders its play button + duration (the `.playable` state), then navigates
/// History → session detail and captures it. Dark (app-forced via `-uitestDark`). Simulator-only.
final class VoiceNotesScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .light   // app forces dark via -uitestDark; device stays light
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testSessionDetailPlaybackControlDark() throws {
        app.launchArguments = ["-uitestSeedVoiceNote", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        // History tab → the seeded finished session.
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 4))

        // Open the session detail (the only row — tap the first session button).
        let row = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Bench")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()

        // The playback control renders a Play button (accessibilityLabel "Play voice note").
        // Robust: scroll it FULLY into the safe content area before the shot. `scrollUntilFullyVisible`
        // (ScreenshotVisibility) XCTFails if it cannot get there — so a capture is never taken on an
        // off-frame/clipped button. Replaces a bare `waitForExistence` that returned before the button was
        // in frame and flaked ~1 in 5 (existence ≠ visible).
        XCTAssertTrue(app.buttons["Play voice note"].waitForExistence(timeout: 4))
        scrollUntilFullyVisible(app.buttons["Play voice note"], in: app)
        shot("voice-notes-01-playback-control-dark")
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
