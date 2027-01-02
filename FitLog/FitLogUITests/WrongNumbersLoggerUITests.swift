import XCTest

/// The logger's edit card follows the set it edits, and the variation sheet names the "Last time" block's day (feature
/// "wrong-numbers", slice 2, P5 and P7; docs/features/logger.md "Editing and deleting a set" and "The 'Last time'
/// block"). On the `-uitestSeedLastTime` history — Flat · Barbell bench three days ago, 175 × 7 first, in pounds, and no
/// dumbbell history. Dark via `-uitestDark`.
///
/// Helpers copied (not referenced) from `TrustFixesBandReasonUITests` and `LoggerDeleteRefillUITests`.
final class WrongNumbersLoggerUITests: XCTestCase {

    private let app = XCUIApplication()
    private let barbellKey = "bench_press|angle=flat|equipment=barbell"
    private let dumbbellKey = "bench_press|angle=flat|equipment=dumbbell"
    private let weightTitle = "Weight (lbs)"
    private let perHandTitle = "Per hand (lbs)"
    private let perHandCaption = "Per hand · both arms count toward volume"

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        // Discard the active session the test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - The edit card (P5)

    /// P5 — a barbell set edited while the picker stands on Dumbbell is titled and captioned for the barbell. Saves
    /// `wrong-numbers-01-logger-edit-card-follows-set-dark`. PLANT: take the edit card's style from the picker → RED.
    @MainActor
    func testEditCard_barbellSetWhileDumbbellPicked_isTitledForTheSet() throws {
        openLogger()
        logSetAndSkipTheRest(row: row1(barbellKey))

        pickEquipment("Dumbbell")
        showInputCard()
        XCTAssertTrue(app.buttons["Log Set"].exists, "no edit is open")
        XCTAssertTrue(text(perHandTitle).appears(within: UITestWait.element), "the picker took effect: per hand")

        openForEdit(row1(barbellKey))
        showInputCard()
        XCTAssertTrue(text(weightTitle).appears(within: UITestWait.element), "the edit card reads '\(weightTitle)'")
        XCTAssertTrue(barbellCaption.appears(within: UITestWait.element), "the edit card's caption is the barbell's")
        XCTAssertFalse(text(perHandTitle).exists, "no '\(perHandTitle)' on the edit card")
        XCTAssertFalse(text(perHandCaption).exists, "no '\(perHandCaption)' on the edit card")

        for _ in 0..<3 { scroller(in: app).swipeDown() }   // the very top, so the navigation bar covers nothing
        scrollUntilFullyVisible(variationChip, in: app)
        XCTAssertTrue(variationChip.label.contains("Dumbbell"), "the picker still reads Dumbbell: '\(variationChip.label)'")
        XCTAssertTrue(isFullyVisible(text(weightTitle), in: app), "the card's title is fully visible")
        XCTAssertTrue(isFullyVisible(barbellCaption, in: app), "the card's caption is fully visible")
        settleForPicture()
        shot("wrong-numbers-01-logger-edit-card-follows-set-dark")
    }

    /// P5, the other way round — a dumbbell set edited while the picker stands on Barbell reads per hand. PLANT: take
    /// the edit card's style from the picker → RED.
    @MainActor
    func testEditCard_dumbbellSetWhileBarbellPicked_isTitledPerHand() throws {
        openLogger()
        pickEquipment("Dumbbell")
        showInputCard()
        XCTAssertTrue(text(perHandTitle).appears(within: UITestWait.element), "the picker took effect: per hand")
        XCTAssertTrue(poll { self.readWeight() == "0" },
                      "with no dumbbell history the weight is 0 — it reads '\(readWeight() ?? "nil")'")
        let plus = app.buttons.matching(identifier: "plus.circle.fill").element(boundBy: 0)   // the load's "+"
        XCTAssertTrue(plus.isHittable, "the load + can be tapped")
        plus.tap()
        XCTAssertTrue(poll { self.readWeight() == "0.5" }, "one step up — it reads '\(readWeight() ?? "nil")'")
        logSetAndSkipTheRest(row: row1(dumbbellKey))

        pickEquipment("Barbell")
        showInputCard()
        XCTAssertTrue(app.buttons["Log Set"].exists, "no edit is open")
        XCTAssertTrue(text(weightTitle).appears(within: UITestWait.element), "the picker took effect: the bar's total")

        openForEdit(row1(dumbbellKey))
        showInputCard()
        XCTAssertTrue(text(perHandTitle).appears(within: UITestWait.element), "the edit card reads '\(perHandTitle)'")
        XCTAssertTrue(text(perHandCaption).appears(within: UITestWait.element), "the edit card's caption is per hand")
        XCTAssertFalse(text(weightTitle).exists, "no '\(weightTitle)' on the edit card")
        XCTAssertFalse(barbellCaption.exists, "no barbell caption on the edit card")
    }

    // MARK: - The variation sheet (P7)

    /// P7 — the sheet's date line is the "Last time" block's heading, character for character. Saves
    /// `wrong-numbers-02-variation-sheet-last-time-dark`. PLANT: a line from the finish time in the relative form
    /// ("3 Days Ago · …"), or no date line → RED.
    ///
    /// The block's own heading can be in the element tree too, before the sheet opens and behind it, so a text with the
    /// right label proves nothing by itself: the sheet's line is found by its place, directly under the sheet's header.
    @MainActor
    func testVariationSheet_showsTheLastTimeBlocksHeading() throws {
        openLogger()
        let block = app.descendants(matching: .any)["lastTimeBlock"]
        XCTAssertTrue(block.appears(within: UITestWait.element), "the Last time block")
        _ = poll { block.label.hasPrefix("Last time") }   // the first-time line shows until the history is read
        let label = block.label
        let heading = try XCTUnwrap(Self.heading(fromBlockLabel: label), "the block's day can't be read from '\(label)'")

        openVariationSheet()
        let header = text("LAST TIME · FLAT · BARBELL")   // only the sheet has it
        XCTAssertTrue(header.appears(within: UITestWait.element), "the sheet's recap header")
        var found: XCUIElement?
        _ = poll {
            found = self.line(reading: heading, directlyUnder: header)
            return found != nil
        }
        let sheetLine = try XCTUnwrap(found, "the sheet reads '\(heading)' directly under its header — "
                                      + "\(textsUnder(header))")
        let ago = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Ago")).firstMatch
        XCTAssertFalse(ago.exists, "no relative date: '\(ago.exists ? ago.label : "")'")

        settleForPicture()
        XCTAssertTrue(app.frame.contains(sheetLine.frame), "the line is on screen: \(sheetLine.frame)")
        shot("wrong-numbers-02-variation-sheet-last-time-dark")
    }

    /// The static text that reads exactly `label` and stands directly under `header`: its top at most 20 points below
    /// the header's bottom, its leading edge on the header's. nil when none does.
    @MainActor
    private func line(reading label: String, directlyUnder header: XCUIElement) -> XCUIElement? {
        let top = header.frame
        return app.staticTexts.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first {
            let frame = $0.frame
            return frame.minY >= top.maxY && frame.minY - top.maxY <= 20 && abs(frame.minX - top.minX) <= 2
        }
    }

    /// For a failure message: the header's frame, and each static text that begins within 60 points under it.
    @MainActor
    private func textsUnder(_ header: XCUIElement) -> String {
        let top = header.frame
        let texts = app.staticTexts.allElementsBoundByIndex.compactMap { element -> String? in
            let frame = element.frame
            guard frame.minY >= top.maxY, frame.minY - top.maxY <= 60 else { return nil }
            return "'\(element.label)' \(frame)"
        }
        return "the header's frame: \(top); under it: \(texts.isEmpty ? "no text" : texts.joined(separator: ", "))"
    }

    /// The heading the block shows, read from its spoken label: "Last time, Wednesday, December 30, 2026. 4 sets: …" →
    /// "Last time · Wed · Dec 30, 2026"; with no year in the label none in the heading; "Last time, today. …" →
    /// "Last time · Today". nil when the label has another form.
    private static func heading(fromBlockLabel label: String) -> String? {
        let start = "Last time, "
        guard label.hasPrefix(start) else { return nil }
        let rest = label.dropFirst(start.count)
        guard let stop = rest.firstIndex(of: ".") else { return nil }
        let day = String(rest[..<stop])
        if day == "today" { return "Last time · Today" }

        let parts = day.components(separatedBy: ", ")   // the weekday, "December 30", and the year only when it is said
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let monthAndDay = parts[1].components(separatedBy: " ")
        guard parts[0].count >= 3, monthAndDay.count == 2, monthAndDay[0].count >= 3, Int(monthAndDay[1]) != nil else {
            return nil
        }
        var heading = "Last time · \(parts[0].prefix(3)) · \(monthAndDay[0].prefix(3)) \(monthAndDay[1])"
        if parts.count == 3 {
            guard Int(parts[2]) != nil else { return nil }
            heading += ", \(parts[2])"
        }
        return heading
    }

    // MARK: - Elements

    @MainActor private var weightField: XCUIElement { app.textFields["weightValue"] }
    @MainActor private func readWeight() -> String? { weightField.value as? String }

    /// The static text that reads exactly `label`.
    @MainActor private func text(_ label: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The barbell caption, whatever the bar's weight.
    @MainActor private var barbellCaption: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Enter total incl.")).firstMatch
    }

    @MainActor private var variationChip: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Change'")).firstMatch
    }

    /// Row 1 of the card of `variationKey`.
    @MainActor private func row1(_ variationKey: String) -> XCUIElement {
        app.staticTexts["loggedSetRow-\(variationKey)-1"]
    }

    // MARK: - Steps

    @MainActor
    private func openLogger(file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-uitestSeedLastTime", "-uitestDark"]
        app.launch()
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.appears(within: UITestWait.nav), "Start Workout", file: file, line: line)
        start.tap()
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the logger opens", file: file, line: line)
        XCTAssertTrue(poll { self.readWeight() == "175" },
                      "the logger opens on last time's 175 — it reads '\(readWeight() ?? "nil")'", file: file, line: line)
    }

    /// Logs the working set on the input card, waits for its `row` and skips the rest it started.
    @MainActor
    private func logSetAndSkipTheRest(row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let log = app.buttons["Log Set"]
        revealAtTop(log, "Log Set", file: file, line: line)
        log.tap()
        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.appears(within: UITestWait.element), "a working set starts the rest", file: file, line: line)
        skip.tap()
        XCTAssertTrue(skip.disappears(within: UITestWait.element), "the rest card is gone", file: file, line: line)
        XCTAssertTrue(locate(row), "the set's row is there", file: file, line: line)
    }

    @MainActor
    private func openVariationSheet(file: StaticString = #filePath, line: UInt = #line) {
        revealAtTop(variationChip, "the variation chip", file: file, line: line)
        variationChip.tap()
        XCTAssertTrue(app.buttons["Done"].appears(within: UITestWait.nav), "the variation sheet opens",
                      file: file, line: line)
    }

    /// Chooses `name` — "Barbell" or "Dumbbell" — in the variation sheet and closes the sheet.
    @MainActor
    private func pickEquipment(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        openVariationSheet(file: file, line: line)
        tapChoice(name, among: ["Barbell", "Dumbbell"], in: app, limit: UITestWait.element,
                  message: "'\(name)' is selected after the tap", file: file, line: line)
        let done = app.buttons["Done"]
        done.tap()
        XCTAssertTrue(done.disappears(within: UITestWait.element), "the variation sheet closes", file: file, line: line)
        XCTAssertTrue(poll { self.variationChip.exists && self.variationChip.label.contains(name) },
                      "the variation chip reads '\(name)'", file: file, line: line)
    }

    @MainActor
    private func openForEdit(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(locate(row), "the set's row is there", file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(row, in: app), "the set's row can be tapped", file: file, line: line)
        row.tap()
        XCTAssertTrue(app.buttons["Update"].appears(within: UITestWait.element), "the edit card shows Update",
                      file: file, line: line)
    }

    // MARK: - Helpers

    /// Polls `condition` every quarter second until it holds; returns whether it did within `timeout` seconds.
    @MainActor
    private func poll(_ timeout: TimeInterval = UITestWait.element, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }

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

    // MARK: - Pictures

    /// No keyboard, and the screen has come to rest.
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
