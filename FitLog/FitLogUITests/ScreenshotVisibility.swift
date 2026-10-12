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
}
