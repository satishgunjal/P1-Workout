import XCTest

/// Load-tolerant UI-test timeouts (Coach-suite hardening, 2026-09-18). Xcode 27's UI-test runner is
/// measurably slower under full-suite load, so the old scattered 2/3/4/5s `waitForExistence` literals
/// timed out on elements that WERE coming — flaky, not app regressions. Standardize on two generous
/// values so a wait never loses a race under load (raising a wait only costs time when the element is
/// genuinely absent, which the assertion is meant to catch anyway).
enum UITestWait {
    /// Launch, cover presentation, tab switches, navigation-bar appearance — the slowest transitions.
    static let nav: TimeInterval = 10
    /// An element's existence after navigation has settled (rows, static texts, fields, buttons).
    static let element: TimeInterval = 8
}

/// The shared "look first" waits (2026-11-30): `appears(within:)` and `disappears(within:)`.
///
/// **WHY — XCTest's own wait looks late.** XCTest's `waitForExistence(timeout:)` and `waitForNonExistence(timeout:)`
/// make their FIRST check about one second after the call, also when the thing is already on the screen, while a plain
/// `exists` read takes about 0.07 s (measured by the Workshop from the gate's result bundle, 2026-11-30). So these
/// helpers read the screen first and only fall back to XCTest's own wait when the thing is not there yet (appears) or
/// still there (disappears): the same check, the same time limit, the same `false` after the whole limit when the
/// thing never comes (appears) or never goes (disappears). A real wait still shows in the step list as XCTest's
/// own wait step (for `appears`, "Waiting … to exist").
///
/// A new wait in a UI test uses this pair, `appears(within:)` and `disappears(within:)`. Three kinds of wait keep
/// XCTest's raw call ON PURPOSE: a wait whose result is thrown away (`_ = ….waitForExistence(…)`, a deliberate
/// pause); the last wait before a picture (`shot(…)`) in a screenshot test; and "must not appear within 3 s"
/// (`XCTAssertFalse(….waitForExistence(timeout: 3), …)`), which needs its whole time.
extension XCUIElement {
    @MainActor
    func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }

    @MainActor
    func disappears(within timeout: TimeInterval) -> Bool {
        !exists || waitForNonExistence(timeout: timeout)
    }
}

/// Shared visibility helpers for the screenshot suites (Phase 5.2, 2026-08-20).
///
/// **WHY THIS EXISTS — the wrong predicate.** Every screenshot suite had its own `scrollTo` /
/// `reveal` whose stop condition was `element.isHittable`. That is the wrong test for a
/// SCREENSHOT: a view can be hittable while CLIPPED at the edge of the scroll view, and it can be
/// reported hittable while not usefully in frame at all. Two committed fixtures were produced that
/// way — `analytics-05`'s duration chart was cut off by the tab bar, and `exercises-01` stopped at
/// the top of Settings with the EXERCISES header clipped at the bottom edge and the card it is
/// named for entirely below the fold. In both cases the helper returned `true` and the capture
/// proceeded, so a committed image became evidence for something never actually shown.
///
/// The rule these helpers enforce instead:
/// 1. **Full containment in the SAFE CONTENT AREA** — the window minus any nav bar and tab bar —
///    not mere hittability.
/// 2. **A helper that cannot reach its state FAILS the test.** It never returns quietly and lets a
///    `shot()` fire on whatever happens to be on screen. Reaching a state is the helper's job; if
///    it did not arrive, the capture is not evidence.
extension XCTestCase {

    /// The window minus the nav bar (top) and tab bar (bottom) — the region a screenshot can
    /// actually show content in. Bars are subtracted only when they sit against the corresponding
    /// edge, so an inline toolbar in the middle of a sheet is not mistaken for a chrome bar.
    /// A window frame we can trust: non-empty, PORTRAIT (the app is portrait-only on iPhone, so width ≤
    /// height — LOCKED in the build settings 2026-10-12 and guarded by `OrientationLockUITests`), and STABLE
    /// across two consecutive reads. Each `.frame` read forces a fresh accessibility snapshot, so this loop
    /// is self-pacing (no fixed sleep); it returns the first settled portrait frame, or the last read if none
    /// settled.
    /// CORRECTED RECORD (2026-10-12): the non-portrait frame this guard was written for — a safe area whose
    /// width equalled the window HEIGHT (≈874) — was first explained as a mid-transition read under Xcode
    /// 27's slower runner. It was a genuinely LANDSCAPE app. iPhone then allowed landscape, and the template
    /// launch test (`FitLogUITestsLaunchTests`, `runsForEachTargetApplicationUIConfiguration = true`) ran
    /// once per supported orientation, ending in landscape with nothing rotating the device back, so the
    /// next suite on that parallel test copy found a landscape window.
    @MainActor
    func stableWindowFrame(in app: XCUIApplication, tries: Int = 12) -> CGRect {
        var last = app.windows.firstMatch.frame
        for _ in 0..<tries {
            let f = app.windows.firstMatch.frame
            if f == last, f.width > 0, f.height > 0, f.width <= f.height { return f }   // settled + portrait
            last = f
        }
        return last
    }

    /// A safe-area rect we can trust: non-empty and PORTRAIT (width < height; the app is portrait-only on
    /// iPhone). The rect recorded at failing gates, (0,0,874,338) — width (874, == the portrait window
    /// height) GREATER than height (338) — is exactly a LANDSCAPE iPhone 17 window (874 × 402) minus the
    /// 64-point tab bar: a parallel test copy the launch test had left in landscape (see
    /// `stableWindowFrame`). It was first recorded (2026-09-18) as frozen geometry from a STARVED worker;
    /// corrected 2026-10-12. `stableWindowFrame` guards the window frame only on its early-return; on
    /// FALLBACK it returns the non-portrait `last`, so the rect still reaches `safeContentArea`/
    /// `isFullyVisible`. This is the central sanity gate that rejects it: a non-portrait area is treated as
    /// "not settled / not fully visible" so a scroll loop re-reads instead of swiping against the wrong
    /// geometry. With the portrait lock it should never fire; it stays as the backstop.
    /// (`-collect-test-diagnostics never` stays on the gate for its own, separate reason: it stops one
    /// failure's diagnostics collection from stalling a worker for up to 600 s.)
    @MainActor
    func isPlausibleArea(_ area: CGRect) -> Bool { area.width > 0 && area.height > 0 && area.width < area.height }

    @MainActor
    func safeContentArea(in app: XCUIApplication) -> CGRect {
        var area = stableWindowFrame(in: app)
        for bar in [app.navigationBars.firstMatch, app.tabBars.firstMatch] where bar.exists && bar.frame.height > 0 {
            let f = bar.frame
            if abs(f.minY - area.minY) < 2 {                       // chrome pinned to the top
                area = CGRect(x: area.minX, y: f.maxY, width: area.width, height: area.maxY - f.maxY)
            } else if abs(f.maxY - area.maxY) < 2 {                // chrome pinned to the bottom
                area = CGRect(x: area.minX, y: area.minY, width: area.width, height: f.minY - area.minY)
            }
        }
        return area
    }

    /// KNOWN LIMIT (measured 2026-08-20, not hypothetical): a TRANSLUCENT nav bar lets content
    /// scroll UNDERNEATH it, so an element can satisfy this containment test while being visually
    /// dimmed and overlapped by the bar's title. `analytics-07`'s "RIR trend" header lands exactly
    /// there — present and uncut by the tab bar, but partly obscured at the top. Closing that gap
    /// needs the bar's translucency inset, which XCUITest does not expose; this predicate is a
    /// large improvement on `isHittable`, not a guarantee of legibility.
    ///
    /// Is `element` wholly inside the safe content area? An element TALLER than the area can never
    /// be contained, so for those the test is that it spans the area (nothing above or below is
    /// missing that could be scrolled into view).
    @MainActor
    func isFullyVisible(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let f = element.frame
        guard f.width > 0, f.height > 0 else { return false }
        let area = safeContentArea(in: app)
        guard isPlausibleArea(area) else { return false }   // degenerate/non-portrait rect = not settled, not visible
        if f.height >= area.height { return f.minY <= area.minY && f.maxY >= area.maxY }
        return area.contains(f)
    }

    /// The scrollable container to swipe. Falls back to the app element when a screen has none.
    @MainActor
    func scroller(in app: XCUIApplication) -> XCUIElement {
        app.scrollViews.firstMatch.exists ? app.scrollViews.firstMatch : app.descendants(matching: .any).firstMatch
    }

    /// Scroll until `element` is HITTABLE (tappable). The right target for a TAP — hittability is all a
    /// tap needs, and it never reads the safe area, so it is immune to the non-portrait-window failure
    /// (a landscape test copy — see `isPlausibleArea`) that `scrollUntilFullyVisible` guards against.
    /// Do NOT use this for a SCREENSHOT target: a clipped-but-
    /// hittable element yields a bad capture — use `scrollUntilFullyVisible` there. Swipes up only (targets
    /// live below the fold); load-tolerant cap. Promoted from CoachDataScreenshotTests (2026-09-18) so all
    /// suites share one hardened tap-scroll path.
    @MainActor
    @discardableResult
    func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 20) -> Bool {
        let sv = scroller(in: app)
        var tries = 0
        while !element.isHittable && tries < maxSwipes {
            sv.swipeUp()
            tries += 1
        }
        return element.isHittable
    }

    /// Scroll until `element` is FULLY visible in the safe content area.
    /// **FAILS the test** if it cannot get there — never returns quietly.
    @MainActor
    @discardableResult
    func scrollUntilFullyVisible(_ element: XCUIElement, in app: XCUIApplication,
                                 maxSwipes: Int = 20,
                                 file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let sv = scroller(in: app)
        for _ in 0...maxSwipes {
            if isFullyVisible(element, in: app) { return true }
            let area = safeContentArea(in: app)
            if element.exists && element.frame.minY < area.minY { sv.swipeDown() } else { sv.swipeUp() }
        }
        XCTFail("could not bring element fully into the safe content area after \(maxSwipes) swipes — "
                + "a screenshot taken now would not show it; frame=\(element.exists ? "\(element.frame)" : "does not exist"), "
                + "safeArea=\(safeContentArea(in: app))", file: file, line: line)
        return false
    }

    /// Nudge the scroller by roughly a quarter of its height. A full `swipeUp()` moves far enough
    /// to jump clean past a section header, and once a header leaves the viewport SwiftUI RECYCLES
    /// it — `exists` goes false and its frame is unreadable. Small steps keep the target observable.
    @MainActor
    func nudge(_ scroller: XCUIElement, down: Bool) {
        let from = scroller.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.35 : 0.70))
        let to   = scroller.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.70 : 0.35))
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    /// Scroll a SECTION HEADER to the top of the safe content area, so whatever follows it (a
    /// chart, a list) gets the full remaining height and is captured UNCUT.
    ///
    /// Merely making a header "fully visible" is not enough for a section screenshot: a header can
    /// be wholly on screen while sitting at the very bottom, leaving its chart off-frame. That is
    /// how `analytics-02`/`-05` and `-07`/`-08` became one frame captured twice — the second target
    /// was already on screen, so the old helper never scrolled.
    ///
    /// **RECYCLING (the bug that broke the first version of this helper).** A lazy SwiftUI list
    /// drops off-screen views, so a header scrolled ABOVE the viewport reports `exists == false`
    /// and has no frame. A correction branch written as `if element.frame.minY < area.minY` can
    /// therefore never fire: the element is simply gone. `sawIt` tracks "we had it and lost it",
    /// which is the only reliable signal that we overshot upward.
    ///
    /// Succeeds when the header is fully visible AND in the top quarter, or — for a section near
    /// the end of the content, which cannot be pushed up any further — when it is merely fully
    /// visible. **FAILS the test** when the header cannot be brought fully into frame at all.
    @MainActor
    @discardableResult
    func scrollSectionToTop(_ element: XCUIElement, in app: XCUIApplication,
                            maxSteps: Int = 40,
                            file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let sv = scroller(in: app)
        var sawIt = false
        var stalled = 0
        var lastY = CGFloat.nan
        // After half the budget, stop insisting on the TOP BAND and accept mere full visibility.
        //
        // ⚠️ FLAKE FIX (measured 2026-08-20): without this the helper could oscillate — nudge up,
        // overshoot, the header is recycled so `exists` goes false, nudge back down, overshoot again —
        // until the budget ran out, then fail with `frame=does not exist … sawIt=true`. Observed 1 pass
        // / 2 fails on the SAME commit and simulator, which randomly reddened a regen. Full visibility
        // (uncut) is the substantive requirement; top-of-frame is framing polish, so give up the polish
        // rather than the run.
        let relaxAfter = maxSteps / 2

        for step in 0...maxSteps {
            let area = safeContentArea(in: app)
            let relaxed = step >= relaxAfter
            if element.exists {
                sawIt = true
                let f = element.frame
                if isFullyVisible(element, in: app),
                   relaxed || f.minY <= area.minY + area.height * 0.25 { return true }
                if f.minY < area.minY { nudge(sv, down: true); continue }   // overshot a little
                if f.minY == lastY { stalled += 1 } else { stalled = 0 }
                lastY = f.minY
                if stalled >= 2 { break }                                    // content will not move further
            } else if sawIt {
                // Recycled above. Come back, then accept immediately if that made it fully visible —
                // continuing to chase the top band from here is what caused the oscillation.
                nudge(sv, down: true)
                if isFullyVisible(element, in: app) { return true }
                continue
            }
            nudge(sv, down: false)
        }

        // A section at the very end cannot be pushed to the top; uncut is the real requirement.
        if isFullyVisible(element, in: app) { return true }
        XCTFail("could not bring the section header into frame — a screenshot taken now would not "
                + "show its section uncut; frame="
                + "\(element.exists ? "\(element.frame)" : "does not exist (recycled or absent)")"
                + ", safeArea=\(safeContentArea(in: app)), sawIt=\(sawIt)", file: file, line: line)
        return false
    }

    /// Convenience: the first static text whose label contains `text`.
    @MainActor
    func staticText(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    // MARK: - Settings: the grouped main screen and its pushed screens (2026-11-19)
    //
    // Settings is a SwiftUI List (a collection view, not in `app.scrollViews`), and how SwiftUI exposes a list row to
    // XCUITest is not fixed: a row may surface as one button ("Routines, 3"), as a label plus a value, or as several
    // elements that all carry the row's identifier. These helpers are written for any of those shapes, and every
    // helper that scrolls, taps or waits checks that it happened and FAILS the test when it did not.

    /// Today → Settings: the gear, then the "Settings" bar. Fails the test when either step doesn't happen.
    @MainActor
    func openSettingsFromToday(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let gear = app.buttons["Settings"]
        XCTAssertTrue(gear.appears(within: UITestWait.nav), "the Settings button is on Today",
                      file: file, line: line)
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].appears(within: UITestWait.nav), "Settings opens",
                      file: file, line: line)
    }

    /// The first element carrying the accessibility identifier `id`, whatever its type.
    @MainActor
    func settingsElement(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// A row's text: the labels AND values of ALL the elements carrying `id`, joined with spaces.
    @MainActor
    func settingsRowText(_ id: String, in app: XCUIApplication) -> String {
        var parts: [String] = []
        for element in app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex
        where element.exists {
            if !element.label.isEmpty { parts.append(element.label) }
            if let value = element.value as? String, !value.isEmpty { parts.append(value) }
        }
        return parts.joined(separator: " ")
    }

    /// The single option among `options` that the row's text contains, or nil when it holds none or more than one. An
    /// option found only inside another found option ("Connected" inside "Not Connected") is not counted on its own.
    @MainActor
    func currentSettingsRowValue(_ id: String, among options: [String], in app: XCUIApplication) -> String? {
        let text = settingsRowText(id, in: app)
        let found = options.filter { text.contains($0) }
        let distinct = found.filter { option in !found.contains { $0 != option && $0.contains(option) } }
        return distinct.count == 1 ? distinct[0] : nil
    }

    /// The single option among `options` that the row's text contains. Fails the test when the row doesn't appear, or
    /// reads none of the options, or more than one.
    @MainActor
    @discardableResult
    func settingsRowValue(_ id: String, among options: [String], in app: XCUIApplication,
                          file: StaticString = #filePath, line: UInt = #line) -> String? {
        XCTAssertTrue(settingsElement(id, in: app).appears(within: UITestWait.element),
                      "the '\(id)' row exists", file: file, line: line)
        guard let value = currentSettingsRowValue(id, among: options, in: app) else {
            XCTFail("'\(id)' should read exactly one of \(options) — it reads '\(settingsRowText(id, in: app))'",
                    file: file, line: line)
            return nil
        }
        return value
    }

    /// The main screen's Backup and Restore row (`settingsBackupRow`) reads exactly `expected` as its value, and is on
    /// screen. Brings the row on screen; waits up to `timeout` seconds for the row to read `expected` among the values
    /// the row can have (a failed backup's "!" is read through its VoiceOver label, "Last backup failed"); then checks
    /// the row names "Backup and Restore" and that, with every "Backup and Restore" and every `expected` removed,
    /// nothing but spaces and commas is left — so "Uploading… 40%" is not "Uploading…". Fails the test otherwise.
    @MainActor
    func assertSettingsBackupRow(reads expected: String, timeout: TimeInterval = UITestWait.element,
                                 in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let id = "settingsBackupRow"
        let values = ["Today", "Yesterday", "Not backed up yet", "Uploading…", "Waiting to upload",
                      "Last backup failed", "Preparing…", "iCloud Off", "Checking…", "Unavailable", "iCloud Full"]
        let row = settingsElement(id, in: app)
        bringOnSettingsScreen(row, in: app, file: file, line: line)
        let reached = settingsPoll(timeout: timeout) {
            currentSettingsRowValue(id, among: values, in: app) == expected
        }
        guard reached else {
            XCTFail("the Backup and Restore row should read '\(expected)' — it reads '\(settingsRowText(id, in: app))'",
                    file: file, line: line)
            return
        }
        let text = settingsRowText(id, in: app)
        XCTAssertTrue(text.contains("Backup and Restore"), "the Backup and Restore row — got '\(text)'",
                      file: file, line: line)
        let rest = text.replacingOccurrences(of: "Backup and Restore", with: "")
            .replacingOccurrences(of: expected, with: "")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
        XCTAssertEqual(rest, "", "the Backup and Restore row reads only '\(expected)' as its value — got '\(text)'",
                       file: file, line: line)
        XCTAssertTrue(isOnSettingsScreen(row, in: app), "the Backup and Restore row is on screen — "
                      + settingsScreenFacts(row, in: app), file: file, line: line)
    }

    /// Polls `condition` until it holds; returns whether it did within `timeout` seconds.
    @MainActor
    func settingsPoll(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }

    /// The bottom edge of the navigation bar of the Settings screen that is showing — the bar the Settings sheet's
    /// lists scroll under. Only the Settings sheet's own screens are looked at, by title ("Settings", "Body Weight",
    /// "Coach", "Backup and Restore", "Developer Tools"; a navigation bar's identifier is its title). A bar counts only
    /// when it has a frame and ends in the top half of the window. With none of them, this is the window's top edge.
    @MainActor
    func settingsScreenTop(in app: XCUIApplication, window: CGRect) -> CGFloat {
        var top = window.minY
        for title in ["Settings", "Body Weight", "Coach", "Backup and Restore", "Developer Tools"] {
            let bar = app.navigationBars.matching(identifier: title).firstMatch
            guard bar.exists else { continue }
            let f = bar.frame
            if f.height > 0, f.maxY < window.midY { top = max(top, f.maxY) }
        }
        return top
    }

    /// Is `element` on the Settings screen that is showing: wholly at or below that screen's own navigation bar
    /// (`settingsScreenTop`) and wholly inside the window, each with a 1-point allowance?
    ///
    /// Why a bar of another screen is not counted: Settings is a sheet presented over Today (TodayView), and Today's
    /// navigation bar can be in the tree behind the sheet — hand-traced from the code, not measured. It is not the bar
    /// the Settings list scrolls under. Today's bar is now inline and shows no title (`.toolbar(removing: .title)`); the
    /// app draws Today's title in the page (`TodayTitle`). At the gate of 2026-11-19 Today's bar was "FitLog", a large
    /// title, taller than the sheet's inline bar. The earlier
    /// version measured against the lowest bar of the whole tree, and at the gate of 2026-11-19 the main screen's walk and the Developer Tools walk each failed on their FIRST element —
    /// "'settingsHeaderGeneral' never came on screen after 12 steps" and "'developerHeaderAPIKey' never came on
    /// screen after 12 steps" — while in the same gate `SettingsScreenshotTests` found both headers and their
    /// pictures show them at the top of their lists. Which bar was counted there was NOT measured; the failure text
    /// now carries every bar's frame (`settingsScreenFacts`).
    @MainActor
    func isOnSettingsScreen(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let f = element.frame
        guard f.width > 0, f.height > 0 else { return false }
        let window = stableWindowFrame(in: app)
        let top = settingsScreenTop(in: app, window: window)
        return f.minY >= top - 1 && f.maxY <= window.maxY + 1
    }

    /// The facts a failure to find `element` on a Settings screen needs, as one string: the element's frame, the top
    /// edge `settingsScreenTop` uses, the window, and every navigation bar in the tree with its identifier and frame.
    /// Asserts nothing.
    @MainActor
    func settingsScreenFacts(_ element: XCUIElement, in app: XCUIApplication) -> String {
        let window = stableWindowFrame(in: app)
        let frame = element.exists ? "\(element.frame)" : "does not exist"
        let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.exists }
            .map { "'\($0.identifier)' \($0.frame)" }
        return "frame=\(frame), top=\(settingsScreenTop(in: app, window: window)), window=\(window), "
            + "navigationBars=[\(bars.joined(separator: "; "))]"
    }

    /// Brings `element` on screen in small steps: first toward the end of the list, then — if it never appeared —
    /// back toward the top with shorter drags. Fails the test when it never comes on screen.
    @MainActor
    @discardableResult
    func bringOnSettingsScreen(_ element: XCUIElement, in app: XCUIApplication, maxSteps: Int = 24,
                               file: StaticString = #filePath, line: UInt = #line) -> Bool {
        for _ in 0..<maxSteps {
            if isOnSettingsScreen(element, in: app) { return true }
            if element.exists && element.frame.minY < app.windows.firstMatch.frame.midY {
                shortDragTowardTop(app)
            } else {
                nudge(app, down: false)
            }
        }
        for _ in 0..<maxSteps {
            if isOnSettingsScreen(element, in: app) { return true }
            shortDragTowardTop(app)
        }
        if isOnSettingsScreen(element, in: app) { return true }
        XCTFail("could not bring the element on screen — " + settingsScreenFacts(element, in: app),
                file: file, line: line)
        return false
    }

    /// A short downward drag (about 15% of the window) that shows content nearer the top of the list — short, so that
    /// at the top of a sheet it can't pull the sheet closed.
    @MainActor
    private func shortDragTowardTop(_ app: XCUIApplication) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.60))
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    /// Picks `option` from the inline menu of the row `id` (Units, Appearance) and waits until the row reads it. If
    /// the row already reads it, does nothing. Fails the test when the row never reads the option. Before tapping the
    /// row it waits until the row can be tapped (the look-first waits no longer give the sheet a one-second pause
    /// before the tap), and fails the test when it never can.
    ///
    /// Up to three tries. Measured once on the pinned simulator (capture run, 2026-11-19): a pick of "System" from the
    /// Appearance menu was not taken — the item was found hittable and tapped, and the row kept reading "Appearance,
    /// Dark" for the whole wait. The cause was not measured. So each try waits for the item's frame to settle before
    /// tapping, taps a different way (the element, then its centre, then its left quarter by coordinate), and notes
    /// what it saw; a pick that takes on a later try is recorded in the test's log, and three tries that don't take
    /// fail the test with every try's note. A later tap's log line (a later try, or the row's second tap that showed
    /// the menu) opens with the counted words `TAP SENT AGAIN:`.
    @MainActor
    func pickSettingsMenuOption(_ option: String, row id: String, among options: [String], in app: XCUIApplication,
                                file: StaticString = #filePath, line: UInt = #line) {
        let row = settingsElement(id, in: app)
        XCTAssertTrue(row.appears(within: UITestWait.element), "the '\(id)' row exists",
                      file: file, line: line)
        if currentSettingsRowValue(id, among: options, in: app) == option { return }
        bringOnSettingsScreen(row, in: app, file: file, line: line)

        let tapWays = ["item.tap()", "the item's centre by coordinate", "the item's left quarter by coordinate"]
        var notes: [String] = []
        for attempt in 1...3 {
            // a. An earlier try may have left the menu open: use its item without tapping the row again.
            var item = settingsMenuItem(option, in: app, timeout: 0)
            if item == nil {
                guard waitUntilHittable(row, timeout: UITestWait.element) else {
                    XCTFail("the '\(id)' row never became tappable within \(Int(UITestWait.element)) s — it reads "
                            + "'\(settingsRowText(id, in: app))'", file: file, line: line)
                    return
                }
                row.tap()
                item = settingsMenuItem(option, in: app, timeout: 4)
                if item == nil {
                    row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
                    item = settingsMenuItem(option, in: app, timeout: UITestWait.element)
                    if item != nil { noteMenuShownBySecondTap(row: id, option: option) }
                }
            }
            guard let item else {
                notes.append("try \(attempt): the menu never showed a hittable '\(option)'; "
                             + "the row read '\(settingsRowText(id, in: app))'")
                continue
            }

            // b. Wait for the menu to settle before tapping.
            let (settled, frame) = settledFrame(of: item)

            // c. Tap — a different way on each try.
            switch attempt {
            case 1: item.tap()
            case 2: item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            default: item.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            }

            // d. Did the row take it?
            if settingsPoll(timeout: 4, { currentSettingsRowValue(id, among: options, in: app) == option }) {
                if attempt > 1 {
                    XCTContext.runActivity(named: "TAP SENT AGAIN: '\(id)' took '\(option)' on try \(attempt) of 3; "
                                           + "earlier tries: \(notes.joined(separator: " | "))") { _ in }
                }
                return
            }

            // e. It didn't: note what this try saw.
            let stillOpen = settingsMenuItem(option, in: app, timeout: 0) != nil
            notes.append("try \(attempt): tapped by \(tapWays[attempt - 1]); item frame \(frame), "
                         + "\(settled ? "settled" : "not settled within 3 s"); the row read "
                         + "'\(settingsRowText(id, in: app))'; a hittable '\(option)' "
                         + "\(stillOpen ? "is still there (the menu is open)" : "is gone")")
        }
        XCTFail("'\(id)' never read '\(option)' after three tries — it reads '\(settingsRowText(id, in: app))'. "
                + notes.joined(separator: " | "), file: file, line: line)
    }

    /// Reads `item`'s frame every 0.25 seconds until three reads in a row are equal and non-empty, for at most 3
    /// seconds. Returns whether it settled and the last frame read.
    @MainActor
    private func settledFrame(of item: XCUIElement) -> (Bool, CGRect) {
        var reads: [CGRect] = []
        let deadline = Date().addingTimeInterval(3)
        while true {
            let frame = item.exists ? item.frame : .zero
            reads.append(frame)
            if reads.count >= 3 {
                let lastThree = reads.suffix(3)
                if !frame.isEmpty, lastThree.allSatisfy({ $0 == frame }) { return (true, frame) }
            }
            if Date() >= deadline { return (false, frame) }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    /// The last hittable button labelled exactly `option` — a menu item sits above the row that opened it — waiting up
    /// to `timeout` seconds for one; nil when none appears.
    @MainActor
    private func settingsMenuItem(_ option: String, in app: XCUIApplication, timeout: TimeInterval) -> XCUIElement? {
        var found: XCUIElement?
        _ = settingsPoll(timeout: timeout) {
            found = app.buttons.matching(NSPredicate(format: "label == %@", option))
                .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.last
            return found != nil
        }
        return found
    }

    /// Opens the pushed Settings screen behind the row `id` and checks its bar `title` appears.
    ///
    /// Order: scroll first, then check. The Settings main screen is a lazy List, and a row below the fold is not in
    /// the tree XCUITest reads (`exists` is false, no frame) until the list is scrolled to it — so the row is brought
    /// on screen (`bringOnSettingsScreen`, which tolerates a row that doesn't exist yet and fails the test when it
    /// never comes on screen), and only then asserted to exist and tapped. The short wait before it is not an
    /// assertion: it only lets a row that is already on screen render.
    ///
    /// The row tap goes through `tapUntilTaken`: it is sent again only while the screen shows no change — the same
    /// navigation bars as before the tap, and the row still there to be tapped. A pushed screen, a sheet or an alert
    /// over the row ends the tapping. The reading names every bar that exists, so the helper works from any screen
    /// (Settings, Coach, …).
    @MainActor
    func openSettingsScreen(row id: String, title: String, in app: XCUIApplication,
                            file: StaticString = #filePath, line: UInt = #line) {
        let row = settingsElement(id, in: app)
        _ = row.waitForExistence(timeout: 2)
        guard bringOnSettingsScreen(row, in: app, file: file, line: line) else { return }
        XCTAssertTrue(row.exists, "the '\(id)' row exists", file: file, line: line)
        tapUntilTaken(row, limit: UITestWait.nav, message: "'\(id)' opens the screen titled '\(title)'",
                      reading: {
                          let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.exists }
                              .map { $0.identifier }.joined(separator: ", ")
                          let tappable = row.exists && row.isHittable
                          return bars + (tappable ? "; the row can be tapped" : "; the row cannot be tapped")
                      },
                      taken: { app.navigationBars[title].exists },
                      file: file, line: line)
    }

    /// From the pushed screen titled `title`, back to the Settings main screen (its bar's back button); checks the
    /// "Settings" bar returns.
    @MainActor
    func goBackToSettings(from title: String, in app: XCUIApplication,
                          file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.appears(within: UITestWait.nav), "on the '\(title)' screen", file: file, line: line)
        let named = bar.buttons["Settings"]
        let back = named.exists ? named : (bar.buttons["Back"].exists ? bar.buttons["Back"] : bar.buttons.element(boundBy: 0))
        XCTAssertTrue(back.exists, "the '\(title)' screen has a back button", file: file, line: line)
        back.tap()
        XCTAssertTrue(app.navigationBars["Settings"].appears(within: UITestWait.nav),
                      "back on the Settings main screen", file: file, line: line)
    }

    /// Walks a list top to bottom: for each identifier in turn, brings the element on screen with small steps (the
    /// shared `nudge`), checks it exists and that the previous one still exists and sits above it. `afterEachStep`
    /// runs after every scroll step; `onReach` runs once each element is on screen. Fails the test when an element
    /// never appears.
    @MainActor
    func walkSettingsList(_ ids: [String], in app: XCUIApplication, maxStepsPerElement: Int = 12,
                          afterEachStep: () -> Void = {},
                          onReach: (String, XCUIElement) -> Void = { _, _ in },
                          file: StaticString = #filePath, line: UInt = #line) {
        var previous: (id: String, element: XCUIElement)?
        // Not an assertion: lets a list that is still arriving after a push render before the first scroll. A missing
        // element still fails the walk below.
        if !ids.isEmpty { _ = settingsElement(ids[0], in: app).waitForExistence(timeout: UITestWait.element) }
        for id in ids {
            let element = settingsElement(id, in: app)
            var steps = 0
            while !isOnSettingsScreen(element, in: app) && steps < maxStepsPerElement {
                nudge(app, down: false)
                steps += 1
                afterEachStep()
            }
            guard isOnSettingsScreen(element, in: app) else {
                XCTFail("'\(id)' never came on screen after \(steps) steps — missing, or out of order: "
                        + settingsScreenFacts(element, in: app), file: file, line: line)
                return
            }
            if let previous {
                XCTAssertTrue(previous.element.exists, "'\(previous.id)' is still there when '\(id)' comes on screen",
                              file: file, line: line)
                XCTAssertLessThan(previous.element.frame.minY, element.frame.minY,
                                  "'\(previous.id)' sits above '\(id)'", file: file, line: line)
            }
            onReach(id, element)
            previous = (id, element)
        }
    }

    // MARK: - Settings: switches and menus (2026-11-21)
    //
    // No FitLog UI test flipped a switch before the Automatic Backup switch, and which way of tapping one works on the
    // pinned simulator is NOT measured — so `setSettingsSwitch` tries three different ways and confirms the result.

    /// The switch carrying `id` (an element of type switch); it may not exist.
    @MainActor
    func settingsSwitch(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.switches.matching(identifier: id).firstMatch
    }

    /// The switch's state without asserting anything: true for the value "1", false for "0"; nil when there is no such
    /// switch or its value is anything else.
    @MainActor
    private func settingsSwitchState(_ id: String, in app: XCUIApplication) -> Bool? {
        let toggle = settingsSwitch(id, in: app)
        guard toggle.exists else { return nil }
        switch toggle.value as? String {
        case "1": return true
        case "0": return false
        default:  return nil
        }
    }

    /// What the switch reads, as words, for a failure message.
    @MainActor
    private func settingsSwitchReading(_ id: String, in app: XCUIApplication) -> String {
        let toggle = settingsSwitch(id, in: app)
        guard toggle.exists else { return "no such switch" }
        return "value '\(toggle.value.map { "\($0)" } ?? "nil")'"
    }

    /// Reads the switch carrying `id`: its value "1" is on (true), "0" is off (false). Fails the test — and returns nil —
    /// when there is no such switch or its value is another.
    @MainActor
    @discardableResult
    func readSettingsSwitch(_ id: String, in app: XCUIApplication,
                            file: StaticString = #filePath, line: UInt = #line) -> Bool? {
        guard settingsSwitch(id, in: app).exists else {
            XCTFail("there is no switch '\(id)'", file: file, line: line)
            return nil
        }
        guard let state = settingsSwitchState(id, in: app) else {
            XCTFail("the switch '\(id)' should read \"1\" or \"0\" — it reads \(settingsSwitchReading(id, in: app))",
                    file: file, line: line)
            return nil
        }
        return state
    }

    /// One try at flipping the switch `id`, in the way numbered `way` (1, 2 or 3); returns a note of what was done.
    /// 1: the switch nested inside the element when there is one, else the element. 2: the element's right edge by
    /// coordinate (dx 0.9, dy 0.5). 3: the element itself. A tap that needs a hittable element falls back to the
    /// element's centre by coordinate when it is not hittable, so a try is always made.
    @MainActor
    private func tapSettingsSwitch(_ id: String, way: Int, in app: XCUIApplication) -> String {
        let element = settingsElement(id, in: app)
        guard element.exists else { return "the element does not exist" }
        func tap(_ target: XCUIElement, _ name: String) -> String {
            if target.isHittable {
                target.tap()
                return "\(name).tap()"
            }
            target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            return "\(name)'s centre by coordinate (it was not hittable)"
        }
        switch way {
        case 1:
            let nested = element.switches.firstMatch
            return nested.exists ? tap(nested, "the switch inside the element") : tap(element, "the element")
        case 2:
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            return "the element's right edge by coordinate"
        default:
            return tap(element, "the element")
        }
    }

    /// Sets the switch `id` to `wanted`. Brings it on screen; if it already reads the wanted value, does nothing.
    /// Otherwise up to three tries, each a different way (`tapSettingsSwitch`), and after each polls up to 4 seconds for
    /// the wanted value; the value is re-read before the next try, so a slow first tap is never followed by a second
    /// flip. Fails the test, with every try's note, when the value never arrives. A later try's log line opens with the
    /// counted words `TAP SENT AGAIN:`.
    @MainActor
    func setSettingsSwitch(_ id: String, on wanted: Bool, in app: XCUIApplication,
                           file: StaticString = #filePath, line: UInt = #line) {
        let element = settingsElement(id, in: app)
        XCTAssertTrue(element.appears(within: UITestWait.element), "the '\(id)' switch exists",
                      file: file, line: line)
        guard bringOnSettingsScreen(element, in: app, file: file, line: line) else { return }
        var notes: [String] = []
        for attempt in 1...3 {
            if settingsSwitchState(id, in: app) == wanted {
                if attempt > 1 {
                    XCTContext.runActivity(named: "'\(id)' took \(wanted ? "on" : "off") by try \(attempt - 1) of 3 "
                                           + "(slowly); tries: \(notes.joined(separator: " | "))") { _ in }
                }
                return
            }
            let way = tapSettingsSwitch(id, way: attempt, in: app)
            if settingsPoll(timeout: 4, { settingsSwitchState(id, in: app) == wanted }) {
                if attempt > 1 {
                    XCTContext.runActivity(named: "TAP SENT AGAIN: '\(id)' took \(wanted ? "on" : "off") on try "
                                           + "\(attempt) of 3 "
                                           + "(\(way)); earlier tries: \(notes.joined(separator: " | "))") { _ in }
                }
                return
            }
            notes.append("try \(attempt): \(way); the switch then read \(settingsSwitchReading(id, in: app))")
        }
        XCTFail("the '\(id)' switch never read \(wanted ? "on" : "off") after three tries. "
                + notes.joined(separator: " | "), file: file, line: line)
    }

    /// Tries to flip the switch `id` the same three ways as `setSettingsSwitch`, about a second apart, and asserts
    /// nothing — for a switch that must NOT change (signed out): the test reads the value afterwards.
    @MainActor
    func attemptSettingsSwitchFlip(_ id: String, in app: XCUIApplication) {
        for way in 1...3 {
            _ = tapSettingsSwitch(id, way: way, in: app)
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Opens the inline menu of the row `id` and waits until `option` is a hittable button in it. A menu that is already
    /// open is left as it is. Taps the row; if no item shows, taps its right edge by coordinate. Fails the test when
    /// the menu never shows `option`. Before tapping the row it waits until the row can be tapped (the look-first waits
    /// no longer give the sheet a one-second pause before the tap), and fails the test when it never can. A menu shown
    /// only by the second tap writes a log line opening with the counted words `TAP SENT AGAIN:`.
    @MainActor
    func openSettingsMenu(row id: String, showing option: String, in app: XCUIApplication,
                          file: StaticString = #filePath, line: UInt = #line) {
        let row = settingsElement(id, in: app)
        XCTAssertTrue(row.appears(within: UITestWait.element), "the '\(id)' row exists",
                      file: file, line: line)
        guard bringOnSettingsScreen(row, in: app, file: file, line: line) else { return }
        if settingsMenuItem(option, in: app, timeout: 0) != nil { return }
        guard waitUntilHittable(row, timeout: UITestWait.element) else {
            XCTFail("the '\(id)' row never became tappable within \(Int(UITestWait.element)) s — it reads "
                    + "'\(settingsRowText(id, in: app))'", file: file, line: line)
            return
        }
        row.tap()
        if settingsMenuItem(option, in: app, timeout: 4) != nil { return }
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        if settingsMenuItem(option, in: app, timeout: UITestWait.element) != nil {
            noteMenuShownBySecondTap(row: id, option: option)
            return
        }
        XCTFail("the menu of '\(id)' never showed a hittable '\(option)' — the row reads "
                + "'\(settingsRowText(id, in: app))'", file: file, line: line)
    }

    /// Writes the test's log line for a menu of the row `id` that showed `option` only after the row's second tap
    /// (its right edge) — `pickSettingsMenuOption` and `openSettingsMenu`. It opens with the counted words
    /// `TAP SENT AGAIN:`.
    @MainActor
    private func noteMenuShownBySecondTap(row id: String, option: String) {
        XCTContext.runActivity(named: "TAP SENT AGAIN: the menu of '\(id)' showed '\(option)' after a second tap of "
                               + "the row (its right edge); the first tap showed no item within 4 s") { _ in }
    }

    // MARK: - A tap the app did not take: sent again (2026-11-30)

    /// The most taps `tapUntilTaken` sends in one call.
    private static let tapUntilTakenTries = 3
    /// The seconds of no change on the screen after which `tapUntilTaken` sends its next tap.
    private static let tapUntilTakenNoChangeSeconds: TimeInterval = 2

    /// The shared "sent again" taps (2026-11-30): `tapUntilTaken`, and `tapChoice` for a choice among several buttons.
    ///
    /// **WHY — the app sometimes does not complete a tap.** In a whole-suite run the app does not complete one tap in
    /// about one run of five. The cause is not known (measured by the Workshop, 2026-11-30: `FinishWorkoutChipsUITests`
    /// failed five times in about 28 runs, one caught on a screen recording; a Settings row lost its tap in the same
    /// run).
    ///
    /// So the helper taps `element`, then reads the screen: `reading` returns, as text, what the screen shows of the
    /// thing the tap should change (read once before the first tap), and `taken` says whether the wanted effect is
    /// there. `limit` is the whole time allowed, counted from the moment the first tap returns. Three outcomes:
    /// 1. **Taken** — the wanted effect is there: it returns `true`. A choice already selected before the tap is tapped
    ///    once and found taken at the first reading.
    /// 2. **No change** — the screen still reads what it read before the tap: the tap is sent again, up to 3 tries
    ///    inside the caller's limit, a new tap after 2 s of no change (the last try reads for the rest of the limit).
    ///    When no try is taken, the test fails with "TAP NOT TAKEN" and every try's note.
    /// 3. **Taken, other answer** — the screen changed, but not to the wanted effect: no second tap is sent, and the
    ///    test fails with "TAP TAKEN, OTHER ANSWER" unless the wanted effect arrives within the limit.
    /// A tap taken on a later try is written in the test's log as ONE line per call, opening with the fixed words
    /// `TAP SENT AGAIN:`. Those words are counted, so they are never changed and never written for anything else.
    ///
    /// The rule for a new test: a tap whose effect is checked at once uses this helper ONLY when a second tap cannot do
    /// harm — a choice among several, or a row that opens a screen while the helper's reading shows the first screen
    /// unchanged. A tap that acts each time it lands (Log Set, Delete, Update, Save, a switch, a weekday chip, a thumb)
    /// never uses it: a first tap that was only slow, sent again, would act twice.
    @MainActor
    @discardableResult
    func tapUntilTaken(_ element: XCUIElement, limit: TimeInterval, message: String, reading: () -> String,
                       taken: () -> Bool, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let before = reading()
        var notes: [String] = []
        var deadline = Date.distantFuture
        var isTaken = false
        var current = before
        for attempt in 1...Self.tapUntilTakenTries {
            element.tap()
            if attempt == 1 { deadline = Date().addingTimeInterval(limit) }
            let rest = max(deadline.timeIntervalSinceNow, 0)
            let window = attempt < Self.tapUntilTakenTries ? min(Self.tapUntilTakenNoChangeSeconds, rest) : rest
            _ = settingsPoll(timeout: window) {
                isTaken = taken()
                current = reading()
                return isTaken || current != before
            }
            if !isTaken && current != before {
                // Taken, other answer: no further tap in this call — read on for the rest of the limit.
                _ = settingsPoll(timeout: max(deadline.timeIntervalSinceNow, 0)) {
                    isTaken = taken()
                    current = reading()
                    return isTaken
                }
                guard isTaken else {
                    XCTFail("\(message) — TAP TAKEN, OTHER ANSWER: after try \(attempt) the screen read '\(current)' "
                            + "(before the tap: '\(before)')", file: file, line: line)
                    return false
                }
            }
            if isTaken {
                if attempt > 1 {
                    XCTContext.runActivity(named: "TAP SENT AGAIN: \(message) — taken on try \(attempt) of "
                                           + "\(Self.tapUntilTakenTries); \(notes.joined(separator: "; "))") { _ in }
                }
                return true
            }
            notes.append("try \(attempt): no change after \(Int(window.rounded())) s, the screen read '\(current)'")
            if Date() >= deadline { break }
        }
        XCTFail("\(message) — TAP NOT TAKEN: \(notes.count) tries, no change on the screen; "
                + notes.joined(separator: "; "), file: file, line: line)
        return false
    }

    /// Taps the button `name`, one of the buttons `choices` of which one at a time is selected, through
    /// `tapUntilTaken`: taken when `name` is selected; the reading is the selected names in the order of `choices`,
    /// joined by ", " ("none" when none is).
    @MainActor
    @discardableResult
    func tapChoice(_ name: String, among choices: [String], in app: XCUIApplication, limit: TimeInterval,
                   message: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        tapUntilTaken(app.buttons[name], limit: limit, message: message,
                      reading: {
                          let selected = choices.filter { app.buttons[$0].isSelected }
                          return selected.isEmpty ? "none" : selected.joined(separator: ", ")
                      },
                      taken: { app.buttons[name].isSelected },
                      file: file, line: line)
    }
}
