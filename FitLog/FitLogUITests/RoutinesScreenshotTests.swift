import XCTest

/// Screenshot driver for the Routines screens (schema v8, Phase 2b) — list + detail, the
/// start-from-routine FAB menu, and (2026-10-01) the RoutineNameSheet duplicate-name + rename states. Uses the `-uitestSeedRoutines` seed (Pull Day: three pull-up grips
/// + a dip; Push Day) + `-uitestDark`. Shot names match `screenshots/routines/routines-NN-*.png`.
/// v14 (routines linked to weekdays): `-uitestRoutineWeekdays` gives Push Day Monday and Thursday (the list row and the
/// Days section); `-uitestRoutineOnToday` puts Pull Day on the launch date's weekday (Today's shortcut, home-07). Each
/// test launches with only the flags it needs, so a test without them never sees Today offer a routine.
/// RT15 (2026-11-09): `-uitestSeedRoutineDue`, on its own, gives two routines on the launch date's weekday, one due —
/// Today's single offer and the + menu's "Due today" (routines-07).
final class RoutinesScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-uitestSeedRoutines", "-uitestDark"] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 10))
    }

    /// Settings → Routines list, then a routine's detail (shows distinct variation labels + bare dip).
    /// Waits are load-tolerant (10s nav-bar / 8s row): the Xcode-27 runner is ~2x slower under the full
    /// suite, so the former 4s waits timed out mid-navigation and cascaded to row-not-found / tap failures
    /// (2026-09-18 gate flake). The elements are present; only the waits were too tight.
    @MainActor func testRoutinesListAndDetail() throws {
        launch(["-uitestRoutineWeekdays"])
        openRoutines()
        XCTAssertTrue(app.navigationBars["Routines"].waitForExistence(timeout: 10))
        shot("routines-01-list")

        let pull = elementContaining("Pull Day")
        XCTAssertTrue(pull.waitForExistence(timeout: 8), "Pull Day routine row not found")
        pull.tap()
        XCTAssertTrue(app.navigationBars["Pull Day"].waitForExistence(timeout: 10))
        shot("routines-02-detail")
    }

    /// The Today FAB is a menu when a startable routine exists ("Empty Workout" + per-routine items).
    @MainActor func testStartFromRoutineMenu() throws {
        launch()
        let fab = app.buttons["Start Workout"]
        XCTAssertTrue(fab.waitForExistence(timeout: UITestWait.element))
        fab.tap()
        // The menu content ("Empty Workout" / the routine names) appears as an overlay.
        _ = elementContaining("Empty Workout").waitForExistence(timeout: UITestWait.element)
        shot("routines-03-start-menu")
    }

    // MARK: - Unique routine names (LOCKED #13, 2026-10-01) — the RoutineNameSheet wiring

    /// The DUPLICATE-NAME state on the create sheet. The seed has "Push Day"; typing "push day" (a case variant) must
    /// show the inline "already exists" footer AND disable Create — the SwiftUI wiring the unit tests cannot see
    /// (they pin `RoutineNameRule.decision`, not that the sheet renders it). Every state is ASSERTED before the
    /// capture, so a missing message or an enabled Create fails the test rather than producing a misleading shot.
    @MainActor func testNewRoutine_duplicateName_showsInlineMessage_andDisablesCreate() throws {
        launch()
        openRoutines()
        XCTAssertTrue(app.navigationBars["Routines"].waitForExistence(timeout: UITestWait.nav))
        let plus = app.buttons["New Routine"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: UITestWait.element), "the New Routine (+) button")
        plus.tap()

        let field = app.textFields["routineNameField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.nav), "the New Routine sheet's name field")
        field.tap()
        field.typeText("push day")

        let message = app.staticTexts["routineNameTakenMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: UITestWait.element), "the inline duplicate-name message appears")
        XCTAssertEqual(message.label, "A routine called “Push Day” already exists.", "names the EXISTING routine")
        XCTAssertTrue(isFullyVisible(message, in: app), "the message is on screen, not clipped or hidden")
        // KEYBOARD CLEARANCE — local to this test (the shared isFullyVisible does not subtract the keyboard). The
        // message's bottom edge must sit at or above the keyboard's top edge, so any overlap fails. If no software
        // keyboard is on screen (e.g. a hardware keyboard is connected to the simulator), the check CANNOT run — that
        // is reported as a failure, never skipped silently, because a green result would then prove nothing.
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: UITestWait.element), !keyboard.frame.isEmpty {
            XCTAssertLessThanOrEqual(message.frame.maxY, keyboard.frame.minY,
                                     "the duplicate-name message is above the keyboard, not covered by it "
                                     + "(message maxY \(message.frame.maxY), keyboard minY \(keyboard.frame.minY))")
        } else {
            XCTFail("keyboard-clearance check could not run: no software keyboard on screen (hardware keyboard "
                    + "connected?) — the message's keyboard clearance is UNVERIFIED")
        }
        let create = app.navigationBars["New Routine"].buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: UITestWait.element), "the sheet's Create button")
        XCTAssertFalse(create.isEnabled, "Create is DISABLED for a taken name")
        shot("routines-04-duplicate-name")
    }

    /// The RENAME sheet opens pre-filled with the routine's current name, and Save is enabled (a routine's own name is
    /// not a conflict). Asserted before the capture.
    @MainActor func testRenameRoutine_sheetOpensPrefilledWithCurrentName() throws {
        launch()
        openRoutines()
        XCTAssertTrue(app.navigationBars["Routines"].waitForExistence(timeout: UITestWait.nav))
        let push = elementContaining("Push Day")
        XCTAssertTrue(push.waitForExistence(timeout: UITestWait.element), "Push Day routine row not found")
        push.tap()
        let detailBar = app.navigationBars["Push Day"]
        XCTAssertTrue(detailBar.waitForExistence(timeout: UITestWait.nav), "the Push Day detail screen")

        // The toolbar "…" menu, found by its fixed test identifier (RoutineDetailView) — never by guessing its label.
        let more = detailBar.buttons["routineMoreMenu"]
        XCTAssertTrue(more.waitForExistence(timeout: UITestWait.element), "the detail screen's … menu (routineMoreMenu)")
        more.tap()
        let rename = app.buttons["Rename Routine"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: UITestWait.element), "the Rename Routine menu item")
        rename.tap()

        let field = app.textFields["routineNameField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.nav), "the Rename Routine sheet's name field")
        XCTAssertTrue(app.navigationBars["Rename Routine"].waitForExistence(timeout: UITestWait.element), "titled Rename Routine")
        XCTAssertEqual(field.value as? String, "Push Day", "pre-filled with the routine's CURRENT name")
        XCTAssertFalse(app.staticTexts["routineNameTakenMessage"].exists, "its own name is not a duplicate — no message")
        let save = app.navigationBars["Rename Routine"].buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: UITestWait.element), "the sheet's Save button")
        XCTAssertTrue(save.isEnabled, "Save is enabled for the routine's own (unchanged) name")
        shot("routines-05-rename-sheet")
    }

    // MARK: - Routines linked to weekdays (v14)

    /// The routine's "Days" section, at the top of its screen: Push Day's seeded Monday and Thursday are selected
    /// (routines-06). Toggling Tuesday on and Monday off, leaving the screen and opening it again keeps the new days,
    /// and the list row shows them.
    @MainActor func testRoutineDays_toggledDaysSurviveLeavingAndReopening() throws {
        launch(["-uitestRoutineWeekdays"])
        openRoutines()
        XCTAssertTrue(app.navigationBars["Routines"].waitForExistence(timeout: UITestWait.nav))
        let push = elementContaining("Push Day")
        XCTAssertTrue(push.waitForExistence(timeout: UITestWait.element), "Push Day routine row not found")
        push.tap()
        XCTAssertTrue(app.navigationBars["Push Day"].waitForExistence(timeout: UITestWait.nav), "the Push Day screen")

        let monday = app.buttons["routineDay-2"], tuesday = app.buttons["routineDay-3"]
        let thursday = app.buttons["routineDay-5"]
        XCTAssertTrue(monday.waitForExistence(timeout: UITestWait.element), "the Days section's Monday")
        for weekday in 1...7 {
            XCTAssertTrue(app.buttons["routineDay-\(weekday)"].exists, "all seven days are shown (\(weekday))")
        }
        XCTAssertTrue(monday.isSelected, "seeded Monday is selected")
        XCTAssertTrue(thursday.isSelected, "seeded Thursday is selected")
        XCTAssertFalse(tuesday.isSelected, "Tuesday is not")
        shot("routines-06-days")

        tuesday.tap()
        monday.tap()
        XCTAssertTrue(waitUntil { tuesday.isSelected && !monday.isSelected }, "the taps toggle the days")

        let back = app.navigationBars["Push Day"].buttons["Routines"]
        XCTAssertTrue(back.waitForExistence(timeout: UITestWait.element), "the back button to the list")
        back.tap()
        XCTAssertTrue(app.navigationBars["Routines"].waitForExistence(timeout: UITestWait.nav))
        XCTAssertTrue(elementContaining("Tue, Thu · 2 exercises").waitForExistence(timeout: UITestWait.element),
                      "the list row shows the new days")

        elementContaining("Push Day").tap()
        XCTAssertTrue(app.navigationBars["Push Day"].waitForExistence(timeout: UITestWait.nav), "reopened")
        XCTAssertTrue(tuesday.waitForExistence(timeout: UITestWait.element))
        XCTAssertTrue(tuesday.isSelected, "Tuesday survived leaving and reopening")
        XCTAssertTrue(thursday.isSelected, "Thursday survived")
        XCTAssertFalse(monday.isSelected, "Monday stayed off")
    }

    /// Today's shortcut: Pull Day is on the launch date's weekday, so Today offers it just below the Readiness card
    /// (home-07); its Start opens the logger on the routine's FIRST entry — the cue names the second.
    @MainActor func testTodayShortcut_startOpensTheLoggerOnTheRoutinesFirstEntry() throws {
        launch(["-uitestRoutineOnToday"])
        let title = app.staticTexts["Today · Pull Day"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "Today offers today's routine")
        XCTAssertTrue(app.staticTexts["4 exercises"].exists, "with its exercise count")
        XCTAssertFalse(elementContaining("Today · Push Day").exists, "a routine without today's weekday isn't offered")
        XCTAssertTrue(app.buttons["Start Workout"].exists, "the + menu is still there")
        let start = app.buttons["Start the Pull Day routine"]
        XCTAssertTrue(start.waitForExistence(timeout: UITestWait.element), "the Start button, by its VoiceOver label")
        shot("home-07-routine-today-dark")

        start.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: UITestWait.nav), "the logger opened")
        XCTAssertTrue(elementContaining("Next in routine: Pull-up · Standard · Overhand")
                        .waitForExistence(timeout: UITestWait.element),
                      "the logger is on the routine's first entry — its cue names the second")
    }

    /// The due routine (RT15), over `-uitestSeedRoutineDue` alone: Barbell Day (first in order, done 2 days ago) and
    /// Dumbbell Day (second, done 9 days ago) are both on the launch date's weekday. Today offers only Dumbbell Day;
    /// the + menu lists it first, subtitled "Due today" — and since iOS lists a menu that opens upward from the bottom,
    /// first is the LOWEST routine on screen, just above "Empty Workout" (operator decision 2026-11-09; routines-07).
    @MainActor func testRoutineDue_todayOffersOnlyTheDueOne_andTheMenuListsItFirst() throws {
        app.launchArguments = ["-uitestSeedRoutineDue", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Today · Dumbbell Day"].waitForExistence(timeout: UITestWait.element),
                      "Today offers the due routine")
        XCTAssertFalse(elementContaining("Today · Barbell Day").exists, "and only the due one")

        let fab = app.buttons["Start Workout"]
        XCTAssertTrue(fab.waitForExistence(timeout: UITestWait.element))
        fab.tap()
        let dumbbell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Dumbbell Day")).firstMatch
        let barbell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Barbell Day")).firstMatch
        let empty = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Empty Workout")).firstMatch
        XCTAssertTrue(dumbbell.waitForExistence(timeout: UITestWait.element), "the menu's Dumbbell Day item")
        XCTAssertTrue(barbell.exists, "the menu's Barbell Day item")
        XCTAssertTrue(empty.exists, "the menu's Empty Workout item")
        // iOS doesn't expose a menu item's subtitle to accessibility (neither label nor value), so the subtitle is
        // checked by its second line — the due item is taller than the other; VoiceOver is checked on the phone.
        XCTAssertGreaterThan(dumbbell.frame.height, barbell.frame.height,
                             "the due routine carries the Due today subtitle (a second line)")
        XCTAssertGreaterThan(dumbbell.frame.minY, barbell.frame.minY,
                             "the due routine is listed first — the lowest routine on an upward menu")
        XCTAssertLessThan(dumbbell.frame.minY, empty.frame.minY, "still above Empty Workout")
        shot("routines-07-start-menu-due-today-dark")
    }

    /// Polls `condition` until it holds or the element wait runs out.
    @MainActor private func waitUntil(_ condition: @escaping () -> Bool) -> Bool {
        let predicate = NSPredicate { _, _ in condition() }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: UITestWait.element) == .completed
    }

    // MARK: - Helpers

    /// Open the gear → scroll the "Manage Routines" card into view (robust, no fixed swipe count)
    /// → tap it to push RoutinesView.
    @MainActor private func openRoutines() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: 8) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: 8)
        let manage = elementContaining("Manage Routines")
        scrollUntilHittable(manage, in: app)   // shared hardened tap-scroll (2026-09-18)
        manage.tap()
    }

    /// First element whose accessibility label contains `text` (robust to merged NavigationLink labels).
    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
