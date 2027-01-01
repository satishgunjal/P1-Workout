import SwiftUI

/// The stale card's time line on Today, "Started 3h 5m ago". It updates ITSELF once a minute, counted from the workout's
/// start, and exists only inside that card.
struct TodayStartedAgoText: View {
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 60)) { _ in
            // The real time, not the schedule's own date (see `TodayElapsedText`).
            Text(Self.text(startedAt: startedAt, now: Date()))
        }
    }

    /// The whole line: hours and minutes from one hour on, otherwise the minutes.
    static func text(startedAt: Date, now: Date) -> String {
        let secs = Int(now.timeIntervalSince(startedAt))
        let h = secs / 3600
        let m = (secs % 3600) / 60
        if h > 0 { return "Started \(h)h \(m)m ago" }
        return "Started \(m) min ago"
    }
}
