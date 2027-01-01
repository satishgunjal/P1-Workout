// SIMULATOR-ONLY, like `UITestSeed.swift` (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator, so a
// physical-device build compiles it out. Kept in its own file so this seed never edits the shared one.
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData

extension UITestSeed {
    /// `-uitestSeedBand`: one finished workout of a custom band exercise, for the line under a disabled Log Set, Update
    /// or Add (docs/features/load-model.md "Entering a load") — dispatched from `FitLogApp` after `seedIfRequested`,
    /// whose central reset has already emptied the store.
    static let bandArgument = "-uitestSeedBand"

    /// The custom band exercise the seed logs ("Green × 15").
    static let bandExerciseName = "Band Pull-Apart"

    static func seedBandIfRequested(into container: ModelContainer,
                                    arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(bandArgument) else { return }
        seedBand(into: container)
    }

    /// Yesterday, one finished workout: two working sets of the band exercise, each Green × 15.
    static func seedBand(into container: ModelContainer) {
        let context = ModelContext(container)

        let bandID = CustomExercise.makeID()
        context.insert(CustomExercise(id: bandID, name: bandExerciseName, dimensionsJSON: "[]",
                                      loadType: "bodyweight", loadKind: "band"))

        let finishedAt = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        let startedAt = finishedAt.addingTimeInterval(-20 * 60)
        let session = WorkoutSession(startedAt: startedAt, finishedAt: finishedAt,
                                     dayKey: DateFormatter.localDayKey(from: finishedAt), status: "finished",
                                     lastInteractionAt: finishedAt, bodyweightKg: 80)
        context.insert(session)
        for order in 1...2 {
            context.insert(WorkoutSet(sessionID: session.id, exerciseID: bandID, variationKey: bandID,
                                      attributes: [:], externalLoadKg: nil, reps: 15, orderIndex: order,
                                      setKind: "working", loggedAt: startedAt.addingTimeInterval(Double(order) * 180),
                                      loadMode: LoadMode.band.rawValue, bandLabel: "Green"))
        }

        try? context.save()
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
        UserDefaults.standard.set("bench_press", forKey: UserDefaultsKeys.lastSelectedExerciseID)
    }
}
#endif
