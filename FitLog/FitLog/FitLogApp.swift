//
//
//  FitLogApp.swift
//  FitLog
//
//  Created by Satish Gunjal on 4/11/26.
//

import SwiftUI
import SwiftData
import UserNotifications

@main
struct FitLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    /// The app's store schema.
    static let storeSchema = Schema(fitLogModels)

    /// The app's ONE store configuration ((dn), operator decision 2026-10-20) — the launch container is built from it,
    /// a store-load failure sets aside the files at its location (`RecoveryRecordingsList.storeURL(of:)`, like every
    /// later lookup), and a test proves the real container opens exactly this file.
    ///
    /// CloudKit OPT-OUT (LOCKED: iCloud Drive, NOT CloudKit). Adding the iCloud entitlement (for the
    /// iCloud DOCUMENTS file-backup transport, ICloudBackup) makes SwiftData auto-enable CloudKit
    /// MIRRORING of this store — which requires every attribute to be optional or defaulted (ours
    /// are not), so the store fails to load and the app can't launch. We do NOT sync the store via
    /// CloudKit (only push/pull the 4.0 container file), so explicitly opt out with `.none`.
    static let storeConfiguration = ModelConfiguration(schema: storeSchema, isStoredInMemoryOnly: false,
                                                       cloudKitDatabase: .none)

    var sharedModelContainer: ModelContainer = {
        let container: ModelContainer
        do {
            container = try FitLogApp.openStore(FitLogApp.storeConfiguration, schema: FitLogApp.storeSchema,
                                                voiceNotesDirectory: VoiceNoteStore.directory())
        } catch {
            fatalError("[FitLog] Could not create fresh store after preservation: \(error)")
        }

        // Every `-uitest…` launch argument has effect ONLY in DEBUG SIMULATOR builds (data safety, 2026-10-04): a DEBUG
        // build on a physical device is the operator's phone, with real training data, so `UITestSeed`, the Coach test
        // states and the lock / golden-set overrides are all compiled out there. A `-uitest…` argument on a device gets
        // a one-line warning and nothing else. (The `-uitest` prefix test is repeated here because
        // `UITestSeed.isUITestLaunch` does not exist in a device build. This is the ONE `-uitest` literal a device
        // build keeps.)
        #if DEBUG && targetEnvironment(simulator)
        UITestSeed.seedIfRequested(into: container)
        UITestSeed.seedLastTimeIfRequested(into: container)   // after the central reset in seedIfRequested
        UITestSeed.seedRoutineDueIfRequested(into: container)   // likewise
        UITestSeed.seedBandIfRequested(into: container)   // likewise
        UITestSeed.seedCoachLongThreadIfRequested(into: container)   // likewise
        #elseif DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-uitest") }) {
            print("[FitLog] ⚠️ UI-test launch arguments are ignored on devices — nothing was seeded or changed.")
        }
        #endif
        // Handed to the AppDelegate so the voice-note orphan sweep can run ONCE at startup, before any screen can
        // record (VN6). This property is initialised with the App value, before UIKit calls didFinishLaunching.
        AppDelegate.launchModelContainer = container
        return container
    }()

    /// Opens the store `configuration` names — and, if that fails (a migration or store-load failure), PRESERVES its
    /// files by renaming them aside (`preserveCorruptStore`, at `RecoveryRecordingsList.storeURL(of: configuration)`,
    /// the same lookup every later recovery check uses), never deleting user data, sets the one-time recovery flag
    /// (`storeRecoveryOccurred`) in `defaults`, and opens a fresh store so the app can still launch. Throws only if the
    /// fresh store can't be opened either (the launch then stops). `voiceNotesDirectory` is read only on a failure.
    /// `defaults` and `open` are test seams: production passes neither (standard defaults; a real `ModelContainer`).
    static func openStore(_ configuration: ModelConfiguration, schema: Schema,
                          voiceNotesDirectory: @autoclosure () -> URL,
                          defaults: UserDefaults = .standard,
                          open: ((ModelConfiguration) throws -> ModelContainer)? = nil) throws -> ModelContainer {
        let open = open ?? { try ModelContainer(for: schema, configurations: [$0]) }
        do {
            return try open(configuration)
        } catch {
            if let storeURL = RecoveryRecordingsList.storeURL(of: configuration),
               let ts = preserveCorruptStore(at: storeURL, voiceNotesDirectory: voiceNotesDirectory()) {
                defaults.set(true, forKey: UserDefaultsKeys.storeRecoveryOccurred)
                print("[FitLog] ⚠️ Store load failed — files renamed to *.corrupt-\(ts). Error: \(error)")
            }
            return try open(configuration)
        }
    }

    /// Renames the three SQLite store files (main, -wal, -shm) to timestamped
    /// `.corrupt-<ts>` names so they are preserved for recovery but no longer
    /// block a fresh store from opening. Returns the timestamp used, or nil if
    /// the main store file did not exist (nothing to preserve) or no free timestamp was found.
    ///
    /// The timestamp is a FREE one: `timestamp`, or the first later second for which no set-aside store file, list or
    /// copies folder exists yet — so a recovery never shares one with an earlier recovery.
    ///
    /// In the same step — FIRST, before the renames, before the fresh store opens, and before any sweep — it writes the
    /// name of every entry then in `voiceNotesDirectory` into `<store>.corrupt-<ts>.recordings` beside the store
    /// (`RecoveryRecordingsList`, (dm)): the owners of those recordings are in the store set aside, so the orphan
    /// sweep and a restore never delete a name on the list. If the list can't be written, none is, and they then
    /// delete no recording at all. Then it copies every entry into `<store>.corrupt-<ts>.VoiceNotes/`, so a later
    /// delete or re-record of a restored owner can never destroy the set-aside store's take; a failed copy is logged
    /// and the rest kept. `listIO` is a test seam.
    @discardableResult
    static func preserveCorruptStore(
        at storeURL: URL,
        voiceNotesDirectory: URL,
        timestamp: Int = Int(Date().timeIntervalSince1970),
        listIO: RecoveryRecordingsList.IO = .live
    ) -> Int? {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return nil }
        guard let free = RecoveryRecordingsList.freeTimestamp(startingAt: timestamp, besideStoreAt: storeURL) else {
            print("[FitLog] ⚠️ Store recovery: no free timestamp beside the store, so nothing was set aside.")
            return nil
        }
        // The list and the copies FIRST, then the renames: an app death in between leaves a lone list (and copies),
        // which the sweep and a restore ignore (no store was set aside) — never a set-aside store without its list.
        // `VoiceNotes/` is listed ONCE, for both; if it can't be listed, neither a list nor a copy is made.
        if let names = RecoveryRecordingsList.listVoiceNotes(voiceNotesDirectory, io: listIO) {
            RecoveryRecordingsList.write(names: names, besideStoreAt: storeURL, timestamp: free, io: listIO)
            RecoveryRecordingsList.copyRecordings(names, from: voiceNotesDirectory, besideStoreAt: storeURL,
                                                  timestamp: free, io: listIO)
        }
        let dir  = storeURL.deletingLastPathComponent()
        let base = storeURL.lastPathComponent
        for name in [base, base + "-wal", base + "-shm"] {
            let src = dir.appendingPathComponent(name)
            let dst = dir.appendingPathComponent(name + ".corrupt-\(free)")
            do {
                try FileManager.default.moveItem(at: src, to: dst)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                continue   // no -wal or -shm to set aside: normal
            } catch {
                // Logged, never swallowed: the file stays where it was, under its own name — nothing is deleted.
                print("[FitLog] ⚠️ Store recovery: couldn't set \(name) aside as \(dst.lastPathComponent): \(error)")
            }
        }
        return free
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    // Notification permission is requested at WORKOUT START (TodayView),
                    // not at cold launch — see docs/features/notifications.md.
                    registerCustomCatalogProvider()
                    runGhostCleanupIfNeeded()
                    runBodyweightBackfillIfNeeded()
                    runLoadModeBackfillIfNeeded()
                    runBodyweightLoadRepairIfNeeded()
                    runAgentRetentionPruneIfNeeded()
                }
        }
        .modelContainer(sharedModelContainer)
    }

    /// Register the merged-catalog custom-exercise provider (v10). Backs `ExerciseCatalog`'s custom
    /// side with a dedicated context on the shared store, so `all` / `exercise(id:)` transparently
    /// include user-defined exercises. Idempotent (just sets the closure).
    private func registerCustomCatalogProvider() {
        let ctx = ModelContext(sharedModelContainer)
        ExerciseCatalog.registerCustomProvider {
            (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
    }

    /// Turn-log retention prune (LOCKED #4, Build 9d): trim positives to their short trace and delete
    /// unrated turns past 90 days / 500. RECURRING (unlike the one-time backfills), so it is guarded by a
    /// 24h timestamp rather than a done-flag — at most once per day, not every launch. Runs at launch, on
    /// the main actor, BEFORE any Coach turn, so it can never run mid-turn (iOS background execution is
    /// unreliable, so not backgrounded — the rollup design's reasoning).
    private func runAgentRetentionPruneIfNeeded() {
        let key = UserDefaultsKeys.lastAgentPruneAt
        let last = UserDefaults.standard.object(forKey: key) as? Date
        if let last, Date().timeIntervalSince(last) < 24 * 60 * 60 { return }
        let ctx = ModelContext(sharedModelContainer)
        do {
            _ = try AgentRetentionPruner(context: ctx).prune()
            UserDefaults.standard.set(Date(), forKey: key)
        } catch {
            // TRANSIENT per the CRUD convention: a failed maintenance prune costs nothing the user did —
            // log only, and do NOT stamp the timestamp, so it is retried next launch.
            print("[FitLog] ⚠️ Agent retention prune failed: \(error)")
        }
    }

    /// One-time cleanup: delete all sessions that were discarded before the discard path
    /// was fixed to delete immediately. Guarded by a UserDefaults flag so it never repeats.
    private func runGhostCleanupIfNeeded() {
        let key = UserDefaultsKeys.ghostCleanupV1Done
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let ctx = ModelContext(sharedModelContainer)
        let discarded: [WorkoutSession]
        do {
            discarded = try ctx.fetch(
                FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "discarded" }))
        } catch {
            // TRANSIENT per the CRUD convention (no user action behind it): log only; the flag stays unset,
            // so it runs again next launch, as before.
            print("[FitLog] ⚠️ Ghost cleanup skipped — couldn't read the discarded workouts: \(error)")
            return
        }
        var allDeleted = true
        for session in discarded {
            do {
                try WriteCommandExecutor(context: ctx).deleteSession(session, origin: .system)
            } catch {
                // Log only, never silent. The delete rolled back, so that row and its recordings are whole.
                print("[FitLog] ⚠️ Ghost cleanup couldn't delete a discarded workout: \(error)")
                allDeleted = false
            }
        }
        // Done only when EVERY delete succeeded — a failure is retried at the next launch.
        if allDeleted { UserDefaults.standard.set(true, forKey: key) }
    }

    /// One-time v4→v5 backfill: seeds a `BodyweightEntry` for every session that
    /// carries a `bodyweightKg` (copy, not move — bodyweightKg stays for lift math).
    /// Guarded by a UserDefaults flag so it runs exactly once, mirroring
    /// `runGhostCleanupIfNeeded()`.
    private func runBodyweightBackfillIfNeeded() {
        let key = UserDefaultsKeys.didBackfillBodyweightV5
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let ctx = ModelContext(sharedModelContainer)
        do {
            try BodyweightBackfill.run(context: ctx)
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            // Leave the flag unset so the backfill retries on the next launch.
            print("[FitLog] ⚠️ Bodyweight backfill failed; will retry next launch. Error: \(error)")
        }
    }

    /// One-time v8→v9 backfill: resolves and persists `WorkoutSet.loadMode` for every existing set
    /// that has none yet (via the shared `resolveLoadMode`). Guarded by a UserDefaults flag so it
    /// runs exactly once, mirroring `runBodyweightBackfillIfNeeded()`. Rows stay CORRECT before this
    /// runs (the read accessor resolves nil on the fly); the backfill just persists the value.
    private func runLoadModeBackfillIfNeeded() {
        let key = UserDefaultsKeys.didBackfillLoadModeV9
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let ctx = ModelContext(sharedModelContainer)
        do {
            try LoadModeBackfill.run(context: ctx)
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            // Leave the flag unset so the backfill retries on the next launch.
            print("[FitLog] ⚠️ Load-mode backfill failed; will retry next launch. Error: \(error)")
        }
    }

    /// One-time repair: a set of a bodyweight exercise stored without a load becomes a bodyweight set (0 kg). The key,
    /// the log line and the retry after a failure are `BodyweightLoadRepair.runOnce`'s.
    private func runBodyweightLoadRepairIfNeeded() {
        BodyweightLoadRepair.runOnce(context: ModelContext(sharedModelContainer), defaults: UserDefaults.standard)
    }
}

// MARK: - AppDelegate (foreground notification display)

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The app's model container, set by `FitLogApp.sharedModelContainer` as it is built — before
    /// didFinishLaunching — so the launch sweeps can use it. nil only if that ever stops being true.
    static var launchModelContainer: ModelContainer?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        runNetworkCacheSweep()
        runTempFileSweep()
        runIncompleteSafetyCopyCleanup()
        runVoiceNoteOrphanSweep()
        return true
    }

    /// Every-launch clean-up of half-written pre-restore safety copies: an `incomplete-pre-restore-<UUID>`
    /// folder a crash left mid-write (or a failed restore's copy that was set aside but not deleted) holds a
    /// full copy of the user's data. Removes ONLY those, and a failed restore's `pending-pre-restore-<UUID>` copy the
    /// discard marker names ((du)) — never an unmarked pending copy (a crash before a restore's save: maybe the only
    /// copy of the user's pre-restore data) and never a `pre-restore-<timestamp>` snapshot
    /// (`BackupService.removeIncompleteSnapshots`). On the main thread, deliberately: every restore runs on
    /// the main actor too, so the clean-up can never delete a safety copy while one is being written. A
    /// leftover is rare, so the start is normally just one folder listing.
    private func runIncompleteSafetyCopyCleanup() {
        let removed = BackupService.removeIncompleteSnapshots(at: .real)
        if !removed.isEmpty { print("[FitLog] Removed \(removed.count) incomplete or failed-restore safety-copy folder(s).") }
    }

    /// The voice-note orphan sweep (VN6), ONCE per launch, at startup — before any screen can create a
    /// recording — through a fresh context from the shared container. `LaunchSweepGate` makes any second call
    /// a no-op: a fresh context can't see another context's unsaved changes, so a mid-session run could delete
    /// a just-attached recording. The sweep itself deletes only when it can be sure (see
    /// `VoiceNoteStore.sweepOrphans`). Then re-applies `.complete` protection to every `.m4a` (idempotent).
    /// Synchronous on the main thread: it must finish before the first screen appears.
    ///
    /// Inside the same once-per-launch gate, FIRST: the staged-copy clean-up ((dt)) — the hidden
    /// `.<UUID>.restoring` copies a restore or import left in `VoiceNotes/` when the app died between its copy and
    /// its move (`VoiceNoteStore.sweepStagedCopies`), only those whose change time is before this launch. It needs no
    /// store, so it runs even when the container is missing. Its primary protection is this timing: once, at startup,
    /// on the main thread like every restore and import, before any screen exists — so it never meets a copy being
    /// staged.
    private func runVoiceNoteOrphanSweep() {
        let launchedAt = Date()
        let removed = LaunchSweepGate.shared.runOnce { () -> Int in
            let staged = VoiceNoteStore.sweepStagedCopies(in: VoiceNoteStore.directory(), changedBefore: launchedAt)
            if !staged.isEmpty { print("[FitLog] Staged-copy clean-up removed \(staged.count) file(s).") }
            guard let container = Self.launchModelContainer else {
                print("[FitLog] ⚠️ Voice-note orphan sweep skipped — no model container at startup; the orphan sweep deleted nothing.")
                return 0
            }
            return VoiceNoteStore.sweepOrphans(context: ModelContext(container))
        }
        if let removed, removed > 0 { print("[FitLog] Voice-note orphan sweep removed \(removed) file(s).") }
        VoiceNoteStore.reprotectAll()   // upgrade pre-existing files to .complete (idempotent)
    }

    /// Every-launch network-cache sweep (roadmap (db)): deletes the shared `URLCache`'s files in
    /// `Library/Caches/<bundle id>/` — where Coach's requests, key included, were once stored — via
    /// `NetworkCacheSweeper`. Runs ONCE per process (this delegate method), first, OFF the main thread, and
    /// long before any Coach turn (which needs the user). Coach's no-store session never opens that cache,
    /// so nothing recreates the files; it deliberately does NOT call the shared cache's
    /// `removeAllCachedResponses()`, because touching the shared cache could open — and recreate — them.
    private func runNetworkCacheSweep() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let directory = NetworkCacheSweeper.cacheDirectory(
                cachesDirectory: caches, bundleIdentifier: Bundle.main.bundleIdentifier) else { return }
        Task.detached(priority: .utility) {
            let removed = NetworkCacheSweeper.sweep(directory: directory)
            if !removed.isEmpty { print("[FitLog] Network-cache sweep removed \(removed.count) item(s).") }
        }
    }

    /// Every-launch temp sweep (roadmap (bs)): removes FitLog's own leftovers from `tmp/` — export copies,
    /// Coach feedback exports, an orphaned recording temp — via `TempFileSweeper`. Runs ONCE per process
    /// (this delegate method), OFF the main thread so a large folder can't slow the start, and only on
    /// entries modified before launch, so nothing this run creates (a live recording) is ever touched.
    private func runTempFileSweep() {
        let launchedAt = Date()
        let tmp = FileManager.default.temporaryDirectory
        Task.detached(priority: .utility) {
            let removed = TempFileSweeper.sweep(directory: tmp, modifiedBefore: launchedAt)
            if !removed.isEmpty { print("[FitLog] Temp sweep removed \(removed.count) item(s).") }
        }
    }

    // Foreground presentation (this method fires ONLY when the app is foregrounded).
    // Rest-done (Option A): suppress the banner in the foreground — the in-app rest card
    // already carries it — so rest-done shows ONLY when backgrounded. Everything else
    // (incl. the stale-session alert) keeps showing its banner + sound.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if notification.request.identifier == NotificationService.restDoneID {
            completionHandler([])
        } else {
            completionHandler([.banner, .sound])
        }
    }

    // Notification TAP (Stage 2): route both workout alerts (rest-done + stale-session) to
    // the active workout. TodayView opens the cover iff a session is still active; if it was
    // already finished/discarded it simply stays on Today (no jarring nav, no black screen).
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        if id == NotificationService.restDoneID || id == NotificationService.staleWorkoutID {
            AppRouter.shared.requestOpenActiveWorkout()
        }
        completionHandler()
    }
}
