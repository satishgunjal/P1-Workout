import SwiftUI

/// The Stats tab's root (the Analytics screen). It takes no input from the shell, so an update of the shell does not create
/// the screen again (see `TabRootToday`). It reads only the day (`TabRootDay`) and whether a saved workout changed
/// (`TabRootStatsChanges`), and tells the latter when Stats comes on screen and leaves it: a new day or a changed workout
/// creates the screen's value again, and the screen keeps its state. Never hand it anything.
struct TabRootStats: View {
    var body: some View {
        let _ = RedrawProbe.count(.statsRoot)   // once per run of this body; counts only under its launch argument
        let _ = TabRootDay.shared.dayKey   // read so that a new day runs this body: the notes' dates, the range
        let _ = TabRootStatsChanges.shared.revision   // read so that a changed workout does: the screen fetches in its body
        AnalyticsView()
            .onAppear { TabRootStatsChanges.shared.appeared() }
            .onDisappear { TabRootStatsChanges.shared.disappeared() }
    }
}
