//
//  FitLogApp.swift
//  FitLog
//
//  Created by Satish Gunjal on 4/11/26.
//

import SwiftUI
import SwiftData

@main
struct FitLogApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            WorkoutSession.self,
            WorkoutSet.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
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
