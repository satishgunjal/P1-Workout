import XCTest
import SwiftData
@testable import FitLog

/// iCloud backup (Build A — write/transport). Real iCloud sync is device-only (Tier-2) and not
/// exercised here; these pin the SIM-testable contract: the mockable availability rule, the fixed
/// single-latest package name, that the transported package is the EXISTING `exportContainer` output
/// (reuse, not a reimplementation), that the iCloud-bound copy is NOT `.complete` (IC2, where
/// observable), and the coordinated single-latest OVERWRITE (via local URLs — no iCloud needed).
final class ICloudBackupTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ICloudBackupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    // MARK: single-latest fixed name + container id

    func testFixedNames() {
        XCTAssertEqual(ICloudBackup.backupPackageName, "FitLogBackup.fitlogbackup")
        XCTAssertEqual(ICloudBackup.containerIdentifier, "iCloud.com.satish.FitLog")
    }

    // MARK: availability (mockable)

    func testAvailable_reflectsTokenPresence() {
        XCTAssertTrue(ICloudBackup.available(token: NSObject()))
        XCTAssertFalse(ICloudBackup.available(token: nil))
    }

    // MARK: reuses exportContainer (not a reimplementation)

    func testTransportedPackage_isTheExistingExportContainerOutput() throws {
        let ctx = try makeStore()
        let tmp = try makeTempDir()
        // The helper builds the package by calling THIS exact API into a `.fitlogbackup` dir.
        let pkg = tmp.appendingPathComponent(ICloudBackup.backupPackageName, isDirectory: true)
        try BackupService(context: ctx, includeAudio: false).isolated(sandbox).exportContainer(to: pkg)

        let payload = pkg.appendingPathComponent(BackupService.payloadFilename)
        XCTAssertTrue(FileManager.default.fileExists(atPath: payload.path),
                      "the transported package is the 4.0 container built by exportContainer (payload.json present)")
        // Probe only schemaVersion (a partial Decodable) so the assertion isn't coupled to the
        // payload's `.iso8601` date-encoding strategy — proves it's the 4.0 container.
        struct VersionProbe: Decodable { let schemaVersion: String }
        let probe = try JSONDecoder().decode(VersionProbe.self, from: Data(contentsOf: payload))
        XCTAssertEqual(probe.schemaVersion, BackupService.currentFormatVersion, "must be the 4.0 payload")
    }

    // MARK: IC2 — iCloud-bound copy is NOT .complete (where observable)

    func testICloudBoundCopy_isNotCompleteProtected() throws {
        let ctx = try makeStore()
        let tmp = try makeTempDir()
        let pkg = tmp.appendingPathComponent(ICloudBackup.backupPackageName, isDirectory: true)
        try BackupService(context: ctx, includeAudio: false).isolated(sandbox).exportContainer(to: pkg)

        let payload = pkg.appendingPathComponent(BackupService.payloadFilename)
        let prot = try FileManager.default.attributesOfItem(atPath: payload.path)[.protectionKey] as? FileProtectionType
        // On the simulator .protectionKey is typically absent (nil) → trivially not .complete; on device
        // it inherits the container default, never .complete. Either way the iCloud copy must NOT be
        // .complete, so iCloud's upload daemon can read it while the device is locked (IC2).
        XCTAssertNotEqual(prot, .complete)
    }

    // MARK: single-latest OVERWRITE (coordinated replace, local URLs — no iCloud)

    func testReplacePackage_overwritesExistingDestination() throws {
        let root = try makeTempDir()
        let fm = FileManager.default

        // src = the "new" package with a marker file.
        let src = root.appendingPathComponent("src.fitlogbackup", isDirectory: true)
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try "new".data(using: .utf8)!.write(to: src.appendingPathComponent("payload.json"))

        // dest = a pre-existing "old latest" that must be fully replaced.
        let dest = root.appendingPathComponent(ICloudBackup.backupPackageName, isDirectory: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        try "old".data(using: .utf8)!.write(to: dest.appendingPathComponent("payload.json"))
        try "stale".data(using: .utf8)!.write(to: dest.appendingPathComponent("stale.txt"))

        try ICloudBackup.replacePackage(from: src, to: dest)

        let restored = try String(contentsOf: dest.appendingPathComponent("payload.json"), encoding: .utf8)
        XCTAssertEqual(restored, "new", "the latest must be overwritten by the new package")
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("stale.txt").path),
                       "overwrite must fully replace, not merge, the previous package")
    }

    // MARK: IC3 download-gate (Build B) — mockable, no real iCloud

    func testAwaitDownload_alreadyCurrent_returnsWithoutTriggeringDownload() async throws {
        var started = false
        try await ICloudBackup.awaitDownload(
            status: { .current },
            startDownload: { started = true },
            maxPolls: 5, poll: { _ in }
        )
        XCTAssertFalse(started, "an already-local package must NOT trigger a download")
    }

    func testAwaitDownload_becomesCurrent_triggersOnceThenReturns() async throws {
        var started = 0
        var polls = 0
        try await ICloudBackup.awaitDownload(
            status: { polls += 1; return polls >= 3 ? .current : .notDownloaded },
            startDownload: { started += 1 },
            maxPolls: 10, poll: { _ in }
        )
        XCTAssertEqual(started, 1, "a placeholder must trigger the download exactly once, then wait for .current")
    }

    func testAwaitDownload_neverCurrent_throwsDownloadFailed() async {
        do {
            try await ICloudBackup.awaitDownload(
                status: { .notDownloaded },
                startDownload: {},
                maxPolls: 3, poll: { _ in }
            )
            XCTFail("a package that never becomes local must throw .downloadFailed (so restore is NOT reached)")
        } catch {
            XCTAssertEqual(error as? ICloudBackup.CloudError, .downloadFailed)
        }
    }

    // MARK: locate → no-backup-found (Build B)

    func testIsUbiquitousItemPresent_falseWhenAbsent_trueWhenPresent() throws {
        let dir = try makeTempDir()
        let pkg = dir.appendingPathComponent(ICloudBackup.backupPackageName, isDirectory: true)
        XCTAssertFalse(ICloudBackup.isUbiquitousItemPresent(at: pkg),
                       "absent package → not present (restore surfaces the informational no-backup-found)")
        try FileManager.default.createDirectory(at: pkg, withIntermediateDirectories: true)
        XCTAssertTrue(ICloudBackup.isUbiquitousItemPresent(at: pkg), "downloaded package → present")
    }
}
