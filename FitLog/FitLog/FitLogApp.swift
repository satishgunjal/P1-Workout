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

    var sharedModelContainer: ModelContainer = {
        let schema = Schema(versionedSchema: FitLogSchemaV3.self)
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        func makeContainer() throws -> ModelContainer {
            try ModelContainer(
                for: schema,
                migrationPlan: FitLogMigrationPlan.self,
                configurations: [modelConfiguration]
            )
        }

        let container: ModelContainer
        do {
            container = try makeContainer()
        } catch {
            // Clean reset (D4): no real data exists pre-redesign. If an old/incompatible
            // store is on disk, drop it and start SchemaV2 fresh rather than crashing.
            if let url = modelConfiguration.url as URL?,
               FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
                try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("store-shm"))
                try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("store-wal"))
            }
            do {
                container = try makeContainer()
            } catch {
                fatalError("Could not create ModelContainer after clean reset: \(error)")
            }
        }

        #if DEBUG
        UITestSeed.seedIfRequested(into: container)
        #endif
        return container
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    NotificationService.requestPermission()
                }
        }
        .modelContainer(sharedModelContainer)
    }
}

// MARK: - AppDelegate (foreground notification display)

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Show notifications even when the app is in the foreground
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
