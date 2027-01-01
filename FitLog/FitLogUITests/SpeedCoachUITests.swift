import XCTest

/// Coach's conversation on screen (docs/features/coach.md "The thread"): a streamed piece and a typed character run no
/// settled row's code; the list follows a streamed answer at the bottom, and leaves a user who scrolled up where they are
/// when the turn settles; only the newest 20 exchanges are built at opening, and the earlier ones come at the top of the
/// list with the place kept. What a later piece does to a scrolled-up user is NOT shown here (see that test).
///
/// `-uitestCoachSlowStream` answers every question in eight pieces 0.3 s apart and then keeps the turn in flight for
/// 8 s more; `-uitestRedrawProbe` gives the number of times a settled row's body ran; `-uitestSeedCoachThread` stores
/// three exchanges, `-uitestSeedCoachLongThread` 45. No live API is reached.
///
/// READ FROM ONE SNAPSHOT. Everything that belongs together while the answer streams is read from one `app.snapshot()`
/// (`Picture`): single elements are read too slowly for pieces 0.3 s apart. The conversation is a plain stack, so an
/// element of a BUILT exchange is in the tree also when it is off screen: "exists" here means a frame in the tree, "on
/// screen" a frame inside the visible part. "In flight" means that the send button reads "Stop" in that same picture.
final class SpeedCoachUITests: XCTestCase {

    let app = XCUIApplication()

    /// The pieces of the slow answer (`SlowStreamAgentProvider`).
    private let lastPiece = 8
    /// Longer than the probe's own refresh, which is every half second.
    private let probeRefresh: TimeInterval = 0.6
    /// The whole scripted turn takes about 10.5 s.
    private let turnWait: TimeInterval = 20
    /// How many tries the scrolled-up test has to scroll before the turn settles, the first try included.
    private let scrollTries = 3
    /// The most drags one way to the top of the list may take. Twenty seeded exchanges are about eight.
    private let dragLimit = 16
    /// How far, in points, a text may stand from where an ordinary drag would have left it, and still have kept its place.
    private let placeAllowance: CGFloat = 30

    /// The last picture taken, for the failure texts.
    private var lastPicture = Picture()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - No settled row runs

    /// P8 — A STREAMED PIECE RUNS NO SETTLED ROW. With three settled exchanges on screen and a question sent, the probe's
    /// `coachSettledRow` is the same number once the second piece is there and once the seventh is. PLANTS: a settled row
    /// that reads the streamed answer, or a screen that reads it and hands its rows something new at each piece → RED.
    @MainActor func testStreamedPieces_runNoSettledRow() throws {
        openCoach(["-uitestSeedCoachThread", "-uitestCoachSlowStream", "-uitestRedrawProbe"])
        try assertThreeRowsCounted()
        ask("What should I do next?")

        let early = try XCTUnwrap(try firstPicture(within: turnWait) { $0.inFlight && $0.pieces >= 2 },
                                  "the second piece came while the turn was in flight — \(lastPicture.summary)")
        XCTAssertLessThan(early.pieces, 7, "the first picture with piece 2 came too late to compare — \(early.summary)")
        let first = try XCTUnwrap(early.settledRowRuns, "the probe is on Coach's screen — \(early.summary)")

        _ = try XCTUnwrap(try firstPicture(within: turnWait) { $0.inFlight && $0.pieces >= 7 },
                          "the seventh piece came while the turn was in flight — \(lastPicture.summary)")
        // The probe refreshes twice a second: wait it out, then read again, still inside the same turn.
        Thread.sleep(forTimeInterval: probeRefresh)
        let late = try takePicture()
        XCTAssertTrue(late.inFlight, "the second number was read while the turn was in flight — \(late.summary)")
        let second = try XCTUnwrap(late.settledRowRuns, "the probe is on Coach's screen — \(late.summary)")

        XCTAssertEqual(first, second, "settled rows ran while the answer streamed: \(first) runs at piece "
                       + "\(early.pieces), \(second) at piece \(late.pieces)")
    }

    /// Decision 12 — A TYPED CHARACTER RUNS NO SETTLED ROW. The probe's number before a sentence is typed (the field
    /// focused, the keyboard up) and after it is the same. PLANTS: a screen that reads `input` for its empty state, or an
    /// input row drawn by the screen that holds the rows → RED.
    @MainActor func testTypedCharacters_runNoSettledRow() throws {
        openCoach(["-uitestSeedCoachThread", "-uitestCoachSlowStream", "-uitestRedrawProbe"])
        try assertThreeRowsCounted()

        let field = inputField
        XCTAssertTrue(field.appears(within: UITestWait.element), "the input field")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.appears(within: UITestWait.element), "a software keyboard is up")
        Thread.sleep(forTimeInterval: probeRefresh)
        let before = try takePicture()
        let first = try XCTUnwrap(before.settledRowRuns, "the probe is on Coach's screen — \(before.summary)")

        let sentence = "How did my last week of training go?"
        field.typeText(sentence)
        Thread.sleep(forTimeInterval: probeRefresh)
        XCTAssertEqual(field.value as? String, sentence, "the sentence was typed")
        let after = try takePicture()
        let second = try XCTUnwrap(after.settledRowRuns, "the probe is on Coach's screen — \(after.summary)")

        XCTAssertEqual(first, second, "settled rows ran while typing \(sentence.count) characters")
    }

    // MARK: - Following the newest text

    /// P9 — COACH OPENS AT THE NEWEST EXCHANGE AND STAYS WITH A STREAMED ANSWER, without a scroll by the test at any
    /// point. PLANTS: a Coach that opens at its first built exchange; a stream that is not followed, so that only the
    /// settle scrolls; a follow that ends one piece behind; a settle that leaves the rating control out of view → RED.
    @MainActor func testOpensAtTheNewest_andFollowsTheStream() throws {
        openCoach(["-uitestSeedCoachLongThread", "-uitestCoachSlowStream"])
        let opened = try firstPicture(within: UITestWait.element) { $0.shows($0.frame(of: "Seed question 45")) }
        XCTAssertNotNil(opened, "Coach opens with 'Seed question 45' in view — at "
                        + "\(describe(lastPicture.frame(of: "Seed question 45"))); \(lastPicture.summary)")

        ask("What should I do next?")
        // The whole answer is there and the turn still runs: its last line is in view.
        let whole = try firstPicture(within: turnWait) { picture in
            guard picture.inFlight, picture.pieces == lastPiece, let text = picture.streamedText,
                  let area = picture.visibleArea else { return picture.hasSettled }
            return text.maxY > area.minY && text.maxY <= area.maxY + 1
        }
        XCTAssertEqual(whole?.inFlight, true, "the lower edge of the streamed answer was in view while the turn was in "
                       + "flight — \(lastPicture.summary)")

        // Settled: the last paragraph and the last rating control are in view.
        let settled = try firstPicture(within: turnWait) { picture in
            picture.hasSettled && picture.shows(picture.frame(of: "Slow stream piece 8."))
                && picture.shows(picture.rateUps.last)
        }
        let picture = try XCTUnwrap(settled, "the settled answer's last line and its rating control are in view — line at "
                                    + "\(describe(lastPicture.frame(of: "Slow stream piece 8."))), control at "
                                    + "\(describe(lastPicture.rateUps.last)); \(lastPicture.summary)")
        XCTAssertEqual(picture.rateUps.count, 21, "the newest 20 exchanges and the new one")
        let rateUp = app.buttons.matching(identifier: "coachRateUp").element(boundBy: picture.rateUps.count - 1)
        XCTAssertTrue(waitUntilHittable(rateUp, timeout: UITestWait.element), "the last answer's thumbs up can be tapped")
        rateUp.tap()
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { rateUp.isSelected }, "the thumbs up is selected")
    }

    /// P9, second run — SCROLLED UP, COACH STAYS WHERE THE USER IS. With the turn in flight the test scrolls up by about one
    /// screen; the whole answer and then its settle leave the list where it is. PLANTS, each → RED: a Coach that always
    /// follows; one that pulls a scrolled-up user back down for the settle.
    ///
    /// NOT SHOWN: a pull for a later streamed piece alone. XCUITest performs the gesture only after the pieces have come,
    /// so none arrives while the user is scrolled up.
    ///
    /// A gesture that returned after the settle proved nothing about the settle, so the test starts over with a fresh
    /// launch, `scrollTries` tries at most. Nothing else is excused: the checks that Coach stayed come first, in every try,
    /// and fail the test at once.
    @MainActor func testScrolledUp_staysWhereTheUserIs() throws {
        var tries: [String] = []
        for number in 1...scrollTries {
            let seconds = try scrollUpAfterTheSecondPiece()
            let dragged = try takePicture()
            let top = try topmostSeedTextAtRest(after: dragged)

            let arrived = try XCTUnwrap(try firstPicture(within: turnWait) { $0.pieces == lastPiece },
                                        "the eighth piece arrived — \(lastPicture.summary)")
            try assertStayed(arrived, at: top, "once the eighth piece arrived")

            XCTAssertNotNil(try firstPicture(within: turnWait) { $0.hasSettled }, "the turn settled — \(lastPicture.summary)")
            Thread.sleep(forTimeInterval: 1)   // a late scroll would show by then
            try assertStayed(try takePicture(), at: top, "after the turn settled")

            if dragged.inFlight { return }   // scrolled before the settle: proved
            tries.append("try \(number): \(String(format: "%.1f", seconds)) s, \(dragged.pieces) pieces")
        }
        // The figures first: a failure text is cut after about 300 characters.
        XCTFail(tries.joined(separator: "; ") + " — from the send to the return of the scroll; the turn had settled by then, "
                + "so nothing was proved about the settle")
    }

    // MARK: - Which exchanges are built

    /// P11 — ONLY THE NEWEST 20 ARE BUILT, THE EARLIER ONES COME AT THE TOP, AND THE PLACE IS KEPT. Of 45 exchanges, 26 to 45
    /// are in the tree when Coach opens; the way to the top brings 6 to 25, the next one 1 to 5; a new opening starts again
    /// with 26 to 45. THE PLACE: over the drag that brings the earlier ones, the exchange that was the first built one moves
    /// as far as over an ordinary drag of the same length — every drag is the same one and is held at its end, so that
    /// nothing glides. PLANTS, each → RED: a Coach that builds every exchange at opening; one that never adds the earlier
    /// ones, or adds another number of them; one that loses the place when they appear, or is off by the height of the
    /// navigation bar; a window that outlives the cover.
    @MainActor func testOpensWithTheNewest20_earlierOnesComeAtTheTop() throws {
        openCoach(["-uitestSeedCoachLongThread"])
        try assertNewest20Built("when Coach opens")

        // An ordinary drag, far from the top: how far it really moves the text (a little less than the finger's way).
        let opened = try pictureAtRest(watching: "Seed question 26")
        let area = try XCTUnwrap(opened.visibleArea, "the visible part of the list — \(opened.summary)")
        let fingerWay = area.height * 0.7
        let afterOne = try pictureAfterDrag(in: area, by: fingerWay, watching: "Seed question 26")
        let ordinary = try moved("Seed question 26", from: opened, to: afterOne)
        XCTAssertNil(afterOne.frame(of: "Seed question 25"), "one drag from the end does not reach the top — \(afterOne.standing)")
        XCTAssertGreaterThan(ordinary, fingerWay / 2, "a drag of \(fingerWay) points moves the list — it moved \(ordinary); "
                             + afterOne.standing)

        // The first way to the top: 6 to 25 come, and 26 keeps its place.
        let second = try dragToTheTop(from: afterOne, in: area, by: fingerWay, ordinary: ordinary,
                                      keeping: "Seed question 26", untilExists: "Seed question 25")
        XCTAssertNotNil(second.frame(of: "Seed question 25"), "'Seed question 25' was added — \(second.standing)")
        XCTAssertNotNil(second.frame(of: "Seed question 6"), "'Seed question 6' was added — \(second.standing)")
        XCTAssertNil(second.frame(of: "Seed question 5"), "'Seed question 5' was not — \(second.standing)")

        // The second way: 1 to 5 come, and 6 keeps its place.
        let third = try dragToTheTop(from: second, in: area, by: fingerWay, ordinary: ordinary,
                                     keeping: "Seed question 6", untilExists: "Seed question 5")
        XCTAssertNotNil(third.frame(of: "Seed question 1"), "'Seed question 1' was added — \(third.standing)")

        // A new opening starts again with the newest 20.
        app.buttons["coachCloseButton"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].disappears(within: UITestWait.nav), "Coach closes")
        let slot = app.tabBars.buttons["Coach"]
        XCTAssertTrue(waitUntilHittable(slot, timeout: UITestWait.nav), "the Coach slot can be tapped again")
        slot.tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].appears(within: UITestWait.nav), "the Coach cover is presented again")
        try assertNewest20Built("when Coach is opened again")
    }

    // MARK: - One picture of the screen

    /// What one snapshot of the accessibility tree shows, all read at the same moment.
    private struct Picture {
        var texts: [(label: String, frame: CGRect)] = []
        /// The thumbs up of every settled answer, in the order of the tree: oldest first.
        var rateUps: [CGRect] = []
        var sendLabel: String?
        /// The probe's `coachSettledRow`. Every copy of the probe shows the same counter, so the highest is the newest.
        var settledRowRuns: Int?
        var bar: CGRect?
        var field: CGRect?
        /// The scroll view that holds the settled answers.
        var list: CGRect?

        var inFlight: Bool { sendLabel == "Stop" }

        /// The turn is over and its answer stands in the conversation: each piece is a paragraph of its own.
        var hasSettled: Bool { sendLabel != nil && !inFlight && frame(of: "Slow stream piece 8.") != nil }

        /// How many pieces of the slow answer have arrived.
        var pieces: Int {
            (1...8).last { number in texts.contains { $0.label.contains("Slow stream piece \(number).") } } ?? 0
        }

        /// The one text the answer is while it streams.
        var streamedText: CGRect? {
            texts.first { $0.label.contains("Slow stream piece 1.") }?.frame
        }

        /// The part of the list the user sees: below the navigation bar, above the input row.
        var visibleArea: CGRect? {
            guard let bar, let field, let list else { return nil }
            let top = max(bar.maxY, list.minY), bottom = min(list.maxY, field.minY)
            guard bottom > top else { return nil }
            return CGRect(x: list.minX, y: top, width: list.width, height: bottom - top)
        }

        /// The text labelled EXACTLY `label` ("Seed question 4" is a prefix of "Seed question 45").
        func frame(of label: String) -> CGRect? { texts.first { $0.label == label }?.frame }

        /// `frame` stands wholly in the visible part of the list, with a 1-point allowance.
        func shows(_ frame: CGRect?) -> Bool {
            guard let frame, frame.height > 0, let area = visibleArea else { return false }
            return frame.minY >= area.minY - 1 && frame.maxY <= area.maxY + 1
        }

        /// The topmost seeded text wholly in view.
        var topmostSeedText: String? {
            texts.filter { ($0.label.hasPrefix("Seed question ") || $0.label.hasPrefix("Seed answer ")) && shows($0.frame) }
                .min { $0.frame.minY < $1.frame.minY }?.label
        }

        /// Where the LAST line of the slow answer stands: its own paragraph once settled, the last line of the one
        /// streamed text before.
        var lastLine: CGRect? {
            if let paragraph = frame(of: "Slow stream piece 8.") { return paragraph }
            guard pieces == 8, let text = streamedText else { return nil }
            let line = min(text.height, 16)
            return CGRect(x: text.minX, y: text.maxY - line, width: text.width, height: line)
        }

        /// Which seeded questions are in the tree, and the topmost seeded text in view: where the list stands.
        var standing: String {
            let numbers = texts.compactMap { text -> Int? in
                guard text.label.hasPrefix("Seed question ") else { return nil }
                return Int(text.label.dropFirst("Seed question ".count))
            }
            let questions = numbers.isEmpty ? "none" : "\(numbers.min() ?? 0) to \(numbers.max() ?? 0) (\(numbers.count))"
            return "questions in the tree: \(questions); topmost in view: \(topmostSeedText ?? "none")"
        }

        var summary: String {
            "pieces \(pieces), send button '\(sendLabel ?? "none")', settled-row runs "
                + "\(settledRowRuns.map { "\($0)" } ?? "none"), visible part \(visibleArea.map { "\($0)" } ?? "unknown"), "
                + "streamed text \(streamedText.map { "\($0)" } ?? "none")"
        }
    }

    @MainActor private func takePicture() throws -> Picture {
        var picture = Picture()
        func walk(_ element: any XCUIElementSnapshot, bar: CGRect?, list: CGRect?) {
            var bar = bar, list = list
            switch element.elementType {
            case .navigationBar: bar = element.frame
            case .scrollView:    list = element.frame
            case .staticText:    picture.texts.append((element.label, element.frame))
            default:             break
            }
            switch element.identifier {
            case "coachCloseButton":
                if let bar { picture.bar = bar }
            case "coachInputField":
                picture.field = picture.field ?? element.frame
            case "coachSendButton":
                if element.elementType == .button { picture.sendLabel = element.label }
            case "coachRateUp":
                if element.elementType == .button {
                    picture.rateUps.append(element.frame)
                    if let list { picture.list = list }
                }
            case "redrawProbe":
                let counts = (element.value as? String ?? "").split(separator: " ")
                if let count = counts.first(where: { $0.hasPrefix("coachSettledRow=") }),
                   let runs = Int(count.dropFirst("coachSettledRow=".count)) {
                    picture.settledRowRuns = max(picture.settledRowRuns ?? 0, runs)
                }
            default:
                break
            }
            for child in element.children { walk(child, bar: bar, list: list) }
        }
        walk(try app.snapshot(), bar: nil, list: nil)
        lastPicture = picture
        return picture
    }

    /// Takes one picture after another until `holds`; nil when none did within `timeout` seconds (`lastPicture` is then
    /// the last one taken).
    @MainActor private func firstPicture(within timeout: TimeInterval, where holds: (Picture) -> Bool) throws -> Picture? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let picture = try takePicture()
            if holds(picture) { return picture }
        } while Date() < deadline
        return nil
    }

    // MARK: - Helpers

    /// Launches with `arguments`, in dark, and opens Coach from its slot.
    @MainActor private func openCoach(_ arguments: [String], file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-uitestDark"] + arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appeared", file: file, line: line)
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].appears(within: UITestWait.nav), "the Coach cover is presented",
                      file: file, line: line)
    }

    /// The field, whichever type backs it (`axis: .vertical` may give a text view).
    @MainActor private var inputField: XCUIElement {
        app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
    }

    /// Types `question` and sends it.
    @MainActor private func ask(_ question: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = inputField
        XCTAssertTrue(field.appears(within: UITestWait.element), "the input field", file: file, line: line)
        field.tap()
        field.typeText(question)
        let send = app.buttons["coachSendButton"]
        XCTAssertTrue(send.isEnabled, "typed text enables send", file: file, line: line)
        send.tap()
    }

    /// One try of the scroll: a fresh launch (its store is reset, so the conversation is the seeded one again), Coach open
    /// at the newest exchange, a question sent, and, once its second piece is there, a scroll up by about one screen.
    /// Returns the seconds from the return of the tap on send to the return of the gesture.
    @MainActor private func scrollUpAfterTheSecondPiece() throws -> TimeInterval {
        openCoach(["-uitestSeedCoachLongThread", "-uitestCoachSlowStream"])
        let opened = try XCTUnwrap(try firstPicture(within: UITestWait.element) { $0.shows($0.frame(of: "Seed question 45")) },
                                   "Coach opens with 'Seed question 45' in view — \(lastPicture.summary)")
        // Inside the visible part of the list with the keyboard down, as it is now and again after the send.
        let list = try XCTUnwrap(opened.visibleArea, "the visible part of the list")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let from = origin.withOffset(CGVector(dx: list.midX, dy: list.minY + list.height * 0.1))
        let to = origin.withOffset(CGVector(dx: list.midX, dy: list.minY + list.height * 0.9))

        ask("What should I do next?")
        let sent = Date()
        _ = try XCTUnwrap(try firstPicture(within: turnWait) { $0.inFlight && $0.pieces >= 2 },
                          "the second piece came while the turn was in flight — \(lastPicture.summary)")
        // Short, and held at its end to keep the glide small.
        from.press(forDuration: 0.01, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0.2)
        return Date().timeIntervalSince(sent)
    }

    /// The topmost seeded text wholly in view once the list is at rest: the same text at the same height in two pictures in
    /// a row, `first` being the first of them. The turn may settle meanwhile.
    @MainActor private func topmostSeedTextAtRest(after first: Picture) throws -> String {
        var previous = first
        let rest = try firstPicture(within: UITestWait.element) { picture in
            defer { previous = picture }
            guard let label = picture.topmostSeedText, label == previous.topmostSeedText else { return false }
            return picture.frame(of: label)?.minY == previous.frame(of: label)?.minY
        }
        return try XCTUnwrap(rest?.topmostSeedText, "the list came to rest after the scroll, with a seeded text wholly in view — "
                             + lastPicture.summary)
    }

    /// Coach stands at its newest exchange with 26 to 45 in the tree, and nothing earlier.
    @MainActor private func assertNewest20Built(_ moment: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let opened = try firstPicture(within: UITestWait.element) { $0.shows($0.frame(of: "Seed question 45")) }
        let picture = try XCTUnwrap(opened, "'Seed question 45' is on screen \(moment) — at "
                                    + "\(describe(lastPicture.frame(of: "Seed question 45"))); \(lastPicture.standing)",
                                    file: file, line: line)
        XCTAssertNotNil(picture.frame(of: "Seed question 26"), "'Seed question 26' exists \(moment) — \(picture.standing)",
                        file: file, line: line)
        XCTAssertNil(picture.frame(of: "Seed question 25"), "'Seed question 25' does not exist \(moment) — \(picture.standing)",
                     file: file, line: line)
    }

    /// Drags toward the top until `earlier` is in the tree, `dragLimit` drags at most. Over the drag that brought it, `first`
    /// — the first built exchange until then — must have moved by `ordinary`. Then `first` is brought into view, with two
    /// more drags at most. Returns the last picture, at rest.
    @MainActor private func dragToTheTop(from start: Picture, in area: CGRect, by fingerWay: CGFloat, ordinary: CGFloat,
                                         keeping first: String, untilExists earlier: String,
                                         file: StaticString = #filePath, line: UInt = #line) throws -> Picture {
        var picture = start
        var drags = 0
        while picture.frame(of: earlier) == nil {
            guard drags < dragLimit else {
                XCTFail("'\(earlier)' did not come within \(dragLimit) drags of \(fingerWay) points — '\(first)' at "
                        + "\(describe(picture.frame(of: first))); \(picture.standing)", file: file, line: line)
                return picture
            }
            let before = picture
            picture = try pictureAfterDrag(in: area, by: fingerWay, watching: first)
            drags += 1
            guard picture.frame(of: earlier) != nil else { continue }
            let way = try moved(first, from: before, to: picture)
            XCTAssertEqual(way, ordinary, accuracy: placeAllowance, "'\(first)' kept its place: it moved \(way) points over the "
                           + "drag that brought '\(earlier)', \(ordinary) over an ordinary one — \(picture.standing)",
                           file: file, line: line)
        }

        // It stands above the visible part by less than one drag, or in view already.
        var extra = 0
        while !picture.shows(picture.frame(of: first)), extra < 2 {
            picture = try pictureAfterDrag(in: area, by: fingerWay, watching: first)
            extra += 1
        }
        XCTAssertTrue(picture.shows(picture.frame(of: first)), "'\(first)' is on screen after \(extra) more drags — at "
                      + "\(describe(picture.frame(of: first))); \(picture.standing)", file: file, line: line)
        return picture
    }

    /// One drag down the list by `fingerWay` points, inside `area`, slow and held at its end so that nothing glides; then
    /// the picture at rest. Every call makes the same drag.
    @MainActor private func pictureAfterDrag(in area: CGRect, by fingerWay: CGFloat, watching label: String) throws -> Picture {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let top = area.minY + (area.height - fingerWay) / 2
        let from = origin.withOffset(CGVector(dx: area.midX, dy: top))
        let to = origin.withOffset(CGVector(dx: area.midX, dy: top + fingerWay))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        return try pictureAtRest(watching: label)
    }

    /// The list at rest: `label` at the same height in two pictures in a row.
    @MainActor private func pictureAtRest(watching label: String) throws -> Picture {
        var previous: CGFloat?
        let rest = try firstPicture(within: UITestWait.element) { picture in
            defer { previous = picture.frame(of: label)?.minY }
            guard let now = picture.frame(of: label)?.minY else { return false }
            return now == previous
        }
        return try XCTUnwrap(rest, "the list came to rest with '\(label)' in the tree — at "
                             + "\(describe(lastPicture.frame(of: label))); \(lastPicture.standing)")
    }

    /// How far down `label` moved on screen between two pictures.
    private func moved(_ label: String, from before: Picture, to after: Picture) throws -> CGFloat {
        let start = try XCTUnwrap(before.frame(of: label), "'\(label)' is in the tree before the drag — \(before.standing)")
        let end = try XCTUnwrap(after.frame(of: label), "'\(label)' is in the tree after the drag — \(after.standing)")
        return end.minY - start.minY
    }

    /// Three settled exchanges, and the probe has counted each of them at least once: it really counts.
    @MainActor private func assertThreeRowsCounted(file: StaticString = #filePath, line: UInt = #line) throws {
        let counted = try firstPicture(within: UITestWait.element) { $0.rateUps.count == 3 && ($0.settledRowRuns ?? 0) >= 3 }
        XCTAssertNotNil(counted, "three settled exchanges, each counted by the probe — \(lastPicture.rateUps.count) "
                        + "rating controls; \(lastPicture.summary)", file: file, line: line)
    }

    /// The user is where they scrolled to: `text` is still wholly in view, and the answer's last line, which is in the
    /// tree, is not in the visible part.
    @MainActor private func assertStayed(_ picture: Picture, at text: String, _ moment: String,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let area = try XCTUnwrap(picture.visibleArea, "the visible part of the list \(moment)", file: file, line: line)
        let lastLine = try XCTUnwrap(picture.lastLine, "'Slow stream piece 8.' is in the tree \(moment) — \(picture.summary)",
                                     file: file, line: line)
        XCTAssertFalse(lastLine.intersects(area), "'Slow stream piece 8.' is not in view \(moment) — at \(lastLine); "
                       + picture.summary, file: file, line: line)
        XCTAssertTrue(picture.shows(picture.frame(of: text)), "'\(text)' is still in view \(moment) — at "
                      + "\(describe(picture.frame(of: text))); \(picture.summary)", file: file, line: line)
    }

    private func describe(_ frame: CGRect?) -> String { frame.map { "\($0)" } ?? "not in the tree" }
}
