// SIMULATOR-ONLY, like `UITestSeed.swift` (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator, so a
// physical-device build compiles it out. Kept in its own file so this seed never edits the shared one (at its ceiling).
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData

extension UITestSeed {
    /// `-uitestSeedRoutineDue`: two routines on the LAUNCH date's weekday, the second one due
    /// (docs/features/routines.md RT15) — dispatched from `FitLogApp` right after `seedIfRequested`, whose central
    /// reset has already emptied the store.
    static let routineDueArgument = "-uitestSeedRoutineDue"
    /// The routine done 2 days ago (first in the routines' order).
    static let routineDueRecentName = "Barbell Day"
    /// The routine done 9 days ago — the due one (second in the routines' order).
    static let routineDueOlderName = "Dumbbell Day"

    static func seedRoutineDueIfRequested(into container: ModelContainer,
                                          arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(routineDueArgument) else { return }
        seedRoutineDue(into: container)
    }

    /// Barbell Day (sortOrder 0) and Dumbbell Day (sortOrder 1) differ by one variation (the bench's equipment), both
    /// on `now`'s weekday. One finished workout 2 days ago logged Barbell Day's entries, with a dumbbell-bench WARM-UP
    /// (ignored); one 9 days ago logged Dumbbell Day's. So Dumbbell Day is due: Today offers only it, and the + menu
    /// lists it first, subtitled "Due today".
    static func seedRoutineDue(into container: ModelContainer, now: Date = Date(), calendar: Calendar = .current) {
        let context = ModelContext(container)
        let weekday = RoutineWeekdays.storedMask([calendar.component(.weekday, from: now)])
        let barbell = Routine(name: routineDueRecentName, sortOrder: 0, weekdayMask: weekday)
        let dumbbell = Routine(name: routineDueOlderName, sortOrder: 1, weekdayMask: weekday)
        context.insert(barbell)
        context.insert(dumbbell)

        let benchBarbell = ("bench_press", ["angle": "Flat", "equipment": "Barbell"])
        let benchDumbbell = ("bench_press", ["angle": "Flat", "equipment": "Dumbbell"])
        let squat = ("squat", ["bar_position": "Low bar"])
        let deadlift = ("deadlift", ["bar_type": "Standard"])
        func key(_ e: (String, [String: String])) -> String {
            VariationKeyGenerator.key(exerciseID: e.0, attributes: e.1)
        }
        for (index, e) in [benchBarbell, squat, deadlift].enumerated() {
            context.insert(RoutineExercise(routineID: barbell.id, orderIndex: index, exerciseID: e.0,
                                           variationKey: key(e)))
        }
        for (index, e) in [benchDumbbell, squat, deadlift].enumerated() {
            context.insert(RoutineExercise(routineID: dumbbell.id, orderIndex: index, exerciseID: e.0,
                                           variationKey: key(e)))
        }

        func workout(daysAgo: Int, working: [(String, [String: String])], warmups: [(String, [String: String])] = []) {
            let finishedAt = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            let session = WorkoutSession(startedAt: finishedAt.addingTimeInterval(-3600), finishedAt: finishedAt,
                                         dayKey: DateFormatter.localDayKey(from: finishedAt), status: "finished",
                                         lastInteractionAt: finishedAt, bodyweightKg: 80)
            context.insert(session)
            var order = 0
            for (e, kind) in warmups.map({ ($0, "warmup") }) + working.map({ ($0, "working") }) {
                order += 1
                context.insert(WorkoutSet(sessionID: session.id, exerciseID: e.0, variationKey: key(e), attributes: e.1,
                                          externalLoadKg: 60, reps: 5, orderIndex: order, setKind: kind,
                                          loggedAt: session.startedAt.addingTimeInterval(Double(order) * 180),
                                          loadMode: LoadMode.external.rawValue))
            }
        }
        workout(daysAgo: 2, working: [benchBarbell, squat, deadlift], warmups: [benchDumbbell])
        workout(daysAgo: 9, working: [benchDumbbell, squat, deadlift])

        try? context.save()
    }
}
#endif
