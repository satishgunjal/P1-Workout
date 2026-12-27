import XCTest

/// Settings → Coach (docs/features/settings-export.md, "The Settings screen"): five groups in order — Permissions,
/// Usage, Memory, Conversation, Data — each with its controls and footnote (Permissions: the Workout Data and Health
/// Data switches, both off on a clean launch, and — nothing picked, so the app's default provider — the Anthropic
/// footnote), and Delete All Coach Data's alert with exactly
/// Cancel and Delete. Not a screenshot test. It never taps a switch, Delete, "Clear" or the stepper: each writes
/// consent or the simulator's real UserDefaults (the switches' alerts are `SettingsCoachPermissionsUITests`').
final class SettingsCoachScreenUITests: XCTestCase {

    /// Each header's words, compared lowercased.
    private let headerWords = [
        "coachHeaderPermissions": "permissions",
        "coachHeaderUsage": "usage", "coachHeaderMemory": "memory",
        "coachHeaderConversation": "conversation", "coachHeaderData": "data"
    ]
    private let permissionsFootnote = "What Coach may send to Anthropic's Claude API to answer your questions. "
        + "Turning Health Data off also clears your Coach conversation."
    private let usageFootnote = "An estimate from this app's own usage, not a bill. The limit stops Coach on this "
        + "device only — reinstalling resets it. Set $0 to pause Coach."
    private let memoryFootnote = "Coach uses these facts on every question."
    private let conversationFootnote = "Hides your Coach conversation from the screen and from what Coach reads next. "
        + "Your rated answers are kept, and this can't be undone here."
    private let dataFootnote = "Permanently deletes your Coach conversation history and any saved diagnostic runs. "
        + "Your stored memory facts, consent, and other settings are kept — delete individual facts in Coach Memory "
        + "above. This can't be undone."
    private let deleteAlertMessage = "This permanently deletes your Coach conversation history and any saved "
        + "diagnostic runs. Your stored memory facts (delete those in Coach Memory), your consent, and your settings "
        + "are kept. It also resets this month's Coach usage figure, since that's calculated from the deleted "
        + "conversation. This can't be undone."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCoachScreen_fiveGroupsInOrder_theirControls_andTheDeleteAlert() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestClean"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)

        // One walk, top to bottom: each header, then its rows — so each control sits under its own header and above
        // the next one.
        let order = ["coachHeaderPermissions", "coachWorkoutDataToggle", "coachHealthDataToggle",
                     "coachPermissionsFootnote",
                     "coachHeaderUsage", "coachUsageHeadline", "coachUsageDetail",
                     "coachHeaderMemory", "coachMemoryRow",
                     "coachHeaderConversation", "clearConversationButton",
                     "coachHeaderData", "deleteAllCoachDataButton"]
        var reachedHeaders: [String] = []
        walkSettingsList(order, in: app, onReach: { id, element in
            if let words = headerWords[id] {
                XCTAssertEqual(element.label.lowercased(), words, "the header '\(words)'")
                reachedHeaders.append(id)
            }
            switch id {
            case "coachWorkoutDataToggle", "coachHealthDataToggle":
                let label = id == "coachWorkoutDataToggle" ? "Workout Data" : "Health Data"
                let toggle = settingsSwitch(id, in: app)
                XCTAssertTrue(toggle.exists, "the '\(id)' switch")
                XCTAssertEqual(toggle.label, label, "the '\(id)' switch's label")
                XCTAssertEqual(readSettingsSwitch(id, in: app), false, "'\(label)' reads off on a clean launch")
            case "coachPermissionsFootnote":
                XCTAssertEqual(element.label, permissionsFootnote, "the Permissions footnote (Anthropic), exactly")
            case "coachUsageHeadline":
                // The limit is whatever an earlier test left in UserDefaults, so no fixed figure.
                XCTAssertNotNil(element.label.range(
                    of: #"^About \$\d+(\.\d\d)? of \$\d+(\.\d\d)? used this month$"#, options: .regularExpression),
                    "the headline 'About $X of $Y used this month' — got '\(element.label)'")
            case "coachHeaderMemory":
                // A SwiftUI Stepper's buttons may carry "<id>-Increment" / "<id>-Decrement" rather than the plain
                // identifier.
                let stepper = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier BEGINSWITH %@", "coachUsageCapStepper")).firstMatch
                XCTAssertTrue(stepper.exists, "the 'coachUsageCapStepper' stepper")
                let limit = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS %@", "Monthly limit · $")).firstMatch
                XCTAssertTrue(limit.exists, "the 'Monthly limit · $…' label")
                let detail = settingsElement("coachUsageDetail", in: app)
                XCTAssertGreaterThan(limit.frame.minY, detail.frame.minY, "the limit sits below the detail line")
                XCTAssertLessThan(limit.frame.minY, element.frame.minY, "the limit sits above the Memory header")
                XCTAssertTrue(exactText(usageFootnote, in: app).exists, "the Usage footnote, exactly")
            case "coachMemoryRow":
                let text = settingsRowText(id, in: app)
                XCTAssertTrue(text.contains("What Coach Remembers"), "the Memory row's name — got '\(text)'")
                XCTAssertTrue(text.contains("None"), "an empty store reads None — got '\(text)'")
            case "coachHeaderConversation":
                XCTAssertTrue(exactText(memoryFootnote, in: app).exists, "the Memory footnote, exactly")
            case "clearConversationButton":
                let button = app.buttons["clearConversationButton"]
                XCTAssertTrue(button.exists, "the 'clearConversationButton' button")
                XCTAssertEqual(button.label, "Clear Conversation")
            case "coachHeaderData":
                XCTAssertTrue(exactText(conversationFootnote, in: app).exists, "the Conversation footnote, exactly")
            case "deleteAllCoachDataButton":
                let button = app.buttons["deleteAllCoachDataButton"]
                XCTAssertTrue(button.exists, "the 'deleteAllCoachDataButton' button")
                XCTAssertEqual(button.label, "Delete All Coach Data")
            default:
                break
            }
        })
        XCTAssertEqual(reachedHeaders, ["coachHeaderPermissions", "coachHeaderUsage", "coachHeaderMemory",
                                        "coachHeaderConversation", "coachHeaderData"], "the five headers, in order")

        let dataNote = exactText(dataFootnote, in: app)
        bringOnSettingsScreen(dataNote, in: app)
        XCTAssertTrue(dataNote.exists, "the Data footnote, exactly")

        // The alert, then Cancel — never Delete.
        let deleteButton = app.buttons["deleteAllCoachDataButton"]
        XCTAssertTrue(waitUntilHittable(deleteButton, timeout: UITestWait.element), "Delete All Coach Data can be tapped")
        deleteButton.tap()
        let alert = assertConfirmationAlert("Delete all Coach data?", message: deleteAlertMessage, action: "Delete",
                                            in: app)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(waitUntilHittable(cancel, timeout: UITestWait.element), "the alert has settled")
        cancel.tap()
        XCTAssertTrue(alert.disappears(within: UITestWait.element), "Cancel closes the alert")
        XCTAssertTrue(app.navigationBars["Coach"].exists, "still on the Coach screen")
    }

    // MARK: - Helpers

    /// A static text whose label is exactly `text` (an NSPredicate: XCUITest refuses a subscript lookup by a long
    /// string).
    @MainActor private func exactText(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }
}
