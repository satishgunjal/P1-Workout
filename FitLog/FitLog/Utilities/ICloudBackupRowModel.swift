import Foundation
import Observation
import SwiftData

/// The Back Up to iCloud row's model (docs/features/settings-export.md, "iCloud backup and restore" → "Back up"): the
/// tap's backup, the readings of the iCloud copy, the tick, and the remembered failure. It is the app's ONE model
/// (`shared`), alive as long as the app and read by every Settings sheet, so a backup is visible and guarded wherever it
/// started: a Settings sheet opened during a backup shows "Preparing…" — on the main screen's row and on the Back Up to
/// iCloud row — and a start while a backup is being built or written does nothing. Two views read its `state`: the main
/// screen's Backup and Restore row (`SettingsBackupRowLabel`, its value — "Preparing…" while a backup is built, the
/// copy's date during the tick — which the sheet keeps current with `follow()`) and the Back Up to iCloud row on the
/// Backup and Restore screen (`SettingsICloudBackUpRow`, which also watches with `watch()` while it shows).
///
/// It tells three situations apart that have no status line on the Back Up to iCloud row, each with its own grey value
/// on the main screen's row ("iCloud Off", "Checking…", "Unavailable"): `.iCloudOff` — iCloud not available to FitLog,
/// known without a reading from the `isSignedIn` seam (live: `ICloudBackup.isAvailable`) — at the model's build and at
/// every reading; `.checking` — signed in, from the build until the first reading returns, and never again;
/// `.unavailable` — signed in, but the reading gave no usable answer. None of the three shows a remembered failure, and
/// none clears it.
///
/// The remembered failure is the ONLY thing it stores: one string under `failureKey` in `seams.defaults` — the
/// failure's raw value. The next backup clears it when it starts; an upload failure (iCloud full, an upload error) is
/// also cleared by the first reading that reports the copy fully uploaded, while "Couldn't back up" (the row's own)
/// stays until the next backup. It stores no backup date: "Last backed up" is the iCloud copy's own date, from the seam.
/// It never raises a toast; the only alerts it asks for are not signed in and iCloud unavailable.
@MainActor
@Observable
final class ICloudBackupRowModel {

    /// Everything the model reaches outside itself, so a test can drive it with fake states and a sleep that returns
    /// at once. Every closure runs on the main actor, like the model.
    struct Seams {
        /// One reading of the iCloud copy.
        var status: @MainActor () async -> ICloudCopy
        /// Waits — the tick's 3 seconds and the watch's poll interval.
        var sleep: @MainActor (Duration) async -> Void
        /// Where the remembered failure lives.
        var defaults: UserDefaults
        /// Where the "Include voice recordings" setting lives (`UserDefaultsKeys.backupIncludeAudio`); the app's is
        /// `.standard`. Only read, never written.
        var settings: UserDefaults
        /// The backup's write, given the store and whether voice recordings are included.
        var write: @MainActor (ModelContext, Bool) async throws -> Void
        /// Called when the Backup and Restore screen starts and stops watching (the live percent query).
        var startWatching: @MainActor () -> Void = {}
        var stopWatching: @MainActor () -> Void = {}
        /// iCloud is available to FitLog — read at the model's build and before every reading, so signed out is known
        /// without a reading. Live: `ICloudBackup.isAvailable`; the fake status and the tests keep the default, signed in.
        /// Declared last, so the memberwise init's existing calls stay as they are.
        var isSignedIn: @MainActor () -> Bool = { true }
    }

    /// The alerts the tap asks the view for — the existing "iCloud Backup Failed" alert's two messages.
    enum Alert: Equatable { case notSignedIn, unavailable }

    /// The remembered failure's key (declared here, beside the only code that reads or writes it).
    static let failureKey = "iCloudBackupLastFailure"
    static let tickDuration: Duration = .seconds(3)
    static let pollInterval: Duration = .seconds(1)

    /// What the Back Up to iCloud row shows, and — through `SettingsRowValues.backup` — the main screen's Backup and
    /// Restore row's value. At the build: `.iCloudOff` when `seams.isSignedIn()` is false, otherwise `.checking`, which
    /// the first reading replaces; nothing sets `.checking` afterwards.
    private(set) var state: ICloudBackupRow.State

    private let seams: Seams
    /// A backup is being built or written.
    @ObservationIgnored private var isWriting = false
    /// Bumped by every backup's start, so a reading that was in flight then is dropped.
    @ObservationIgnored private var backupGeneration = 0
    /// This model's backup returned and its upload is awaited: the first fully uploaded reading shows the tick.
    @ObservationIgnored private var awaitingUpload = false
    /// The backup whose tick is showing; nil when no tick shows.
    @ObservationIgnored private var tickOwner: Int?

    init(seams: Seams) {
        self.seams = seams
        self.state = seams.isSignedIn() ? .checking : .iCloudOff
    }

    // MARK: - The tap

    /// The backup itself, whoever started it (the tap or the schedule). Starting it clears a remembered failure and shows "Preparing…"; a write that returns makes
    /// the model await this backup's upload and read the copy once; not signed in or unavailable remembers nothing,
    /// refreshes once (`refresh()`, which makes no reading when `seams.isSignedIn()` is false) and asks for the
    /// matching alert; any other failure is remembered and shown in the row. No
    /// alert on success, and never a toast. A start while a backup is being built or written does nothing.
    func backUp(_ write: () async throws -> Void) async -> Alert? {
        guard !isWriting else { return nil }
        isWriting = true
        backupGeneration += 1
        tickOwner = nil
        awaitingUpload = false
        seams.defaults.removeObject(forKey: Self.failureKey)
        state = .preparing
        do {
            try await write()
            isWriting = false
            awaitingUpload = true
            await refresh()
            return nil
        } catch ICloudBackup.CloudError.notSignedIn {
            isWriting = false
            await refresh()
            return .notSignedIn
        } catch ICloudBackup.CloudError.unavailable {
            isWriting = false
            await refresh()
            return .unavailable
        } catch {
            isWriting = false
            print("[FitLog] ⚠️ iCloud backup failed: \(error)")
            remember(.couldNotBackUp)
            state = .failed(.couldNotBackUp)
            return nil
        }
    }

    /// The tap's start: the backup, with the "Include voice recordings" setting read at the moment this is called.
    func backUp(context: ModelContext) async -> Alert? {
        let includeAudio = seams.settings.bool(forKey: UserDefaultsKeys.backupIncludeAudio)
        return await backUp { try await seams.write(context, includeAudio) }
    }

    /// The automatic schedule's start: the same backup as the tap's, with the returned alert request dropped — it shows
    /// no alert, raises no toast and adds no text; the row shows what happened. Its one caller is the schedule's trigger
    /// (`AutoBackupTrigger`), which decides first whether a backup is due and may start; this start itself guards
    /// nothing beyond the tap's own rule (a start while a backup is built or written does nothing).
    func backUpAutomatically(context: ModelContext) async {
        _ = await backUp(context: context)
    }

    /// A backup is being built or written — what the schedule's trigger reads as "a backup is already running".
    var isBackingUp: Bool { isWriting }

    // MARK: - Reading the copy

    /// One reading of the iCloud copy for the schedule's trigger: the seam's answer and nothing else — `state` is not
    /// changed and no failure is remembered or cleared.
    func readCopy() async -> ICloudCopy {
        await seams.status()
    }

    /// One reading of the seam. Does nothing while a backup is being built or written (R1); a reading that was in
    /// flight when a backup started is dropped (R2); while the tick shows, the row is left alone (R3). Then: not signed
    /// in (`seams.isSignedIn()` false) → `.iCloudOff` with NO reading; a reading with no usable answer → `.unavailable`,
    /// or `.iCloudOff` if signed out meanwhile — neither shows a remembered failure nor clears it; a copy iOS reports
    /// fully uploaded clears a
    /// remembered upload failure (iCloud full or an upload error — never "Couldn't back up", the row's own) and its own
    /// failure, if any, is not remembered; a copy not fully uploaded that carries a failure has it remembered; a
    /// remembered failure shows, whatever the seam says, until the next backup starts or — an upload failure — until
    /// a fully uploaded reading clears it; otherwise the copy's state — and the first
    /// fully uploaded reading of this model's own backup shows the tick for `tickDuration` before its date. The tick
    /// carries that reading's copy date (`.backedUp(date)`), so the main screen's row shows the date during the tick
    /// too. A copy already uploaded with no backup of this model awaited shows its date at once, with no tick.
    func refresh() async {
        guard !isWriting, tickOwner == nil else { return }
        // Signed out is known without a reading.
        guard seams.isSignedIn() else {
            state = .iCloudOff
            return
        }
        let generation = backupGeneration
        let copy = await seams.status()
        guard generation == backupGeneration, !isWriting, tickOwner == nil else { return }

        if copy == .unavailable {
            state = seams.isSignedIn() ? .unavailable : .iCloudOff
            return
        }
        if case .present(let status) = copy {
            if status.isUploaded {
                // iCloud has the copy: a remembered upload failure is over; the row's own failure stays.
                if let remembered = rememberedFailure, remembered != .couldNotBackUp {
                    seams.defaults.removeObject(forKey: Self.failureKey)
                }
            } else if let failure = status.failure {
                remember(failure)
            }
        }
        if let failure = rememberedFailure {
            state = .failed(failure)
            return
        }
        let next = ICloudBackupRow.state(for: copy)
        if awaitingUpload, case .lastBackedUp(let date) = next {
            awaitingUpload = false
            tickOwner = generation
            state = .backedUp(date)
            await seams.sleep(Self.tickDuration)
            // A new backup that started meanwhile took over the row (it cleared `tickOwner`).
            guard tickOwner == generation else { return }
            tickOwner = nil
            state = next
            return
        }
        state = next
    }

    /// Follows the copy for as long as the Settings sheet is open: a reading, then `pollInterval`, until the task is
    /// cancelled (the sheet closed). It does not start the percent query — the main screen's row never shows a
    /// percentage.
    func follow() async {
        while !Task.isCancelled {
            await refresh()
            await seams.sleep(Self.pollInterval)
        }
    }

    /// Follows the copy while the Backup and Restore screen shows: `follow()` with the watching seams (the live percent
    /// query) started before it and stopped after it, when the screen went away.
    func watch() async {
        seams.startWatching()
        defer { seams.stopWatching() }
        await follow()
    }

    // MARK: - The remembered failure

    /// The remembered failure, read-only (the schedule's trigger reads it too); only `remember` and a backup's start or a
    /// fully uploaded reading change it.
    var rememberedFailure: ICloudBackupFailure? {
        seams.defaults.string(forKey: Self.failureKey).flatMap(ICloudBackupFailure.init(rawValue:))
    }

    private func remember(_ failure: ICloudBackupFailure) {
        seams.defaults.set(failure.rawValue, forKey: Self.failureKey)
    }

    // MARK: - The app's model

    /// The app's one model, built once. Nothing else builds it; tests build their own with `init(seams:)`.
    static let shared = makeForApp()

    /// iCloud is available: an identity token exists — or, in a DEBUG simulator build, a fake status scenario is active
    /// (`ICloudBackupFakeStatus`). The Backup and Restore screen's rows and the schedule's trigger both read this.
    static var iCloudIsAvailable: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ICloudBackupFakeStatus.active != nil { return true }
        #endif
        return ICloudBackup.isAvailable
    }

    /// The live seams — the live reading with the percent query's percentage, a real sleep, `UserDefaults.standard` for
    /// the remembered failure and for the voice-recordings setting, the write `ICloudBackup.backUp` (its only call in
    /// the app), the percent query started and stopped by `watch()`, and `ICloudBackup.isAvailable` as `isSignedIn` — or,
    /// in a DEBUG simulator build launched with one of the fake arguments, the fake's seams (`ICloudBackupFakeStatus`,
    /// which keep `isSignedIn`'s default, signed in).
    private static func makeForApp() -> ICloudBackupRowModel {
        #if DEBUG && targetEnvironment(simulator)
        if let fake = ICloudBackupFakeStatus.active { return ICloudBackupRowModel(seams: fake.seams) }
        #endif
        let query = ICloudBackupPercentQuery()
        return ICloudBackupRowModel(seams: Seams(
            status: { await ICloudBackup.liveCopyState(percentUploaded: query.percentUploaded) },
            sleep: { duration in try? await Task.sleep(for: duration) },
            defaults: .standard,
            settings: .standard,
            write: { context, includeAudio in
                try await ICloudBackup.backUp(context: context, includeAudio: includeAudio)
            },
            startWatching: { query.start() },
            stopWatching: { query.stop() },
            isSignedIn: { ICloudBackup.isAvailable }))
    }
}
