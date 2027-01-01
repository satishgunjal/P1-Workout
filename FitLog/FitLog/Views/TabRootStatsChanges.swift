import Foundation
import Observation
import SwiftData

/// Tells the Stats tab's root that a saved workout changed. The Analytics screen reads rest times, duration, density, RIR
/// and session notes with plain fetches in its body, and an update of the shell does not create it again
/// (`TabRootToday`). So its root reads `revision`, which rises when the store changed something those fetches show: at
/// once while Stats is on screen, else once when it appears. A hidden Stats is never run for a saved set, and an
/// appearing with no change runs nothing. Guard: `SpeedTabRootStatsTests`, `SpeedTabsUITests`.
@MainActor
@Observable
final class TabRootStatsChanges {
    /// Made when the root's body first runs, so nothing saved before that first reading of the store is noted.
    static let shared = TabRootStatsChanges()

    /// The models `AnalyticsView`'s repository fetches show: the workouts (their times, notes and body weight), their sets,
    /// and the custom exercises (the rest rows' names). A weigh-in is not one: the screen has a live query for it. An
    /// `ExerciseNote` is not one either: the notes shown are the workouts' own.
    static let shownModels: [any PersistentModel.Type] = [WorkoutSession.self, WorkoutSet.self, CustomExercise.self]
    private static let shownNames = Set(shownModels.map { String(describing: $0) })

    /// The one observed value.
    private(set) var revision = 0

    /// Not observed: writing them wakes nobody.
    @ObservationIgnored private var isOnScreen = false
    @ObservationIgnored private var changedWhileHidden = false

    /// `center` is the device's, where SwiftData posts. The observer is never removed: the app's one instance lives as
    /// long as the app, and the block holds it weakly.
    init(center: NotificationCenter = .default) {
        _ = center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] notification in
            let names = TabRootStatsChanges.changedModels(in: notification)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.saved(names)
            }
        }
    }

    /// Stats came on screen: what changed while it was hidden counts now, once.
    func appeared() {
        isOnScreen = true
        guard changedWhileHidden else { return }
        changedWhileHidden = false
        revision += 1
    }

    func disappeared() {
        isOnScreen = false
    }

    /// A save that touched the models `names`; none named counts as one that matters.
    private func saved(_ names: Set<String>) {
        guard names.isEmpty || !names.isDisjoint(with: Self.shownNames) else { return }
        if isOnScreen { revision += 1 } else { changedWhileHidden = true }
    }

    /// The names of the models a `ModelContext.didSave` notification says were inserted, updated or deleted.
    nonisolated private static func changedModels(in notification: Notification) -> Set<String> {
        let info = notification.userInfo ?? [:]
        let keys: [ModelContext.NotificationKey] = [.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers]
        var names: Set<String> = []
        for key in keys {
            let value = info[key.rawValue] ?? info[key]
            if let identifiers = value as? [PersistentIdentifier] {
                names.formUnion(identifiers.map { $0.entityName })
            } else if let identifiers = value as? Set<PersistentIdentifier> {
                names.formUnion(identifiers.map { $0.entityName })
            }
        }
        return names
    }
}
