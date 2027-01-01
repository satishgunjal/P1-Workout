import SwiftUI

/// The in-progress card's time line on Today, "1:05 elapsed". It updates ITSELF once a second, so Today's own body does not
/// run while the time does (guard: `SpeedTabsUITests`). It exists only inside that card: with no workout in progress nothing
/// ticks.
struct TodayElapsedText: View {
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { _ in
            // The real time, not the schedule's own date: start + n seconds minus start can come out a hair under n in
            // floating point, and cutting to whole seconds would then lose a second.
            Text(Self.text(startedAt: startedAt, now: Date()))
        }
    }

    /// The whole line: minutes and two-digit seconds, from one hour on hours with two-digit minutes and seconds. A start
    /// in the future gives "0:00 elapsed", never a negative time.
    static func text(startedAt: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(startedAt)))
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d elapsed", h, m, s) }
        return String(format: "%d:%02d elapsed", m, s)
    }
}
