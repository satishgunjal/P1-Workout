import XCTest

/// The red failure message on the logger (feature "trust-fixes", slice 2, P6, P7, P8 and P12;
/// docs/features/settings-export.md SE1): it stays until it is tapped or until the same kind of action succeeds, a tap
/// closes that message only and reaches nothing under it, and the messages stand at the top of the screen, the newest
/// lowest. Each launch passes one or two simulator-only arguments that make the FIRST save of one kind of logger set write
/// fail (`Views/ActiveWorkoutSetWrites.swift`), on the `-uitestSeedLastTime` history: Flat · Barbell bench, last time
/// 175 × 7 · 175 × 6 · 155 × 6 · 155 × 5, in pounds. Dark via `-uitestDark`. Helpers copied (not referenced) from
/// `LoggerFailedSaveUITests` and `TrustFixesDatabaseRecoveryUITests`.
final class TrustFixesFailureMessageUITests: XCTestCase {

    private let app = XCUIApplication()
    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let saveText = "Couldn't save the set — please try again"
    private let deleteText = "Couldn't delete the set — please try again"

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        // Discard the active session this test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - The tests

    /// P6 — a failed Update's message is still on screen 5 seconds later. PLANT: a message removed after a time → RED.
    @MainActor
    func testFailedUpdate_messageIsStillThereAfterFiveSeconds() throws {
        openLogger(failing: ["-uitestFailFirstSetUpdate"])
        logWarmUp()
        openRow1ForEdit()

        tapUpdate()

        XCTAssertTrue(message(saveText).appears(within: UITestWait.element), "the message shows")
        Thread.sleep(forTimeInterval: 5)
        XCTAssertTrue(message(saveText).exists, "it is still there after 5 seconds")
        XCTAssertTrue(app.frame.contains(message(saveText).frame), "and still on screen")
    }

    /// P7 — two messages; a tap on the first, exactly where the logger's Finish button lies beneath it, closes the first
    /// only and opens no finish screen. PLANT: a tap that closes both, closes none, or reaches the button → RED.
    @MainActor
    func testTapOnAMessage_closesOnlyIt_andReachesNothingUnderIt() throws {
        openLogger(failing: ["-uitestFailFirstSetUpdate", "-uitestFailFirstSetDelete"])
        logWarmUp()
        let finish = loggerBar.buttons["Finish"]
        XCTAssertTrue(finish.appears(within: UITestWait.element), "the logger's Finish button")
        let finishFrame = finish.frame
        openRow1ForEdit()

        tapUpdate()
        XCTAssertTrue(message(saveText).appears(within: UITestWait.element), "the failed Update's message")
        try deleteFromEditCard()
        XCTAssertTrue(message(deleteText).appears(within: UITestWait.element), "the failed Delete's message")
        XCTAssertEqual(messages.count, 2, "two messages")

        let point = CGPoint(x: finishFrame.midX, y: finishFrame.midY)
        XCTAssertTrue(message(saveText).frame.contains(point),
                      "the first message \(message(saveText).frame) covers the Finish button's centre \(point)")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()

        XCTAssertTrue(message(saveText).disappears(within: UITestWait.element), "the tapped message goes")
        XCTAssertTrue(message(deleteText).exists, "the other one stays")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.navigationBars["Finish Workout"].exists, "the finish screen did not open")
        XCTAssertTrue(message(deleteText).exists, "the other one is still on screen")
        XCTAssertTrue(loggerBar.exists, "the logger is still shown")
        XCTAssertTrue(app.buttons["Update"].exists, "with the edit still open")
    }

    /// P8 — a failed Log Set's message goes when the second Log Set stores the set, with no tap on it. PLANT: a success
    /// that leaves the message standing → RED.
    @MainActor
    func testSuccessOfTheSameKind_removesTheMessage() throws {
        openLogger(failing: ["-uitestFailFirstSetLog"])

        tapLogSet()

        XCTAssertTrue(message(saveText).appears(within: UITestWait.element), "the failed Log Set's message")
        XCTAssertFalse(locate(row1), "no row: nothing was stored")

        showInputCard()
        XCTAssertTrue(message(saveText).exists, "the message is on screen when Log Set is tapped again")
        tapLogSet()

        XCTAssertTrue(message(saveText).disappears(within: UITestWait.element), "the saved set takes the message away")
        XCTAssertTrue(locate(row1), "the set's row appears")
        XCTAssertEqual(messages.count, 0, "no message is left")
    }

    /// P12 — one message, then two: at the top of the screen under the status bar, 16 points from each side, the newest
    /// lowest. Saves `trust-fixes-02-failure-message-dark` and `trust-fixes-03-failure-messages-stacked-dark`. PLANT:
    /// messages at the bottom, or a newer one above an older one → RED.
    @MainActor
    func testTwoFailures_standAtTheTop_theNewestLowest() throws {
        openLogger(failing: ["-uitestFailFirstSetUpdate", "-uitestFailFirstSetDelete"])
        logWarmUp()
        openRow1ForEdit()

        tapUpdate()
        XCTAssertTrue(message(saveText).appears(within: UITestWait.element), "the failed Update's message")
        XCTAssertEqual(messages.count, 1, "exactly one message")
        settleForPicture()
        shot("trust-fixes-02-failure-message-dark")

        try deleteFromEditCard()
        XCTAssertTrue(message(deleteText).appears(within: UITestWait.element), "the failed Delete's message")
        XCTAssertTrue(app.sheets.firstMatch.disappears(within: UITestWait.element), "the dialog is gone")
        XCTAssertEqual(messages.count, 2, "exactly two messages")
        settleForPicture()
        shot("trust-fixes-03-failure-messages-stacked-dark")

        let screen = app.frame
        let first = message(saveText).frame
        let second = message(deleteText).frame
        XCTAssertLessThanOrEqual(first.maxY, screen.minY + screen.height / 3, "the first lies in the top third: \(first)")
        XCTAssertGreaterThanOrEqual(first.minY, loggerBar.frame.minY - 1,
                                    "it starts under the status bar: \(first), the logger's bar \(loggerBar.frame)")
        for (name, frame) in [("first", first), ("second", second)] {
            XCTAssertEqual(frame.minX, screen.minX + 16, accuracy: 1, "the \(name) message's left edge")
            XCTAssertEqual(frame.maxX, screen.maxX - 16, accuracy: 1, "the \(name) message's right edge")
        }
        XCTAssertGreaterThanOrEqual(second.minY, first.maxY, "the newest is the lowest: \(first), \(second)")
    }

    // MARK: - Elements

    @MainActor private var messages: XCUIElementQuery { app.buttons.matching(identifier: "failureMessage") }

    /// The failure message that reads exactly `text`.
    @MainActor private func message(_ text: String) -> XCUIElement {
        messages.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// The logger's navigation bar: the one that holds "Finish".
    @MainActor private var loggerBar: XCUIElement {
        app.navigationBars.containing(.button, identifier: "Finish").firstMatch
    }

    @MainActor private var weightField: XCUIElement { app.textFields["weightValue"] }
    @MainActor private var row1: XCUIElement { app.staticTexts["loggedSetRow-\(benchKey)-1"] }

    // MARK: - Opening

    @MainActor
    private func openLogger(failing failArguments: [String]) {
        app.launchArguments = ["-uitestSeedLastTime", "-uitestDark"] + failArguments
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.appears(within: UITestWait.nav) { start.tap() }
        else if resume.appears(within: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the logger opens")
    }

    /// Logs one warm-up with the pre-filled numbers: a working set would start the rest card.
    @MainActor
    private func logWarmUp(file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        tapChoice("Warmup", among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "'Warmup' is selected after the tap", file: file, line: line)
        tapLogSet(file: file, line: line)
        XCTAssertTrue(locate(row1), "the warm-up is logged", file: file, line: line)
    }

    // MARK: - Reading and acting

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
    private func showInputCard(file: StaticString = #filePath, line: UInt = #line) {
        revealAtTop(weightField, "the input card", file: file, line: line)
    }

    /// Brings `target` into the screen's element tree — it may be below the fold. True when it exists.
    @MainActor
    private func locate(_ target: XCUIElement) -> Bool {
        if target.appears(within: 2) { return true }
        for _ in 0..<6 {
            scroller(in: app).swipeUp()
            if target.exists { return true }
        }
        return target.appears(within: UITestWait.element)
    }

    @MainActor
    private func tapLogSet(file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let log = app.buttons["Log Set"]
        revealAtTop(log, "Log Set", file: file, line: line)
        log.tap()
    }

    /// Taps row 1 and waits for the edit card.
    @MainActor
    private func openRow1ForEdit(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(locate(row1), "row 1 exists", file: file, line: line)
        showInputCard(file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(row1, in: app), "row 1 can be tapped", file: file, line: line)
        row1.tap()
        XCTAssertTrue(app.buttons["Update"].appears(within: UITestWait.element), "the edit card shows Update",
                      file: file, line: line)
    }

    /// The edit card's Update.
    @MainActor
    private func tapUpdate(file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let update = app.buttons["Update"]
        XCTAssertTrue(update.appears(within: UITestWait.element), "the edit card's Update", file: file, line: line)
        revealAtTop(update, "the edit card's Update", file: file, line: line)
        update.tap()
    }

    /// The edit card's Delete, then the confirmation dialog's Delete. The edit card's button is the one labelled
    /// exactly "Delete" on Update's row (a set row's trash button is labelled "Delete set N").
    @MainActor
    private func deleteFromEditCard(file: StaticString = #filePath, line: UInt = #line) throws {
        let update = app.buttons["Update"]
        revealAtTop(update, "the edit card's Update", file: file, line: line)
        let found = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).allElementsBoundByIndex
            .first { abs($0.frame.midY - update.frame.midY) < 2 }
        let delete = try XCTUnwrap(found, "the edit card shows Delete beside Update")
        XCTAssertTrue(delete.isHittable, "the edit card's Delete can be tapped", file: file, line: line)
        delete.tap()
        let confirm = app.sheets.buttons["Delete"]
        XCTAssertTrue(confirm.appears(within: UITestWait.element), "the confirmation dialog's Delete",
                      file: file, line: line)
        confirm.tap()
    }

    // MARK: - Pictures

    /// No keyboard, and the message's quarter-second fade is over.
    @MainActor
    private func settleForPicture(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.keyboards.count, 0, "no keyboard in the picture", file: file, line: line)
        Thread.sleep(forTimeInterval: 1)
    }

    /// A screenshot is only taken when no SYSTEM alert (SpringBoard's) is on screen, as in `CoachScreenshotTests`.
    @MainActor private func assertNoSystemAlert(before name: String) {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertFalse(alert.exists,
                       "a system alert is on screen, so '\(name)' would show it instead of the app: \(alert.exists ? alert.label : "")")
    }

    @MainActor private func shot(_ name: String) {
        assertNoSystemAlert(before: name)
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
