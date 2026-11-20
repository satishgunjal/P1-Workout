import XCTest
import SwiftData
import SwiftUI
@testable import FitLog

/// The Backup and Restore screen's four data-changing calls, `SettingsBackupActions`
/// (docs/features/settings-export.md, "The Settings screen"): each reports to the main screen exactly once, only after
/// its call succeeded, and the main screen's answer — `SettingsBackupActions.barWeightReload(for:)` — reloads the Bar
/// Weight field, so a typed bar not yet saved is dropped and `save()` then writes nothing. A failed call reports
/// nothing and leaves the typed bar as it was.
///
/// Every service here is `.isolated(sandbox)` and every field is built on the sandbox's own defaults ((ga)), never
/// `.standard`; the tripwire is armed first in `setUp`. Stored kilograms are compared exactly.
@MainActor
final class SettingsBackupActionsTests: XCTestCase {

    private var sandbox: TestSandbox!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Helpers

    /// The Bar Weight field the report reaches — a reference, so the `Binding` the app's handler takes can read and
    /// write it.
    @MainActor final class FieldBox {
        var field: BarWeightField
        init(_ field: BarWeightField) { self.field = field }
    }

    /// The number of reports received.
    @MainActor final class Counter { var calls = 0 }

    /// The report built from the app's own handler over a binding on `box.field`, wrapped only to count its calls.
    struct Report {
        let box: FieldBox
        let counter: Counter
        let onDataReplaced: () -> Void
    }

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SettingsBackupActionsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Exports a backup container to `url` while the sandbox's defaults hold bar 15.0 kg and unit "kg" (one finished
    /// workout in it), then sets the sandbox's defaults to bar 20.41 kg and unit "lbs" — the settings the field opens on.
    private func exportContainer(to url: URL) throws {
        sandbox.defaults.set(15.0, forKey: UserDefaultsKeys.barWeightKg)
        sandbox.defaults.set("kg", forKey: UserDefaultsKeys.displayUnit)
        let source = try makeStore()
        source.insert(WorkoutSession(dayKey: "2001-01-01", status: "finished"))
        try source.save()
        try BackupService(context: source).isolated(sandbox).exportContainer(to: url)
        setOpeningSettings()
    }

    /// Bar 20.41 kg and unit "lbs" in the sandbox's defaults.
    private func setOpeningSettings() {
        sandbox.defaults.set(20.41, forKey: UserDefaultsKeys.barWeightKg)
        sandbox.defaults.set("lbs", forKey: UserDefaultsKeys.displayUnit)
    }

    /// A field on the sandbox's defaults with "50" typed, and the report: the app's handler,
    /// `SettingsBackupActions.barWeightReload(for:)`, over a binding on that field, wrapped only to count calls.
    private func makeReport() -> Report {
        var field = BarWeightField(defaults: sandbox.defaults)
        field.userTyped("50")
        let box = FieldBox(field)
        let counter = Counter()
        let reload = SettingsBackupActions.barWeightReload(for: Binding(get: { box.field }, set: { box.field = $0 }))
        return Report(box: box, counter: counter, onDataReplaced: { counter.calls += 1; reload() })
    }

    /// The actions on a fresh store, its service isolated to the sandbox (its safety copies in `snapshots`, or the
    /// sandbox's own folder).
    private func makeActions(_ report: Report, snapshots: URL? = nil) throws -> SettingsBackupActions {
        var service = BackupService(context: try makeStore(), audioDirectoryOverride: try makeTempDir())
        if let snapshots { service.snapshotLocation = sandbox.snapshotLocation(at: snapshots) }
        return SettingsBackupActions(service: service.isolated(sandbox), onDataReplaced: report.onDataReplaced)
    }

    /// The bar stored in the sandbox's defaults, exactly, or nil when absent.
    private func storedBar() -> Double? {
        sandbox.defaults.object(forKey: UserDefaultsKeys.barWeightKg) as? Double
    }

    /// One report; the field reads "15" in "kg"; after `save()` the stored bar is exactly 15.0.
    private func assertReloadedTo15Kg(_ report: Report, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(report.counter.calls, 1, "exactly one report", file: file, line: line)
        XCTAssertEqual(report.box.field.text, "15", "the field shows the restored bar", file: file, line: line)
        XCTAssertEqual(report.box.field.unit, "kg", "in the restored unit", file: file, line: line)
        report.box.field.save()
        XCTAssertEqual(storedBar(), 15.0, "save writes nothing: the restored bar stays", file: file, line: line)
    }

    struct ICloudTestError: Error {}

    // MARK: - Success: one report, the typed bar dropped

    func testRestoreFromAFile_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing() throws {
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try exportContainer(to: container)
        let report = makeReport()
        let actions = try makeActions(report)

        try actions.restoreFromFile(at: container)

        assertReloadedTo15Kg(report)
    }

    func testAddFromABackupFile_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing() throws {
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try exportContainer(to: container)
        let report = makeReport()
        let actions = try makeActions(report)

        try actions.addFromBackupFile(at: container)

        assertReloadedTo15Kg(report)
    }

    func testUndoLastRestore_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing() throws {
        // The container seeded as a trusted safety copy: `pre-restore-<seconds>` in the sandbox's snapshot folder.
        try exportContainer(to: sandbox.snapshots.appendingPathComponent("pre-restore-1700000000", isDirectory: true))
        let report = makeReport()
        let actions = try makeActions(report, snapshots: sandbox.snapshots)

        try actions.undoLastRestore()

        assertReloadedTo15Kg(report)
    }

    func testRestoreFromICloud_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing() async throws {
        setOpeningSettings()
        let report = makeReport()
        var actions = try makeActions(report)
        let defaults = sandbox.defaults
        actions.iCloudRestore = { _ in
            defaults.set(15.0, forKey: UserDefaultsKeys.barWeightKg)
            defaults.set("kg", forKey: UserDefaultsKeys.displayUnit)
        }

        try await actions.restoreFromICloud()

        assertReloadedTo15Kg(report)
    }

    // MARK: - Failure: no report, the typed bar stays

    func testFailedRestoreImportUndoAndICloudRestore_reportNothing_andTheTypedBarStays() async throws {
        setOpeningSettings()
        let emptyFolder = try makeTempDir()      // no payload.json: the restore and the import both throw
        let noSafetyCopy = try makeTempDir()     // no `pre-restore-<seconds>` folder: the undo throws

        let calls: [(String, @MainActor (SettingsBackupActions) async throws -> Void)] = [
            ("Restore from a File", { @MainActor actions in try actions.restoreFromFile(at: emptyFolder) }),
            ("Add from a Backup File", { @MainActor actions in try actions.addFromBackupFile(at: emptyFolder) }),
            ("Undo Last Restore", { @MainActor actions in try actions.undoLastRestore() }),
            ("Restore from iCloud", { @MainActor actions in try await actions.restoreFromICloud() }),
        ]
        for (name, call) in calls {
            let report = makeReport()
            var actions = try makeActions(report, snapshots: noSafetyCopy)
            actions.iCloudRestore = { _ in throw ICloudTestError() }

            do {
                try await call(actions)
                XCTFail("\(name): the call should throw")
            } catch {}

            XCTAssertEqual(report.counter.calls, 0, "\(name): no report")
            XCTAssertEqual(report.box.field.text, "50", "\(name): the typed bar stays")
            report.box.field.save()
            XCTAssertEqual(storedBar(), UnitConversion.fromDisplay(50, unit: "lbs"),
                           "\(name): save then stores the typed 50 lbs, exactly")
            setOpeningSettings()
        }
    }
}
