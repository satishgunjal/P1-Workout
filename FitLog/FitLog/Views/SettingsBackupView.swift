import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

/// Settings → Backup and Restore (docs/features/settings-export.md, "The Settings screen"): three groups in order —
/// Back Up, Restore, Add Workouts — holding every backup, restore and import control, their confirmations, the import
/// alerts, and the ONE `.fileImporter` (SE4). The results of the restores, and the iCloud backup's "iCloud Backup Failed"
/// alert, are the main screen's state (`outcome`), presented on Settings' NavigationStack (`SettingsBackupOutcomeAlerts`).
/// The Back Up to iCloud row's states are `ICloudBackupRowModel`'s — the app's one model, handed down by the main screen. The four calls that replace
/// or add to the data go through `SettingsBackupActions`, whose report (`onDataReplaced`) reaches the main screen's Bar
/// Weight field. The Back Up group also holds the Automatic Backup switch and its Frequency row: two device preferences
/// this view owns (`AutoBackupSettings`), which the automatic schedule reads (`AutoBackupTrigger`). Turning the switch
/// on asks the schedule at once whether a backup is due (`AutoBackupTrigger.switchTurnedOn`); turning it off does nothing.
/// From the tap on Restore from iCloud until Cancel or the restore's end, the screen holds the schedule back
/// (`AutoBackupTrigger.restoreBegan()` / `restoreEnded()`).
struct SettingsBackupView: View {
    @AppStorage(UserDefaultsKeys.backupIncludeAudio) private var backupIncludeAudio = false
    /// The Automatic Backup switch — a device preference (not in a backup, not changed by a restore or an import).
    @AppStorage(UserDefaultsKeys.autoBackupEnabled, store: AutoBackupSettings.store)
    private var automaticBackup = false
    /// The automatic backup's frequency in days — a device preference, kept while the switch is off.
    @AppStorage(UserDefaultsKeys.autoBackupFrequencyDays, store: AutoBackupSettings.store)
    private var autoBackupFrequencyDays = AutoBackupSettings.defaultFrequencyDays
    @Environment(\.modelContext) private var modelContext

    /// The Back Up to iCloud row's model — the app's one model (`ICloudBackupRowModel.shared`, handed down by the main
    /// screen), alive as long as the app: leaving this screen, or closing and opening Settings, while a backup is built
    /// still shows "Preparing…" and keeps the row disabled, and a remembered failure still shows. This screen watches it
    /// while it shows (`.task`).
    let iCloudBackupRow: ICloudBackupRowModel
    /// An iCloud restore is downloading or running — the main screen's state, so it outlives this screen.
    @Binding var iCloudRestoreInFlight: Bool
    /// The results of the restores and the iCloud backup's alert — the main screen's state, so a result that arrives
    /// after the user left this screen still shows (`SettingsBackupOutcomeAlerts`, on Settings' NavigationStack).
    @Binding var outcome: SettingsBackupOutcome
    /// The report after a SUCCESSFUL restore or import — the main screen reloads its Bar Weight field.
    let onDataReplaced: () -> Void

    @State private var importError: String? = nil
    @State private var showImportError = false
    @State private var importSuccess = false
    // Import (add/merge) and Restore (replace) share ONE `.fileImporter` keyed by this mode. SwiftUI
    // honors only a single file-importer per view — two on the same view silently broke Import (the
    // later-attached Restore won, so Import's picker never presented). See docs/features/settings-export.md.
    private enum FilePickerMode { case importMerge, restoreReplace }
    @State private var filePickerMode: FilePickerMode = .importMerge
    @State private var showFilePicker = false
    // Restore-replace (Build B2) — distinct from add/merge Import.
    @State private var showRestoreConfirm = false
    // Undo: restore from the most-recent pre-restore snapshot (U5). Tapping the "Undo Last Restore" row raises this
    // alert; Undo routes through restoreFromLatestPreRestoreSnapshot.
    @State private var showUndoRestoreConfirm = false
    /// Read-only: timestamp of the most recent pre-restore snapshot (confirms the seatbelt ran).
    @State private var lastSnapshotDate: Date? = nil
    // iCloud availability gates both iCloud rows. The iCloud backup's progress, result and failures show in its row
    // (`ICloudBackupRowModel`); only not signed in and unavailable raise the "iCloud Backup Failed" alert.
    @State private var iCloudAvailable = SettingsBackupView.iCloudIsAvailable
    // iCloud restore (Build B — pull + feed the existing restoreReplace). Same confirm + success/failed
    // alerts as local restore; a distinct informational "no backup found" alert.
    @State private var showICloudRestoreConfirm = false

    var body: some View {
        List {
            backUpGroup
            restoreGroup
            addWorkoutsGroup
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Backup and Restore")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refreshLastSnapshotDate(); iCloudAvailable = Self.iCloudIsAvailable }
        // The Back Up to iCloud row follows the iCloud copy while this screen shows, and stops when it doesn't.
        .task { await iCloudBackupRow.watch() }
        // Mid-session iCloud sign-in/out (IC5): re-gate the rows live.
        .onReceive(NotificationCenter.default.publisher(for: .NSUbiquityIdentityDidChange)) { _ in
            iCloudAvailable = Self.iCloudIsAvailable
        }
        // ONE file-importer for both Import (add/merge) and Restore (replace) — keyed by
        // `filePickerMode`. Accepts a single .json (3.0/4.0-payload) OR a 4.0 container folder.
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.json, .folder]) { result in
            switch filePickerMode {
            case .importMerge:    handleImport(result: result)
            case .restoreReplace: handleRestore(result: result)
            }
        }
        // Restore-replace: a single deliberate-action confirm, THEN the shared source picker.
        .alert("Restore from a File?", isPresented: $showRestoreConfirm) {
            Button("Restore", role: .destructive) {
                filePickerMode = .restoreReplace
                showFilePicker = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces ALL current data with the backup you choose next. Your current data is backed up first. This can't be undone from within the app.")
        }
        // Undo (U7): restore from the MOST-RECENT pre-restore snapshot. Routes through
        // restoreFromLatestPreRestoreSnapshot → restoreReplace (its own seatbelt fires).
        .alert("Undo Last Restore?", isPresented: $showUndoRestoreConfirm) {
            Button("Undo", role: .destructive) { undoRestoreFromSnapshot() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restore your data from before the last restore? Your current data is backed up first.")
        }
        // SAME deliberate-action wording as local restore (routes through the same restoreReplace, so
        // the pre-restore seatbelt fires). Restore → download-gate + restore.
        .alert("Restore from iCloud Backup?", isPresented: $showICloudRestoreConfirm) {
            // The restore takes its own hold on the schedule first; only then is the confirmation's hold released.
            Button("Restore", role: .destructive) {
                restoreFromICloud()
                AutoBackupTrigger.shared.restoreEnded()
            }
            Button("Cancel", role: .cancel) { AutoBackupTrigger.shared.restoreEnded() }
        } message: {
            Text("This replaces ALL current data with your iCloud backup. Your current data is backed up first. This can't be undone from within the app.")
        }
        .alert("Import Failed", isPresented: $showImportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "Unknown error")
        }
        .alert("Import Successful", isPresented: $importSuccess) {
            Button("OK", role: .cancel) {}
        }
        // The five result alerts (the restores' outcomes and "iCloud Backup Failed") are on Settings' NavigationStack,
        // driven by `outcome` — see `SettingsBackupOutcomeAlerts`.
    }

    /// iCloud is available — the app's one rule, `ICloudBackupRowModel.iCloudIsAvailable`.
    private static var iCloudIsAvailable: Bool { ICloudBackupRowModel.iCloudIsAvailable }

    // MARK: - The groups

    /// BACK UP: Back Up to iCloud (its states under its name — `SettingsICloudBackUpRow`), the Automatic Backup switch,
    /// its Frequency menu (only while the switch is on), Export a Backup File, and the Include voice recordings switch.
    /// Signed out of iCloud, the iCloud row, the switch and the Frequency row are disabled (dimmed, not tappable; the
    /// saved preferences are kept) and the footnote starts with "Sign into iCloud to back up or restore." The footnote
    /// is `SettingsRowValues.backUpFootnote`: it ends with the automatic sentence while the switch is on.
    private var backUpGroup: some View {
        Section {
            SettingsICloudBackUpRow(model: iCloudBackupRow, iCloudAvailable: iCloudAvailable, onTap: backUpToICloud)

            Toggle("Automatic Backup", isOn: $automaticBackup)
                .disabled(!iCloudAvailable)
                .accessibilityIdentifier("backupAutomaticToggle")
                // Turned ON: the schedule's check runs at once, with no delay — an unstructured Task, like the tap's,
                // so it survives leaving the screen. Turned off: nothing.
                .onChange(of: automaticBackup) { _, isOn in
                    guard isOn else { return }
                    let context = modelContext
                    Task { await AutoBackupTrigger.shared.switchTurnedOn(context: context) }
                }

            if automaticBackup {
                Picker("Frequency", selection: $autoBackupFrequencyDays) {
                    ForEach(AutoBackupSettings.options, id: \.days) { option in
                        Text(option.label).tag(option.days)
                    }
                }
                .pickerStyle(.menu)
                .disabled(!iCloudAvailable)
                .accessibilityIdentifier("backupFrequencyRow")
            }

            Button("Export a Backup File", action: exportWorkouts)
                .accessibilityIdentifier("backupExportRow")

            // Governs every backup FitLog writes: the export and the iCloud backup (the safety copy always has audio).
            Toggle("Include voice recordings", isOn: $backupIncludeAudio)
                .accessibilityIdentifier("backupIncludeAudioToggle")
        } header: {
            Text("Back Up").accessibilityIdentifier("backupHeaderBackUp")
        } footer: {
            Text(SettingsRowValues.backUpFootnote(iCloudAvailable: iCloudAvailable, automaticBackup: automaticBackup))
        }
    }

    /// RESTORE: Restore from iCloud ("Downloading backup…" while it downloads), Restore from a File, and Undo Last
    /// Restore. Each asks `restoreAllowed()` FIRST, before its alert (SE9).
    private var restoreGroup: some View {
        Section {
            // Showing the confirmation holds the automatic schedule back (once per confirmation shown).
            Button(action: {
                if restoreAllowed(), !showICloudRestoreConfirm {
                    AutoBackupTrigger.shared.restoreBegan()
                    showICloudRestoreConfirm = true
                }
            }) {
                HStack {
                    Text("Restore from iCloud")
                    Spacer()
                    if iCloudRestoreInFlight {
                        Text("Downloading backup…").foregroundStyle(Color.secondary)
                    }
                }
            }
            .disabled(!iCloudAvailable || iCloudRestoreInFlight)
            .accessibilityIdentifier("backupICloudRestoreRow")

            // Restore-REPLACE from a local FILE (distinct from Add from a Backup File, which merges; and from
            // "Restore from iCloud" above). Replaces ALL data.
            Button("Restore from a File") { if restoreAllowed() { showRestoreConfirm = true } }
                .accessibilityIdentifier("backupRestoreFromFileRow")

            undoRow
        } header: {
            Text("Restore").accessibilityIdentifier("backupHeaderRestore")
        } footer: {
            Text("A restore replaces all current data. FitLog saves a copy of your current data first, so you can undo it.")
        }
    }

    /// "Undo Last Restore" — the undo entry point (U5/U6). With a safety copy: a button showing its date and time →
    /// the "Undo Last Restore?" alert → restore the MOST-RECENT snapshot (routes through `restoreReplace`, so its own
    /// seatbelt fires — undo-the-undo). With none: "None yet", not a button (U6).
    @ViewBuilder private var undoRow: some View {
        let row = SettingsRowValues.undoLastRestore(latest: lastSnapshotDate)
        if row.isTappable {
            Button(action: { if restoreAllowed() { showUndoRestoreConfirm = true } }) {
                HStack {
                    Text("Undo Last Restore")
                    Spacer()
                    Text(row.value).foregroundStyle(Color.secondary)
                }
            }
            .accessibilityIdentifier("backupUndoRow")
        } else {
            LabeledContent("Undo Last Restore", value: row.value)
                .accessibilityIdentifier("backupUndoRow")
        }
    }

    /// ADD WORKOUTS: Add from a Backup File — the add/merge import: sets the mode and presents the one importer.
    private var addWorkoutsGroup: some View {
        Section {
            Button("Add from a Backup File") { filePickerMode = .importMerge; showFilePicker = true }
                .accessibilityIdentifier("backupAddFromFileRow")
        } header: {
            Text("Add Workouts").accessibilityIdentifier("backupHeaderAddWorkouts")
        } footer: {
            Text("Adds what's in a backup file but not on this iPhone — workouts, routines, weigh-ins and more. Nothing is deleted. Your units, appearance and bar weight are taken from the file.")
        }
    }

    // MARK: - The flows (logic unchanged)

    /// The four calls that replace or add to the data, each reporting `onDataReplaced` once, on success only.
    private var actions: SettingsBackupActions {
        SettingsBackupActions(service: BackupService(context: modelContext), onDataReplaced: onDataReplaced)
    }

    /// Back up the current data to iCloud — from this tap. Builds the 4.0 container via the existing export and
    /// transports it as the `.fitlogbackup` package, with the "Include voice recordings" setting the model reads when it
    /// starts. An unstructured Task, so it survives leaving the screen. All handling of the result is the row model's
    /// (`ICloudBackupRowModel.backUp(context:)`): the row shows the progress, the tick,
    /// the date and any failure; this view raises no toast, and an alert only for not signed in and unavailable.
    private func backUpToICloud() {
        let model = iCloudBackupRow
        Task {
            let alert = await model.backUp(context: modelContext)
            switch alert {
            case .notSignedIn?:
                iCloudAvailable = false
                outcome.iCloudBackupErrorText = "You're not signed into iCloud. Sign in from the iOS Settings app, then try again."
                outcome.showICloudBackupError = true
            case .unavailable?:
                outcome.iCloudBackupErrorText = "iCloud isn't available right now. Check that iCloud Drive is on for FitLog in the iOS Settings app."
                outcome.showICloudBackupError = true
            case nil:
                break
            }
        }
    }

    /// Restore from iCloud (Build B — pull + feed the existing restoreReplace). The transport (locate +
    /// IC3 download-gate) runs BEFORE restoreReplace, so any transport failure leaves the store untouched.
    /// no-backup-found → informational alert; download fail/timeout → actionable alert; a bad container →
    /// restoreReplace's RestoreError → the same Restore-Failed alert as local; success → the report, then the same
    /// Restore-Complete alert (the seatbelt fired inside restoreReplace, source-agnostic).
    private func restoreFromICloud() {
        guard !iCloudRestoreInFlight else { return }
        iCloudRestoreInFlight = true
        AutoBackupTrigger.shared.restoreBegan()
        Task {
            defer {
                iCloudRestoreInFlight = false
                AutoBackupTrigger.shared.restoreEnded()
            }
            do {
                try await actions.restoreFromICloud()   // reports to the main screen: its Bar Weight field reloads
                refreshLastSnapshotDate()      // an iCloud restore wrote a pre-restore snapshot too
                outcome.showRestoreSuccess = true      // reuse the local "Restore Complete" alert
            } catch ICloudBackup.CloudError.notSignedIn {
                iCloudAvailable = false
                outcome.iCloudBackupErrorText = "You're not signed into iCloud. Sign in from the iOS Settings app, then try again."
                outcome.showICloudBackupError = true
            } catch ICloudBackup.CloudError.noBackupFound {
                outcome.showICloudNoBackup = true      // informational, not an error
            } catch ICloudBackup.CloudError.downloadFailed {
                outcome.restoreErrorText = "Couldn't download the iCloud backup — try again when connected."
                outcome.showRestoreError = true
            } catch ICloudBackup.CloudError.unavailable {
                outcome.restoreErrorText = "iCloud isn't available right now. Check that iCloud Drive is on for FitLog in the iOS Settings app."
                outcome.showRestoreError = true
            } catch {
                // RestoreError from restoreReplace (non-4.0 / corrupt / seatbelt / apply rolled back) or
                // any other → the same Restore-Failed alert as a local restore; a workout-in-progress
                // refusal → "Finish Your Workout First". Each RestoreError leaves the store, the voice-note
                // audio and the settings as they were: the refusal and the first three throw before any
                // change, and an apply failure is rolled back before anything is committed.
                print("[FitLog] ⚠️ iCloud restore failed: \(error)")
                surfaceRestoreError(error)
            }
        }
    }

    private func refreshLastSnapshotDate() {
        lastSnapshotDate = BackupService(context: modelContext).latestPreRestoreSnapshotDate()
    }

    private func exportWorkouts() {
        // 4.0 container (folder) — payload.json + an optional VoiceNotes/ dir when audio is included.
        let service = BackupService(context: modelContext, includeAudio: backupIncludeAudio)
        guard let url = try? service.exportContainer() else { return }
        // Deletes this export copy from tmp/ once the share finishes (docs/features/settings-export.md).
        let av = ExportShareSheet.activityController(sharing: url)
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        presenter.present(av, animated: true)
    }

    private func handleImport(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else { return }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                // Auto-detects a 4.0 container folder vs. a single 3.0/4.0-payload .json; reports to the main
                // screen on success (its Bar Weight field reloads — the imported bar shows, the old one is never
                // written back).
                try actions.addFromBackupFile(at: url)
                importSuccess = true
            } catch {
                // "Import Failed" with the error's message: a rolled-back failure is
                // `BackupService.ImportError.applyFailed` ("The backup couldn't be imported. Nothing was
                // changed."); a payload that can't be read or decoded keeps its own system message.
                importError = error.localizedDescription
                showImportError = true
            }
        case .failure(let error):
            importError = error.localizedDescription
            showImportError = true
        }
    }

    /// Every restore entry point — Restore from a File, Restore from iCloud, the "Undo Last Restore" row — asks this
    /// FIRST, before its confirmation, file picker or iCloud download: a restore is NOT allowed while a workout is in
    /// progress (operator decision 2026-10-16; the safety copy holds finished workouts only). The same check
    /// `restoreReplace` makes at its start, so the two can't disagree. Refused → the "Finish Your Workout First" alert
    /// (or, if the check itself fails, "Restore Failed") and nothing starts.
    private func restoreAllowed() -> Bool {
        do {
            try BackupService(context: modelContext).refuseIfWorkoutInProgress()
            return true
        } catch {
            surfaceRestoreError(error)
            return false
        }
    }

    /// A restore's failure → its alert: the workout-in-progress refusal gets "Finish Your Workout First"
    /// (the service refuses too, should any path get past an entry point); every other error, "Restore
    /// Failed" with its message.
    private func surfaceRestoreError(_ error: Error) {
        if case BackupService.RestoreError.workoutInProgress = error {
            outcome.showWorkoutInProgress = true
        } else {
            outcome.restoreErrorText = error.localizedDescription
            outcome.showRestoreError = true
        }
    }

    /// UNDO (U5): restore from the MOST-RECENT pre-restore snapshot. Routes through
    /// `BackupService.restoreFromLatestPreRestoreSnapshot`, which reuses `restoreReplace` verbatim —
    /// its own seatbelt writes a fresh snapshot BEFORE clearing (so the user can undo the undo), then
    /// strictly-older snapshots are pruned. Success reuses the local "Restore Complete" alert;
    /// failures reuse the "Restore Failed" alert with the error's message (validate-before-clear keeps
    /// the store intact on a corrupt snapshot; an apply failure is rolled back — "Nothing was changed").
    /// No-snapshot can't normally reach here (the row isn't tappable then).
    private func undoRestoreFromSnapshot() {
        do {
            try actions.undoLastRestore()   // reports to the main screen: its Bar Weight field reloads
            refreshLastSnapshotDate()       // a fresh seatbelt snapshot was written; older ones pruned
            outcome.showRestoreSuccess = true
        } catch {
            print("[FitLog] ⚠️ Undo restore-from-snapshot failed: \(error)")
            surfaceRestoreError(error)
        }
    }

    /// Restore-REPLACE from the chosen source (validate-before-clear + automatic pre-restore
    /// seatbelt live inside `BackupService.restoreReplace`). Failures surface to the user in the
    /// "Restore Failed" alert, with the `RestoreError`'s message — all-or-nothing, so each says nothing
    /// was changed.
    private func handleRestore(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else { return }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                try actions.restoreFromFile(at: url)   // reports to the main screen: its Bar Weight field reloads
                refreshLastSnapshotDate()               // a fresh snapshot was just written
                outcome.showRestoreSuccess = true
            } catch {
                surfaceRestoreError(error)
            }
        case .failure(let error):
            outcome.restoreErrorText = error.localizedDescription
            outcome.showRestoreError = true
        }
    }
}
