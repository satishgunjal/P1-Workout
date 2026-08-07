import SwiftUI

struct ContentView: View {
    @AppStorage(UserDefaultsKeys.appearance) private var appearance = "system"
    @AppStorage(UserDefaultsKeys.storeRecoveryOccurred) private var storeRecoveryOccurred = false
    @Environment(\.scenePhase) private var scenePhase

    /// Root app-lock controller (Face ID gate + app-switcher privacy cover). This is the ONLY
    /// root-level scenePhase observer — it drives the grace timestamp + privacy cover. Per-screen
    /// scenePhase handlers (ActiveWorkoutView / FinishWorkoutSheet audio) are separate & untouched.
    @State private var lock = AppLock.shared
    /// App-wide passive error surface (CRUD-save failures) — rendered as the top ZStack layer.
    @State private var errorReporter = ErrorReporter.shared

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
        // reintroduce the unmount — do NOT add one. The CRUD toast likewise lives in its own
        // UIWindow (ToastWindowManager); nothing lock/cover/toast-related renders in this tree.
        appTabs
            .preferredColorScheme(preferredColorScheme)
            .onChange(of: scenePhase) { _, phase in
                lock.handleScenePhase(phase)
                LockWindowManager.shared.refresh()   // sync window with the new phase (snapshot-critical on background)
            }
            .onChange(of: lock.isLocked) { _, _ in LockWindowManager.shared.refresh() }
            .onChange(of: lock.showPrivacyCover) { _, _ in LockWindowManager.shared.refresh() }
            .onAppear {
                ToastWindowManager.shared.install(reporter: errorReporter)
                LockWindowManager.shared.install(lock: lock)   // installs + refreshes (cold-launch-locked shows now)
            }
    }

    private var appTabs: some View {
        TabView {
            TodayView()
                .tabItem { Label("Today", systemImage: "house.fill") }
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.fill") }
            ProgressChartView()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
            AnalyticsView()
                .tabItem { Label("Analytics", systemImage: "chart.bar.xaxis") }
        }
        .alert("Database Recovery", isPresented: $storeRecoveryOccurred) {
            Button("OK") { storeRecoveryOccurred = false }
        } message: {
            Text("A database error occurred on the previous launch. Your original data files were preserved on device and were not deleted. Contact support if you need help recovering them.")
        }
    }
}
