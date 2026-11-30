import XCTest

/// Today's in-progress card is up to date when the logger closes (docs/features/history.md, "The session title on
/// Today"): its count is `SetFormatting.setCountText` over all the active workout's sets, read through a live query, so a
/// warm-up logged in the logger shows on the card as soon as the logger closes — with no relaunch. The seed
/// `-uitestSeedActiveHome` is an active workout of 2 working Bench Press sets and no warm-up. Ends with the committed
/// screenshot `home-09-active-warmup-count-dark`. A second test logs and saves a workout of 2 warm-ups and 3 working
/// sets from a clean store and checks the finished workout's surfaces on screen — Today's Last Workout card and its
/// History row — still read "3 sets" (working sets only).
///
/// The logger moves (the Working / Warmup segment and Log Set, the input card brought on screen by swiping DOWN until the
/// weight field can be tapped) are copied from `FinishWorkoutChipsUITests`' helpers. Every assertion names its step.
final class TodayActiveCardUITests: XCTestCase {

    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        // Discard the active session this test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
    }

    /// P6: one warm-up logged in the logger, the logger closed → the card reads "2 sets · 1 warmup", not the stale
    /// "2 sets", with no relaunch.
    @MainActor
    func testActiveCard_countsAWarmupLoggedInTheLogger_afterClose_noRelaunch() throws {
        // Launched ONCE; never relaunched below.
        app.launchArguments = ["-uitestSeedActiveHome", "-uitestDark"]
        app.launch()

        // STEP 1 — the in-progress card, before: 2 working sets.
        let card = app.buttons["todayActiveCard"]
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.nav), "step 1: Today shows the in-progress card")
        XCTAssertEqual(card.value as? String, "2 sets", "step 1: the card counts the seed's 2 working sets")

        // STEP 2 — open the logger from the card.
        card.tap()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav),
                      "step 2: the logger opens from the card")

        // STEP 3 — choose a warm-up.
        let before = deleteButtons.count
        selectKind("Warmup", step: "step 3 (warm-up)")

        // STEP 4 — log it: one more row, and no rest.
        tapLogSet(step: "step 4 (log the warm-up)")
        XCTAssertTrue(poll { self.deleteButtons.count == before + 1 },
                      "step 4: the warm-up is logged — \(before + 1) rows expected, \(deleteButtons.count) found")
        XCTAssertFalse(app.buttons["Skip"].exists, "step 4: a warm-up starts no rest")

        // STEP 5 — close the logger; Today shows the card again.
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: UITestWait.element), "step 5: the logger's Close")
        close.tap()
        XCTAssertTrue(app.buttons["Log Set"].waitForNonExistence(timeout: UITestWait.nav), "step 5: the logger closed")
        XCTAssertTrue(poll(UITestWait.nav) { card.exists && card.isHittable },
                      "step 5: Today's in-progress card is back and can be tapped")

        // STEP 6 — the card counts the warm-up, with no relaunch.
        let expected = "2 sets \u{00B7} 1 warmup"
        _ = poll { (card.value as? String) == expected }
        XCTAssertEqual(card.value as? String, expected,
                       "step 6: the card counts the warm-up after the logger closed — it must not still read the "
                       + "stale \"2 sets\"")

        // STEP 7 — the card lies on screen; the committed screenshot.
        let window = stableWindowFrame(in: app)
        XCTAssertTrue(window.contains(card.frame),
                      "step 7: the card lies on screen — its frame \(card.frame), the window \(window)")
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = "home-09-active-warmup-count-dark"
        s.lifetime = .keepAlways
        add(s)
    }

    /// P7 on screen: a workout of 2 warm-ups and 3 working sets of Bench Press, logged in the logger and saved, reads
    /// "3 sets" — never "5 sets", never a warm-up count — on Today's Last Workout card and on its History row. Goes RED
    /// if a finished workout's surface on screen counts warm-ups (e.g. Today's working-sets-only query widened).
    @MainActor
    func testLastWorkoutCard_finishedWorkoutWithWarmups_reads3Sets() throws {
        // STEP 1 — start a workout on a clean store (launched ONCE; never relaunched below); the logger opens on
        // Bench Press.
        openLogger()
        XCTAssertTrue(app.buttons["Bench Press"].firstMatch.waitForExistence(timeout: UITestWait.element),
                      "step 1: the logger opens on Bench Press (the clean store's default exercise)")

        // STEP 2 — two warm-ups; a warm-up starts no rest.
        for n in 1...2 {
            let step = "step 2 (warm-up \(n))"
            selectKind("Warmup", step: step)
            tapLogSet(step: step)
            XCTAssertTrue(poll { self.deleteButtons.count == n },
                          "\(step): the warm-up is logged — \(n) rows expected, \(deleteButtons.count) found")
            XCTAssertFalse(app.buttons["Skip"].exists, "\(step): a warm-up starts no rest")
        }

        // STEP 3 — three working sets, each rest skipped.
        for n in 1...3 {
            let step = "step 3 (working set \(n))"
            selectKind("Working", step: step)
            tapLogSet(step: step)
            skipRest(step: step)
            XCTAssertTrue(poll { self.deleteButtons.count == 2 + n },
                          "\(step): the working set is logged — \(2 + n) rows expected, \(deleteButtons.count) found")
        }
        XCTAssertEqual(deleteButtons.count, 5, "step 3: the workout holds 2 warm-ups and 3 working sets")

        // STEP 4 — Finish, then Save Workout (not empty, so no empty-workout dialog).
        scrollToTop()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: UITestWait.element), "step 4: the logger's Finish")
        finish.tap()
        let save = app.buttons["Save Workout"]
        XCTAssertTrue(save.waitForExistence(timeout: UITestWait.nav), "step 4: the finish sheet opens")
        save.tap()
        XCTAssertTrue(app.buttons["Log Set"].waitForNonExistence(timeout: UITestWait.nav),
                      "step 4: the workout is saved and the logger closed")

        // STEP 5 — Today's Last Workout card reads 3 sets.
        let card = app.descendants(matching: .any).matching(identifier: "todayLastWorkoutCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.nav), "step 5: Today shows the Last Workout card")
        _ = poll { self.lastWorkoutCardText().contains("3 sets \u{00B7} ") }
        let cardText = lastWorkoutCardText()
        XCTAssertTrue(cardText.contains("3 sets \u{00B7} "),
                      "step 5: the Last Workout card counts the 3 working sets — it reads '\(cardText)'")
        XCTAssertFalse(cardText.contains("warmup"),
                       "step 5: the Last Workout card names no warm-ups — it reads '\(cardText)'")
        XCTAssertFalse(cardText.contains("5 sets"),
                       "step 5: the Last Workout card does not count the warm-ups — it reads '\(cardText)'")

        // STEP 6 — the History row reads 3 sets.
        let historyTab = app.tabBars.buttons["History"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: UITestWait.nav), "step 6: the History tab")
        historyTab.tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UITestWait.nav), "step 6: History opens")
        let statLines = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "[0-9]+ sets? \u{00B7} .*"))
        var swipes = 0
        while !statLines.firstMatch.waitForExistence(timeout: swipes == 0 ? UITestWait.element : 2) && swipes < 4 {
            scroller(in: app).swipeUp()
            swipes += 1
        }
        XCTAssertTrue(statLines.firstMatch.exists, "step 6: History shows the workout's row and its stat line")
        let rowLines = statLines.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        XCTAssertFalse(rowLines.isEmpty, "step 6: the row's stat line is on screen in History")
        for line in rowLines {
            XCTAssertTrue(line.label.hasPrefix("3 sets \u{00B7} "),
                          "step 6: the History row counts the 3 working sets — it reads '\(line.label)'")
            XCTAssertFalse(line.label.contains("warmup"),
                           "step 6: the History row names no warm-ups — it reads '\(line.label)'")
            XCTAssertFalse(line.label.contains("5 sets"),
                           "step 6: the History row does not count the warm-ups — it reads '\(line.label)'")
        }
    }

    // MARK: - Today's Last Workout card

    /// The Last Workout card's text: the label of every element carrying `todayLastWorkoutCard`, and of every static
    /// text inside them — whichever way SwiftUI exposes the card's NavigationLink.
    @MainActor
    private func lastWorkoutCardText() -> String {
        var parts: [String] = []
        let elements = app.descendants(matching: .any).matching(identifier: "todayLastWorkoutCard")
        for element in elements.allElementsBoundByIndex where element.exists {
            if !element.label.isEmpty { parts.append(element.label) }
            for text in element.staticTexts.allElementsBoundByIndex where text.exists && !text.label.isEmpty {
                parts.append(text.label)
            }
        }
        return parts.joined(separator: " | ")
    }

    // MARK: - Opening (copied from FinishWorkoutChipsUITests)

    /// Start (or, after an interrupted run, resume) a workout, the way the passing logger suites do.
    @MainActor
    private func openLogger() {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: UITestWait.nav) { start.tap() }
        else if resume.waitForExistence(timeout: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav), "step 1: the logger opens")
    }

    /// Swipes the logger's scroll view (the shared `scroller(in:)`) down to its top.
    @MainActor
    private func scrollToTop() {
        for _ in 0..<3 { scroller(in: app).swipeDown() }
    }

    /// A working set starts the rest (the rest card sits above the scroll view): Skip it.
    @MainActor
    private func skipRest(step: String, file: StaticString = #filePath, line: UInt = #line) {
        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: UITestWait.element), "\(step): a working set starts the rest",
                      file: file, line: line)
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: UITestWait.element), "\(step): the rest ended after Skip",
                      file: file, line: line)
    }

    // MARK: - The logger's rows

    /// The logger's set rows for the exercise on screen, by their delete buttons ("Delete set 1", …).
    private var deleteButtons: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Delete set "))
    }

    // MARK: - Moving on the logger (copied from FinishWorkoutChipsUITests)

    private var weightField: XCUIElement { app.textFields["weightValue"] }

    /// Swipes the screen down until `target` can be tapped; fails the test when it never can.
    @MainActor
    private func revealAtTop(_ target: XCUIElement, _ what: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        var swipes = 0
        while !target.isHittable && swipes < 6 {
            scroller(in: app).swipeDown()
            swipes += 1
        }
        XCTAssertTrue(target.isHittable, "\(what) is on screen and can be tapped", file: file, line: line)
    }

    /// The input card on screen: the weight field can be tapped.
    @MainActor
    private func showInputCard(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(weightField.waitForExistence(timeout: UITestWait.element), "\(step): the input card's weight field",
                      file: file, line: line)
        revealAtTop(weightField, "\(step): the input card", file: file, line: line)
    }

    /// Selects the Working / Warmup segment `name` and checks it is selected.
    @MainActor
    private func selectKind(_ name: String, step: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(step, file: file, line: line)
        let segment = app.buttons[name]
        XCTAssertTrue(segment.waitForExistence(timeout: UITestWait.element), "\(step): the '\(name)' choice",
                      file: file, line: line)
        tapChoice(name, among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "\(step): '\(name)' is selected after the tap", file: file, line: line)
    }

    @MainActor
    private func tapLogSet(step: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(step, file: file, line: line)
        let log = app.buttons["Log Set"]
        XCTAssertTrue(log.waitForExistence(timeout: UITestWait.element), "\(step): Log Set", file: file, line: line)
        revealAtTop(log, "\(step): Log Set", file: file, line: line)
        log.tap()
    }

    /// Polls `condition` until it holds; returns whether it did within `timeout` seconds.
    @MainActor
    private func poll(_ timeout: TimeInterval = UITestWait.element, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }
}
