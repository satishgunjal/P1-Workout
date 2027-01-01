import SwiftUI

/// The Today tab's root. It takes no input and holds no property, so an update of the shell (`ContentView`: Coach opens or
/// closes, the tab, the app's phase or the lock changes) finds nothing changed and does not create the screen again.
/// Never give it a property. Guard: `SpeedTabsUITests`, through the redraw probe.
struct TabRootToday: View {
    var body: some View {
        let _ = RedrawProbe.count(.todayRoot)   // once per run of this body; counts only under its launch argument
        TodayView()
    }
}
