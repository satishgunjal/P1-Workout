#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only deterministic data seeding for UI-test screenshot runs.
/// Triggered by launch argument `-uitestSeedBench`. Never compiled into release.
enum UITestSeed {
    static func seedIfRequested(into container: ModelContainer) {
        guard ProcessInfo.processInfo.arguments.contains("-uitestSeedBench") else { return }
        let context = ModelContext(container)

        // Start from a clean slate so the seed is deterministic across reruns.
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        // A finished bench session 5 days ago: Flat · Barbell, 135 × 8 · 135 × 7 · 145 × 5.
        let fiveDaysAgo = Calendar.current.date(byAdding: .day, value: -5, to: Date()) ?? Date()
        let session = WorkoutSession(
            startedAt: fiveDaysAgo.addingTimeInterval(-3600),
            finishedAt: fiveDaysAgo,
            dayKey: DateFormatter.localDayKey(from: fiveDaysAgo),
            status: "finished",
            lastInteractionAt: fiveDaysAgo,
            bodyweightKg: 80
        )
        context.insert(session)

        let flatBarbell = "bench_press|angle=flat|equipment=barbell"
        let attrs = ["angle": "Flat", "equipment": "Barbell"]
        let lbsToKg = { (lb: Double) in lb / 2.20462 }
        let sets: [(Double, Int)] = [(135, 8), (135, 7), (145, 5)]
        for (index, entry) in sets.enumerated() {
            context.insert(WorkoutSet(
                sessionID: session.id,
                exerciseID: "bench_press",
                variationKey: flatBarbell,
                attributes: attrs,
                externalLoadKg: lbsToKg(entry.0),
                reps: entry.1,
                orderIndex: index + 1,
                setKind: "working",
                loggedAt: fiveDaysAgo
            ))
        }
        context.insert(ExerciseNote(
            sessionID: session.id,
            exerciseID: "bench_press",
            text: "Paused reps — felt strong, add weight next time.",
            createdAt: fiveDaysAgo
        ))

        try? context.save()

        // New active sessions auto-populate bodyweight from Settings; set it so the
        // bodyweight lifts (pull-up/dip) compute volume in the captures.
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
        UserDefaults.standard.set("bench_press", forKey: UserDefaultsKeys.lastSelectedExerciseID)
    }
}
#endif
