// SIMULATOR-ONLY (data safety, 2026-10-04): the Back Up to iCloud row's fake status, for the UI tests and the pictures —
// the simulator has no iCloud. Like every `-uitest…` argument, it requires BOTH `DEBUG` and the simulator; every call
// site is wrapped in the same condition. Kept out of `UITestSeed.swift` (at its file-size ceiling).
#if DEBUG && targetEnvironment(simulator)
import Foundation

/// One launch flag per scenario, read from the launch arguments, in memory only. In every scenario the Backup and
/// Restore screen treats iCloud as available; the write is the fake's (the `write` seam ignores its arguments and runs
/// the fake's own), so the real `ICloudBackup.backUp` is never called; the percent query is never started; and the remembered failure lives in the
/// fake's OWN UserDefaults suite, emptied once at the start of each launch — never in `UserDefaults.standard` (the
/// UI-test reset does not clear UserDefaults). "Today 09:41" is 09:41 local time of the current day, computed at each
/// reading. (docs/features/settings-export.md, "iCloud backup and restore" → "Back up".)
final class ICloudBackupFakeStatus {

    enum Scenario: String, CaseIterable {
        /// A copy present, not uploaded, not uploading.
        case waiting = "-uitestICloudBackupWaiting"
        /// A copy uploading at 40.
        case uploading40 = "-uitestICloudBackupUploading40"
        /// A copy fully uploaded, made today 09:41.
        case uploaded = "-uitestICloudBackupUploaded"
        /// A copy present, not uploaded, failure iCloud full.
        case full = "-uitestICloudBackupFull"
        /// No copy; a tap's write never returns.
        case preparing = "-uitestICloudBackupPreparing"
        /// A copy fully uploaded, made today 09:41; a tap's write returns at once; the tick's wait does not end.
        case tick = "-uitestICloudBackupTick"
        /// No copy until a write succeeds; the first write throws; every later write takes about a second and
        /// succeeds, after which two readings report uploading at 40, then fully uploaded, made today 09:41; the
        /// tick's wait is the real 3 seconds.
        case failsOnce = "-uitestICloudBackupFailsOnce"
        /// Signed in; a reading of the copy never returns while the Settings sheet is open (it returns no copy only
        /// once its task is cancelled — the sheet closed), so the main screen's row stays on "Checking…"; a tap's
        /// write returns at once.
        case checking = "-uitestICloudBackupChecking"
        /// Signed in; every reading gives no usable answer (`ICloudCopy.unavailable`), so the main screen's row reads
        /// "Unavailable"; a tap's write returns at once.
        case noAnswer = "-uitestICloudBackupNoAnswer"
        /// A copy present, made today 09:41, not uploaded, not uploading, failure an upload error (`.upload`), so the
        /// main screen's row shows the "!"; a tap's write returns at once.
        case uploadError = "-uitestICloudBackupUploadError"
    }

    /// The fake's own suite for the remembered failure.
    static let suiteName = "FitLogUITest.ICloudBackupFakeStatus"

    /// This launch's fake, or nil when no fake argument was passed. Built once per launch (a static is initialized
    /// once), so its suite is emptied once — a Settings sheet opened again keeps the remembered failure.
    static let active: ICloudBackupFakeStatus? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let scenario = Scenario.allCases.first(where: { arguments.contains($0.rawValue) }),
              let defaults = UserDefaults(suiteName: ICloudBackupFakeStatus.suiteName) else { return nil }
        defaults.removePersistentDomain(forName: ICloudBackupFakeStatus.suiteName)
        return ICloudBackupFakeStatus(scenario: scenario, defaults: defaults)
    }()

    let scenario: Scenario
    private let defaults: UserDefaults
    /// `-uitestICloudBackupFailsOnce`: the writes so far, whether one succeeded, and the readings since it did.
    private var writes = 0
    private var succeeded = false
    private var readingsSinceSuccess = 0

    private init(scenario: Scenario, defaults: UserDefaults) {
        self.scenario = scenario
        self.defaults = defaults
    }

    /// The row model's seams for this scenario.
    var seams: ICloudBackupRowModel.Seams {
        ICloudBackupRowModel.Seams(
            status: { await self.status() },
            sleep: { duration in await self.sleep(duration) },
            defaults: defaults,
            settings: .standard,
            write: { _, _ in try await self.write() })
    }

    // MARK: - The scenarios

    private func status() async -> ICloudCopy {
        switch scenario {
        case .checking:
            await Self.hold()
            return .absent
        case .noAnswer:    return .unavailable
        case .waiting:     return copy(uploaded: false, uploading: false)
        case .uploading40: return copy(uploaded: false, uploading: true, percent: 40)
        case .uploaded, .tick: return copy(uploaded: true, uploading: false)
        case .full:        return copy(uploaded: false, uploading: false, failure: .iCloudFull)
        case .uploadError: return copy(uploaded: false, uploading: false, failure: .upload)
        case .preparing:   return .absent
        case .failsOnce:
            guard succeeded else { return .absent }
            readingsSinceSuccess += 1
            return readingsSinceSuccess <= 2 ? copy(uploaded: false, uploading: true, percent: 40)
                                             : copy(uploaded: true, uploading: false)
        }
    }

    private func write() async throws {
        switch scenario {
        case .preparing:
            await Self.hold()
        case .failsOnce:
            writes += 1
            if writes == 1 { throw ICloudBackup.CloudError.writeFailed }
            try? await Task.sleep(for: .seconds(1))
            succeeded = true
            readingsSinceSuccess = 0
        case .waiting, .uploading40, .uploaded, .full, .tick, .checking, .noAnswer, .uploadError:
            return
        }
    }

    private func sleep(_ duration: Duration) async {
        if scenario == .tick && duration == ICloudBackupRowModel.tickDuration {
            await Self.hold()
            return
        }
        try? await Task.sleep(for: duration)
    }

    /// A copy made today at 09:41 local time.
    private func copy(uploaded: Bool, uploading: Bool, percent: Double? = nil,
                      failure: ICloudBackupFailure? = nil) -> ICloudCopy {
        let now = Date()
        let madeAt = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: now) ?? now
        return .present(ICloudUploadStatus(isUploaded: uploaded, isUploading: uploading, percentUploaded: percent,
                                           failure: failure, madeAt: madeAt))
    }

    /// Never returns until its task is cancelled — a minute's sleep at a time, so no continuation is left behind.
    private static func hold() async {
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
    }
}
#endif
