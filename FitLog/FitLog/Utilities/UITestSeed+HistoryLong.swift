// SIMULATOR-ONLY, like `UITestSeed.swift` (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator, so a
// physical-device build compiles it out. In its own file because `UITestSeed.swift` is at its size ceiling.
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData

extension UITestSeed {
    /// `-uitestHistoryLong` (with `-uitestSeedHistory`): a history of 3,000 finished workouts INSTEAD of the ordinary
    /// history seed, for tests that need a long list. Without the argument the ordinary seed is unchanged.
    static let historyLongArgument = "-uitestHistoryLong"

    static let historyLongCount = 3_000

    /// The positions, counted from the newest workout (0), that hold Overhead Press · Barbell. No other workout does,
    /// so a test finds "about row 100" by that name.
    static let historyLongOverheadPressPositions = 96...104

    /// The history seed `arguments` ask for: the long one with `-uitestHistoryLong`, else the ordinary one.
    static func seedRequestedHistory(into container: ModelContainer, arguments: [String]) {
        if arguments.contains(historyLongArgument) {
            seedLongHistory(into: container)
        } else {
            seedHistory(into: container)
        }
    }

    /// One exercise of a long-history workout: its catalog id, its variation and its working load in kg.
    private struct LongHistoryExercise {
        let id: String
        let attributes: [String: String]
        let loadKg: Double
    }

    /// Finished workouts, 3 to 5 a week, the newest yesterday and never two on one day. Each holds ONE exercise with 3
    /// or 4 working sets, so the card's trash asks "Delete Workout?" at once. Everything is stored in one save.
    private static func seedLongHistory(into container: ModelContainer) {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        let inTurn = [
            LongHistoryExercise(id: "bench_press", attributes: ["angle": "Flat", "equipment": "Barbell"], loadKg: 60),
            LongHistoryExercise(id: "squat", attributes: ["bar_position": "Low bar"], loadKg: 90),
            LongHistoryExercise(id: "deadlift", attributes: ["bar_type": "Standard"], loadKg: 120),
        ]
        // No position: the title then reads exactly "Overhead Press · Barbell".
        let overheadPress = LongHistoryExercise(id: "overhead_press", attributes: ["equipment": "Barbell"], loadKg: 40)
        // Days before the week's last day, week by week in turn: 4, 3, 5 and 4 workouts.
        let weeks = [[0, 2, 4, 6], [1, 3, 5], [0, 1, 3, 4, 6], [0, 2, 3, 5]]

        for position in 0..<historyLongCount {
            let exercise = historyLongOverheadPressPositions.contains(position)
                ? overheadPress : inTurn[position % inTurn.count]
            let session = makeSession(context, daysAgo: longHistoryDaysAgo(position: position, weeks: weeks),
                                      durationMin: 45 + position % 30, bodyweightKg: 80)
            addSets(context, session: session, exerciseID: exercise.id,
                    variationKey: VariationKeyGenerator.key(exerciseID: exercise.id, attributes: exercise.attributes),
                    attributes: exercise.attributes,
                    entries: (0..<(3 + position % 2)).map { (exercise.loadKg + 2.5 * Double($0), 8 - $0, 2) },
                    startOrder: 1)
        }
        do { try context.save() } catch { print("[FitLog] ⚠️ The long history seed failed: \(error)") }
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }

    /// Whole days from the workout at `position` (0 = the newest, yesterday) to today, going through `weeks` in turn.
    private static func longHistoryDaysAgo(position: Int, weeks: [[Int]]) -> Int {
        let perCycle = weeks.reduce(0) { $0 + $1.count }
        var rest = position % perCycle
        var week = 0
        while rest >= weeks[week].count {
            rest -= weeks[week].count
            week += 1
        }
        return 1 + 7 * (position / perCycle * weeks.count + week) + weeks[week][rest]
    }
}
#endif
