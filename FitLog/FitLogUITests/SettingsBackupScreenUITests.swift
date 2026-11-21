import XCTest

/// Settings → Backup and Restore (docs/features/settings-export.md, "The Settings screen"): three groups in order —
/// Back Up, Restore, Add Workouts — with their rows and footnotes, the two iCloud rows not tappable while the simulator
/// is signed out of iCloud, none of the old cards' headers or labels, and Add from a Backup File opening the file
/// picker; and the Automatic Backup switch and its Frequency row (signed in through the debug fake status
/// `-uitestICloudBackupUploaded`, signed out without it), and the automatic backup that turning the switch on, or
/// opening FitLog with it on, starts when one is due (`-uitestICloudBackupPreparing`). Not a screenshot test.
final class SettingsBackupScreenUITests: XCTestCase {

    /// Each header's words, compared lowercased.
    private let headerWords = [
        "backupHeaderBackUp": "back up", "backupHeaderRestore": "restore", "backupHeaderAddWorkouts": "add workouts"
    ]
    /// The five plain buttons and their names, compared exactly.
    private let buttonNames = [
        "backupICloudBackUpRow": "Back Up to iCloud", "backupExportRow": "Export a Backup File",
        "backupICloudRestoreRow": "Restore from iCloud", "backupRestoreFromFileRow": "Restore from a File",
        "backupAddFromFileRow": "Add from a Backup File"
    ]
    private let signedOutBackUpFootnote = "Sign into iCloud to back up or restore. iCloud keeps your latest backup. "
        + "Export saves a copy wherever you choose — use it if iCloud is full or off. Voice recordings make a backup "
        + "larger."
    private let restoreFootnote = "A restore replaces all current data. FitLog saves a copy of your current data first, "
        + "so you can undo it."
    private let addWorkoutsFootnote = "Adds what's in a backup file but not on this iPhone — workouts, routines, "
        + "weigh-ins and more. Nothing is deleted. Your units, appearance and bar weight are taken from the file."

    /// The old cards' headers and labels, none of which may be on the screen — each compared exactly (case-sensitive:
    /// "Back up to iCloud" is the old name, "Back Up to iCloud" the new one).
    private let oldTexts = [
        "On This Device", "iCloud", "Export Workout Data", "Import Workout Data", "Back up to iCloud",
        "Include voice recordings in backup", "Last pre-restore backup", "Sign into iCloud to back up",
        "Sign into iCloud to restore"
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - 1. The groups in order, their rows, the footnotes, the signed-out iCloud rows

    @MainActor
    func testBackupScreen_threeGroupsInOrder_theirRows_theFootnotes_andTheSignedOutICloudRows() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", "-uitestSeedPreRestore"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertNoOldCards(in: app)

        // One walk, top to bottom: each header, then its rows — so each row sits under its own header and above the
        // next one.
        let order = ["backupHeaderBackUp", "backupICloudBackUpRow", "backupAutomaticToggle", "backupExportRow",
                     "backupIncludeAudioToggle", "backupHeaderRestore", "backupICloudRestoreRow", "backupRestoreFromFileRow", "backupUndoRow",
                     "backupHeaderAddWorkouts", "backupAddFromFileRow"]
        var reachedHeaders: [String] = []
        walkSettingsList(order, in: app, afterEachStep: { assertNoOldCards(in: app) }, onReach: { id, element in
            if let words = headerWords[id] {
                XCTAssertEqual(element.label.lowercased(), words, "the header '\(words)'")
                reachedHeaders.append(id)
            }
            if let name = buttonNames[id] {
                let button = app.buttons[id]
                XCTAssertTrue(button.exists, "the '\(id)' button")
                XCTAssertEqual(button.label, name, "the '\(id)' button's name, exactly")
            }
            switch id {
            case "backupICloudBackUpRow":
                // The simulator is signed out of iCloud.
                XCTAssertFalse(app.buttons["backupICloudBackUpRow"].isEnabled, "signed out: Back Up to iCloud is not tappable")
                // Signed out, the row is the button alone: no status line, no progress bar, no tick, no spinner.
                XCTAssertFalse(settingsElement("backupICloudStatus", in: app).waitForExistence(timeout: 3),
                               "signed out: no status line under Back Up to iCloud")
                for part in ["backupICloudProgress", "backupICloudTick", "backupICloudSpinner"] {
                    XCTAssertFalse(settingsElement(part, in: app).exists, "signed out: no '\(part)'")
                }
            case "backupAutomaticToggle":
                // Signed out: the switch reads off, is not tappable, and there is no Frequency row.
                XCTAssertEqual(readSettingsSwitch(id, in: app), false, "signed out: Automatic Backup reads off")
                XCTAssertFalse(settingsSwitch(id, in: app).isEnabled, "signed out: Automatic Backup is not tappable")
                XCTAssertFalse(settingsElement("backupFrequencyRow", in: app).exists,
                               "Automatic Backup is off: no Frequency row")
            case "backupIncludeAudioToggle":
                let text = settingsRowText(id, in: app)
                XCTAssertTrue(text.contains("Include voice recordings"), "the switch row — got '\(text)'")
                XCTAssertFalse(text.contains("in backup"), "the switch's old name is gone — got '\(text)'")
            case "backupHeaderRestore":
                let footnote = exactText(signedOutBackUpFootnote, in: app)
                XCTAssertTrue(footnote.exists, "the signed-out Back Up footnote, exactly")
                XCTAssertTrue(footnote.label.hasPrefix("Sign into iCloud to back up or restore."),
                              "the Back Up footnote begins with the sign-in sentence — got '\(footnote.label)'")
            case "backupICloudRestoreRow":
                XCTAssertFalse(app.buttons["backupICloudRestoreRow"].isEnabled,
                               "signed out: Restore from iCloud is not tappable")
            case "backupUndoRow":
                XCTAssertTrue(app.buttons["backupUndoRow"].exists, "a safety copy is seeded: the Undo row is a button")
                let text = settingsRowText(id, in: app)
                XCTAssertTrue(text.contains("Undo Last Restore"), "the Undo row's name — got '\(text)'")
                XCTAssertFalse(text.contains("None yet"), "a safety copy is seeded: not 'None yet' — got '\(text)'")
                XCTAssertFalse(text.contains("Tap to restore"), "the old caption is gone — got '\(text)'")
            case "backupHeaderAddWorkouts":
                XCTAssertTrue(exactText(restoreFootnote, in: app).exists, "the Restore footnote, exactly")
            default:
                break
            }
        })
        XCTAssertEqual(reachedHeaders, ["backupHeaderBackUp", "backupHeaderRestore", "backupHeaderAddWorkouts"],
                       "the three headers, in order")

        let addNote = exactText(addWorkoutsFootnote, in: app)
        bringOnSettingsScreen(addNote, in: app)
        XCTAssertTrue(addNote.exists, "the Add Workouts footnote, exactly")
        assertNoOldCards(in: app)
    }

    // MARK: - 2. Add from a Backup File opens the file picker

    @MainActor
    func testAddFromABackupFile_opensTheFilePicker() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)

        let row = app.buttons["backupAddFromFileRow"]
        bringOnSettingsScreen(row, in: app)
        XCTAssertTrue(waitUntilHittable(row, timeout: UITestWait.element), "Add from a Backup File can be tapped")
        row.tap()

        XCTAssertTrue(waitUntilNotHittable(row, timeout: UITestWait.nav),
                      "the file picker opens over the Backup and Restore screen, so the row can no longer be tapped")
        XCTAssertEqual(app.alerts.count, 0, "Add opens the picker directly, with no alert")
        app.terminate()
    }

    // MARK: - 3. A failed backup shows in the row and stays until the next one, which runs to the date

    /// `-uitestICloudBackupFailsOnce` (the debug-only fake status, `ICloudBackupFakeStatus`): no copy until a write
    /// succeeds; the first write fails; a later one succeeds, then the copy uploads (two readings at 40) and is fully
    /// uploaded, made today at 09:41.
    @MainActor
    func testBackUp_failureShowsInTheRow_staysUntilTheNextBackup_whichRunsToTheDate_withNoAlert() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", "-uitestICloudBackupFailsOnce"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertICloudStatus("Not backed up yet", in: app)

        tapBackUpToICloud(in: app)
        assertICloudStatus(couldNotBackUp, in: app)
        XCTAssertEqual(app.alerts.count, 0, "a failed backup shows in the row, with no alert")
        XCTAssertEqual(staticTexts(beginningWith: "Couldn't back up", in: app).count, 1,
                       "exactly one text begins with \"Couldn't back up\" — the row's, and no toast")

        // The screen closed and opened again.
        goBackToSettings(from: "Backup and Restore", in: app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertICloudStatus(couldNotBackUp, in: app)

        // Settings closed with Done, then opened again.
        goBackToSettings(from: "Backup and Restore", in: app)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: UITestWait.element), "the 'Done' button")
        done.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: UITestWait.nav), "Settings closes")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertICloudStatus(couldNotBackUp, in: app)

        // The next backup clears the failure and runs to the copy's date.
        tapBackUpToICloud(in: app)
        let prefix = "Last backed up: Today at "
        let status = settingsElement("backupICloudStatus", in: app)
        let reached = settingsPoll(timeout: 30) { status.exists && status.label.hasPrefix(prefix) }
        XCTAssertTrue(reached, "within 30 seconds the row reads '\(prefix)…' — it reads "
                      + "'\(status.exists ? status.label : "nothing")'")
        XCTAssertGreaterThan(status.label.count, prefix.count, "the date's time follows — got '\(status.label)'")
        XCTAssertFalse(settingsElement("backupICloudTick", in: app).exists, "the tick has given way to the date")
        XCTAssertEqual(app.alerts.count, 0, "a successful backup shows no alert")
        XCTAssertEqual(staticTexts(beginningWith: "Couldn't back up", in: app).count, 0,
                       "the failure is gone after the next backup")
    }

    // MARK: - 4. A backup still being built shows on a Settings sheet opened again, and cannot be tapped again

    /// `-uitestICloudBackupPreparing` (the debug-only fake status): no copy, and a tap's write never returns. The app's
    /// one backup model outlives the Settings sheet: closed with Done and opened again, the row still reads
    /// "Preparing…" with its spinner and the button is not enabled.
    @MainActor
    func testBackUp_stillShowsPreparing_andCannotBeTapped_afterSettingsIsClosedAndOpenedAgain() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", "-uitestICloudBackupPreparing"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertICloudStatus("Not backed up yet", in: app)

        tapBackUpToICloud(in: app)
        assertICloudStatus("Preparing…", in: app)
        let button = app.buttons["backupICloudBackUpRow"]
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { button.exists && !button.isEnabled },
                      "while the backup is built, Back Up to iCloud is not enabled")

        goBackToSettings(from: "Backup and Restore", in: app)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: UITestWait.element), "the 'Done' button")
        done.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: UITestWait.nav), "Settings closes")

        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertICloudStatus("Preparing…", in: app)
        XCTAssertTrue(settingsElement("backupICloudSpinner", in: app).waitForExistence(timeout: UITestWait.element),
                      "the spinner beside 'Preparing…'")
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { button.exists && !button.isEnabled },
                      "Back Up to iCloud is still not enabled after Settings was opened again")
        XCTAssertEqual(app.alerts.count, 0, "no alert is showing")
    }

    // MARK: - 5. Automatic Backup: off by default, no Frequency row; on, Frequency "Every 30 days" and the footnote's sentence

    @MainActor
    func testAutomaticBackup_offByDefaultWithNoFrequencyRow_turnedOnShowsFrequencyEvery30DaysAndTheFootnoteSentence() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", signedIn]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)

        // Off, signed in: the Back Up group in order, with no Frequency row.
        walkSettingsList(["backupHeaderBackUp", "backupICloudBackUpRow", automaticId, "backupExportRow",
                          "backupIncludeAudioToggle"], in: app, onReach: { id, _ in
            guard id == automaticId else { return }
            XCTAssertEqual(settingsSwitch(id, in: app).label, "Automatic Backup", "the switch's label, exactly")
            XCTAssertEqual(readSettingsSwitch(id, in: app), false, "Automatic Backup is off by default")
            XCTAssertTrue(settingsSwitch(id, in: app).isEnabled, "signed in: the switch is enabled")
            XCTAssertFalse(settingsElement(frequencyId, in: app).exists, "off: no Frequency row")
            XCTAssertEqual(staticTexts(labelled: "Frequency", in: app).count, 0, "off: no text 'Frequency'")
        })
        assertBackUpFootnote(baseBackUpFootnote, in: app)

        // On: Frequency appears right under the switch, reading "Every 30 days"; the footnote gains the sentence.
        setSettingsSwitch(automaticId, on: true, in: app)
        bringOnSettingsScreen(settingsElement("backupICloudBackUpRow", in: app), in: app)
        walkSettingsList(["backupICloudBackUpRow", automaticId, frequencyId, "backupExportRow",
                          "backupIncludeAudioToggle"], in: app, onReach: { id, _ in
            switch id {
            case automaticId:
                XCTAssertEqual(readSettingsSwitch(id, in: app), true, "the switch reads on")
            case frequencyId:
                let text = settingsRowText(id, in: app)
                XCTAssertTrue(text.contains("Frequency"), "the Frequency row's name — got '\(text)'")
                XCTAssertEqual(currentSettingsRowValue(id, among: frequencyOptions, in: app), "Every 30 days",
                               "the Frequency row reads Every 30 days — got '\(text)'")
            default:
                break
            }
        })
        assertBackUpFootnote(baseBackUpFootnote + " " + automaticSentence, in: app)
        XCTAssertFalse(exactText(baseBackUpFootnote, in: app).exists,
                       "the bare base footnote is no longer a text on screen")

        // Off again: the row is gone and the footnote is the base text again.
        setSettingsSwitch(automaticId, on: false, in: app)
        XCTAssertTrue(settingsElement(frequencyId, in: app).waitForNonExistence(timeout: UITestWait.element),
                      "off: the Frequency row is gone")
        assertBackUpFootnote(baseBackUpFootnote, in: app)
        XCTAssertFalse(exactText(baseBackUpFootnote + " " + automaticSentence, in: app).exists,
                       "off: the footnote has no automatic sentence")
        app.terminate()
    }

    // MARK: - 6. The Frequency menu: four options, the choice kept through off and on and a relaunch

    @MainActor
    func testFrequencyMenu_offersItsFourOptions_andTheChoiceIsKeptThroughOffAndOnAndARelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean", signedIn]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        setSettingsSwitch(automaticId, on: true, in: app)

        // The menu offers each of the four options, each exactly once. Their order on screen is not asserted here: the
        // unit test pins it.
        openSettingsMenu(row: frequencyId, showing: "Daily", in: app)
        for option in frequencyOptions {
            let items = app.buttons.matching(NSPredicate(format: "label == %@", option))
            let offered = settingsPoll(timeout: UITestWait.element) { items.count == 1 && items.firstMatch.isHittable }
            XCTAssertTrue(offered, "the menu offers '\(option)' once, as a hittable button — it has \(items.count)")
        }

        // Each choice shows as the row's value.
        for option in ["Every 7 days", "Daily", "Every 14 days", "Every 7 days"] {
            pickSettingsMenuOption(option, row: frequencyId, among: frequencyOptions, in: app)
            XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: app), option,
                           "the Frequency row reads \(option)")
        }

        // Kept through off and on.
        setSettingsSwitch(automaticId, on: false, in: app)
        XCTAssertTrue(settingsElement(frequencyId, in: app).waitForNonExistence(timeout: UITestWait.element),
                      "off: the Frequency row is gone")
        setSettingsSwitch(automaticId, on: true, in: app)
        XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: app), "Every 7 days",
                       "turned off and on again, the row still reads Every 7 days")

        // Kept through a relaunch.
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["-uitestKeepStore", signedIn]
        relaunched.launch()
        openSettingsFromToday(relaunched)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: relaunched)
        assertAutomaticSwitch(reads: true, in: relaunched)
        XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: relaunched), "Every 7 days",
                       "after a relaunch the row still reads Every 7 days")
        relaunched.terminate()
    }

    // MARK: - 7. Signed out: the switch and the Frequency row are not tappable, and the saved setting is kept

    @MainActor
    func testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept() throws {
        // Launch 1, signed in: the switch on, "Every 14 days".
        let first = XCUIApplication()
        first.launchArguments = ["-uitestClean", signedIn]
        first.launch()
        openSettingsFromToday(first)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: first)
        setSettingsSwitch(automaticId, on: true, in: first)
        pickSettingsMenuOption("Every 14 days", row: frequencyId, among: frequencyOptions, in: first)
        XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: first), "Every 14 days")
        first.terminate()

        // Launch 2, signed out (no fake status): both rows are there, still set, and not tappable.
        let signedOut = XCUIApplication()
        signedOut.launchArguments = ["-uitestKeepStore"]
        signedOut.launch()
        openSettingsFromToday(signedOut)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: signedOut)
        assertAutomaticSwitch(reads: true, in: signedOut)
        XCTAssertFalse(settingsSwitch(automaticId, in: signedOut).isEnabled, "signed out: the switch is not tappable")
        XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: signedOut), "Every 14 days",
                       "signed out: the saved frequency is kept")
        let rowButtons = signedOut.buttons.matching(identifier: frequencyId).allElementsBoundByIndex
        XCTAssertFalse(rowButtons.contains { $0.isEnabled }, "signed out: no Frequency button is enabled")

        attemptSettingsSwitchFlip(automaticId, in: signedOut)
        XCTAssertEqual(readSettingsSwitch(automaticId, in: signedOut), true, "a tap on the dimmed switch changed nothing")
        XCTAssertTrue(settingsElement(frequencyId, in: signedOut).exists, "the Frequency row is still there")

        // A tap on the dimmed Frequency row opens no menu: none of the four options shows as a button of its own.
        let row = settingsElement(frequencyId, in: signedOut)
        bringOnSettingsScreen(row, in: signedOut)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let menuOptions = signedOut.buttons.matching(
            NSPredicate(format: "label IN %@ AND identifier != %@", argumentArray: [frequencyOptions, frequencyId]))
        let opened = settingsPoll(timeout: 3) { menuOptions.allElementsBoundByIndex.contains { $0.exists && $0.isHittable } }
        XCTAssertFalse(opened, "signed out: a tap on the Frequency row opens no menu")
        assertAutomaticSwitch(reads: true, in: signedOut)
        XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: signedOut), "Every 14 days",
                       "signed out: the frequency is unchanged after the tap")

        assertBackUpFootnote(signInSentence + baseBackUpFootnote + " " + automaticSentence, in: signedOut)
        signedOut.terminate()

        // Launch 3, signed in again: the saved setting is there and tappable.
        let signedIn3 = XCUIApplication()
        signedIn3.launchArguments = ["-uitestKeepStore", signedIn]
        signedIn3.launch()
        openSettingsFromToday(signedIn3)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: signedIn3)
        assertAutomaticSwitch(reads: true, in: signedIn3)
        XCTAssertTrue(settingsSwitch(automaticId, in: signedIn3).isEnabled, "signed in again: the switch is enabled")
        XCTAssertEqual(settingsRowValue(frequencyId, among: frequencyOptions, in: signedIn3), "Every 14 days",
                       "signed in again: the saved frequency is still Every 14 days")
        signedIn3.terminate()
    }

    // MARK: - 8. Automatic Backup turned on with a backup due starts one at once

    /// `-uitestICloudBackupPreparing` (the debug-only fake status): no copy, so a backup is due, and the write never
    /// returns; `-uitestSeedHistory` puts finished workouts in the store. First the test waits up to 10 seconds with the
    /// switch still off and asserts the row never reads "Preparing…": the opening's own check runs 5 seconds after FitLog
    /// becomes active and reads the switch only then, so the switch is turned on only once that check has had its time and started
    /// nothing. Then turning the switch on starts the backup with no delay: the row reads "Preparing…" with its spinner
    /// and Back Up to iCloud is not enabled, with no alert.
    @MainActor
    func testAutomaticBackup_turnedOnWithABackupDue_showsPreparingAtOnce() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestSeedHistory", "-uitestICloudBackupPreparing"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        assertICloudStatus("Not backed up yet", in: app)

        // The opening's check runs out with the switch off.
        let status = settingsElement("backupICloudStatus", in: app)
        let startedWhileOff = settingsPoll(timeout: 10) { status.exists && status.label == "Preparing…" }
        XCTAssertFalse(startedWhileOff, "with the switch off, the opening's check started no backup")
        assertICloudStatus("Not backed up yet", in: app)

        setSettingsSwitch(automaticId, on: true, in: app)
        assertICloudStatus("Preparing…", in: app)
        XCTAssertTrue(settingsElement("backupICloudSpinner", in: app).waitForExistence(timeout: UITestWait.element),
                      "the spinner beside 'Preparing…'")
        let button = app.buttons["backupICloudBackUpRow"]
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { button.exists && !button.isEnabled },
                      "while the automatic backup is built, Back Up to iCloud is not enabled")
        XCTAssertEqual(app.alerts.count, 0, "an automatic backup shows no alert")
        app.terminate()
    }

    // MARK: - 9. Automatic Backup on and due: opening FitLog starts a backup

    /// Launch 1, `-uitestICloudBackupUploaded` (a copy fully uploaded today, so nothing is due): with the switch turned
    /// on, the row reads the copy's date. Launch 2 keeps the store and the switch
    /// (`-uitestKeepStore`) with `-uitestICloudBackupPreparing` (no copy, so a backup is due; the write never returns):
    /// without any tap on Back Up to iCloud, the opening's check — 5 seconds after the opening — starts the backup, and
    /// the row reads "Preparing…".
    @MainActor
    func testAutomaticBackup_onAndDue_openingFitLogStartsABackup_shownAsPreparing() throws {
        let first = XCUIApplication()
        first.launchArguments = ["-uitestSeedHistory", "-uitestICloudBackupUploaded"]
        first.launch()
        openSettingsFromToday(first)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: first)
        setSettingsSwitch(automaticId, on: true, in: first)
        let prefix = "Last backed up: Today at "
        let firstStatus = settingsElement("backupICloudStatus", in: first)
        let dated = settingsPoll(timeout: UITestWait.element) { firstStatus.exists && firstStatus.label.hasPrefix(prefix) }
        XCTAssertTrue(dated, "nothing was due: the row still reads '\(prefix)…' — it reads "
                      + "'\(firstStatus.exists ? firstStatus.label : "nothing")'")
        first.terminate()

        let second = XCUIApplication()
        second.launchArguments = ["-uitestKeepStore", "-uitestICloudBackupPreparing"]
        second.launch()
        openSettingsFromToday(second)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: second)
        let status = settingsElement("backupICloudStatus", in: second)
        let preparing = settingsPoll(timeout: 30) { status.exists && status.label == "Preparing…" }
        XCTAssertTrue(preparing, "within 30 seconds of the opening the row reads 'Preparing…' — it reads "
                      + "'\(status.exists ? status.label : "nothing")'")
        assertAutomaticSwitch(reads: true, in: second)
        XCTAssertEqual(second.alerts.count, 0, "an automatic backup shows no alert")
        second.terminate()
    }

    // MARK: - Helpers

    private let automaticId = "backupAutomaticToggle"
    private let frequencyId = "backupFrequencyRow"
    /// The fake status that makes the simulator "signed into iCloud" (`ICloudBackupFakeStatus`).
    private let signedIn = "-uitestICloudBackupUploaded"
    private let frequencyOptions = ["Daily", "Every 7 days", "Every 14 days", "Every 30 days"]
    private let signInSentence = "Sign into iCloud to back up or restore. "
    private let baseBackUpFootnote = "iCloud keeps your latest backup. Export saves a copy wherever you choose — "
        + "use it if iCloud is full or off. Voice recordings make a backup larger."
    private let automaticSentence = "FitLog backs up when you open it, once your last backup is older than this — "
        + "never during a workout."

    /// The Automatic Backup switch reads `expected`: brings it on screen first; fails the test when it can't be found.
    @MainActor private func assertAutomaticSwitch(reads expected: Bool, in app: XCUIApplication,
                                                  file: StaticString = #filePath, line: UInt = #line) {
        let element = settingsElement(automaticId, in: app)
        XCTAssertTrue(element.waitForExistence(timeout: UITestWait.element), "the Automatic Backup switch exists",
                      file: file, line: line)
        bringOnSettingsScreen(element, in: app, file: file, line: line)
        XCTAssertEqual(readSettingsSwitch(automaticId, in: app, file: file, line: line), expected,
                       "the Automatic Backup switch reads \(expected ? "on" : "off")", file: file, line: line)
    }

    /// The Back Up footnote is, exactly, `text`: brings it on screen; fails the test when it never appears.
    @MainActor private func assertBackUpFootnote(_ text: String, in app: XCUIApplication,
                                                 file: StaticString = #filePath, line: UInt = #line) {
        let footnote = exactText(text, in: app)
        bringOnSettingsScreen(footnote, in: app, file: file, line: line)
        XCTAssertTrue(footnote.exists, "the Back Up footnote reads exactly '\(text)'", file: file, line: line)
    }

    /// The static texts whose label is exactly `label`.
    @MainActor private func staticTexts(labelled label: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label))
    }

    private let couldNotBackUp = "Couldn't back up — please try again."

    /// Waits until the Back Up to iCloud row's status line reads exactly `expected`; fails the test when it doesn't.
    @MainActor private func assertICloudStatus(_ expected: String, in app: XCUIApplication,
                                               file: StaticString = #filePath, line: UInt = #line) {
        let status = settingsElement("backupICloudStatus", in: app)
        let reached = settingsPoll(timeout: UITestWait.element) { status.exists && status.label == expected }
        XCTAssertTrue(reached, "the Back Up to iCloud status reads '\(expected)' — it reads "
                      + "'\(status.exists ? status.label : "nothing")'", file: file, line: line)
    }

    /// Taps Back Up to iCloud once it can be tapped; fails the test when it never can.
    @MainActor private func tapBackUpToICloud(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["backupICloudBackUpRow"]
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the Back Up to iCloud button",
                      file: file, line: line)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { row.isEnabled && row.isHittable },
                      "Back Up to iCloud can be tapped", file: file, line: line)
        row.tap()
    }

    /// The static texts whose label begins with `prefix`.
    @MainActor private func staticTexts(beginningWith prefix: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
    }

    /// A static text whose label is exactly `text` (an NSPredicate: XCUITest refuses a subscript lookup by a long
    /// string).
    @MainActor private func exactText(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// No static text or button on the screen is labelled exactly one of the old cards' headers or labels.
    @MainActor private func assertNoOldCards(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for text in oldTexts {
            let predicate = NSPredicate(format: "label == %@", text)
            XCTAssertEqual(app.staticTexts.matching(predicate).count, 0, "no static text '\(text)'",
                           file: file, line: line)
            XCTAssertEqual(app.buttons.matching(predicate).count, 0, "no button '\(text)'", file: file, line: line)
        }
    }
}
