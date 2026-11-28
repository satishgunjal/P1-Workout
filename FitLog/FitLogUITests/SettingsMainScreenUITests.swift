import XCTest

/// The Settings main screen (docs/features/settings-export.md, "The Settings screen"): its groups and rows in order,
/// with none of the old cards; the version line; the Units and Appearance menus writing their settings; the Body Weight
/// screen; Developer Tools holding the four developer tools, none of them left on the main screen; and the Backup and
/// Restore row's value after a failed backup and the next one, and during the tick. Not a screenshot test.
final class SettingsMainScreenUITests: XCTestCase {

    /// The main screen's order, top to bottom: each group's header, then its rows; the version line last.
    private let mainScreenOrder = [
        "settingsHeaderGeneral", "settingsUnitsRow", "settingsAppearanceRow", "barWeightField",
        "settingsHeaderWorkouts", "settingsRoutinesRow", "settingsCustomExercisesRow", "settingsBodyWeightRow",
        "settingsHeaderCoach", "settingsCoachRow",
        "settingsHeaderHealthAndPrivacy", "settingsAppleHealthRow", "settingsAppLockToggle",
        "settingsHeaderData", "settingsBackupRow",
        "settingsHeaderDeveloper", "settingsDeveloperToolsRow",
        "settingsVersionLine"
    ]

    /// Each header's words.
    private let headerWords = [
        "settingsHeaderGeneral": "General", "settingsHeaderWorkouts": "Workouts", "settingsHeaderCoach": "Coach",
        "settingsHeaderHealthAndPrivacy": "Health and Privacy", "settingsHeaderData": "Data",
        "settingsHeaderDeveloper": "Developer"
    ]

    /// The old cards' headers and labels, none of which may be on the main screen.
    private let oldTexts = [
        "Display", "Profile", "Security", "Exercises", "On This Device", "iCloud", "Coach Usage", "Coach Memory",
        "Coach Conversation", "Coach Data", "Agent API Key · Debug", "Coach Spend · Debug", "Golden Set · Debug",
        "Coach Feedback · Debug", "Weight Unit", "Manage Routines"
    ]

    /// Controls that live on pushed screens now, never on the main screen.
    private let pushedIdentifiers = ["bodyWeightField", "coachUsageHeadline", "deleteAllCoachDataButton", "agentKeyField"]

    private let units = ["lbs", "kg"]
    private let appearances = ["System", "Light", "Dark"]
    private let healthValues = ["Connected", "Not Connected", "Off", "Unavailable", "Reading\u{2026}"]
    private let generalFootnote = "Bar Weight is shown in the logger's reminder to log the total, including the bar."
    private let appLockFootnote = "App Lock requires Face ID or your passcode to open FitLog."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - 1. The groups and rows in order, no old cards, the version line

    @MainActor
    func testMainScreen_groupsAndRowsInOrder_noOldCards_andTheVersionLine() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean"]
        app.launch()
        openSettingsFromToday(app)
        XCTAssertTrue(app.navigationBars["Settings"].exists, "the bar 'Settings'")
        XCTAssertTrue(app.buttons["Done"].exists, "the 'Done' button")
        assertNoOldCards(in: app)

        var unitsValue: String?
        walkSettingsList(mainScreenOrder, in: app, afterEachStep: { assertNoOldCards(in: app) }, onReach: { id, element in
            if let words = headerWords[id] {
                XCTAssertEqual(element.label.lowercased(), words.lowercased(), "the header '\(words)'")
            }
            let text = settingsRowText(id, in: app)
            switch id {
            case "settingsUnitsRow":
                XCTAssertTrue(text.contains("Units"), "the Units row — got '\(text)'")
                unitsValue = settingsRowValue(id, among: units, in: app)
            case "settingsAppearanceRow":
                XCTAssertTrue(text.contains("Appearance"), "the Appearance row — got '\(text)'")
                settingsRowValue(id, among: appearances, in: app)
            case "barWeightField":
                XCTAssertTrue(app.staticTexts["Bar Weight"].exists, "the 'Bar Weight' name")
                XCTAssertEqual(settingsElement("barWeightUnit", in: app).label, unitsValue,
                               "the Bar Weight unit is the Units row's value")
            case "settingsHeaderWorkouts":
                XCTAssertTrue(exactText(generalFootnote, in: app).exists, "the General footnote, exactly")
            case "settingsRoutinesRow":
                XCTAssertTrue(text.contains("Routines") && text.contains("None"), "Routines · None — got '\(text)'")
            case "settingsCustomExercisesRow":
                XCTAssertTrue(text.contains("Custom Exercises") && text.contains("None"),
                              "Custom Exercises · None — got '\(text)'")
            case "settingsBodyWeightRow":
                XCTAssertTrue(text.contains("Body Weight") && text.contains("None"), "Body Weight · None — got '\(text)'")
            case "settingsCoachRow":
                XCTAssertTrue(text.contains("Coach"), "the Coach row — got '\(text)'")
                let spend = text.range(of: #"\$\d+(\.\d\d)? of \$\d+(\.\d\d)?"#, options: .regularExpression) != nil
                XCTAssertTrue(text.contains("Paused") || text.contains("Limit reached") || spend,
                              "the Coach row shows the spend, Paused or Limit reached — got '\(text)'")
            case "settingsAppleHealthRow":
                XCTAssertTrue(text.contains("Apple Health"), "the Apple Health row — got '\(text)'")
                settingsRowValue(id, among: healthValues, in: app)
            case "settingsAppLockToggle":
                XCTAssertTrue(element.label.contains("App Lock"), "the App Lock switch — got '\(element.label)'")
            case "settingsHeaderData":
                XCTAssertTrue(exactText(appLockFootnote, in: app).exists, "the App Lock footnote line, exactly")
            case "settingsBackupRow":
                XCTAssertTrue(text.contains("Backup and Restore"), "the Backup and Restore row — got '\(text)'")
                // The row has no value: with every "Backup and Restore" removed, nothing but spaces and commas is left.
                let rest = text.replacingOccurrences(of: "Backup and Restore", with: "")
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
                XCTAssertEqual(rest, "", "the Backup and Restore row has no value — got '\(text)'")
            case "settingsDeveloperToolsRow":
                XCTAssertTrue(text.contains("Developer Tools"), "the Developer Tools row — got '\(text)'")
            case "settingsVersionLine":
                XCTAssertNotNil(element.label.range(of: #"^FitLog \S+ \(\S+\)$"#, options: .regularExpression),
                                "the version line 'FitLog {version} ({build})' — got '\(element.label)'")
            default:
                break
            }
        })

        // The very bottom: step until the version line stops moving, then check once more.
        let versionLine = settingsElement("settingsVersionLine", in: app)
        var lastY = versionLine.frame.minY
        for _ in 0..<8 {
            nudge(app, down: false)
            let y = versionLine.frame.minY
            if y == lastY { break }
            lastY = y
        }
        assertNoOldCards(in: app)
    }

    // MARK: - 2. The Units and Appearance menus write their settings

    @MainActor
    func testUnitsAndAppearanceMenus_writeTheirSettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean"]
        app.launch()
        openSettingsFromToday(app)
        let unit = settingsRowValue("settingsUnitsRow", among: units, in: app) ?? "lbs"
        let appearance = settingsRowValue("settingsAppearanceRow", among: appearances, in: app) ?? "System"
        addTeardownBlock { @MainActor [self] in
            let restore = XCUIApplication()
            restore.launchArguments = ["-uitestClean"]
            restore.launch()
            openSettingsFromToday(restore)
            pickSettingsMenuOption(unit, row: "settingsUnitsRow", among: units, in: restore)
            pickSettingsMenuOption(appearance, row: "settingsAppearanceRow", among: appearances, in: restore)
            restore.buttons["Done"].tap()
        }

        if unit == "kg" {
            pickSettingsMenuOption("lbs", row: "settingsUnitsRow", among: units, in: app)
            XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "lbs", "Units reads lbs first")
        }
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "lbs", "Units reads lbs")
        pickSettingsMenuOption("kg", row: "settingsUnitsRow", among: units, in: app)
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "kg", "picking kg: Units reads kg")
        XCTAssertEqual(settingsElement("barWeightUnit", in: app).label, "kg", "and the Bar Weight unit reads kg")

        if appearance == "Dark" {
            pickSettingsMenuOption("System", row: "settingsAppearanceRow", among: appearances, in: app)
        }
        pickSettingsMenuOption("Dark", row: "settingsAppearanceRow", among: appearances, in: app)
        XCTAssertEqual(settingsRowValue("settingsAppearanceRow", among: appearances, in: app), "Dark",
                       "picking Dark: Appearance reads Dark")

        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: UITestWait.nav), "Settings closed")
        openSettingsFromToday(app)
        XCTAssertEqual(settingsRowValue("settingsUnitsRow", among: units, in: app), "kg", "Units is still kg")
        XCTAssertEqual(settingsElement("barWeightUnit", in: app).label, "kg", "the Bar Weight unit is still kg")
        XCTAssertEqual(settingsRowValue("settingsAppearanceRow", among: appearances, in: app), "Dark",
                       "Appearance is still Dark")
    }

    // MARK: - 3. The Body Weight screen

    @MainActor
    func testBodyWeightScreen_logUpdatesTheFootnote_andTheScreenStaysOpen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean"]
        app.launch()
        openSettingsFromToday(app)
        let unit = settingsRowValue("settingsUnitsRow", among: units, in: app) ?? "lbs"
        let rowBefore = settingsRowText("settingsBodyWeightRow", in: app)
        XCTAssertTrue(rowBefore.contains("Body Weight") && rowBefore.contains("None"),
                      "the Body Weight row reads None — got '\(rowBefore)'")
        openSettingsScreen(row: "settingsBodyWeightRow", title: "Body Weight", in: app)

        let field = app.textFields["bodyWeightField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the field 'bodyWeightField'")
        let log = app.buttons["Log"]
        XCTAssertTrue(log.exists, "the Log button")
        XCTAssertFalse(log.isEnabled, "Log is disabled while nothing is typed")
        XCTAssertTrue(app.staticTexts["No weight logged yet"].exists, "'No weight logged yet', exactly")
        XCTAssertTrue(app.staticTexts["Each weigh-in is added to your history."].exists,
                      "'Each weigh-in is added to your history.', exactly")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Last logged:")).firstMatch.exists,
                       "nothing is logged yet")

        field.tap()
        field.typeText("80")
        XCTAssertTrue(log.isEnabled, "Log is enabled for 80")
        log.tap()

        XCTAssertFalse(app.navigationBars["Settings"].waitForExistence(timeout: 3),
                       "the main screen did not come back — the Body Weight screen stays open")
        let logged = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Last logged: 80 \(unit) · "))
            .firstMatch
        XCTAssertTrue(logged.waitForExistence(timeout: UITestWait.element), "the footnote reads 'Last logged: 80 \(unit) · …'")
        XCTAssertTrue(app.staticTexts["No weight logged yet"].waitForNonExistence(timeout: UITestWait.element),
                      "'No weight logged yet' is gone")
        XCTAssertTrue(app.staticTexts["Each weigh-in is added to your history."].exists, "the second line stays")
        XCTAssertTrue(app.navigationBars["Body Weight"].exists, "the bar 'Body Weight' is still there")
        let after = (field.value as? String) ?? ""
        XCTAssertTrue(after.isEmpty || after == field.placeholderValue, "the field no longer holds a number: '\(after)'")
        XCTAssertFalse(log.isEnabled, "Log is disabled after logging")

        goBackToSettings(from: "Body Weight", in: app)
        let rowAfter = settingsRowText("settingsBodyWeightRow", in: app)
        XCTAssertTrue(rowAfter.contains("80 \(unit)"), "the Body Weight row reads 80 \(unit) — got '\(rowAfter)'")
    }

    // MARK: - 4. Developer Tools holds the four tools; the main screen holds none

    @MainActor
    func testDeveloperTools_holdsTheFourTools_andTheMainScreenHoldsNone() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestClearAgentKey"]
        app.launch()
        openSettingsFromToday(app)

        // The main screen, from the top down to the Developer Tools row and on to the very bottom.
        let tools = ["agentKeyField", "feedbackExportButton", "goldenSetRow"]
        func assertNoToolOnTheMainScreen() {
            for id in tools {
                XCTAssertFalse(settingsElement(id, in: app).exists, "'\(id)' is not on the main screen")
            }
        }
        assertNoToolOnTheMainScreen()
        let developerRow = settingsElement("settingsDeveloperToolsRow", in: app)
        var steps = 0
        while !isOnSettingsScreen(developerRow, in: app) && steps < 16 {
            nudge(app, down: false)
            steps += 1
            assertNoToolOnTheMainScreen()
        }
        XCTAssertTrue(isOnSettingsScreen(developerRow, in: app), "the Developer Tools row came on screen")
        for _ in 0..<4 {
            nudge(app, down: false)
            assertNoToolOnTheMainScreen()
        }

        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        // One walk, top to bottom: each header, then its tools — so each tool sits under its own header and above the
        // next one.
        let words = ["developerHeaderAPIKey": "API Key", "developerHeaderCoachSpend": "Coach Spend",
                     "developerHeaderCoachFeedback": "Coach Feedback", "developerHeaderGoldenSet": "Golden Set"]
        let order = ["developerHeaderAPIKey", "agentKeyField",
                     "developerHeaderCoachSpend", "agentSpendLastTurn",
                     "developerHeaderCoachFeedback", "feedbackExportStats", "feedbackExportButton",
                     "developerHeaderGoldenSet", "goldenSetRow"]
        var reachedHeaders: [String] = []
        walkSettingsList(order, in: app, onReach: { id, element in
            if let header = words[id] {
                XCTAssertEqual(element.label.lowercased(), header.lowercased(), "the header '\(header)'")
                reachedHeaders.append(id)
            }
            if id == "agentKeyField" {
                XCTAssertTrue(app.secureTextFields["agentKeyField"].exists, "'agentKeyField' is the secure key field")
            }
        })
        XCTAssertEqual(reachedHeaders, ["developerHeaderAPIKey", "developerHeaderCoachSpend",
                                        "developerHeaderCoachFeedback", "developerHeaderGoldenSet"],
                       "the four headers, in order")
    }

    // MARK: - 5. The Apple Health row, Not Connected: it reads "Not Connected" and a tap opens the Health primer

    /// With Health behaving as never asked (`-uitestHealthNotAsked`, in memory only), the row is a Button: it reads
    /// "Apple Health" with the value "Not Connected", and a tap opens the Health primer. "Not Now" closes the primer;
    /// "Continue" is never tapped — it asks iOS for Health access. The row's colours are not tested: a UI test cannot
    /// read a colour.
    @MainActor
    func testAppleHealthRow_notConnected_readsNotConnected_andATapOpensTheHealthPrimer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", "-uitestHealthNotAsked"]
        app.launch()
        openSettingsFromToday(app)

        let row = settingsElement("settingsAppleHealthRow", in: app)
        XCTAssertTrue(bringOnSettingsScreen(row, in: app), "the Apple Health row came on screen")
        XCTAssertTrue(row.exists, "the Apple Health row exists")
        let text = settingsRowText("settingsAppleHealthRow", in: app)
        XCTAssertTrue(text.contains("Apple Health"), "the Apple Health row — got '\(text)'")
        XCTAssertEqual(settingsRowValue("settingsAppleHealthRow", among: healthValues, in: app), "Not Connected",
                       "the Apple Health row reads Not Connected")

        XCTAssertFalse(app.buttons["Not Now"].exists, "the Health primer is not open before the tap")
        row.tap()

        XCTAssertTrue(app.staticTexts["Connect Apple Health"].waitForExistence(timeout: UITestWait.nav),
                      "the tap opened the Health primer")
        let notNow = app.buttons["Not Now"]
        XCTAssertTrue(notNow.exists, "the primer's 'Not Now' button")

        // Never "Continue": it asks iOS for Health access.
        XCTAssertTrue(waitUntilHittable(notNow, timeout: UITestWait.element), "'Not Now' can be tapped")
        notNow.tap()
        XCTAssertTrue(app.staticTexts["Connect Apple Health"].waitForNonExistence(timeout: UITestWait.nav),
                      "'Not Now' closed the primer")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: UITestWait.nav),
                      "the bar 'Settings' is showing again")
        XCTAssertEqual(settingsRowValue("settingsAppleHealthRow", among: healthValues, in: app), "Not Connected",
                       "the row still reads Not Connected")
    }

    // MARK: - 6. The Backup and Restore row: a failure shows the mark, and the row follows the next backup to "Today"

    /// `-uitestICloudBackupFailsOnce` (the debug-only fake status): no copy until a write succeeds; the first write
    /// fails; a later one succeeds, and the copy then uploads and is fully uploaded, made today. The main screen's row
    /// reads "Not backed up yet", then — after the failed backup, seen from the Backup and Restore screen — "Last
    /// backup failed" (the "!"'s VoiceOver label), then, after the next backup is started and the screen left at once,
    /// "Today", with no alert.
    @MainActor
    func testBackupRow_aFailureShowsTheMark_andTheRowFollowsTheNextBackupToToday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", "-uitestICloudBackupFailsOnce"]
        app.launch()
        openSettingsFromToday(app)
        assertSettingsBackupRow(reads: "Not backed up yet", in: app)

        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        tapBackUpToICloud(in: app)
        let status = settingsElement("backupICloudStatus", in: app)
        let failure = "Couldn't back up — please try again."
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { status.exists && status.label == failure },
                      "the Back Up to iCloud status reads '\(failure)' — it reads "
                      + "'\(status.exists ? status.label : "nothing")'")
        goBackToSettings(from: "Backup and Restore", in: app)
        assertSettingsBackupRow(reads: "Last backup failed", in: app)

        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        tapBackUpToICloud(in: app)
        goBackToSettings(from: "Backup and Restore", in: app)
        assertSettingsBackupRow(reads: "Today", timeout: 30, in: app)
        XCTAssertEqual(app.alerts.count, 0, "no alert is showing")
    }

    // MARK: - 7. The Backup and Restore row during the tick: the copy's date, while the Backup screen reads "Backed up"

    /// `-uitestICloudBackupTick` (the debug-only fake status): a copy fully uploaded, made today; a tap's write returns
    /// at once and the tick's wait does not end. The main screen's row reads "Today"; after Back Up to iCloud is tapped
    /// and the Backup and Restore screen's status reads "Backed up", the main screen's row still reads "Today" — the
    /// tick's copy date, not only the row's name — and the Backup and Restore screen, opened again, still reads
    /// "Backed up" with the tick. No alert.
    @MainActor
    func testBackupRow_duringTheTick_readsToday_andTheBackupScreenStillReadsBackedUp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", "-uitestICloudBackupTick"]
        app.launch()
        openSettingsFromToday(app)
        assertSettingsBackupRow(reads: "Today", in: app)

        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        tapBackUpToICloud(in: app)
        let status = settingsElement("backupICloudStatus", in: app)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { status.exists && status.label == "Backed up" },
                      "the Back Up to iCloud status reads 'Backed up' — it reads "
                      + "'\(status.exists ? status.label : "nothing")'")
        goBackToSettings(from: "Backup and Restore", in: app)
        assertSettingsBackupRow(reads: "Today", in: app)

        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        let again = settingsElement("backupICloudStatus", in: app)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { again.exists && again.label == "Backed up" },
                      "opened again, the status still reads 'Backed up' — it reads "
                      + "'\(again.exists ? again.label : "nothing")'")
        XCTAssertTrue(settingsElement("backupICloudTick", in: app).waitForExistence(timeout: UITestWait.element),
                      "the tick still shows")
        XCTAssertEqual(app.alerts.count, 0, "no alert is showing")
    }

    // MARK: - Helpers

    /// Taps Back Up to iCloud once it can be tapped; fails the test when it never can.
    @MainActor private func tapBackUpToICloud(in app: XCUIApplication, file: StaticString = #filePath,
                                              line: UInt = #line) {
        let button = app.buttons["backupICloudBackUpRow"]
        XCTAssertTrue(button.waitForExistence(timeout: UITestWait.element), "the Back Up to iCloud button",
                      file: file, line: line)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { button.isEnabled && button.isHittable },
                      "Back Up to iCloud can be tapped", file: file, line: line)
        button.tap()
    }

    /// A static text whose label is exactly `text` (an NSPredicate: XCUITest refuses a subscript lookup by a long
    /// string).
    @MainActor private func exactText(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// The main screen holds none of the old cards' headers or labels, and none of the controls that live on pushed
    /// screens.
    @MainActor private func assertNoOldCards(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for text in oldTexts {
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", text)).count, 0,
                           "the old '\(text)' is not on the main screen", file: file, line: line)
        }
        for id in pushedIdentifiers {
            XCTAssertFalse(settingsElement(id, in: app).exists, "'\(id)' is not on the main screen",
                           file: file, line: line)
        }
    }
}
