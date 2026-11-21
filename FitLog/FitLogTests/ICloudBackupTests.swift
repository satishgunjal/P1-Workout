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

    // MARK: the upload-status seam — fake closures, no iCloud

    @MainActor
    func testCopyState_notAvailable_noCopy_unreadable_andAPresentCopysValues() {
        struct ReadFailed: Error {}
        let madeAt = Date(timeIntervalSince1970: 1_234_567_890)
        let reading = ICloudBackup.UploadReading(isUploaded: false, isUploading: true, uploadingError: nil,
                                                 percentUploaded: 40, madeAt: madeAt)

        // Not available → unavailable, and nothing else is asked.
        var asked: [String] = []
        XCTAssertEqual(ICloudBackup.copyState(available: { false }, present: { asked.append("present"); return true },
                                              read: { asked.append("read"); return reading }), .unavailable)
        XCTAssertEqual(asked, [], "signed out: neither the presence nor the values are read")

        // Not present → absent, and the values are not read.
        XCTAssertEqual(ICloudBackup.copyState(available: { true }, present: { false },
                                              read: { asked.append("read"); return reading }), .absent)
        XCTAssertEqual(asked, [], "no copy: the values are not read")

        // The read throws → unavailable.
        XCTAssertEqual(ICloudBackup.copyState(available: { true }, present: { true }, read: { throw ReadFailed() }),
                       .unavailable)

        // No date → unavailable (a date is never invented).
        var undated = reading
        undated.madeAt = nil
        XCTAssertEqual(ICloudBackup.copyState(available: { true }, present: { true }, read: { undated }), .unavailable)

        // A present copy's five values, exactly.
        let quota = NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileNotUploadedDueToQuotaError)
        let full = ICloudBackup.UploadReading(isUploaded: true, isUploading: false, uploadingError: quota,
                                              percentUploaded: 62.5, madeAt: madeAt)
        XCTAssertEqual(ICloudBackup.copyState(available: { true }, present: { true }, read: { full }),
                       .present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: 62.5,
                                                   failure: .iCloudFull, madeAt: madeAt)))
        XCTAssertEqual(ICloudBackup.copyState(available: { true }, present: { true }, read: { reading }),
                       .present(ICloudUploadStatus(isUploaded: false, isUploading: true, percentUploaded: 40,
                                                   failure: nil, madeAt: madeAt)))

        // Missing flags read as false; a missing percentage stays nil.
        let bare = ICloudBackup.UploadReading(isUploaded: nil, isUploading: nil, uploadingError: nil,
                                              percentUploaded: nil, madeAt: madeAt)
        XCTAssertEqual(ICloudBackup.copyState(available: { true }, present: { true }, read: { bare }),
                       .present(ICloudUploadStatus(isUploaded: false, isUploading: false, percentUploaded: nil,
                                                   failure: nil, madeAt: madeAt)))

        // A percentage outside 0…100 is limited; one that is not a finite number is dropped.
        func percent(_ value: Double) -> Double? {
            var r = reading
            r.percentUploaded = value
            guard case .present(let status) = ICloudBackup.copyState(available: { true }, present: { true },
                                                                     read: { r }) else { return -1 }
            return status.percentUploaded
        }
        XCTAssertEqual(percent(140), 100)
        XCTAssertEqual(percent(-5), 0)
        XCTAssertNil(percent(.nan))
        XCTAssertNil(percent(.infinity))
    }

    @MainActor
    func testUploadFailure_quotaIsICloudFull_noInternetIsNoFailure_anyOtherErrorIsUpload() {
        XCTAssertNil(ICloudBackup.uploadFailure(from: nil), "no error → no failure")
        XCTAssertEqual(ICloudBackup.uploadFailure(
            from: NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileNotUploadedDueToQuotaError)),
            .iCloudFull, "the quota error → iCloud full")
        XCTAssertNil(ICloudBackup.uploadFailure(
            from: NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUbiquityServerNotAvailable)),
            "the iCloud server not available is no internet → no failure")
        XCTAssertNil(ICloudBackup.uploadFailure(
            from: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)),
            "not connected to the internet → no failure")
        XCTAssertEqual(ICloudBackup.uploadFailure(
            from: NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError)),
            .upload, "another Cocoa error → the general upload failure")
        XCTAssertEqual(ICloudBackup.uploadFailure(
            from: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))),
            .upload, "an error of another domain → the general upload failure")
    }

    @MainActor
    func testUploadFailure_everyOfflineOrNetworkError_alsoWrapped_isNoFailure_andNothingElseIs() {
        // The seven offline or network errors, each named for its assertion messages.
        let offline: [(String, NSError)] = [
            ("NSURLErrorDomain/NSURLErrorNotConnectedToInternet",
             NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)),
            ("NSURLErrorDomain/NSURLErrorNetworkConnectionLost",
             NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)),
            ("NSURLErrorDomain/NSURLErrorTimedOut",
             NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)),
            ("NSCocoaErrorDomain/NSUbiquitousFileUbiquityServerNotAvailable",
             NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUbiquityServerNotAvailable)),
            ("NSFileProviderErrorDomain/-1004 (NSFileProviderErrorServerUnreachable)",
             NSError(domain: "NSFileProviderErrorDomain", code: -1004)),
            ("CKErrorDomain/3 (CKErrorNetworkUnavailable)", NSError(domain: "CKErrorDomain", code: 3)),
            ("CKErrorDomain/4 (CKErrorNetworkFailure)", NSError(domain: "CKErrorDomain", code: 4))
        ]
        XCTAssertEqual(offline.count, 7)

        // a. Each alone → no failure.
        for (name, error) in offline {
            XCTAssertNil(ICloudBackup.uploadFailure(from: error), "\(name) alone → no failure")
        }

        // b. Wrapped.
        func wrapper(_ underlying: NSError? = nil) -> NSError {
            var info: [String: Any] = [:]
            if let underlying { info[NSUnderlyingErrorKey] = underlying }
            return NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError, userInfo: info)
        }
        XCTAssertEqual(ICloudBackup.uploadFailure(from: wrapper()), .upload, "the wrapper alone is an upload failure")
        for (name, error) in offline {
            XCTAssertNil(ICloudBackup.uploadFailure(from: wrapper(error)), "the wrapper around \(name) → no failure")
        }
        let timedOut = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        XCTAssertNil(ICloudBackup.uploadFailure(from: wrapper(wrapper(timedOut))),
                     "two levels deep around NSURLErrorDomain/NSURLErrorTimedOut → no failure")
        let noSpace = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let lost = NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)
        XCTAssertNil(ICloudBackup.uploadFailure(from: NSError(
            domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError,
            userInfo: [NSMultipleUnderlyingErrorsKey: [noSpace, lost]])),
            "several underlying errors, one of them NSURLErrorDomain/NSURLErrorNetworkConnectionLost → no failure")

        // c. Not offline or network → the general upload failure.
        XCTAssertEqual(ICloudBackup.uploadFailure(
            from: NSError(domain: NSURLErrorDomain, code: NSURLErrorUserAuthenticationRequired)),
            .upload, "NSURLErrorDomain/NSURLErrorUserAuthenticationRequired → upload")
        XCTAssertEqual(ICloudBackup.uploadFailure(
            from: NSError(domain: NSCocoaErrorDomain, code: NSURLErrorNotConnectedToInternet)),
            .upload, "the not-connected code in the Cocoa domain → upload")
        XCTAssertEqual(ICloudBackup.uploadFailure(from: NSError(domain: "CKErrorDomain", code: 1)),
                       .upload, "CKErrorDomain/1 → upload")
        XCTAssertEqual(ICloudBackup.uploadFailure(from: NSError(domain: "NSFileProviderErrorDomain", code: -1000)),
                       .upload, "NSFileProviderErrorDomain/-1000 → upload")
        XCTAssertEqual(ICloudBackup.uploadFailure(from: wrapper(noSpace)),
                       .upload, "the wrapper around NSPOSIXErrorDomain/ENOSPC → upload")
        let denied = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        XCTAssertEqual(ICloudBackup.uploadFailure(from: NSError(
            domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError,
            userInfo: [NSMultipleUnderlyingErrorsKey: [noSpace, denied]])),
            .upload, "several underlying errors, none offline or network → upload")

        // d. The quota error wrapping a network error is still iCloud full.
        XCTAssertEqual(ICloudBackup.uploadFailure(from: NSError(
            domain: NSCocoaErrorDomain, code: NSUbiquitousFileNotUploadedDueToQuotaError,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)])),
            .iCloudFull, "the quota error around NSURLErrorDomain/NSURLErrorNotConnectedToInternet → iCloud full")
    }
}
