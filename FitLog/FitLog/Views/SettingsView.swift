import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @AppStorage(UserDefaultsKeys.appearance) private var appearance = "system"
    @AppStorage(UserDefaultsKeys.lockEnabled) private var lockEnabled = false
    @AppStorage(UserDefaultsKeys.backupIncludeAudio) private var backupIncludeAudio = false
    /// Operator-set monthly Coach ceiling, USD (#14). `@AppStorage` so the Stepper writes the SAME key
    /// `UserDefaultsAgentSpendCapStore` reads — one key, no second source of truth.
    @AppStorage(UserDefaultsKeys.agentMonthlyCapUSD) private var agentMonthlyCapUSD = UserDefaultsKeys.defaultMonthlyCapUSD
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \BodyweightEntry.loggedAt, order: .reverse)
    private var bodyweightEntries: [BodyweightEntry]
    /// Read with `@Query` so the Routines and Custom Exercises counts are current when the user comes back from them.
    @Query private var routines: [Routine]
    @Query private var customExercises: [CustomExercise]

    /// The Body Weight field — owned here and handed to the Body Weight screen as a binding, so a typed number survives
    /// going back and a Units change still converts it once.
    @State private var bodyWeight = BodyWeightField(defaults: .standard)
    /// The Bar Weight field — shows the saved bar from the moment Settings opens; saves only a typed number.
    @State private var barWeight = BarWeightField(defaults: .standard)
    @State private var importError: String? = nil
    @State private var showImportError = false
    @State private var importSuccess = false
    @State private var showHealthPrimer = false
    @State private var showNoPasscodeWarning = false
    /// Clear-conversation confirm (L14, Build 9a). Deliberate action → a confirmation that says the
    /// conversation is HIDDEN, not deleted, and cannot be un-cleared here.
    @State private var showClearConversationConfirm = false
    @State private var showDeleteAllCoachDataConfirm = false
    // Import (add/merge) and Restore (replace) share ONE `.fileImporter` keyed by this mode. SwiftUI
    // honors only a single file-importer per view — two on the same view silently broke Import (the
    // later-attached Restore won, so Import's picker never presented). See docs/features/settings-export.md.
    private enum FilePickerMode { case importMerge, restoreReplace }
    @State private var filePickerMode: FilePickerMode = .importMerge
    @State private var showFilePicker = false
    // Restore-replace (Build B2) — distinct from add/merge Import.
    @State private var showRestoreConfirm = false
    // Undo: restore from the most-recent pre-restore snapshot (U5). Tapping the "Last pre-restore
    // backup" row raises this alert; Restore routes through restoreFromLatestPreRestoreSnapshot.
    @State private var showUndoRestoreConfirm = false
    @State private var showRestoreSuccess = false
    @State private var restoreErrorText: String? = nil
    @State private var showRestoreError = false
    /// "Finish Your Workout First" — a restore refused because a workout is in progress (operator decision
    /// 2026-10-16). Raised by every restore entry point BEFORE its confirmation, picker or download.
    @State private var showWorkoutInProgress = false
    /// Read-only: timestamp of the most recent pre-restore snapshot (confirms the seatbelt ran).
    @State private var lastSnapshotDate: Date? = nil
    // iCloud backup (Build A — write only). Availability gates the row; success/failure surface via
    // an alert (actionable) or the app-wide toast (transient), matching the Import/Restore pattern.
    @State private var iCloudAvailable = ICloudBackup.isAvailable
    @State private var iCloudInFlight = false
    @State private var showICloudBackupSuccess = false
    @State private var iCloudBackupErrorText: String? = nil
    @State private var showICloudBackupError = false
    // iCloud restore (Build B — pull + feed the existing restoreReplace). Same confirm + success/failed
    // alerts as local restore; a distinct informational "no backup found" alert; a downloading indicator.
    @State private var showICloudRestoreConfirm = false
    @State private var iCloudRestoreInFlight = false
    @State private var showICloudNoBackup = false

    /// Shared readiness source (Stage 5 entry point). Reads Health only; Settings records nothing (the daily readiness
    /// history is written by `TodayView`).
    private let health = HealthKitManager.shared
    /// Root app-lock controller — the toggle routes enable/disable through its auth gate.
    private let lock = AppLock.shared

    var body: some View {
        NavigationStack {
            // The main screen: grouped rows in the iPhone Settings style, each a short name with its value on the
            // right; the bigger areas (Body Weight, Coach, Backup and Restore, Developer Tools) are pushed screens.
            List {
                generalGroup
                workoutsGroup
                coachGroup
                healthAndPrivacyGroup
                dataGroup
                #if DEBUG
                developerGroup
                #endif
                versionLineRow
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { barWeight.save(); dismiss() }
                }
            }
            .sheet(isPresented: $showHealthPrimer) { HealthPrimerView() }
            .alert("Passcode Required", isPresented: $showNoPasscodeWarning) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Set a device passcode in iOS Settings to use App Lock. FitLog uses Face ID with your passcode as the fallback, so a passcode is required.")
            }
            .task { await refreshHealth() }
            .onChange(of: showHealthPrimer) { _, presented in
                // The user may have just connected in the primer → refresh the state.
                if !presented { Task { await refreshHealth() } }
            }
            .onAppear { refreshLastSnapshotDate(); iCloudAvailable = ICloudBackup.isAvailable }
            // A unit change re-shows the bar from kilograms (saved, or a typed number converted once); saves nothing.
            .onChange(of: displayUnit) { _, new in barWeight.unitChanged(to: new); bodyWeight.unitChanged(to: new) }
            // Mid-session iCloud sign-in/out (IC5): re-gate the row live.
            .onReceive(NotificationCenter.default.publisher(for: .NSUbiquityIdentityDidChange)) { _ in
                iCloudAvailable = ICloudBackup.isAvailable
            }
        }
        // The data flows' presentations are on the stack itself, so they present over whichever page is showing —
        // including the pushed Backup and Restore page, where their buttons are.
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
        .alert("Restore from Last Backup?", isPresented: $showUndoRestoreConfirm) {
            Button("Restore", role: .destructive) { undoRestoreFromSnapshot() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restore your data from before the last restore? Your current data is backed up first.")
        }
        .alert("Restore Complete", isPresented: $showRestoreSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your data was replaced with the backup. A snapshot of your previous data was saved first.")
        }
        .alert("Restore Failed", isPresented: $showRestoreError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreErrorText ?? "Unknown error")
        }
        .alert("Finish Your Workout First", isPresented: $showWorkoutInProgress) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(BackupService.RestoreError.workoutInProgress.localizedDescription)
        }
        .alert("Import Failed", isPresented: $showImportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "Unknown error")
        }
        .alert("Import Successful", isPresented: $importSuccess) {
            Button("OK", role: .cancel) {}
        }
        // iCloud backup/restore alerts + the restore confirm are grouped in one ViewModifier so this
        // (already long) body chain stays under the SwiftUI type-checker's limit.
        .modifier(ICloudSurfaces(
            showBackupSuccess: $showICloudBackupSuccess,
            showBackupError: $showICloudBackupError,
            backupErrorText: iCloudBackupErrorText,
            showRestoreConfirm: $showICloudRestoreConfirm,
            showNoBackup: $showICloudNoBackup,
            onRestoreConfirmed: restoreFromICloud
        ))
        // On the stack itself, so it runs when the sheet closes (Done or a swipe down), not on a push.
        .onDisappear { barWeight.save() }
    }

    /// Back up the current data to iCloud (Build A — write). Builds the 4.0 container via the existing
    /// export and transports it as the `.fitlogbackup` package. notSignedIn/unavailable → actionable
    /// alert; any transient write failure → the app-wide toast; success → a confirmation alert.
    private func backUpToICloud() {
        guard !iCloudInFlight else { return }
        iCloudInFlight = true
        Task {
            defer { iCloudInFlight = false }
            do {
                try await ICloudBackup.backUp(context: modelContext, includeAudio: backupIncludeAudio)
                showICloudBackupSuccess = true
            } catch ICloudBackup.CloudError.notSignedIn {
                iCloudAvailable = false
                iCloudBackupErrorText = "You're not signed into iCloud. Sign in from the iOS Settings app, then try again."
                showICloudBackupError = true
            } catch ICloudBackup.CloudError.unavailable {
                iCloudBackupErrorText = "iCloud isn't available right now. Check that iCloud Drive is on for FitLog in the iOS Settings app."
                showICloudBackupError = true
            } catch {
                print("[FitLog] ⚠️ iCloud backup failed: \(error)")
                ErrorReporter.shared.report("Couldn't back up to iCloud — please try again")
            }
        }
    }

    /// Restore from iCloud (Build B — pull + feed the existing restoreReplace). The transport (locate +
    /// IC3 download-gate) runs BEFORE restoreReplace, so any transport failure leaves the store untouched.
    /// no-backup-found → informational alert; download fail/timeout → actionable alert; a bad container →
    /// restoreReplace's RestoreError → the same Restore-Failed alert as local; success → the same
    /// Restore-Complete alert (the seatbelt fired inside restoreReplace, source-agnostic).
    private func restoreFromICloud() {
        guard !iCloudRestoreInFlight else { return }
        iCloudRestoreInFlight = true
        Task {
            defer { iCloudRestoreInFlight = false }
            do {
                try await ICloudBackup.restore(context: modelContext)
                barWeight.reload()             // show the restored bar; never write the old one back
                refreshLastSnapshotDate()      // an iCloud restore wrote a pre-restore snapshot too
                showRestoreSuccess = true      // reuse the local "Restore Complete" alert
            } catch ICloudBackup.CloudError.notSignedIn {
                iCloudAvailable = false
                iCloudBackupErrorText = "You're not signed into iCloud. Sign in from the iOS Settings app, then try again."
                showICloudBackupError = true
            } catch ICloudBackup.CloudError.noBackupFound {
                showICloudNoBackup = true      // informational, not an error
            } catch ICloudBackup.CloudError.downloadFailed {
                restoreErrorText = "Couldn't download the iCloud backup — try again when connected."
                showRestoreError = true
            } catch ICloudBackup.CloudError.unavailable {
                restoreErrorText = "iCloud isn't available right now. Check that iCloud Drive is on for FitLog in the iOS Settings app."
                showRestoreError = true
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

    // MARK: - The main screen's groups

    /// GENERAL: Units and Appearance (inline menus writing the same settings as always) and the Bar Weight field.
    private var generalGroup: some View {
        Section {
            Picker("Units", selection: $displayUnit) {
                Text("lbs").tag("lbs")
                Text("kg").tag("kg")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settingsUnitsRow")

            Picker("Appearance", selection: $appearance) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settingsAppearanceRow")

            HStack {
                Text("Bar Weight")
                Spacer()
                TextField(barWeight.hint, text: Binding(get: { barWeight.text }, set: { barWeight.userTyped($0) }))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                    .accessibilityIdentifier("barWeightField")
                Text(displayUnit)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("barWeightUnit")
            }
        } header: {
            Text("General").accessibilityIdentifier("settingsHeaderGeneral")
        } footer: {
            Text("Bar Weight is shown in the logger's reminder to log the total, including the bar.")
        }
    }

    /// WORKOUTS: Routines and Custom Exercises (their counts) and Body Weight (the last weigh-in), each a pushed screen.
    private var workoutsGroup: some View {
        Section {
            NavigationLink {
                RoutinesView()
            } label: {
                LabeledContent("Routines", value: SettingsRowValues.count(routines.count))
            }
            .accessibilityIdentifier("settingsRoutinesRow")

            NavigationLink {
                CustomExercisesView()
            } label: {
                LabeledContent("Custom Exercises", value: SettingsRowValues.count(customExercises.count))
            }
            .accessibilityIdentifier("settingsCustomExercisesRow")

            NavigationLink {
                SettingsBodyWeightView(bodyWeight: $bodyWeight)
            } label: {
                LabeledContent("Body Weight", value: SettingsRowValues.bodyWeight(
                    latestKg: bodyweightEntries.first?.weightKg, unit: displayUnit))
            }
            .accessibilityIdentifier("settingsBodyWeightRow")
        } header: {
            Text("Workouts").accessibilityIdentifier("settingsHeaderWorkouts")
        }
    }

    /// COACH: the month's estimate against the limit — the same meter call the Coach Usage card makes.
    private var coachGroup: some View {
        let summary = AgentSpendMeter(context: modelContext, prices: AgentConfiguration().prices).summary()
        return Section {
            NavigationLink {
                coachPage
            } label: {
                LabeledContent("Coach", value: SettingsRowValues.coachSpend(summary))
            }
            .accessibilityIdentifier("settingsCoachRow")
        } header: {
            Text("Coach").accessibilityIdentifier("settingsHeaderCoach")
        }
    }

    /// HEALTH AND PRIVACY: the Apple Health row and the App Lock switch, with the state's Health line and the App Lock
    /// line as the footnote.
    private var healthAndPrivacyGroup: some View {
        Section {
            appleHealthRow

            // The binding NEVER writes `lockEnabled` directly — every change routes through `AppLock.setEnabled`,
            // which requires a successful auth (and, when enabling, an enrolled passcode/biometry). On refusal or
            // failure the auth-gated write doesn't happen, so the `@AppStorage`-backed switch snaps back.
            Toggle("App Lock", isOn: Binding(
                get: { lockEnabled },
                set: { desired in
                    Task {
                        let outcome = await lock.setEnabled(desired)
                        if outcome == .refusedNoPasscode { showNoPasscodeWarning = true }
                    }
                }
            ))
            .accessibilityIdentifier("settingsAppLockToggle")
        } header: {
            Text("Health and Privacy").accessibilityIdentifier("settingsHeaderHealthAndPrivacy")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let line = SettingsRowValues.healthFootnote(health.accessState) {
                    Text(line)
                }
                Text("App Lock requires Face ID or your passcode to open FitLog.")
            }
        }
    }

    /// The Apple Health row, by `health.accessState` — an entry point over the shared state and the SAME primer as the
    /// Today card (no query logic of its own). Connected opens the Readiness detail; Not Connected, the primer; Off,
    /// FitLog's page in the iPhone's Settings app; Unavailable and Reading… are plain rows with no chevron.
    @ViewBuilder private var appleHealthRow: some View {
        let row = SettingsRowValues.health(health.accessState)
        switch health.accessState {
        case .connected:
            NavigationLink {
                ReadinessDetailView(health: health)
            } label: {
                LabeledContent("Apple Health", value: row.value)
            }
            .accessibilityIdentifier("settingsAppleHealthRow")
        case .notConnected:
            Button { showHealthPrimer = true } label: { healthButtonLabel(row.value) }
                .accessibilityIdentifier("settingsAppleHealthRow")
        case .accessOff:
            Button { openAppSettings() } label: { healthButtonLabel(row.value) }
                .accessibilityIdentifier("settingsAppleHealthRow")
        case .unavailable, .loading:
            LabeledContent("Apple Health", value: row.value)
                .accessibilityIdentifier("settingsAppleHealthRow")
        }
    }

    /// A Button row drawn like the link rows: the name in the primary colour, the value in the secondary colour, and a
    /// chevron matching the system's.
    private func healthButtonLabel(_ value: String) -> some View {
        HStack {
            Text("Apple Health")
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    /// DATA: Backup and Restore.
    private var dataGroup: some View {
        Section {
            NavigationLink {
                backupPage
            } label: {
                Text("Backup and Restore")
            }
            .accessibilityIdentifier("settingsBackupRow")
        } header: {
            Text("Data").accessibilityIdentifier("settingsHeaderData")
        }
    }

    #if DEBUG
    /// DEVELOPER (debug builds only): the row opening Developer Tools. The group, the row and the screen are all
    /// `#if DEBUG`, so none of them exists in a Release build.
    private var developerGroup: some View {
        Section {
            NavigationLink {
                SettingsDeveloperToolsView()
            } label: {
                Text("Developer Tools")
            }
            .accessibilityIdentifier("settingsDeveloperToolsRow")
        } header: {
            Text("Developer").accessibilityIdentifier("settingsHeaderDeveloper")
        }
    }
    #endif

    /// The version line under the last group, centred and grey; nothing to tap.
    private var versionLineRow: some View {
        Section {
            Text(SettingsRowValues.versionLine(info: Bundle.main.infoDictionary ?? [:]))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("settingsVersionLine")
        }
    }

    // MARK: - The Coach and Backup and Restore pages (today's cards, unchanged inside)

    /// Settings → Coach: the four Coach cards, unchanged. The clear-conversation confirmation and the delete-all
    /// alert stay attached to their cards.
    private var coachPage: some View {
        ScrollView {
            VStack(spacing: 20) {
                coachUsageSection
                coachMemorySection
                coachConversationSection
                coachDataSection
            }
            .padding()
        }
        .navigationTitle("Coach")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Settings → Backup and Restore: the "On This Device" and "iCloud" cards, unchanged. Their alerts and the one
    /// file importer are on the NavigationStack (see `body`), so they present over this page.
    private var backupPage: some View {
        ScrollView {
            dataSection
                .padding()
        }
        .navigationTitle("Backup and Restore")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Data flows, split into two grouped subheaders so LOCAL (this device) vs iCLOUD is unambiguous —
    /// a user otherwise cannot tell "Restore from a File" (local file-picker) from "Restore from iCloud".
    /// Grouping + one label rename ONLY; no behavior change. See docs/features/settings-export.md.
    private var dataSection: some View {
        VStack(spacing: 20) {
            onThisDeviceCard
            iCloudCard
        }
    }

    /// LOCAL flows — Export/Import/Restore all move data through a FILE (the share sheet or the
    /// file-picker). The "Include voice recordings" toggle governs what any backup this app writes
    /// contains, and the pre-restore snapshot is a LOCAL on-device safety net, so both live here.
    private var onThisDeviceCard: some View {
        settingsCard(header: "On This Device") {
            Button(action: exportWorkouts) {
                HStack {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.blue)
                    Text("Export Workout Data")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading)

            Button(action: { filePickerMode = .importMerge; showFilePicker = true }) {
                HStack {
                    Image(systemName: "square.and.arrow.down")
                        .foregroundStyle(.blue)
                    Text("Import Workout Data")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading)

            // Restore-REPLACE from a local FILE (distinct from Import above, which merges; and from
            // "Restore from iCloud" below). Replaces ALL data. Renamed "…from Backup" → "…from a File"
            // so it reads unambiguously against the iCloud restore.
            Button(action: { if restoreAllowed() { showRestoreConfirm = true } }) {
                HStack {
                    Image(systemName: "arrow.clockwise.circle")
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Restore from a File")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Text("Replaces all current data with a backup file — your current data is backed up first")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading)

            Toggle(isOn: $backupIncludeAudio) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include voice recordings in backup")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Text("Off = text and transcripts only. On = also copy the audio files (larger backup).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()

            Divider().padding(.leading)

            // Confirms the seatbelt ran AND — new (U5/U6) — is the UNDO entry point. A local on-device
            // snapshot → stays under "On This Device".
            lastPreRestoreRow
        }
    }

    /// "Last pre-restore backup" — B2.1 display, now ALSO the undo entry point (U5/U6). Tappable when a
    /// snapshot exists → confirm → restore the MOST-RECENT snapshot (routes through `restoreReplace`, so
    /// its own seatbelt fires — undo-the-undo). Informational / NOT tappable when there is none (U6).
    @ViewBuilder private var lastPreRestoreRow: some View {
        if lastSnapshotDate != nil {
            Button(action: { if restoreAllowed() { showUndoRestoreConfirm = true } }) {
                lastPreRestoreRowContent(tappable: true)
            }
            .buttonStyle(.plain)
        } else {
            lastPreRestoreRowContent(tappable: false)
        }
    }

    private func lastPreRestoreRowContent(tappable: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Last pre-restore backup")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Text(tappable ? "\(lastSnapshotText) · Tap to restore" : lastSnapshotText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if tappable {
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding()
        .contentShape(Rectangle())
    }

    /// iCLOUD flows (availability-gated). Transport-only over the same 4.0 container. The rows are
    /// extracted to computed views (keeps each ViewBuilder small for the type-checker); see below.
    private var iCloudCard: some View {
        settingsCard(header: "iCloud") {
            iCloudBackupRow

            Divider().padding(.leading)

            iCloudRestoreRow
        }
    }

    /// Back up to iCloud (Build A — write). Availability-gated (IC5): disabled + explained when iCloud
    /// is unavailable, rather than attempt-and-fail. Mirrors the Health card's per-state row.
    @ViewBuilder private var iCloudBackupRow: some View {
        if iCloudAvailable {
            Button(action: backUpToICloud) {
                HStack(spacing: 12) {
                    Image(systemName: "icloud.and.arrow.up").foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Back up to iCloud").font(.subheadline).foregroundStyle(.primary)
                        Text("Save a copy to your iCloud (replaces the last iCloud backup)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if iCloudInFlight { ProgressView() }
                    else { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                }
                .padding().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(iCloudInFlight)
        } else {
            iCloudUnavailableRow(title: "Back up to iCloud", detail: "Sign into iCloud to back up")
        }
    }

    /// Restore from iCloud (Build B — pull + feed the existing restoreReplace). Availability-gated like
    /// the backup row; routes through the SAME restore-replace (seatbelt fires). "Downloading…" while the
    /// package is pulled from iCloud (IC3 download-gate).
    @ViewBuilder private var iCloudRestoreRow: some View {
        if iCloudAvailable {
            Button(action: { if restoreAllowed() { showICloudRestoreConfirm = true } }) {
                HStack(spacing: 12) {
                    Image(systemName: "icloud.and.arrow.down").foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Restore from iCloud").font(.subheadline).foregroundStyle(.primary)
                        Text(iCloudRestoreInFlight
                             ? "Downloading backup…"
                             : "Replace all current data with your iCloud backup — current data backed up first")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if iCloudRestoreInFlight { ProgressView() }
                    else { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                }
                .padding().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(iCloudRestoreInFlight)
        } else {
            iCloudUnavailableRow(title: "Restore from iCloud", detail: "Sign into iCloud to restore")
        }
    }

    /// Shared disabled/unavailable iCloud row (icloud.slash + explanation).
    private func iCloudUnavailableRow(title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "icloud.slash").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
    }

    /// Displayed value for the last pre-restore snapshot (app's medium-date + short-time style).
    private var lastSnapshotText: String {
        guard let date = lastSnapshotDate else { return "None yet" }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    private func refreshLastSnapshotDate() {
        lastSnapshotDate = BackupService(context: modelContext).latestPreRestoreSnapshotDate()
    }

    // MARK: - Apple Health helpers (the Apple Health row)

    /// Deep-link to FitLog's page in iOS Settings (the closest public entry point to its
    /// Health privacy toggles). The text directions in `HealthCopy.accessOffGuidance`
    /// name the exact path.
    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Recompute readiness state if connected (reuses the existing refresh — no new
    /// query logic) so the Apple Health row reflects the current access state when Settings opens.
    private func refreshHealth() async {
        guard health.isHealthDataAvailable, health.hasRequestedAuthorization else { return }
        await health.refresh()
    }

    // MARK: - Card layout helper

    // MARK: - Coach usage (agent-layer #14 — the client half, Phase 5.2 Build 4)

    /// The allowance, in plain language. **Lives in SETTINGS, not in Coach** — see
    /// `docs/decisions.md` 2026-08-21. Coach has exactly two controls (L8) and its conversation area
    /// must not compete with the answer; an allowance is a standing fact checked occasionally, which is
    /// what Settings is for. Coach only ever mentions spend on the one path where it must: the send that
    /// the cap blocked.
    ///
    /// Every figure is COMPUTED from the token counts on `AgentTurn` — nothing is stored.
    private var coachUsageSection: some View {
        let summary = AgentSpendMeter(context: modelContext,
                                      prices: AgentConfiguration().prices).summary()
        return settingsCard(header: "Coach Usage") {
            VStack(alignment: .leading, spacing: 10) {
                Text(summary.headline)
                    .font(.subheadline)
                    .accessibilityIdentifier("coachUsageHeadline")
                // ⚠️ NOT `.orange` for the at-cap case: FitLog's ACCENT COLOUR IS ORANGE, so
                // `isAtCap ? .orange : .accentColor` was a conditional that could not express a
                // difference — caught by looking at the committed capture. `.red` actually reads as a
                // stop. Colour is the secondary signal regardless: the at-cap state is also stated in
                // words below, because colour alone must never carry the meaning.
                ProgressView(value: summary.fractionUsed)
                    .tint(summary.isAtCap ? Color.red : Color.accentColor)
                Text(summary.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachUsageDetail")

                if summary.isAtCap {
                    Text(summary.capReachedMessage)
                        .font(.caption)
                        .foregroundStyle(Color.orange)
                        .accessibilityIdentifier("coachUsageAtCap")
                }

                Divider()

                Stepper(value: $agentMonthlyCapUSD, in: 0...200, step: 5) {
                    Text("Monthly limit · \(AgentSpendSummary.money(agentMonthlyCapUSD))")
                        .font(.subheadline)
                }
                .accessibilityIdentifier("coachUsageCapStepper")

                // HONEST FRAMING, deliberately in the shipped copy and not only in the docs: this is a
                // guardrail against one runaway sitting, not a boundary. Reinstalling resets it.
                Text("An estimate from this app's own usage, not a bill. The limit stops Coach on this device only — reinstalling resets it. Set $0 to pause Coach.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    // MARK: - Coach memory (agent-layer #17 — the UI half, Phase 5.2 Build 9a)

    /// Entry point to the durable-memory list. Placed with the other Coach cards (Usage above,
    /// Conversation below). #17 requires memory be VISIBLE and individually deletable, because a stored
    /// fact reaches every prompt and a wrong one has no other escape — this card is that door.
    private var coachMemorySection: some View {
        settingsCard(header: "Coach Memory") {
            NavigationLink {
                AgentMemoryView(context: modelContext)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "brain")
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("What Coach Remembers")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Text(coachMemorySubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("coachMemoryRow")
        }
    }

    /// Mirror the Routines/Exercises count convention.
    private var coachMemorySubtitle: String {
        let count = (try? modelContext.fetch(FetchDescriptor<AgentMemory>()))?.count ?? 0
        if count == 0 { return "Facts Coach uses on every question" }
        return count == 1 ? "1 stored fact" : "\(count) stored facts"
    }

    // MARK: - Coach conversation (L14 — clear the visible conversation, Phase 5.2 Build 9a)

    /// The clear-conversation control (L14). It **does not delete anything** — it records a cutoff so
    /// Coach hides the older conversation, in BOTH the visible thread and the prompt window. It lives in
    /// SETTINGS, not in Coach, so nothing in the chat surface implies threads are objects to manage; and
    /// the copy is honest that it cannot be undone here.
    private var coachConversationSection: some View {
        settingsCard(header: "Coach Conversation") {
            VStack(alignment: .leading, spacing: 10) {
                Button(role: .destructive) {
                    showClearConversationConfirm = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "eraser")
                        Text("Clear Conversation")
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("clearConversationButton")

                Text("Hides your Coach conversation from the screen and from what Coach reads next. Your "
                    + "rated answers are kept, and this can't be undone here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .confirmationDialog("Clear conversation?",
                            isPresented: $showClearConversationConfirm, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                UserDefaultsConversationCutoff().setCutoff(Date())
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This hides the conversation — it doesn't delete anything, and it can't be undone here. "
                + "New questions start a fresh conversation.")
        }
    }

    /// Delete all Coach data (agent-layer #17, Build 9d). Unlike Clear Conversation (which only hides),
    /// this REMOVES everything Coach holds. The confirm NAMES what goes — the user is about to lose things
    /// they may not know exist — using the deliberate-action confirm pattern restore uses; it is
    /// irreversible. See `Agent/AgentDataEraser.swift` for the exact scope and the device-preference line.
    private var coachDataSection: some View {
        settingsCard(header: "Coach Data") {
            VStack(alignment: .leading, spacing: 10) {
                Button(role: .destructive) {
                    showDeleteAllCoachDataConfirm = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "trash")
                        Text("Delete All Coach Data")
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("deleteAllCoachDataButton")

                Text("Permanently deletes your Coach conversation history and any saved diagnostic runs. Your "
                    + "stored memory facts, consent, and other settings are kept — delete individual facts in "
                    + "Coach Memory above. This can't be undone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .alert("Delete all Coach data?", isPresented: $showDeleteAllCoachDataConfirm) {
            Button("Delete", role: .destructive) { deleteAllCoachData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your Coach conversation history and any saved diagnostic runs. "
                + "Your stored memory facts (delete those in Coach Memory), your consent, and your settings "
                + "are kept. It also resets this month's Coach usage figure, since that's calculated from the "
                + "deleted conversation. This can't be undone.")
        }
    }

    /// Erase all Coach data via `CoachDataModel` (which toasts + reports no success on failure, the LOCKED
    /// CRUD discipline). No optimistic success.
    private func deleteAllCoachData() {
        _ = CoachDataModel(context: modelContext).eraseAll()
    }

    private func settingsCard<Content: View>(
        header: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(header)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 0) {
                content()
            }
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
        }
    }

    // MARK: - Data helpers (logic unchanged)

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
                // Auto-detects a 4.0 container folder vs. a single 3.0/4.0-payload .json.
                try BackupService(context: modelContext).importBackup(at: url)
                barWeight.reload()   // show the imported bar; never write the old one back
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

    /// Every restore entry point — Restore from a File, Restore from iCloud, the "Last pre-restore backup"
    /// row — asks this FIRST, before its confirmation, file picker or iCloud download: a restore is NOT
    /// allowed while a workout is in progress (operator decision 2026-10-16; the safety copy holds finished
    /// workouts only). The same check `restoreReplace` makes at its start, so the two can't disagree.
    /// Refused → the "Finish Your Workout First" alert (or, if the check itself fails, "Restore Failed")
    /// and nothing starts.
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
            showWorkoutInProgress = true
        } else {
            restoreErrorText = error.localizedDescription
            showRestoreError = true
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
            try BackupService(context: modelContext).restoreFromLatestPreRestoreSnapshot()
            barWeight.reload()          // show the restored bar; never write the old one back
            refreshLastSnapshotDate()   // a fresh seatbelt snapshot was written; older ones pruned
            showRestoreSuccess = true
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
                try BackupService(context: modelContext).restoreReplace(from: url)
                barWeight.reload()          // show the restored bar; never write the old one back
                refreshLastSnapshotDate()   // a fresh snapshot was just written
                showRestoreSuccess = true
            } catch {
                surfaceRestoreError(error)
            }
        case .failure(let error):
            restoreErrorText = error.localizedDescription
            showRestoreError = true
        }
    }
}


/// iCloud backup/restore alerts + the restore confirm, grouped so the (long) `SettingsView` body
/// modifier chain stays under the SwiftUI type-checker's expression limit (Build B). Behavior-identical
/// to applying these four modifiers inline. See docs/features/settings-export.md "iCloud backup".
private struct ICloudSurfaces: ViewModifier {
    @Binding var showBackupSuccess: Bool
    @Binding var showBackupError: Bool
    let backupErrorText: String?
    @Binding var showRestoreConfirm: Bool
    @Binding var showNoBackup: Bool
    let onRestoreConfirmed: () -> Void

    func body(content: Content) -> some View {
        content
            .alert("Backed Up to iCloud", isPresented: $showBackupSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("A copy of your data was saved to iCloud. It uploads in the background when you're online.")
            }
            .alert("iCloud Backup Failed", isPresented: $showBackupError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(backupErrorText ?? "Unknown error")
            }
            // SAME deliberate-action wording as local restore (routes through the same restoreReplace, so
            // the pre-restore seatbelt fires). Restore → download-gate + restore.
            .alert("Restore from iCloud Backup?", isPresented: $showRestoreConfirm) {
                Button("Restore", role: .destructive) { onRestoreConfirmed() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This replaces ALL current data with your iCloud backup. Your current data is backed up first. This can't be undone from within the app.")
            }
            .alert("No iCloud Backup Found", isPresented: $showNoBackup) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Back up to iCloud first, then you can restore here.")
            }
    }
}
