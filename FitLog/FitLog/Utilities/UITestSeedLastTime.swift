// SIMULATOR-ONLY, like `UITestSeed.swift` (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator, so a
// physical-device build compiles it out. Kept in its own file so this seed never edits the shared one.
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData

extension UITestSeed {
    /// `-uitestSeedLastTime`: history for the logger's "Last time" block (docs/features/logger.md) — dispatched from
    /// `FitLogApp` right after `seedIfRequested`, whose central reset has already emptied the store.
    static let lastTimeArgument = "-uitestSeedLastTime"

    /// The custom stack exercise the seed logs ("Stack 7 × 10").
    static let lastTimeStackExerciseName = "Lat Pulldown"

    static func seedLastTimeIfRequested(into container: ModelContainer,
                                        arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(lastTimeArgument) else { return }
        seedLastTime(into: container)
    }

    /// Three days ago, one finished session: Flat · Barbell bench with a warm-up and FOUR working sets
    /// (175 × 7 · 175 × 6 · 155 × 6 · 155 × 5); Standard · Neutral pull-ups with FIVE (BW × 10 · +25 × 6 · +25 × 5 ·
    /// +25 × 5 · −20 × 8), which wrap; and a custom stack exercise with three (Stack 7 × 10 · Stack 8 × 8 ·
    /// Stack 8 × 7). Ten days ago, an older bench session (165 × 8 × 3), so "last time" is the newer one.
    static func seedLastTime(into container: ModelContainer) {
        let context = ModelContext(container)
        let lb = { (x: Double) in x / 2.20462 }

        let stackID = CustomExercise.makeID()
        context.insert(CustomExercise(id: stackID, name: lastTimeStackExerciseName, dimensionsJSON: "[]",
                                      loadType: "bodyweight", loadKind: "stack"))

        func session(daysAgo: Int, minutes: Int) -> WorkoutSession {
            let finishedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
            let s = WorkoutSession(startedAt: finishedAt.addingTimeInterval(-Double(minutes) * 60),
                                   finishedAt: finishedAt, dayKey: DateFormatter.localDayKey(from: finishedAt),
                                   status: "finished", lastInteractionAt: finishedAt, bodyweightKg: 80)
            context.insert(s)
            return s
        }
        var order = 0
        func add(_ s: WorkoutSession, _ exerciseID: String, _ variationKey: String, _ attributes: [String: String],
                 kg: Double?, reps: Int, kind: String = "working", mode: LoadMode, stack: Int? = nil) {
            order += 1
            context.insert(WorkoutSet(sessionID: s.id, exerciseID: exerciseID, variationKey: variationKey,
                                      attributes: attributes, externalLoadKg: kg, reps: reps, orderIndex: order,
                                      setKind: kind, loggedAt: (s.startedAt).addingTimeInterval(Double(order) * 180),
                                      loadMode: mode.rawValue, stackPosition: stack))
        }

        let bench = "bench_press|angle=flat|equipment=barbell"
        let benchAttrs = ["angle": "Flat", "equipment": "Barbell"]
        let pullUp = "pull_up|grip_direction=neutral|grip_width=standard"
        let pullAttrs = ["grip_width": "Standard", "grip_direction": "Neutral"]

        let older = session(daysAgo: 10, minutes: 50)
        for _ in 0..<3 { add(older, "bench_press", bench, benchAttrs, kg: lb(165), reps: 8, mode: .external) }

        let last = session(daysAgo: 3, minutes: 75)
        add(last, "bench_press", bench, benchAttrs, kg: lb(95), reps: 10, kind: "warmup", mode: .external)
        for (load, reps) in [(175.0, 7), (175, 6), (155, 6), (155, 5)] {
            add(last, "bench_press", bench, benchAttrs, kg: lb(load), reps: reps, mode: .external)
        }
        add(last, "pull_up", pullUp, pullAttrs, kg: 0, reps: 10, mode: .bodyweight)
        for reps in [6, 5, 5] { add(last, "pull_up", pullUp, pullAttrs, kg: lb(25), reps: reps, mode: .added) }
        add(last, "pull_up", pullUp, pullAttrs, kg: lb(-20), reps: 8, mode: .assisted)
        for (position, reps) in [(7, 10), (8, 8), (8, 7)] {
            add(last, stackID, stackID, [:], kg: nil, reps: reps, mode: .stack, stack: position)
        }

        try? context.save()
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
        UserDefaults.standard.set("bench_press", forKey: UserDefaultsKeys.lastSelectedExerciseID)
    }
}
#endif
