import SwiftUI
import UIKit
import SwiftData

struct ContentView: View {
    @AppStorage(UserDefaultsKeys.appearance) private var appearance = "system"
    @AppStorage(UserDefaultsKeys.storeRecoveryOccurred) private var storeRecoveryOccurred = false
    @Environment(\.scenePhase) private var scenePhase

    /// Root app-lock controller (Face ID gate + app-switcher privacy cover). The scenePhase observer below is
    /// the ONLY root-level one — it drives the lock's grace timestamp + privacy cover, then the automatic
    /// iCloud backup's trigger (`AutoBackupTrigger`, which also hears the lock's `isLocked` changes and only
    /// reads the lock). Per-screen scenePhase handlers (ActiveWorkoutView / FinishWorkoutSheet audio) are
    /// separate & untouched.
    @State private var lock = AppLock.shared
    /// The app-wide failure messages (CRUD-save failures) — rendered in their own window above this tree
    /// (`ToastWindowManager`), where each stays until it is tapped or its kind of action succeeds.
    @State private var errorReporter = ErrorReporter.shared
    /// The five-slot shell. Owns the selected tab, the Coach cover, AND the `CoachModel` — the last of
    /// those is what makes a running turn survive the cover being dismissed (L17). Selecting the Coach
    /// slot presents the cover WITHOUT changing the selection (L1). See `AppShellModel`.
    @State private var shell = AppShellModel()
    /// The store the Coach model reads/writes through. Coach's model is owned by `shell` (L17), not by
    /// the cover, so a running turn survives dismissal.
    @Environment(\.modelContext) private var modelContext

    private var preferredColorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        // C1 (2026-08-07): the tab tree is rendered UNCONDITIONALLY — there is deliberately NO
        // `if lock.isLocked` branch here. The lock + the app-switcher privacy cover now live in an
        // opaque UIWindow ABOVE this tree (LockWindowManager), so locking no longer unmounts the
        // TabView. That eliminates the Issue-1 unmount (unlock lands back in the live logger with the
        // in-progress variation intact). A lingering `isLocked`-conditional render here would
        // reintroduce the unmount — do NOT add one. The failure messages likewise live in their own
        // UIWindow (ToastWindowManager); nothing lock/cover/message-related renders in this tree.
        appTabs
            .redrawProbeElement()   // UI tests only (`-uitestRedrawProbe`); otherwise the tabs unchanged
            .preferredColorScheme(preferredColorScheme)
            .onChange(of: scenePhase) { _, phase in
                lock.handleScenePhase(phase)
                LockWindowManager.shared.refresh()   // sync window with the new phase (snapshot-critical on background)
                // After the lock has seen the phase, so the trigger reads the lock's new state.
                AutoBackupTrigger.shared.scenePhaseChanged(phase, context: modelContext)
            }
            .onChange(of: lock.isLocked) { _, _ in
                LockWindowManager.shared.refresh()
                AutoBackupTrigger.shared.lockChanged(context: modelContext)
            }
            .onChange(of: lock.showPrivacyCover) { _, _ in LockWindowManager.shared.refresh() }
            .onAppear {
                ToastWindowManager.shared.install(reporter: errorReporter)
                LockWindowManager.shared.install(lock: lock)   // installs + refreshes (cold-launch-locked shows now)
                // SwiftUI does not reliably deliver the launch's first `.active` to `onChange`; the trigger's
                // one-check-per-period rule makes a double delivery harmless.
                AutoBackupTrigger.shared.scenePhaseChanged(scenePhase, context: modelContext)
            }
    }

    /// TabView selection routed through `AppShellModel.select`, so the Coach tag can be INTERCEPTED
    /// (L1): it presents a cover and never becomes the selection. Writing a plain `$shell.selectedTab`
    /// binding here would make Coach a real destination.
    private var tabSelection: Binding<AppTab> {
        Binding(get: { shell.selectedTab }, set: { shell.select($0) })
    }

    private var appTabs: some View {
        // Each tab's screen is created by a root view WITHOUT input (`Views/TabRoot….swift`), so a run of this body does
        // not create the screens again. Do not create a screen here, or hand a root anything.
        TabView(selection: tabSelection) {
            TabRootToday()
                .tabItem { Label(AppTab.today.label, systemImage: AppTab.today.systemImage) }
                .tag(AppTab.today)
            TabRootHistory()
                .tabItem { Label(AppTab.history.label, systemImage: AppTab.history.systemImage) }
                .tag(AppTab.history)
            TabRootProgress()
                .tabItem { Label(AppTab.progress.label, systemImage: AppTab.progress.systemImage) }
                .tag(AppTab.progress)
            // DISPLAYED as "Stats" (L2). The view, its file, its screenshots, and its owner doc all keep
            // the Analytics name — this is a display string, not a rename of the feature.
            TabRootStats()
                .tabItem { Label(AppTab.stats.label, systemImage: AppTab.stats.systemImage) }
                .tag(AppTab.stats)
            // The Coach SLOT. Its content is never displayed — selecting the tag is intercepted before
            // the selection changes — but a tagged view must exist for the tag to be selectable.
            Color.clear
                .tabItem { Label { Text(AppTab.coach.label) } icon: { coachTabIcon } }
                .tag(AppTab.coach)
        }
        .fullScreenCover(isPresented: $shell.isCoachPresented) {
            // The cover OBSERVES a model owned above it; it never creates one (L17).
            CoachView(model: shell.coach(context: modelContext))
        }
        .alert("Database Recovery", isPresented: $storeRecoveryOccurred) {
            Button("OK") { storeRecoveryOccurred = false }
        } message: {
            Text("\(AppName.full) couldn't open its data and started with an empty history. Your original data files are kept on this device and were not deleted. If you have a backup, you can restore it in Settings, under Backup and Restore. Contact support if you need help recovering the original files.")
        }
    }

    /// The Coach slot's icon, pre-tinted in the accent colour with `.alwaysOriginal` so the tab bar does
    /// NOT re-tint it for selected/unselected (L2: the slot is an action, not a destination, and must not
    /// read as one of the four states). Falls back to the plain symbol if the tinted image cannot be
    /// built — never a force-unwrap.
    ///
    /// NOTE (recorded in docs/features/coach.md): this fixes the ICON's colour. SwiftUI exposes no
    /// per-item control over a tab TITLE's colour, so the "Coach" word still follows the system's
    /// unselected style. Since the slot is never selected, it never renders in the SELECTED style — the
    /// part of L2 that matters — but the title is not accent-tinted.
    private var coachTabIcon: Image {
        let accent = UIColor(named: "AccentColor") ?? .systemOrange
        if let tinted = UIImage(systemName: AppTab.coach.systemImage)?
            .withTintColor(accent, renderingMode: .alwaysOriginal) {
            return Image(uiImage: tinted)
        }
        return Image(systemName: AppTab.coach.systemImage)
    }
}
