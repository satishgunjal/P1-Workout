import XCTest

/// Today's title (the app-name feature, P2–P4): the app draws its own one-line title in the page (`TodayTitle`) —
/// "Priority One Workout" when it fits, "P1 Workout" when it does not — and the navigation bar shows no title of its own.
/// The title is the one static text with the accessibility identifier "FitLog". Each label is compared with a LITERAL,
/// never with `AppName`, so a title that still reads "FitLog", or the wrong one of the two names, fails here. The second
/// test ends with the committed screenshot `home-10-title-large-text-dark`.
final class TodayTitleUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// P2: at the default text size the title reads the full name, lies wholly inside the window, and sits above the
    /// date line.
    @MainActor
    func testTitle_defaultTextSize_readsTheFullName_insideTheWindow_aboveTheDateLine() throws {
        let app = launch(["-uitestSeedHistory", "-uitestDark"])
        let title = waitForTitle(in: app)

        XCTAssertEqual(title.label, "Priority One Workout",
                       "the title reads the full name at the default text size — it reads '\(title.label)'")
        assertWhollyInsideWindow(title, in: app)

        let dateText = todayDateLineText()
        let dateLine = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", dateText)).firstMatch
        XCTAssertTrue(dateLine.appears(within: UITestWait.element), "the date line '\(dateText)' is on Today")
        XCTAssertLessThanOrEqual(title.frame.maxY, dateLine.frame.minY,
                                 "the title is above the date line — title \(title.frame), date line \(dateLine.frame)")
    }

    /// P3: at the largest accessibility text size the full name does not fit on one line, so the title reads the short
    /// name, and lies wholly inside the window. Ends with the committed screenshot.
    @MainActor
    func testTitle_largestAccessibilityTextSize_readsTheShortName_insideTheWindow() throws {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                          "-uitestSeedHistory", "-uitestDark"])
        let title = waitForTitle(in: app)

        XCTAssertEqual(title.label, "P1 Workout",
                       "the title reads the short name at the largest accessibility text size — it reads "
                       + "'\(title.label)'")
        assertWhollyInsideWindow(title, in: app)

        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = "home-10-title-large-text-dark"
        s.lifetime = .keepAlways
        add(s)
    }

    /// P4: the navigation bar holds neither name, at rest and after the page is scrolled up (no inline title fading
    /// in).
    @MainActor
    func testNavigationBar_showsNoTitle_atRestAndAfterScrollingUp() throws {
        let app = launch(["-uitestSeedHistory", "-uitestDark"])
        let title = waitForTitle(in: app)
        let barTitles = app.navigationBars.staticTexts.matching(
            NSPredicate(format: "label IN %@", ["Priority One Workout", "P1 Workout"]))

        XCTAssertEqual(barTitles.count, 0,
                       "at rest, no navigation bar shows the app's name as its title — found \(barTitles.count)")

        let restingMinY = title.frame.minY
        app.scrollViews.firstMatch.swipeUp()
        let moved = settingsPoll(timeout: UITestWait.element) {
            !title.exists || title.frame.minY != restingMinY
        }
        XCTAssertTrue(moved, "the page scrolled up — the title's top was \(restingMinY) and is "
                      + "\(title.exists ? "\(title.frame.minY)" : "gone")")

        XCTAssertEqual(barTitles.count, 0,
                       "after scrolling up, no navigation bar shows the app's name as its title — found "
                       + "\(barTitles.count)")
    }

    // MARK: - Helpers

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// The static texts whose identifier is exactly "FitLog" — Today's title.
    @MainActor
    private func titles(in app: XCUIApplication) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "identifier == %@", "FitLog"))
    }

    /// Waits for Today's title and checks it is the only static text with the identifier "FitLog".
    @MainActor
    private func waitForTitle(in app: XCUIApplication, file: StaticString = #filePath,
                              line: UInt = #line) -> XCUIElement {
        let query = titles(in: app)
        let title = query.firstMatch
        XCTAssertTrue(title.appears(within: UITestWait.nav),
                      "Today's title (the static text with the identifier \"FitLog\") appears", file: file, line: line)
        XCTAssertEqual(query.count, 1,
                       "exactly one static text has the identifier \"FitLog\" on Today — found \(query.count)",
                       file: file, line: line)
        return title
    }

    /// The title's frame is non-empty and lies wholly inside the window.
    @MainActor
    private func assertWhollyInsideWindow(_ title: XCUIElement, in app: XCUIApplication,
                                          file: StaticString = #filePath, line: UInt = #line) {
        let frame = title.frame
        let window = stableWindowFrame(in: app)
        XCTAssertFalse(frame.isEmpty, "the title has a non-empty frame — \(frame)", file: file, line: line)
        XCTAssertTrue(window.contains(frame),
                      "the title lies wholly inside the window — title \(frame), window \(window)",
                      file: file, line: line)
    }

    /// Today's date as the date line writes it ("EEEE, MMMM d"); the line shows it in capitals, so it is matched
    /// case-insensitively.
    private func todayDateLineText() -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: Date())
    }
}
