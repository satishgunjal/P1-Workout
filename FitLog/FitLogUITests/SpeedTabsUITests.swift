import XCTest

/// The tabs are not set up again, and Today stays still: opening and closing Coach creates no tab screen again and History
/// keeps its place; Stats follows a deleted workout; Today's body does not run while the in-progress card's time does; the
/// stale card says when the workout started. The counts come from the redraw probe (`-uitestRedrawProbe`, docs/features/coach.md "UI-test plumbing"), read
/// as the accessibility value of `redrawProbe`.
///
/// Seeds: `-uitestSeedHistory` (its workout "Bench Press · Barbell", two days ago, 62 minutes), `-uitestSeedActiveHome` and
/// `-uitestSeedStaleHome` (an active workout that began 3 hours before the launch).
///
/// The probe refreshes itself twice a second: `currentReading()` waits that out first. Nothing is swiped and no tab is
/// switched beyond the named steps — a tab tapped while it is selected goes back to its first screen.
final class SpeedTabsUITests: XCTestCase {

    private let app = XCUIApplication()

    /// Longer than the probe's own refresh, which is every half second.
    private let probeRefresh: TimeInterval = 0.6

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        // Discard the active workout two of these tests leave, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
    }

    // MARK: - The shell

    /// P12 — A SHELL UPDATE CREATES NO TAB SCREEN AGAIN. Today, History and Progress each shown once: each root ran once.
    /// Coach opened and closed twice: the same three numbers, and History still shows the workout that was open. PLANTS,
    /// each → RED: a root that is handed a value which changes with Coach's cover, or screens created by the shell itself;
    /// a tab that loses its place.
    @MainActor
    func testCoachOpenedAndClosed_createsNoTabScreenAgain_andHistoryKeepsItsPlace() throws {
        launch(["-uitestSeedHistory", "-uitestRedrawProbe"])

        // STEP 1 — Today is shown.
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "step 1: Today is shown")

        // STEP 2 — History, and its workout's detail.
        tapTab("History", step: "step 2")
        XCTAssertTrue(app.staticTexts["History"].appears(within: UITestWait.nav), "step 2: History opens")
        XCTAssertTrue(historyCalendarButton.appears(within: UITestWait.element), "step 2: the History list's calendar")
        let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Bench Press · Barbell"))
            .firstMatch
        bringIntoReach(title)
        XCTAssertTrue(title.exists && title.isHittable, "step 2: the History row 'Bench Press · Barbell' can be tapped")
        title.tap()
        XCTAssertTrue(editButton.appears(within: UITestWait.nav), "step 2: the workout's detail opens with 'Edit'")
        XCTAssertTrue(detailText.appears(within: UITestWait.element), "step 2: the detail's own content")

        // STEP 3 — Progress is really shown.
        tapTab("Progress", step: "step 3")
        XCTAssertTrue(app.staticTexts["Progress"].appears(within: UITestWait.nav), "step 3: Progress opens")
        XCTAssertTrue(app.tabBars.buttons["Progress"].isSelected, "step 3: Progress is the selected tab")
        XCTAssertTrue(editButton.disappears(within: UITestWait.nav), "step 3: History's detail is no longer shown")

        // STEP 4 — each of the three screens was created once.
        assertEachShownScreenCreatedOnce("step 4: with the three tabs shown once")

        // STEP 5 — Coach opened and closed, twice.
        for round in 1...2 {
            let step = "step 5, round \(round)"
            tapTab("Coach", step: step)
            let close = app.buttons["coachCloseButton"]
            XCTAssertTrue(close.appears(within: UITestWait.nav), "\(step): Coach opens")
            XCTAssertTrue(waitUntilHittable(close, timeout: UITestWait.nav), "\(step): Coach's close button can be tapped")
            close.tap()
            XCTAssertTrue(close.disappears(within: UITestWait.nav), "\(step): Coach closes")
            XCTAssertTrue(waitUntilHittable(app.tabBars.buttons["History"], timeout: UITestWait.nav),
                          "\(step): the tab bar can be tapped again")
        }

        // STEP 6 — the same three numbers.
        assertEachShownScreenCreatedOnce("step 6: after Coach was opened and closed twice")

        // STEP 7 — History kept its place: the detail is still open, and its screen was not created again.
        tapTab("History", step: "step 7")
        XCTAssertTrue(editButton.appears(within: UITestWait.nav),
                      "step 7: History still shows the workout's detail, with 'Edit' — the probe reads '\(reading())'")
        XCTAssertTrue(detailText.appears(within: UITestWait.element),
                      "step 7: the detail's own content is there — the probe reads '\(reading())'")
        XCTAssertFalse(historyCalendarButton.exists && historyCalendarButton.isHittable,
                       "step 7: History does not show its list — the probe reads '\(reading())'")
        let last = currentReading()
        XCTAssertEqual(count("historyRoot", in: last), 1,
                       "step 7: History's screen was not created again — the probe reads '\(last)'")
    }

    /// P17 — STATS FOLLOWS A CHANGED WORKOUT, AND COACH DOES NOT RUN IT. The figure is Stats' rest row "Dip": a rest row
    /// stands for an exercise with two or more working sets in one finished workout, and only the seeded workout of twelve
    /// days ago holds Dip sets (two) — so with that workout deleted the row must go. "Pull-up", the row above it, comes from
    /// two other workouts and must stay. PLANTS, each → RED: a Stats root that hears of no saved change (the row stays); one
    /// that runs when Coach opens or closes, or at every appearing (the count).
    @MainActor
    func testStats_followsADeletedWorkout_andCoachDoesNotRunIt() throws {
        launch(["-uitestSeedHistory", "-uitestRedrawProbe"])
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav),
                      "step 1: Today is shown — the probe reads '\(reading())'")

        // STEP 2 — Stats, with its rest rows on screen.
        tapTab("Stats", step: "step 2")
        XCTAssertTrue(app.staticTexts["Analytics"].appears(within: UITestWait.nav),
                      "step 2: Stats opens — the probe reads '\(reading())'")
        let restHeader = staticText(containing: "Rest time", in: app)
        scrollSectionToTop(restHeader, in: app)
        let dip = staticTexts("Dip").firstMatch, pullUp = staticTexts("Pull-up").firstMatch
        XCTAssertTrue(dip.appears(within: UITestWait.element) && dip.isHittable,
                      "step 2: the rest row 'Dip' is on screen — the probe reads '\(reading())'")
        XCTAssertTrue(pullUp.exists && pullUp.isHittable,
                      "step 2: the rest row 'Pull-up' is on screen — the probe reads '\(reading())'")
        let opened = currentReading()
        XCTAssertEqual(count("statsRoot", in: opened), 1, "step 2: Stats was created once — the probe reads '\(opened)'")

        // STEP 3 — Coach opened and closed over Stats.
        tapTab("Coach", step: "step 3")
        let close = app.buttons["coachCloseButton"]
        XCTAssertTrue(close.appears(within: UITestWait.nav), "step 3: Coach opens — the probe reads '\(reading())'")
        XCTAssertTrue(waitUntilHittable(close, timeout: UITestWait.nav),
                      "step 3: Coach's close button can be tapped — the probe reads '\(reading())'")
        close.tap()
        XCTAssertTrue(close.disappears(within: UITestWait.nav), "step 3: Coach closes — the probe reads '\(reading())'")
        let afterCoach = currentReading()
        XCTAssertEqual(count("statsRoot", in: afterCoach), 1,
                       "step 3: Coach did not create Stats again — the probe reads '\(afterCoach)'")

        // STEP 4 — the Dip workout, one card, is deleted in History.
        tapTab("History", step: "step 4")
        XCTAssertTrue(historyCalendarButton.appears(within: UITestWait.nav),
                      "step 4: History opens — the probe reads '\(reading())'")
        bringIntoReach(dip)
        XCTAssertTrue(dip.exists && dip.isHittable,
                      "step 4: the History row 'Dip' can be tapped — the probe reads '\(reading())'")
        dip.tap()
        XCTAssertTrue(editButton.appears(within: UITestWait.nav),
                      "step 4: the workout's detail opens with 'Edit' — the probe reads '\(reading())'")
        deleteOpenWorkoutOfOneCard(step: "step 4")
        XCTAssertTrue(settingsPoll(timeout: UITestWait.nav) { self.staticTexts("Dip").count == 0 },
                      "step 4: no 'Dip' left in History — the probe reads '\(reading())'")

        // STEP 5 — Stats again, where it was left: the row is gone, and the one above it is still on screen.
        tapTab("Stats", step: "step 5")
        XCTAssertTrue(restHeader.appears(within: UITestWait.nav),
                      "step 5: Stats shows its rest section — the probe reads '\(reading())'")
        XCTAssertTrue(pullUp.appears(within: UITestWait.element),
                      "step 5: the rest row 'Pull-up' is there — the probe reads '\(reading())'")
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { self.staticTexts("Dip").count == 0 },
                      "step 5: the deleted workout's rest row 'Dip' is gone — the probe reads '\(reading())'")
        XCTAssertTrue(pullUp.exists && pullUp.isHittable,
                      "step 5: the rest row 'Pull-up' is still on screen — the probe reads '\(reading())'")
        let last = currentReading()
        XCTAssertEqual(count("statsRoot", in: last), 2,
                       "step 5: the deleted workout ran Stats' root once — the probe reads '\(last)'")
    }

    // MARK: - Today

    /// P13 — TODAY STAYS STILL WHILE THE TIME RUNS. With the in-progress card on Today and the screen at rest, Today's body
    /// has run as often 3 seconds later. PLANT: a value written by a one-second timer and read by Today → RED (the screen
    /// never comes to rest).
    @MainActor
    func testTodayWithAWorkoutInProgress_staysStill() throws {
        launch(["-uitestSeedActiveHome", "-uitestRedrawProbe"])

        // STEP 1 — the in-progress card is on Today.
        XCTAssertTrue(app.buttons["todayActiveCard"].appears(within: UITestWait.nav),
                      "step 1: Today shows the in-progress card")

        // STEP 2 — at rest: two readings 1.5 s apart are equal.
        var readings = [currentReading()]
        var atRest = false
        let limit = Date().addingTimeInterval(10)
        while !atRest && Date() < limit {
            Thread.sleep(forTimeInterval: 1.5)
            let next = reading()
            let previous = readings.last.flatMap { count("todayBody", in: $0) }
            atRest = previous != nil && previous == count("todayBody", in: next)
            readings.append(next)
        }
        let all = readings.joined(separator: "' | '")
        XCTAssertTrue(atRest, "step 2: Today came to rest within about 10 s — the probe read '\(all)'")

        // STEP 3 — the same number 3 seconds later. Nothing is touched meanwhile.
        let first = currentReading()
        let before = try XCTUnwrap(count("todayBody", in: first), "step 3: the probe names todayBody — it reads '\(first)'")
        XCTAssertGreaterThanOrEqual(before, 1, "step 3: the probe really counts Today's body — it reads '\(first)'")
        Thread.sleep(forTimeInterval: 3)
        let second = reading()
        XCTAssertEqual(count("todayBody", in: second), before,
                       "step 3: Today's body did not run for 3 seconds — first '\(first)', then '\(second)'")
    }

    /// P15 — THE STALE CARD SAYS WHEN THE WORKOUT STARTED: the seeded workout began 3 hours before the launch. PLANT:
    /// changed words, hours that are dropped, or a card that counts from another moment, such as the last set → RED.
    @MainActor
    func testStaleCard_saysWhenTheWorkoutStarted() throws {
        launch(["-uitestSeedStaleHome"])

        // STEP 1 — the stale card is on Today.
        XCTAssertTrue(app.staticTexts["Workout Still Active"].appears(within: UITestWait.nav),
                      "step 1: Today shows the stale card")

        // STEP 2 — its line.
        let line = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Started 3h [0-2]m ago"))
        let appeared = line.firstMatch.appears(within: UITestWait.element)
        let started = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Started "))
            .allElementsBoundByIndex.map { $0.label }
        XCTAssertTrue(appeared, "step 2: the card reads 'Started 3h 0m ago', up to 2 minutes later — found \(started)")
        XCTAssertEqual(line.count, 1, "step 2: one such text on Today — found \(started)")
    }

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }

    /// A text only the workout's detail shows.
    @MainActor private var detailText: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Volume = load moved")).firstMatch
    }

    /// A control only the History list shows, at its top.
    @MainActor private var historyCalendarButton: XCUIElement { app.buttons["Previous month"] }

    /// The static texts labelled exactly `label`.
    @MainActor private func staticTexts(_ label: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label))
    }

    /// A dialog's button: the first hittable button labelled exactly `label` with no identifier; nil when none. Copied from
    /// `HistoryListAfterDeleteUITests`.
    @MainActor private func dialogButton(_ label: String) -> XCUIElement? {
        let query = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == %@", label, ""))
        return query.allElementsBoundByIndex.first { $0.exists && $0.isHittable }
    }

    // MARK: - The probe

    /// The probe's whole value as it stands on the tab screen; a text that says so when there is none.
    @MainActor private func reading() -> String {
        let probe = app.descendants(matching: .any).matching(identifier: "redrawProbe").firstMatch
        guard probe.exists else { return "no redrawProbe element" }
        return probe.value as? String ?? "no value"
    }

    /// A reading that is current: the probe's own refresh is waited out first.
    @MainActor private func currentReading() -> String {
        Thread.sleep(forTimeInterval: probeRefresh)
        return reading()
    }

    /// The number of `place` in a probe value; nil when it is not named there.
    private func count(_ place: String, in reading: String) -> Int? {
        let prefix = "\(place)="
        return reading.split(separator: " ").first { $0.hasPrefix(prefix) }.flatMap { Int($0.dropFirst(prefix.count)) }
    }

    @MainActor private func assertEachShownScreenCreatedOnce(_ moment: String, file: StaticString = #filePath,
                                                             line: UInt = #line) {
        let now = currentReading()
        for root in ["todayRoot", "historyRoot", "progressRoot"] {
            XCTAssertEqual(count(root, in: now), 1, "\(moment), \(root) is 1 — the probe reads '\(now)'",
                           file: file, line: line)
        }
    }

    // MARK: - Acting

    @MainActor private func launch(_ arguments: [String]) {
        app.launchArguments = ["-uitestDark"] + arguments
        app.launch()
    }

    /// Taps the tab bar's `name` ONCE, when it can be tapped.
    @MainActor private func tapTab(_ name: String, step: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.appears(within: UITestWait.nav), "\(step): the \(name) tab", file: file, line: line)
        XCTAssertTrue(waitUntilHittable(tab, timeout: UITestWait.nav), "\(step): the \(name) tab can be tapped",
                      file: file, line: line)
        tab.tap()
    }

    /// Deletes the open workout, which has ONE card, the way its detail offers it: "Edit", the card's trash, "Delete
    /// Workout?"; then the detail is closed. Steps copied from `HistoryListAfterDeleteUITests`.
    @MainActor private func deleteOpenWorkoutOfOneCard(step: String, file: StaticString = #filePath, line: UInt = #line) {
        let done = app.navigationBars.buttons["Done"]
        let trash = app.buttons.matching(identifier: "sessionDetailCardTrash")
        editButton.tap()
        XCTAssertTrue(done.appears(within: UITestWait.element),
                      "\(step): edit mode shows 'Done' — the probe reads '\(reading())'", file: file, line: line)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { trash.count == 1 },
                      "\(step): one card — \(trash.count) found; the probe reads '\(reading())'", file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(trash.firstMatch, in: app),
                      "\(step): the card's trash can be tapped — the probe reads '\(reading())'", file: file, line: line)
        trash.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Delete Workout?"].appears(within: UITestWait.element),
                      "\(step): the dialog 'Delete Workout?' — the probe reads '\(reading())'", file: file, line: line)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { self.dialogButton("Delete Workout") != nil },
                      "\(step): the dialog offers 'Delete Workout' — the probe reads '\(reading())'", file: file, line: line)
        dialogButton("Delete Workout")?.tap()
        XCTAssertTrue(done.disappears(within: UITestWait.nav) && editButton.disappears(within: UITestWait.nav),
                      "\(step): the workout's detail closed — the probe reads '\(reading())'", file: file, line: line)
    }

    /// Waits for `element`, then swipes up until it exists and can be tapped (a lazy list builds a row only once it is near
    /// the screen). At most eight swipes. Copied from `SessionDetailFollowsUITests`.
    @MainActor private func bringIntoReach(_ element: XCUIElement) {
        _ = element.waitForExistence(timeout: UITestWait.element)
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < 8 {
            scroller(in: app).swipeUp()
            swipes += 1
        }
    }
}
