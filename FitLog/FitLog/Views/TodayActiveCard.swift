import SwiftUI
import SwiftData

/// Today's in-progress ("Workout in Progress") and stale ("Workout Still Active") cards, as pure functions of the active
/// workout's sets (docs/features/history.md, "The session title on Today"). Both read ALL the workout's sets — warm-ups
/// and working sets alike — so an exercise logged only as warm-ups is named, and the in-progress card's count names the
/// warm-ups. Finished-workout surfaces (the Last Workout card, `SessionRow`, History, the weekly line) are not built
/// here: they keep counting working sets only.
enum TodayActiveCard {

    /// The cards' exercise line entries, drawn by `SessionTitleLine`: the session title's rule (HI7,
    /// `VariationFormatting.sessionExerciseEntries`) over ALL the workout's sets, in first-logged order (`orderIndex`),
    /// so each exercise reads exactly as it will once the workout is finished.
    static func entries(for sets: [WorkoutSet]) -> [String] {
        VariationFormatting.sessionExerciseEntries(sets).map(\.label)
    }

    /// The in-progress card's count over every exercise's sets: "2 sets", "2 warmup sets", "2 sets · 1 warmup", "0 sets"
    /// (`SetFormatting.setCountText`). The stale card shows no count.
    static func countText(for sets: [WorkoutSet]) -> String {
        SetFormatting.setCountText(working: sets.filter { $0.setKind == "working" }.count,
                                   warmup: sets.filter { $0.setKind == "warmup" }.count)
    }
}

/// Supplies one workout's sets, in `orderIndex` order, through a live SwiftData query — so a card drawn from them redraws
/// on any saved insert or delete of that workout's sets (a set logged in the logger shows on Today when the logger
/// closes), with no relaunch.
struct TodayActiveSessionSets<Content: View>: View {
    @Query private var sets: [WorkoutSet]
    private let content: ([WorkoutSet]) -> Content

    init(sessionID: UUID, @ViewBuilder content: @escaping ([WorkoutSet]) -> Content) {
        let sid = sessionID
        _sets = Query(filter: #Predicate<WorkoutSet> { $0.sessionID == sid }, sort: \WorkoutSet.orderIndex)
        self.content = content
    }

    var body: some View {
        content(sets)
    }
}
