import XCTest

/// Screenshot driver for the Settings sheet — the grouped main screen and its pushed screens — plus a dark-mode
/// spot-check across all tabs. Each test reaches its state, asserts it, then attaches the shot.
final class SettingsScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        // Always start with light so dark-mode shots are deliberate.
        XCUIDevice.shared.appearance = .light
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - 1. Settings light-mode layout

    @MainActor
    func testSettingsLayout() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestHealthNotAsked"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: 5))

        openSettingsFromToday(app)

        // The top of the main screen: the General and Workouts groups.
        assertTopOfMainScreen(app)
        assertAppleHealthRowNotConnected(app)
        shot("settings-01-light")
        shot("settings-02-overview-light")

        // Scroll if anything is below the fold
        app.swipeUp()
        shot("settings-01b-light-scrolled")

        closeSettings()
    }

    // MARK: - 2. Appearance menu: pick Dark, confirm, relaunch

    @MainActor
    func testDarkModePersistence() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestHealthNotAsked"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: 5))

        openSettingsFromToday(app)
        // Pick "Dark" from the Appearance menu.
        pickSettingsMenuOption("Dark", row: "settingsAppearanceRow", among: appearances, in: app)
        XCTAssertEqual(settingsRowValue("settingsAppearanceRow", among: appearances, in: app), "Dark",
                       "the Appearance row reads Dark")
        sleep(1)
        shot("settings-02-dark-selected")
        // Committed dark overview — the top of the main screen.
        assertTopOfMainScreen(app)
        assertAppleHealthRowNotConnected(app)
        shot("settings-01-overview-dark")
        closeSettings()

        // Home should now render dark
        shot("settings-02-home-dark")

        // History tab
        app.tabBars.buttons["History"].tap()
        _ = app.staticTexts["History"].waitForExistence(timeout: 3)
        shot("settings-02-history-dark")

        // Progress tab
        app.tabBars.buttons["Progress"].tap()
        _ = app.staticTexts["Progress"].waitForExistence(timeout: 3)
        shot("settings-02-progress-dark")

        // Back to Today then open a workout to spot-check the logger
        app.tabBars.buttons["Today"].tap()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
        openWorkout()
        shot("settings-02-logger-dark")
        dismissWorkout()

        // Relaunch without seed to confirm persistence. `-uitestKeepStore` is the explicit opt-out from the central
        // UI-test store reset (UITestSeed): this relaunch must see the first launch's seeded data (and the appearance
        // it just set) — the ONE kind of launch that may skip the reset. (A launch with no `-uitest…` argument is not
        // reset anyway; the flag makes the dependency explicit and keeps it working if that ever changes.)
        app.terminate()
        let app2 = XCUIApplication()
        app2.launchArguments = ["-uitestKeepStore"]
        app2.launch()
        _ = app2.staticTexts["FitLog"].waitForExistence(timeout: 5)
        shot("settings-02-home-dark-after-relaunch")

        // Reset to system for subsequent tests
        openSettingsFromToday(app2)
        pickSettingsMenuOption("System", row: "settingsAppearanceRow", among: appearances, in: app2)
        XCTAssertEqual(settingsRowValue("settingsAppearanceRow", among: appearances, in: app2), "System",
                       "the Appearance row reads System again")
        closeSettingsIn(app2)
    }

    // MARK: - 3. Light mode: the tabs

    @MainActor
    func testSettingsAllTabs() throws {
        app.launchArguments = ["-uitestSeedHistory"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        // Home light
        shot("settings-03-home-light")

        // History light
        app.tabBars.buttons["History"].tap()
        _ = app.staticTexts["History"].waitForExistence(timeout: 3)
        shot("settings-03-history-light")

        // Progress light
        app.tabBars.buttons["Progress"].tap()
        _ = app.staticTexts["Progress"].waitForExistence(timeout: 3)
        shot("settings-03-progress-light")

        // Today: open logger
        app.tabBars.buttons["Today"].tap()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
        openWorkout()
        shot("settings-03-logger-light")
        dismissWorkout()
    }

    // MARK: - 4. Backup and Restore (dark)

    /// Settings → Backup and Restore at the top of the screen, without scrolling: the Back Up group (Back Up to iCloud,
    /// the Automatic Backup switch, Export a Backup File, the Include voice recordings switch) with its signed-out
    /// footnote, and the Restore group
    /// (Restore from iCloud, Restore from a File, Undo Last Restore) with its footnote. Dark (app-forced via
    /// `-uitestDark`); a seeded pre-restore folder makes the Undo row show a date and time rather than "None yet".
    @MainActor
    func testBackupDataCardDark() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestSeedPreRestore", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: 5))

        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)

        for (id, words) in [("backupHeaderBackUp", "back up"), ("backupHeaderRestore", "restore")] {
            let header = settingsElement(id, in: app)
            XCTAssertTrue(header.waitForExistence(timeout: UITestWait.element), "the '\(words)' header")
            XCTAssertEqual(header.label.lowercased(), words)
        }
        for id in ["backupICloudBackUpRow", "backupAutomaticToggle", "backupExportRow", "backupIncludeAudioToggle",
                   "backupICloudRestoreRow", "backupRestoreFromFileRow", "backupUndoRow"] {
            XCTAssertTrue(isOnSettingsScreen(settingsElement(id, in: app), in: app), "'\(id)' is on screen")
        }
        // Signed out: the Automatic Backup switch reads off and is dimmed, and there is no Frequency row.
        XCTAssertEqual(readSettingsSwitch("backupAutomaticToggle", in: app), false, "Automatic Backup reads off")
        XCTAssertFalse(settingsSwitch("backupAutomaticToggle", in: app).isEnabled,
                       "signed out: the Automatic Backup switch is not enabled")
        XCTAssertTrue(exactText("Sign into iCloud to back up or restore. iCloud keeps your latest backup. Export saves "
            + "a copy wherever you choose — use it if iCloud is full or off. Voice recordings make a backup larger.").exists,
            "the signed-out Back Up footnote, exactly")
        XCTAssertTrue(exactText("A restore replaces all current data. Priority One Workout saves a copy of your current "
            + "data first, so you can undo it.").exists, "the Restore footnote, exactly")
        let undoText = settingsRowText("backupUndoRow", in: app)
        XCTAssertTrue(undoText.contains("Undo Last Restore"), "the Undo row — got '\(undoText)'")
        XCTAssertFalse(undoText.contains("None yet"), "a safety copy is seeded: not 'None yet' — got '\(undoText)'")
        shot("settings-03-data-card-dark")

        closeSettings()
    }

    // MARK: - 5. The Coach screen's Usage group (agent-layer #14 — the allowance)

    /// The allowance in its RESTING state: under the cap, with a few seeded turns to price. Spend is
    /// seeded through the TURN ROWS — there is no stored cost to inject, since every figure in this group
    /// is computed from token counts at read time. Settings → Coach at the top of the screen: the Permissions group
    /// (its header and both switches) first, then the Usage header and headline below it — the picture is taken there.
    /// The rest of the Usage group, its footnote and the Memory group's header and row are checked after the picture,
    /// each brought on screen first (the Permissions group can push them below the fold).
    ///
    /// Uses the Settings containment helpers rather than an `isHittable` reveal:
    /// hittability is true for a view clipped at the edge of a scroll view, which is how two
    /// committed fixtures came to show something other than what they were named for.
    @MainActor
    func testCoachUsageCardDark() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark",
                               "-uitestClearAgentTurns", "-uitestSeedAgentSpend"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: 5))

        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)

        let headline = app.staticTexts["coachUsageHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 5), "the Usage group is present")

        // PLAIN LANGUAGE, not raw tokens (#14): the release surface talks money and questions.
        XCTAssertTrue(headline.label.contains("used this month"), "got: \(headline.label)")
        XCTAssertFalse(headline.label.lowercased().contains("token"),
                       "raw token counts belong to Developer Tools, not this group")
        XCTAssertFalse(app.staticTexts["coachUsageAtCap"].exists, "resting state: not at the cap")

        // The picture's frame: the Permissions header and both switches, then the Usage header and the headline.
        let permissionsHeader = settingsElement("coachHeaderPermissions", in: app)
        XCTAssertTrue(permissionsHeader.exists, "the Permissions header")
        XCTAssertEqual(permissionsHeader.label.lowercased(), "permissions")
        let usageHeader = settingsElement("coachHeaderUsage", in: app)
        XCTAssertTrue(usageHeader.exists, "the Usage header")
        XCTAssertEqual(usageHeader.label.lowercased(), "usage")
        for (name, element) in [("the Permissions header", permissionsHeader),
                                ("the Workout Data switch", settingsSwitch("coachWorkoutDataToggle", in: app)),
                                ("the Health Data switch", settingsSwitch("coachHealthDataToggle", in: app)),
                                ("the Usage header", usageHeader), ("the headline", headline)] {
            XCTAssertTrue(isOnSettingsScreen(element, in: app), "\(name) is on screen — "
                          + settingsScreenFacts(element, in: app))
        }

        shot("settings-07-coach-usage-dark")

        // After the picture: the rest of the Usage group, its footnote, and the Memory group's header and row, each
        // brought on screen before it is checked.
        let detail = app.staticTexts["coachUsageDetail"]
        bringOnSettingsScreen(detail, in: app)
        XCTAssertTrue(detail.label.contains(" · "), "the middle-dot separator, per the LOCKED convention")
        let limit = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Monthly limit")).firstMatch
        bringOnSettingsScreen(limit, in: app)
        XCTAssertTrue(limit.exists, "the cap is operator-adjustable from here, not a build constant")
        XCTAssertFalse(app.staticTexts["coachUsageAtCap"].exists, "resting state: not at the cap")
        let usageFootnote = exactText("An estimate from this app's own usage, not a bill. The limit stops Coach on "
            + "this device only — reinstalling resets it. Set $0 to pause Coach.")
        bringOnSettingsScreen(usageFootnote, in: app)
        XCTAssertTrue(usageFootnote.exists, "the Usage footnote, exactly")
        let memoryHeader = settingsElement("coachHeaderMemory", in: app)
        bringOnSettingsScreen(memoryHeader, in: app)
        XCTAssertTrue(memoryHeader.exists, "the Memory header")
        XCTAssertEqual(memoryHeader.label.lowercased(), "memory")
        let memoryRow = settingsElement("coachMemoryRow", in: app)
        bringOnSettingsScreen(memoryRow, in: app)
        let memoryText = settingsRowText("coachMemoryRow", in: app)
        XCTAssertTrue(memoryText.contains("What Coach Remembers"), "the Memory row — got '\(memoryText)'")
        XCTAssertTrue(isOnSettingsScreen(memoryRow, in: app), "the Memory row is on screen")

        closeSettings()
    }

    // MARK: - 6. "Restore from a File?" — an alert with Cancel and a red Restore

    /// The confirmation in front of a restore that REPLACES all data: an alert titled "Restore from a File?"
    /// with its message and exactly two buttons, Cancel and Restore (shared `assertConfirmationAlert`). Cancel
    /// closes it and opens no file picker: the row stays tappable, the Backup and Restore screen stays showing, and
    /// no restore result appears.
    @MainActor
    func testRestoreFromFileConfirmDark() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uitestSeedHistory", "-uitestSeedPreRestore", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Restore from a File")).firstMatch
        XCTAssertTrue(row.appears(within: UITestWait.element), "the 'Restore from a File' row exists")
        XCTAssertTrue(scrollUntilHittable(row, in: app), "the 'Restore from a File' row can be tapped")
        row.tap()

        let alert = assertConfirmationAlert(
            "Restore from a File?",
            message: "This replaces ALL current data with the backup you choose next. Your current data is "
                + "backed up first. This can't be undone from within the app.",
            action: "Restore", in: app)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(waitUntilHittable(cancel, timeout: UITestWait.element), "the alert has settled")
        shot("settings-08-restore-confirm-dark")

        cancel.tap()
        XCTAssertTrue(alert.disappears(within: UITestWait.element), "Cancel closes the alert")
        XCTAssertTrue(waitUntilHittable(row, timeout: UITestWait.element), "the row can be tapped again")
        XCTAssertFalse(waitUntilNotHittable(row, timeout: 3), "no file picker covers Settings after Cancel")
        XCTAssertTrue(app.navigationBars["Backup and Restore"].exists, "still on the Backup and Restore screen")
        XCTAssertFalse(app.alerts["Restore Complete"].exists, "Cancel runs no restore")
        XCTAssertFalse(app.alerts["Restore Failed"].exists, "Cancel runs no restore")
    }

    // MARK: - 7. The Body Weight screen (dark)

    /// Settings → Body Weight with weigh-ins logged: the field, Log, and the footnote — "Last logged: …" then "Each
    /// weigh-in is added to your history.". `-uitestSeedProgress` seeds the weigh-in log (`-uitestSeedHistory` seeds
    /// none).
    @MainActor
    func testBodyWeightScreenDark() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uitestSeedProgress", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBodyWeightRow", title: "Body Weight", in: app)

        XCTAssertTrue(app.textFields["bodyWeightField"].appears(within: UITestWait.element), "the field")
        XCTAssertTrue(app.buttons["Log"].exists, "the Log button")
        let lastLogged = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Last logged: ")).firstMatch
        XCTAssertTrue(lastLogged.waitForExistence(timeout: UITestWait.element), "the 'Last logged: …' line")
        let historyLine = app.staticTexts["Each weigh-in is added to your history."]
        XCTAssertTrue(historyLine.exists, "'Each weigh-in is added to your history.'")
        scrollUntilFullyVisible(historyLine, in: app)
        shot("settings-09-body-weight-dark")
    }

    // MARK: - 8. Developer Tools (dark)

    /// Settings → Developer Tools at the top of the screen: the AI Provider group — its header, the Provider menu
    /// reading "Anthropic" and the Model menu reading "claude-sonnet-5-6" (nothing picked: the app's default), both in
    /// frame — and below it the API Key group's
    /// header in frame, with both key fields there and both keys empty. The AI Provider group's menus are checked, and
    /// pictured, by `AIProviderGroupUITests` (`settings-32`, `settings-33`); the Coach Spend group by
    /// `AIProviderSpendUITests` (`settings-30`).
    @MainActor
    func testDeveloperToolsScreenDark() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark", "-uitestClearAgentKey"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)

        let aiProvider = settingsElement("developerHeaderAIProvider", in: app)
        XCTAssertTrue(aiProvider.waitForExistence(timeout: UITestWait.element), "the AI Provider header")
        XCTAssertEqual(aiProvider.label.lowercased(), "ai provider")
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: ["OpenAI", "Anthropic"], in: app), "Anthropic",
                       "the Provider row reads Anthropic")
        XCTAssertEqual(settingsRowValue("aiModelPicker", among: ["gpt-5.6-terra", "claude-sonnet-5-6",
                                                                 "claude-opus-5-6", "claude-haiku-5-5"], in: app),
                       "claude-sonnet-5-6", "the Model row reads claude-sonnet-5-6")
        let providerPicker = settingsElement("aiProviderPicker", in: app)
        let modelPicker = settingsElement("aiModelPicker", in: app)

        let apiKey = settingsElement("developerHeaderAPIKey", in: app)
        XCTAssertTrue(apiKey.waitForExistence(timeout: UITestWait.element), "the API Key header")
        XCTAssertEqual(apiKey.label.lowercased(), "api key")
        let spend = settingsElement("developerHeaderCoachSpend", in: app)
        XCTAssertTrue(spend.exists, "the Coach Spend header")
        XCTAssertEqual(spend.label.lowercased(), "coach spend")
        let field = app.secureTextFields["agentKeyField"]
        XCTAssertTrue(field.exists, "the OpenAI key field")
        let anthropicField = app.secureTextFields["anthropicKeyField"]
        XCTAssertTrue(anthropicField.exists, "the Anthropic key field")
        XCTAssertTrue(isFullyVisible(aiProvider, in: app) && isFullyVisible(providerPicker, in: app)
                      && isFullyVisible(modelPicker, in: app) && isFullyVisible(apiKey, in: app),
                      "the AI Provider header, both menus and the API Key header are in frame at the top of the screen")
        shot("settings-10-developer-tools-dark")
    }

    // MARK: - 9. The Back Up to iCloud row's states (dark) — the debug-only fake status (`ICloudBackupFakeStatus`)

    /// `-uitestICloudBackupPreparing`: no copy, and a tap's write never returns — "Preparing…" with the spinner, and the
    /// button not tappable while the backup is built.
    @MainActor
    func testBackupPreparingDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: "-uitestICloudBackupPreparing")
        assertStatus("Not backed up yet")
        tapBackUpToICloud()
        assertStatus("Preparing…")
        let spinner = settingsElement("backupICloudSpinner", in: app)
        XCTAssertTrue(spinner.waitForExistence(timeout: UITestWait.element), "the spinner beside 'Preparing…'")
        XCTAssertFalse(app.buttons["backupICloudBackUpRow"].isEnabled, "the button is not tappable while it prepares")
        assertOnScreen(["backupICloudStatus", "backupICloudSpinner"])
        shot("settings-11-backup-preparing-dark")
    }

    /// `-uitestICloudBackupUploading40`: a copy uploading at 40 — "Uploading… 40%" and the progress bar.
    @MainActor
    func testBackupUploadingDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: "-uitestICloudBackupUploading40")
        assertStatus("Uploading… 40%")
        let bar = settingsElement("backupICloudProgress", in: app)
        XCTAssertTrue(bar.waitForExistence(timeout: UITestWait.element), "the progress bar")
        XCTAssertEqual(bar.label, "Uploading, 40 percent", "the progress bar's VoiceOver label, exactly")
        assertOnScreen(["backupICloudStatus", "backupICloudProgress"])
        shot("settings-12-backup-uploading-dark")
    }

    /// `-uitestICloudBackupTick`: a fully uploaded copy; a tap's write returns at once and the tick's wait does not end
    /// — the green tick beside "Backed up".
    @MainActor
    func testBackupBackedUpDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: "-uitestICloudBackupTick")
        tapBackUpToICloud()
        assertStatus("Backed up")
        let tick = settingsElement("backupICloudTick", in: app)
        XCTAssertTrue(tick.waitForExistence(timeout: UITestWait.element), "the tick")
        XCTAssertEqual(tick.label, "Backed up", "the tick's VoiceOver label, exactly")
        assertOnScreen(["backupICloudStatus", "backupICloudTick"])
        shot("settings-13-backup-backed-up-dark")
    }

    /// `-uitestICloudBackupUploaded`: a copy fully uploaded today at 09:41 — "Last backed up: Today at …", no tick and
    /// no bar.
    @MainActor
    func testBackupLastBackedUpDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: "-uitestICloudBackupUploaded")
        let prefix = "Last backed up: Today at "
        let status = settingsElement("backupICloudStatus", in: app)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { status.exists && status.label.hasPrefix(prefix) },
                      "the row reads '\(prefix)…' — it reads '\(status.exists ? status.label : "nothing")'")
        XCTAssertGreaterThan(status.label.count, prefix.count, "the time follows — got '\(status.label)'")
        XCTAssertFalse(settingsElement("backupICloudTick", in: app).exists, "no tick")
        XCTAssertFalse(settingsElement("backupICloudProgress", in: app).exists, "no progress bar")
        assertOnScreen(["backupICloudStatus"])
        shot("settings-14-backup-last-backed-up-dark")
    }

    /// `-uitestICloudBackupWaiting`: a copy present, not uploaded and not uploading — "Waiting to upload".
    @MainActor
    func testBackupWaitingToUploadDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: "-uitestICloudBackupWaiting")
        assertStatus("Waiting to upload")
        assertOnScreen(["backupICloudStatus"])
        shot("settings-15-backup-waiting-dark")
    }

    /// `-uitestICloudBackupFull`: a copy that couldn't upload because iCloud is full — the failure, in the row.
    @MainActor
    func testBackupFailedDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: "-uitestICloudBackupFull")
        assertStatus("iCloud is full — the backup couldn't upload. Free up space, or use Export a Backup File.")
        assertOnScreen(["backupICloudStatus"])
        shot("settings-16-backup-failed-dark")
    }

    // MARK: - 9b. Automatic Backup (dark) — the same fake status makes iCloud available

    /// `-uitestICloudBackupUploaded`, the switch turned on: the Frequency row appears under it reading "Every 30 days"
    /// and the Back Up footnote gains the automatic sentence.
    @MainActor
    func testBackupAutomaticOnDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: signedInFake)
        turnAutomaticBackupOn()
        let footnote = exactText(availableBackUpFootnote + " " + automaticSentence)
        XCTAssertTrue(footnote.waitForExistence(timeout: UITestWait.element),
                      "the Back Up footnote with the automatic sentence, exactly")
        assertOnScreen(["backupAutomaticToggle", "backupFrequencyRow"])
        XCTAssertTrue(isOnSettingsScreen(footnote, in: app), "the Back Up footnote is on screen")
        shot("settings-22-backup-automatic-on-dark")
    }

    /// The same, with the Frequency menu open: the four options, each a button.
    @MainActor
    func testBackupFrequencyMenuDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: signedInFake)
        turnAutomaticBackupOn()
        openSettingsMenu(row: "backupFrequencyRow", showing: "Daily", in: app)
        for option in frequencyOptions {
            let items = app.buttons.matching(NSPredicate(format: "label == %@", option))
            XCTAssertTrue(settingsPoll(timeout: UITestWait.element) {
                items.allElementsBoundByIndex.contains { $0.exists && $0.isHittable }
            }, "the menu offers '\(option)' as a hittable button")
        }
        shot("settings-23-backup-frequency-menu-dark")

        // Pick "Every 30 days" so the menu closes.
        closeFrequencyMenu(byChoosing: "Every 30 days")
        XCTAssertEqual(settingsRowValue("backupFrequencyRow", among: frequencyOptions, in: app), "Every 30 days",
                       "the Frequency row reads Every 30 days")
    }

    /// Signed out of iCloud (the second launch has no fake status), with the switch on and "Every 30 days" saved: the
    /// switch and the Frequency row are dimmed, the Back Up to iCloud button too, and the footnote starts with the
    /// sign-in sentence and ends with the automatic one.
    @MainActor
    func testBackupAutomaticSignedOutDark() throws {
        continueAfterFailure = false
        openBackupScreen(fake: signedInFake)
        turnAutomaticBackupOn()
        app.terminate()

        app.launchArguments = ["-uitestKeepStore", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)

        let toggle = settingsElement("backupAutomaticToggle", in: app)
        XCTAssertTrue(toggle.appears(within: UITestWait.element), "the Automatic Backup switch")
        XCTAssertEqual(readSettingsSwitch("backupAutomaticToggle", in: app), true, "the saved switch is still on")
        XCTAssertFalse(settingsSwitch("backupAutomaticToggle", in: app).isEnabled, "signed out: the switch is not enabled")
        XCTAssertEqual(settingsRowValue("backupFrequencyRow", among: frequencyOptions, in: app), "Every 30 days",
                       "the saved frequency is still Every 30 days")
        let rowButtons = app.buttons.matching(identifier: "backupFrequencyRow").allElementsBoundByIndex
        XCTAssertFalse(rowButtons.contains { $0.isEnabled }, "signed out: no Frequency button is enabled")
        XCTAssertFalse(app.buttons["backupICloudBackUpRow"].isEnabled, "signed out: Back Up to iCloud is not enabled")
        let footnote = exactText(signInSentence + availableBackUpFootnote + " " + automaticSentence)
        XCTAssertTrue(footnote.waitForExistence(timeout: UITestWait.element),
                      "the signed-out Back Up footnote with the automatic sentence, exactly")
        assertOnScreen(["backupAutomaticToggle", "backupFrequencyRow"])
        XCTAssertTrue(isOnSettingsScreen(footnote, in: app), "the Back Up footnote is on screen")
        shot("settings-24-backup-automatic-signed-out-dark")
    }

    // MARK: - 10. The main screen's Backup and Restore row (dark) — the same fake status, or none (signed out)

    /// `-uitestICloudBackupUploaded`: a copy fully uploaded today — the row reads "Today".
    @MainActor
    func testMainBackupRowTodayDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupUploaded")
        assertMainBackupRow(reads: "Today")
        shot("settings-17-main-backup-today-dark")
    }

    /// `-uitestICloudBackupPreparing`: no copy (nothing is tapped, so the write that never returns never starts) — the
    /// row reads "Not backed up yet".
    @MainActor
    func testMainBackupRowNotBackedUpDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupPreparing")
        assertMainBackupRow(reads: "Not backed up yet")
        shot("settings-18-main-backup-not-backed-up-dark")
    }

    /// `-uitestICloudBackupUploading40`: a copy uploading at 40 — the row reads "Uploading…", with no percentage.
    @MainActor
    func testMainBackupRowUploadingDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupUploading40")
        assertMainBackupRow(reads: "Uploading…")
        let text = settingsRowText("settingsBackupRow", in: app)
        XCTAssertFalse(text.contains("%") || text.contains("40"), "the row shows no percentage — got '\(text)'")
        shot("settings-19-main-backup-uploading-dark")
    }

    /// `-uitestICloudBackupWaiting`: a copy present, not uploaded and not uploading — the row reads "Waiting to upload".
    @MainActor
    func testMainBackupRowWaitingDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupWaiting")
        assertMainBackupRow(reads: "Waiting to upload")
        shot("settings-20-main-backup-waiting-dark")
    }

    /// `-uitestICloudBackupUploadError`: a copy that couldn't upload because of an upload error — the row shows the
    /// orange "!", which XCUITest reads through its VoiceOver label, "Last backup failed".
    @MainActor
    func testMainBackupRowFailedDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupUploadError")
        assertMainBackupRow(reads: "Last backup failed")
        shot("settings-21-main-backup-failed-dark")
    }

    /// `-uitestICloudBackupFull`: a copy that couldn't upload because iCloud is full — the row reads "iCloud Full" (in
    /// orange, which only the picture shows), never the "!" and its VoiceOver label "Last backup failed".
    @MainActor
    func testMainBackupRowICloudFullDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupFull")
        assertMainBackupRow(reads: "iCloud Full")
        let text = settingsRowText("settingsBackupRow", in: app)
        XCTAssertFalse(text.contains("Last backup failed"), "iCloud full: not the mark — the row reads '\(text)'")
        let marks = settingsElement("settingsBackupRow", in: app).descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Last backup failed"))
        XCTAssertEqual(marks.count, 0, "iCloud full: no element labelled 'Last backup failed' in the row")
        shot("settings-29-main-backup-icloud-full-dark")
    }

    /// `-uitestICloudBackupPreparing`: no copy; Back Up to iCloud is tapped on the Backup and Restore screen and its
    /// write never returns — back on the main screen, the row reads "Preparing…" (words only, no spinner).
    @MainActor
    func testMainBackupRowPreparingDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupPreparing")
        assertMainBackupRow(reads: "Not backed up yet")
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        tapBackUpToICloud()
        assertStatus("Preparing…")
        goBackToSettings(from: "Backup and Restore", in: app)
        assertMainBackupRow(reads: "Preparing…")
        shot("settings-25-main-backup-preparing-dark")
    }

    /// No fake status: the simulator is signed out of iCloud — the row reads "iCloud Off".
    @MainActor
    func testMainBackupRowICloudOffDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: nil)
        assertMainBackupRow(reads: "iCloud Off")
        shot("settings-26-main-backup-icloud-off-dark")
    }

    /// `-uitestICloudBackupChecking`: signed in, and the reading of the copy does not return while the sheet is open —
    /// the row reads "Checking…" (words only, no spinner).
    @MainActor
    func testMainBackupRowCheckingDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupChecking")
        assertMainBackupRow(reads: "Checking…")
        shot("settings-27-main-backup-checking-dark")
    }

    /// `-uitestICloudBackupNoAnswer`: signed in, every reading gives no usable answer — the row reads "Unavailable";
    /// the Backup and Restore screen, opened after the picture, shows the Back Up to iCloud row with no status line.
    @MainActor
    func testMainBackupRowUnavailableDark() throws {
        continueAfterFailure = false
        openMainScreen(fake: "-uitestICloudBackupNoAnswer")
        assertMainBackupRow(reads: "Unavailable")
        shot("settings-28-main-backup-unavailable-dark")

        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app)
        XCTAssertTrue(app.buttons["backupICloudBackUpRow"].appears(within: UITestWait.element),
                      "the Back Up to iCloud row")
        // Give a status line time to appear (the screen's watch reads the copy every second) before asserting none.
        let status = settingsElement("backupICloudStatus", in: app)
        XCTAssertFalse(settingsPoll(timeout: 3) { status.exists },
                       "no usable answer: the Back Up to iCloud row has no status line — it reads "
                       + "'\(status.exists ? status.label : "nothing")'")
    }

    // MARK: - Helpers

    /// Launches with the seeded history, Health not asked, dark and the fake status `fake` — or, with `fake` nil, no
    /// fake status (the simulator is signed out of iCloud) — and opens Settings.
    @MainActor private func openMainScreen(fake: String?, file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-uitestSeedHistory", "-uitestHealthNotAsked", "-uitestDark"]
            + (fake.map { [$0] } ?? [])
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears",
                      file: file, line: line)
        openSettingsFromToday(app, file: file, line: line)
    }

    /// What every main-screen Backup and Restore picture shows: the row reads `value`; the bar "Settings" is there; the
    /// "Data" header is there, reads "data" and is on screen.
    @MainActor private func assertMainBackupRow(reads value: String, file: StaticString = #filePath,
                                                line: UInt = #line) {
        assertSettingsBackupRow(reads: value, in: app, file: file, line: line)
        XCTAssertTrue(app.navigationBars["Settings"].exists, "the bar 'Settings'", file: file, line: line)
        let header = settingsElement("settingsHeaderData", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: UITestWait.element), "the 'data' header", file: file, line: line)
        XCTAssertEqual(header.label.lowercased(), "data", file: file, line: line)
        XCTAssertTrue(isOnSettingsScreen(header, in: app), "the 'data' header is on screen — "
                      + settingsScreenFacts(header, in: app), file: file, line: line)
    }

    private let appearances = ["System", "Light", "Dark"]

    /// The Back Up footnote with iCloud available (the fake status makes it so).
    private let availableBackUpFootnote = "iCloud keeps your latest backup. Export saves a copy wherever you choose — "
        + "use it if iCloud is full or off. Voice recordings make a backup larger."

    /// The fake status that makes iCloud available with a fully uploaded copy (`ICloudBackupFakeStatus`).
    private let signedInFake = "-uitestICloudBackupUploaded"
    private let frequencyOptions = ["Daily", "Every 7 days", "Every 14 days", "Every 30 days"]
    private let signInSentence = "Sign into iCloud to back up or restore. "
    /// The sentence the Back Up footnote ends with while Automatic Backup is on (after one space).
    private let automaticSentence = "Priority One Workout backs up when you open it, once your last backup is older "
        + "than this — never during a workout."

    /// Turns the Automatic Backup switch on and checks that it reads on and the Frequency row reads "Every 30 days".
    @MainActor private func turnAutomaticBackupOn(file: StaticString = #filePath, line: UInt = #line) {
        setSettingsSwitch("backupAutomaticToggle", on: true, in: app, file: file, line: line)
        XCTAssertEqual(readSettingsSwitch("backupAutomaticToggle", in: app, file: file, line: line), true,
                       "the Automatic Backup switch reads on", file: file, line: line)
        XCTAssertEqual(settingsRowValue("backupFrequencyRow", among: frequencyOptions, in: app, file: file, line: line),
                       "Every 30 days", "the Frequency row reads Every 30 days", file: file, line: line)
    }

    /// With the Frequency menu open, taps its item `option` so the menu closes; fails the test when the menu is still
    /// open (its first item, "Daily", still a hittable button) 4 seconds after each of two taps — the item, then its
    /// centre by coordinate. (`pickSettingsMenuOption` returns at once, tapping no item, when the row already reads
    /// the option.)
    @MainActor private func closeFrequencyMenu(byChoosing option: String, file: StaticString = #filePath,
                                               line: UInt = #line) {
        func hittableItems(_ label: String) -> [XCUIElement] {
            app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
                .filter { $0.exists && $0.isHittable }
        }
        for attempt in 1...2 {
            guard let item = hittableItems(option).last else { break }
            if attempt == 1 {
                item.tap()
            } else {
                item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            if settingsPoll(timeout: 4, { hittableItems("Daily").isEmpty }) { return }
        }
        XCTFail("the Frequency menu did not close after choosing '\(option)'", file: file, line: line)
    }

    /// Launches with the seeded history, a safety copy, dark, and the fake status `fake`; opens Settings → Backup and
    /// Restore; and checks what every Back Up to iCloud picture shows: the button labelled exactly "Back Up to iCloud",
    /// the Automatic Backup switch (labelled exactly "Automatic Backup", off, on screen, with no Frequency row), and
    /// the Back Up footnote exactly, all on screen.
    @MainActor private func openBackupScreen(fake: String, file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-uitestSeedHistory", "-uitestSeedPreRestore", "-uitestDark", fake]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears",
                      file: file, line: line)
        openSettingsFromToday(app, file: file, line: line)
        openSettingsScreen(row: "settingsBackupRow", title: "Backup and Restore", in: app, file: file, line: line)
        let button = app.buttons["backupICloudBackUpRow"]
        XCTAssertTrue(button.appears(within: UITestWait.element), "the Back Up to iCloud button",
                      file: file, line: line)
        XCTAssertEqual(button.label, "Back Up to iCloud", "the button's label, exactly", file: file, line: line)
        let footnote = exactText(availableBackUpFootnote)
        XCTAssertTrue(footnote.appears(within: UITestWait.element), "the Back Up footnote, exactly",
                      file: file, line: line)
        let toggle = settingsSwitch("backupAutomaticToggle", in: app)
        XCTAssertTrue(toggle.appears(within: UITestWait.element), "the Automatic Backup switch",
                      file: file, line: line)
        XCTAssertEqual(toggle.label, "Automatic Backup", "the switch's label, exactly", file: file, line: line)
        XCTAssertEqual(readSettingsSwitch("backupAutomaticToggle", in: app, file: file, line: line), false,
                       "the switch reads off", file: file, line: line)
        XCTAssertFalse(settingsElement("backupFrequencyRow", in: app).exists, "no Frequency row while the switch is off",
                       file: file, line: line)
        XCTAssertTrue(isOnSettingsScreen(button, in: app), "the button is on screen", file: file, line: line)
        XCTAssertTrue(isOnSettingsScreen(toggle, in: app), "the Automatic Backup switch is on screen",
                      file: file, line: line)
        XCTAssertTrue(isOnSettingsScreen(footnote, in: app), "the Back Up footnote is on screen", file: file, line: line)
    }

    /// Waits until the Back Up to iCloud row's status line reads exactly `expected`; fails the test when it doesn't.
    @MainActor private func assertStatus(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let status = settingsElement("backupICloudStatus", in: app)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { status.exists && status.label == expected },
                      "the Back Up to iCloud status reads '\(expected)' — it reads "
                      + "'\(status.exists ? status.label : "nothing")'", file: file, line: line)
    }

    /// Taps Back Up to iCloud once it can be tapped; fails the test when it never can.
    @MainActor private func tapBackUpToICloud(file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["backupICloudBackUpRow"]
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { button.exists && button.isEnabled && button.isHittable },
                      "Back Up to iCloud can be tapped", file: file, line: line)
        button.tap()
    }

    /// Each element carrying one of `ids`, and the Back Up to iCloud button, is on screen.
    @MainActor private func assertOnScreen(_ ids: [String], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(isOnSettingsScreen(app.buttons["backupICloudBackUpRow"], in: app), "the button is on screen",
                      file: file, line: line)
        for id in ids {
            XCTAssertTrue(isOnSettingsScreen(settingsElement(id, in: app), in: app), "'\(id)' is on screen",
                          file: file, line: line)
        }
    }

    /// The top of the main screen: the bar "Settings", "Done", the General and Workouts headers and their six rows,
    /// each on screen.
    @MainActor private func assertTopOfMainScreen(_ a: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(a.navigationBars["Settings"].exists, "the bar 'Settings'", file: file, line: line)
        XCTAssertTrue(a.buttons["Done"].exists, "the 'Done' button", file: file, line: line)
        for (id, words) in [("settingsHeaderGeneral", "general"), ("settingsHeaderWorkouts", "workouts")] {
            let header = settingsElement(id, in: a)
            XCTAssertTrue(header.waitForExistence(timeout: UITestWait.element), "the '\(words)' header",
                          file: file, line: line)
            XCTAssertEqual(header.label.lowercased(), words, file: file, line: line)
        }
        for id in ["settingsUnitsRow", "settingsAppearanceRow", "barWeightField",
                   "settingsRoutinesRow", "settingsCustomExercisesRow", "settingsBodyWeightRow"] {
            XCTAssertTrue(isOnSettingsScreen(settingsElement(id, in: a), in: a), "'\(id)' is on screen",
                          file: file, line: line)
        }
    }

    /// The Apple Health row on the main screen, with Health Not Connected: it exists, it is on screen as the picture
    /// shows it (no scrolling here — a row that is not on screen fails), it names "Apple Health", and it reads exactly
    /// "Not Connected".
    @MainActor private func assertAppleHealthRowNotConnected(_ a: XCUIApplication, file: StaticString = #filePath,
                                                             line: UInt = #line) {
        let id = "settingsAppleHealthRow"
        let row = settingsElement(id, in: a)
        XCTAssertTrue(row.exists, "the Apple Health row exists", file: file, line: line)
        XCTAssertTrue(isOnSettingsScreen(row, in: a), "the Apple Health row is on screen", file: file, line: line)
        let text = settingsRowText(id, in: a)
        XCTAssertTrue(text.contains("Apple Health"), "the Apple Health row — got '\(text)'", file: file, line: line)
        let healthValues = ["Connected", "Not Connected", "Off", "Unavailable", "Reading\u{2026}"]
        XCTAssertEqual(currentSettingsRowValue(id, among: healthValues, in: a), "Not Connected",
                       "the Apple Health row reads Not Connected — got '\(text)'", file: file, line: line)
    }

    /// A static text whose label is exactly `text` (an NSPredicate: XCUITest refuses a subscript lookup by a long
    /// string).
    @MainActor private func exactText(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    @MainActor private func closeSettings() {
        closeSettingsIn(app)
    }
    @MainActor private func closeSettingsIn(_ a: XCUIApplication) {
        let done = a.buttons["Done"]
        if done.appears(within: 2) { done.tap() }
        _ = a.staticTexts["FitLog"].waitForExistence(timeout: 3)
    }

    @MainActor private func openWorkout() {
        let fab = app.buttons["Start Workout"]
        if fab.appears(within: 3) { fab.tap() }
        // Wait for the logger to appear (exercise picker or set input)
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 4)
    }

    @MainActor private func dismissWorkout() {
        // Swipe down to dismiss fullScreenCover
        app.swipeDown()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
