import SwiftUI

struct ContentView: View {
    @AppStorage(UserDefaultsKeys.appearance) private var appearance = "system"
    @AppStorage(UserDefaultsKeys.storeRecoveryOccurred) private var storeRecoveryOccurred = false

    private var preferredColorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Today", systemImage: "house.fill") }
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.fill") }
            ProgressChartView()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
            AnalyticsView()
                .tabItem { Label("Analytics", systemImage: "chart.xyaxis.line") }
        }
        .preferredColorScheme(preferredColorScheme)
        .alert("Database Recovery", isPresented: $storeRecoveryOccurred) {
            Button("OK") { storeRecoveryOccurred = false }
        } message: {
            Text("A database error occurred on the previous launch. Your original data files were preserved on device and were not deleted. Contact support if you need help recovering them.")
        }
    }
}
