import XCTest

/// Screenshot driver for the Readiness card and detail screen. The simulator has no real HealthKit data, so
/// `-uitestReadinessFixture` (simulator-only, `UITestSeed`) feeds SYNTHETIC readiness values, built through the logic;
/// `-uitestReadinessVariant<Name>` picks a named variant (green by default) and `-uitestSeedReadinessTraining` seeds the
/// workouts behind the training context. Every shot is test-made — none holds real data. Shot names match
/// `screenshots/readiness/readiness-NN-*.png`.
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
        XCTAssertEqual(info.label, "How Priority One Workout counts sleep", "the ⓘ's accessibility label")
        shot("readiness-02-detail-sleep-info-icon-dark", app)

        info.tap()
        XCTAssertTrue(app.staticTexts["How Priority One Workout counts sleep"].waitForExistence(timeout: UITestWait.nav),
                      "the explanation opened with its approved title")
        XCTAssertTrue(app.buttons["Done"].exists, "the explanation can be dismissed")
        sleep(1)   // let the sheet settle at its detent
        shot("readiness-03-sleep-info-explanation-dark", app)
    }

    // MARK: - The verdict (Phase 5.4 slice 2b)

    /// The connected detail screen: the verdict (green), its reason, suggestion and training context, then both signal
    /// sections — replacing the old hand-captured shot.
    @MainActor func testDetailConnected_readyToTrain() throws {
        let app = launch(variant: "Green", training: true)
        openDetail(app)
        XCTAssertTrue(app.staticTexts["Ready to train"].waitForExistence(timeout: UITestWait.element), "the verdict")
        XCTAssertTrue(app.staticTexts["Compared with your last 60 days"].exists)
        XCTAssertTrue(app.staticTexts["Last 7 days · 18 working sets · usual 12"].exists, "the training context")
        // F3: the read time under the verdict (the fixture's clock, 08:00; en_US's short time has U+202F before AM)
        // and the toolbar's Refresh button.
        XCTAssertTrue(app.staticTexts["Read at 8:00\u{202F}AM"].exists, "the read time under the verdict")
        XCTAssertTrue(app.buttons["Refresh"].exists, "the detail screen's Refresh button")
        shot("readiness-01-detail-connected-dark", app)
    }

    /// The detail screen with an orange verdict and its figure, then the "How readiness works" ⓘ's explanation.
    @MainActor func testDetailVerdict_andHowReadinessWorks() throws {
        let app = launch(variant: "Orange", training: true)
        openDetail(app)
        XCTAssertTrue(app.staticTexts["Take it easier"].waitForExistence(timeout: UITestWait.element), "the verdict")
        XCTAssertTrue(app.staticTexts["HRV 46 ms — 21% below your usual 58 ms"].exists, "the reason, with its figures")
        XCTAssertTrue(app.staticTexts["Keep your top set — cut the back-off sets"].exists, "the suggestion")
        let info = app.buttons["readinessInfoButton-verdict"]
        XCTAssertTrue(info.exists, "the ⓘ beside the verdict")
        XCTAssertEqual(info.label, "How readiness works", "the ⓘ's accessibility label")
        shot("readiness-10-detail-verdict-dark", app)

        info.tap()
        XCTAssertTrue(app.staticTexts["How readiness works"].waitForExistence(timeout: UITestWait.nav),
                      "the explanation opened with its approved title")
        XCTAssertTrue(app.buttons["Done"].exists, "the explanation can be dismissed")
        sleep(1)   // let the sheet settle at its detent
        shot("readiness-11-how-readiness-works-dark", app)
    }

    /// The Today card in each fixture state: the verdict's label leads what VoiceOver reads.
    @MainActor func testCard_readyToTrain() throws {
        captureCard("Green", "Ready to train", "readiness-04-card-ready-dark", contains: "Read at 8:00\u{202F}AM")
    }
    @MainActor func testCard_takeItEasier() throws {
        captureCard("Orange", "Take it easier", "readiness-05-card-take-it-easier-dark")
    }
    @MainActor func testCard_restToday() throws { captureCard("Red", "Rest today", "readiness-06-card-rest-dark") }
    @MainActor func testCard_learning() throws {
        captureCard("Learning", "Learning your normal · 10 of 14 nights", "readiness-07-card-learning-dark")
    }
    @MainActor func testCard_waiting() throws {
        captureCard("Waiting", "Waiting for last night's data", "readiness-08-card-waiting-dark")
    }
    @MainActor func testCard_partial() throws {
        captureCard("Partial", "Ready to train", "readiness-09-card-partial-dark",
                    contains: "Based on sleep and HRV — no resting heart rate last night")
    }
    /// Sleep 1h 40m under its usual — the reason — with resting heart rate 3 bpm up as a note, after the suggestion
    /// (the rubric, 2026-11-08; it replaced the "Sleep under 6 hours" note).
    @MainActor func testCard_sleepUnderUsual_withANote() throws {
        captureCard("ShortSleep", "Take it easier", "readiness-12-card-sleep-under-usual-dark",
                    contains: "Take it easier. Sleep 1h 40m under your usual. Keep your top set — cut the back-off sets. Resting heart rate slightly up — 3 bpm")
    }
    /// Signs of strain over several nights raise the card to Take it easier, with the line and the signals off
    /// (Phase 5.4 slice 3b, HK16).
    @MainActor func testCard_signsOfStrain() throws {
        captureCard("Strain", "Take it easier", "readiness-13-card-signs-of-strain-dark",
                    contains: "Signs of strain over the last few nights. Resting heart rate up · Respiratory rate up · Wrist temperature up")
    }

    /// The detail screen's strain section: the line, each signal off with its figures, and the reminder beneath.
    @MainActor func testDetailSignsOfStrain() throws {
        let app = launch(variant: "Strain")
        openDetail(app)
        XCTAssertTrue(app.staticTexts["Take it easier"].waitForExistence(timeout: UITestWait.element), "the verdict")
        XCTAssertTrue(app.staticTexts["Signs of strain over the last few nights"].exists, "the strain line")
        XCTAssertTrue(app.staticTexts["Resting heart rate — averaging 58 bpm over 7 nights, usual 56"].exists,
                      "a strain line with its figures")
        XCTAssertTrue(app.staticTexts["Respiratory rate — averaging 15.3 over 7 nights, usual 14.6"].exists)
        XCTAssertTrue(app.staticTexts["These are signs, not a diagnosis — they can come from illness, poor sleep, stress, alcohol or travel."].exists,
                      "the reminder beneath")
        sleep(1)   // let the screen settle
        shot("readiness-14-detail-signs-of-strain-dark", app)
    }

    // MARK: - The daily readiness history (Phase 5.4)

    /// The detail screen's "Last 7 days" strip, between the verdict and the signals: a seeded record of each kind and
    /// a gap over the six days before today (`-uitestSeedReadinessHistory`), today's cell from the live card (green).
    @MainActor func testDetailHistoryStrip() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestReadinessVariantGreen", "-uitestSeedReadinessHistory",
                               "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")
        openDetail(app)
        XCTAssertTrue(app.staticTexts["Ready to train"].waitForExistence(timeout: UITestWait.element), "the verdict")
        XCTAssertTrue(app.staticTexts["Last 7 days"].exists, "the strip's heading")
        let labels = (0..<7).map { app.descendants(matching: .any)["readiness-history-cell-\($0)"].label }
        XCTAssertTrue(labels[0].hasSuffix(", Not enough data from last night"), labels[0])
        XCTAssertTrue(labels[1].hasSuffix(", Waiting for last night's data"), labels[1])
        XCTAssertTrue(labels[2].hasSuffix(", Learning your normal · 9 of 14 nights"), labels[2])
        XCTAssertTrue(labels[3].hasSuffix(", no record"), "the gap is an empty cell: \(labels[3])")
        XCTAssertTrue(labels[4].hasSuffix(", Rest today"), labels[4])
        XCTAssertTrue(labels[5].hasSuffix(", Take it easier"), labels[5])
        XCTAssertTrue(labels[6].hasSuffix(", Ready to train"), "today, from the live card: \(labels[6])")
        sleep(1)   // let the screen settle
        shot("readiness-15-detail-history-strip-dark", app)
    }

    /// A user connected before heart rate was asked (F3, `-uitestHeartRateNotAsked`, in memory only): the connected
    /// card ends with "Allow heart rate for your morning reading", then the read time, and its tap opens the primer
    /// instead of the detail screen. Nothing is tapped past the primer, so nothing is asked.
    @MainActor func testCard_allowHeartRate() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestReadinessVariantGreen", "-uitestHeartRateNotAsked",
                               "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")
        let card = card(app)
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.element), "the readiness card")
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "Ready to train"), evaluatedWith: card)
        waitForExpectations(timeout: UITestWait.element)
        XCTAssertTrue((card.value as? String)?.hasSuffix(
            "Allow heart rate for your morning reading. Read at 8:00\u{202F}AM") == true,
                      "the line, then the read time, end what the card reads")
        sleep(1)   // let the card settle
        shot("readiness-17-card-allow-heart-rate-dark", app)
        card.tap()
        XCTAssertTrue(app.staticTexts["Connect Apple Health"].waitForExistence(timeout: UITestWait.nav),
                      "the tap opens the primer, not the detail screen")
        XCTAssertFalse(app.navigationBars["Readiness"].exists, "not the detail screen")
    }

    /// The Health primer, opened from the Today card when Health has never been asked (`-uitestHealthNotAsked`, in
    /// memory only) — with its sentence on the daily summary. Nothing is tapped past it, so nothing is asked.
    @MainActor func testHealthPrimer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestHealthNotAsked", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")
        let card = card(app)
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.element), "the readiness card")
        card.tap()
        XCTAssertTrue(app.staticTexts["Connect Apple Health"].waitForExistence(timeout: UITestWait.nav), "the primer")
        // The EXACT text, matched by label: XCUITest refuses a subscript lookup by a string this long.
        let sentence = "Priority One Workout reads your sleep, HRV, and heart rate to show how recovered you are before "
            + "training. It only reads this. It keeps a short daily readiness summary on your iPhone — not your full "
            + "Health data."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", sentence)).firstMatch
                        .waitForExistence(timeout: UITestWait.element),
                      "the primer's sentence on the daily summary, exactly")
        XCTAssertTrue(app.buttons["Not Now"].exists)
        // The sheet has settled once its Continue button takes taps.
        let continueButton = app.buttons["Continue"]
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: continueButton)
        waitForExpectations(timeout: UITestWait.element)
        shot("readiness-16-health-primer-dark", app)
    }

    // MARK: - The Refresh button while a refresh runs

    /// While a refresh runs, the detail screen's toolbar shows the small spinner, read as "Refreshing", in the Refresh
    /// button's place, and no button. `-uitestReadinessHoldRefresh` lets the launch's first refresh (Today's) complete,
    /// then keeps every later one running, so the green fixture's verdict and "Read at 8:00 AM" stay beneath the spinner.
    /// Opening the screen starts no refresh — Today's reading is fresh — so the test taps Refresh to start one.
    @MainActor func testDetailRefreshing_spinnerInPlaceOfTheArrow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestReadinessVariantGreen", "-uitestReadinessHoldRefresh",
                               "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")
        openDetail(app)
        let refresh = app.buttons["Refresh"]
        XCTAssertTrue(refresh.appears(within: UITestWait.element), "the Refresh button")
        refresh.tap()
        XCTAssertTrue(refreshing(app).waitForExistence(timeout: UITestWait.element), "the spinner, read as Refreshing")
        XCTAssertFalse(app.buttons["Refresh"].exists, "no Refresh button while a refresh runs")
        XCTAssertTrue(app.staticTexts["Ready to train"].waitForExistence(timeout: UITestWait.element),
                      "the first refresh's verdict stays beneath the spinner")
        XCTAssertTrue(app.staticTexts["Read at 8:00\u{202F}AM"].exists, "the first refresh's read time stays")
        sleep(1)   // let the screen settle
        XCTAssertTrue(refreshing(app).exists, "the refresh is still running when the picture is taken")
        XCTAssertFalse(app.buttons["Refresh"].exists, "still no Refresh button when the picture is taken")
        shot("readiness-18-detail-refreshing-dark", app)
    }

    /// With no refresh running, the toolbar has the Refresh button, hittable, and no spinner — and after a tap, once
    /// the fixture's refresh has ended, the button is back and the spinner gone.
    @MainActor func testDetailNotRefreshing_refreshButtonIsBack() throws {
        let app = launch(variant: "Green")
        openDetail(app)
        let refresh = app.buttons["Refresh"]
        XCTAssertTrue(refresh.waitForExistence(timeout: UITestWait.element), "the Refresh button")
        XCTAssertTrue(refresh.isHittable, "the Refresh button takes taps")
        XCTAssertFalse(refreshing(app).exists, "no spinner while no refresh runs")

        refresh.tap()
        XCTAssertTrue(refresh.waitForExistence(timeout: UITestWait.element), "the Refresh button is back")
        XCTAssertTrue(refresh.isHittable, "the Refresh button takes taps again")
        XCTAssertFalse(refreshing(app).exists, "no spinner once the refresh has ended")
        XCTAssertTrue(app.staticTexts["Read at 8:00\u{202F}AM"].exists, "the read time after the refresh")
    }

    // MARK: - Helpers

    /// The toolbar's spinner, by its accessibility label, whatever its element type.
    @MainActor private func refreshing(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Refreshing")).firstMatch
    }

    @MainActor private func launch(variant: String, training: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReadinessFixture", "-uitestReadinessVariant\(variant)", "-uitestDark"]
            + (training ? ["-uitestSeedReadinessTraining"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")
        return app
    }

    @MainActor private func card(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Readiness")).firstMatch
    }

    @MainActor private func openDetail(_ app: XCUIApplication) {
        let card = card(app)
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.element), "the readiness card")
        card.tap()
        XCTAssertTrue(app.navigationBars["Readiness"].waitForExistence(timeout: UITestWait.nav), "the detail screen")
    }

    @MainActor private func captureCard(_ variant: String, _ headline: String, _ name: String, contains: String? = nil) {
        let app = launch(variant: variant)
        let card = card(app)
        XCTAssertTrue(card.waitForExistence(timeout: UITestWait.element), "the readiness card")
        let spoken = NSPredicate(format: "value BEGINSWITH %@", headline)
        expectation(for: spoken, evaluatedWith: card)
        waitForExpectations(timeout: UITestWait.element)
        if let contains {
            XCTAssertTrue((card.value as? String)?.contains(contains) == true, "the card reads \(contains)")
        }
        sleep(1)   // let the card settle
        shot(name, app)
    }

    @MainActor private func shot(_ name: String, _ app: XCUIApplication) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
