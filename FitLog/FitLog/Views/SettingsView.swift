import SwiftUI
import SwiftData
import UIKit

struct SettingsView: View {
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @AppStorage(UserDefaultsKeys.appearance) private var appearance = "system"
    @AppStorage(UserDefaultsKeys.lockEnabled) private var lockEnabled = false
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
    @State private var showHealthPrimer = false
    @State private var showNoPasscodeWarning = false
    /// Bumped by the Coach screen after a limit change or a delete-all, so the Coach row's value is redrawn.
    @State private var coachUsageRevision = 0
    /// The Back Up to iCloud row's model — the APP's one model, alive as long as the app, so a backup started anywhere
    /// (the tap, or the schedule) shows in every Settings sheet opened during it — and the flag for a running iCloud
    /// restore, which stays THIS sheet's: leaving the Backup and Restore screen and coming back while a restore runs
    /// still shows it and keeps its row disabled. Both are handed to the screen (the flag as a binding). The model is
    /// held in a `@State` so a rebuild of this view (TodayView can rebuild it every second during a workout) keeps it.
    @State private var iCloudBackupRow = ICloudBackupRowModel.shared
    @State private var iCloudRestoreInFlight = false
    /// The results of the Backup and Restore screen's restores and the iCloud backup's alert — held here, beside the
    /// row's model and the flag, and presented on the NavigationStack (`SettingsBackupOutcomeAlerts`), so a result that
    /// arrives after the user left that screen still shows over whichever Settings screen is on top.
    @State private var backupOutcome = SettingsBackupOutcome()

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
                Text(AppLockCopy.passcodeRequiredMessage)
            }
            .task { await refreshHealth(isPassive: true) }
            .onChange(of: showHealthPrimer) { _, presented in
                // The user may have just connected in the primer → refresh the state, always.
                if !presented { Task { await refreshHealth(isPassive: false) } }
            }
            // A unit change re-shows the bar from kilograms (saved, or a typed number converted once); saves nothing.
            .onChange(of: displayUnit) { _, new in barWeight.unitChanged(to: new); bodyWeight.unitChanged(to: new) }
        }
        // The Backup and Restore screen's result alerts are on the stack itself, so they present over whichever page
        // is showing — including after the user left that screen while an iCloud backup or restore ran.
        .modifier(SettingsBackupOutcomeAlerts(outcome: $backupOutcome))
        // On the stack itself, so it runs when the sheet closes (Done or a swipe down), not on a push.
        .onDisappear { barWeight.save() }
        // Also on the stack itself, not on the List (SwiftUI may cancel a List's task on a push): the model follows the
        // iCloud copy for as long as the sheet is open, so the Backup and Restore row's value stays current, and stops
        // when the sheet closes. This body never reads the model's state — the row's label does.
        .task { await iCloudBackupRow.follow() }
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

    /// COACH: the month's estimate against the limit — the same meter call the Coach screen's Usage group makes. Reads
    /// `coachUsageRevision` so a limit change or a delete-all on the Coach screen redraws this row.
    private var coachGroup: some View {
        _ = coachUsageRevision
        let summary = AgentSpendMeter(context: modelContext).summary()
        return Section {
            NavigationLink {
                SettingsCoachView(onUsageChanged: { coachUsageRevision += 1 })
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
                Text("App Lock requires Face ID or your passcode to open \(AppName.full).")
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
    /// chevron matching the system's — not the app's accent colour. The colours are explicit (`Color.primary`,
    /// `Color.secondary`, `Color(.tertiaryLabel)`) because inside a Button's label the hierarchical styles
    /// (`.primary`, `.secondary`, `.tertiary`) are levels of the button's tint, which is the accent colour.
    private func healthButtonLabel(_ value: String) -> some View {
        HStack {
            Text("Apple Health")
                .foregroundStyle(Color.primary)
            Spacer()
            Text(value)
                .foregroundStyle(Color.secondary)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
        }
        .contentShape(Rectangle())
    }

    /// DATA: Backup and Restore, with the backup's state as its value (`SettingsBackupRowLabel`, from the same model the
    /// screen's Back Up to iCloud row reads). The screen reports a successful restore or import back here, and the report reloads the
    /// Bar Weight field (`SettingsBackupActions.barWeightReload`), so closing Settings never writes the old bar back.
    private var dataGroup: some View {
        Section {
            NavigationLink {
                SettingsBackupView(iCloudBackupRow: iCloudBackupRow, iCloudRestoreInFlight: $iCloudRestoreInFlight,
                                   outcome: $backupOutcome,
                                   onDataReplaced: SettingsBackupActions.barWeightReload(for: $barWeight))
            } label: {
                SettingsBackupRowLabel(model: iCloudBackupRow)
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

    // MARK: - Apple Health helpers (the Apple Health row)

    /// Deep-link to FitLog's page in iOS Settings (the closest public entry point to its
    /// Health privacy toggles). The text directions in `HealthCopy.accessOffGuidance`
    /// name the exact path.
    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Recompute readiness state if connected (reuses the existing refresh — no new
    /// query logic) so the Apple Health row reflects the current access state when Settings opens. On appearing the
    /// request is passive: a fresh reading, or a read still running, serves it (`ReadinessFreshness`).
    private func refreshHealth(isPassive: Bool) async {
        guard health.isHealthDataAvailable, health.hasRequestedAuthorization else { return }
        guard health.freshnessAnswer(isPassive: isPassive) == .read else { return }
        await health.refresh()
    }
}
