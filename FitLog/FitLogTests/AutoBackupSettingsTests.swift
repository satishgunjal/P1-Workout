import XCTest
import SwiftData
@testable import FitLog

/// The automatic iCloud backup's three device preferences, `AutoBackupSettings`
/// (docs/features/settings-export.md, "iCloud backup and restore"): the Frequency menu's four options in order and the
/// default; that the three preferences are not in a backup and that a restore or an import leaves them as they were;
/// and the DEBUG-simulator reset on a UI-test launch. Every test uses its own UserDefaults suite and sandbox ((ga)) —
/// never `UserDefaults.standard` and never `AutoBackupSettings.store`.
@MainActor
final class AutoBackupSettingsTests: XCTestCase {

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoBackupSettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    /// Sets the three whitelisted settings FIRST, then the three automatic-backup preferences.
    private func fill(_ defaults: UserDefaults, unit: String, appearance: String, barWeightKg: Double,
                      enabled: Bool, days: Int, day: String) {
        defaults.set(unit, forKey: UserDefaultsKeys.displayUnit)
        defaults.set(appearance, forKey: UserDefaultsKeys.appearance)
        defaults.set(barWeightKg, forKey: UserDefaultsKeys.barWeightKg)
        defaults.set(enabled, forKey: UserDefaultsKeys.autoBackupEnabled)
        defaults.set(days, forKey: UserDefaultsKeys.autoBackupFrequencyDays)
        defaults.set(day, forKey: UserDefaultsKeys.autoBackupLastAttemptDay)
    }

    /// The test's own target — an empty in-memory store and a sandbox whose suite holds the target's values: the
    /// whitelisted settings the restore or the import will overwrite, and the three preferences it must leave alone.
    private func makeTarget() throws -> (context: ModelContext, sandbox: TestSandbox) {
        let sandbox = try makeTestSandbox()
        fill(sandbox.defaults, unit: "lbs", appearance: "light", barWeightKg: 20.0,
             enabled: true, days: 14, day: "target-day")
        return (try makeStore(), sandbox)
    }

    private func assertTargetPreferencesUntouched(_ defaults: UserDefaults, _ what: String,
                                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(defaults.object(forKey: UserDefaultsKeys.autoBackupEnabled) as? Bool, true,
                       "\(what): the switch is as it was", file: file, line: line)
        XCTAssertEqual(defaults.object(forKey: UserDefaultsKeys.autoBackupFrequencyDays) as? Int, 14,
                       "\(what): the frequency is as it was", file: file, line: line)
        XCTAssertEqual(defaults.string(forKey: UserDefaultsKeys.autoBackupLastAttemptDay), "target-day",
                       "\(what): the day of the last attempt is as it was", file: file, line: line)
    }

    private func assertSourceSettingsApplied(_ defaults: UserDefaults, _ what: String,
                                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(defaults.string(forKey: UserDefaultsKeys.displayUnit), "kg",
                       "\(what): the backup's units were applied", file: file, line: line)
        XCTAssertEqual(defaults.string(forKey: UserDefaultsKeys.appearance), "dark",
                       "\(what): the backup's appearance was applied", file: file, line: line)
        XCTAssertEqual(defaults.double(forKey: UserDefaultsKeys.barWeightKg), 16.0,
                       "\(what): the backup's bar weight was applied", file: file, line: line)
    }

    // MARK: - The options

    func testOptions_areExactlyDailyAnd7And14And30Days_inOrder_andTheDefaultIs30Days() {
        XCTAssertEqual(AutoBackupSettings.options, [
            AutoBackupSettings.Option(days: 1, label: "Daily"),
            AutoBackupSettings.Option(days: 7, label: "Every 7 days"),
            AutoBackupSettings.Option(days: 14, label: "Every 14 days"),
            AutoBackupSettings.Option(days: 30, label: "Every 30 days"),
        ])
        XCTAssertEqual(AutoBackupSettings.defaultFrequencyDays, 30)
        XCTAssertTrue(AutoBackupSettings.options.map(\.days).contains(AutoBackupSettings.defaultFrequencyDays),
                      "the default is one of the options")
    }

    // MARK: - Not in a backup; a restore or an import leaves them as they were

    func testTheThreePreferences_areNotInABackup_andARestoreOrAnImportLeavesThemAsTheyWere() throws {
        // The SOURCE: whitelisted settings plus the three preferences (false, 987654, a sentinel string).
        let sourceSandbox = try makeTestSandbox()
        fill(sourceSandbox.defaults, unit: "kg", appearance: "dark", barWeightKg: 16.0,
             enabled: false, days: 987654, day: "auto-backup-day-sentinel")
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: try makeStore(), includeAudio: false).isolated(sourceSandbox)
            .exportContainer(to: container)

        // (a) Not in the backup: the settings object holds exactly the three whitelisted keys, and the file's text holds
        // none of the three keys' names nor the two values.
        let payloadURL = container.appendingPathComponent("payload.json")
        let text = String(decoding: try Data(contentsOf: payloadURL), as: UTF8.self)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: payloadURL)) as? [String: Any])
        let settings = try XCTUnwrap(object["settings"] as? [String: Any], "the payload carries a settings object")
        XCTAssertEqual(Set(settings.keys), ["displayUnit", "appearance", "barWeightKg"],
                       "the settings are exactly the three whitelisted keys")
        XCTAssertEqual(settings["displayUnit"] as? String, "kg")
        XCTAssertEqual(settings["appearance"] as? String, "dark")
        XCTAssertEqual(settings["barWeightKg"] as? Double, 16.0)
        for key in [UserDefaultsKeys.autoBackupEnabled, UserDefaultsKeys.autoBackupFrequencyDays,
                    UserDefaultsKeys.autoBackupLastAttemptDay] {
            XCTAssertFalse(text.contains(key), "payload.json does not hold the key '\(key)'")
        }
        XCTAssertFalse(text.contains("987654"), "payload.json does not hold the frequency's value")
        XCTAssertFalse(text.contains("auto-backup-day-sentinel"), "payload.json does not hold the day's value")

        // (b) A restore applies the whitelisted settings (the control) and leaves the three preferences.
        let restoreTarget = try makeTarget()
        try BackupService(context: restoreTarget.context).isolated(restoreTarget.sandbox).restoreReplace(from: container)
        assertSourceSettingsApplied(restoreTarget.sandbox.defaults, "restore")
        assertTargetPreferencesUntouched(restoreTarget.sandbox.defaults, "restore")

        // (c) An import does the same, on a fresh target.
        let importTarget = try makeTarget()
        try BackupService(context: importTarget.context).isolated(importTarget.sandbox).importBackup(at: container)
        assertSourceSettingsApplied(importTarget.sandbox.defaults, "import")
        assertTargetPreferencesUntouched(importTarget.sandbox.defaults, "import")
    }

    // MARK: - The UI-test reset

    #if DEBUG && targetEnvironment(simulator)
    func testUITestReset_removesTheThreePreferences_onlyOnAUITestLaunchWithoutKeepStore() {
        let other = "someOtherKey"
        func fillSuite(_ defaults: UserDefaults) {
            defaults.set(true, forKey: UserDefaultsKeys.autoBackupEnabled)
            defaults.set(7, forKey: UserDefaultsKeys.autoBackupFrequencyDays)
            defaults.set("a-day", forKey: UserDefaultsKeys.autoBackupLastAttemptDay)
            defaults.set("kept", forKey: other)
        }
        func presentKeys(_ defaults: UserDefaults) -> [String] {
            (AutoBackupSettings.keys + [other]).filter { defaults.object(forKey: $0) != nil }
        }

        let uiTestLaunch = makeTestDefaults()
        fillSuite(uiTestLaunch)
        AutoBackupSettings.resetForUITestLaunch(arguments: ["-uitestClean"], in: uiTestLaunch)
        XCTAssertEqual(presentKeys(uiTestLaunch), [other], "a UI-test launch removes exactly the three")
        XCTAssertEqual(uiTestLaunch.string(forKey: other), "kept", "the other key keeps its value")

        let keepStore = makeTestDefaults()
        fillSuite(keepStore)
        AutoBackupSettings.resetForUITestLaunch(arguments: ["-uitestClean", "-uitestKeepStore"], in: keepStore)
        XCTAssertEqual(presentKeys(keepStore), AutoBackupSettings.keys + [other],
                       "with -uitestKeepStore nothing is removed")

        let plain = makeTestDefaults()
        fillSuite(plain)
        AutoBackupSettings.resetForUITestLaunch(arguments: [], in: plain)
        XCTAssertEqual(presentKeys(plain), AutoBackupSettings.keys + [other], "a launch with no arguments removes nothing")
    }
    #endif
}
