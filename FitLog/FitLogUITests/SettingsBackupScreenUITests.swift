import XCTest

/// Settings → Backup and Restore (docs/features/settings-export.md, "The Settings screen"): three groups in order —
/// Back Up, Restore, Add Workouts — with their rows and footnotes, the two iCloud rows not tappable while the simulator
/// is signed out of iCloud, none of the old cards' headers or labels, and Add from a Backup File opening the file
/// picker. Not a screenshot test.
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
        let order = ["backupHeaderBackUp", "backupICloudBackUpRow", "backupExportRow", "backupIncludeAudioToggle",
                     "backupHeaderRestore", "backupICloudRestoreRow", "backupRestoreFromFileRow", "backupUndoRow",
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

    // MARK: - Helpers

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
