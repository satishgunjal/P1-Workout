import SwiftUI

/// The History tab's root. It takes no input from the shell, so an update of the shell does not create the screen again
/// (see `TabRootToday`). It reads only the day (`TabRootDay`): a new day creates the screen's value again, and the screen
/// keeps its state. Never hand it anything.
struct TabRootHistory: View {
    var body: some View {
        let _ = RedrawProbe.count(.historyRoot)   // once per run of this body; counts only under its launch argument
        let _ = TabRootDay.shared.dayKey   // read so that a new day runs this body: the ring on today, "This Week"
        HistoryView()
    }
}
