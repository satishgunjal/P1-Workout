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
        ZStack {
            // Replacement gate: while locked, render the Lock screen INSTEAD of the tab tree so
            // the lock covers an in-progress workout and the Settings sheet (both presented from
            // inside TodayView — an overlay could not cover them).
            if lock.isLocked {
                LockScreenView(lock: lock)
            } else {
                appTabs
            }

            // Privacy cover — net-new root overlay, DISTINCT from the lock; hides content in the
            // app-switcher snapshot the instant the app is non-active (even during grace).
            if lock.showPrivacyCover {
                PrivacyCoverView()
            }

            // App-wide passive error toast (CRUD-save failures). Only while unlocked AND not covered
            // by the privacy screen — so it never draws over the lock or the app-switcher snapshot.
            // Non-blocking overlay.
            if !lock.isLocked && !lock.showPrivacyCover {
                ErrorToastHost(reporter: errorReporter)
            }
        }
        .preferredColorScheme(preferredColorScheme)
        .onChange(of: scenePhase) { _, phase in
            lock.handleScenePhase(phase)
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
