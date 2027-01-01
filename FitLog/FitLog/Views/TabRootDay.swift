import Foundation
import Observation
import UIKit

/// The phone's calendar day, for the roots of the History, Progress and Stats tabs. Those screens show words and ranges
/// worked out from today (the calendar's ring, "This Week", a note's "Yesterday", the 3 months), and an update of the
/// shell does not create them again (`TabRootToday`). So their roots read this day: a new one runs each of them once,
/// and nothing else does. Guard: `SpeedTabRootDayTests`.
@MainActor
@Observable
final class TabRootDay {
    static let shared = TabRootDay()

    /// The day as `DateFormatter.localDayKey` gives it, in the phone's zone.
    private(set) var dayKey: String

    private let now: () -> Date

    /// `center` and `now` are the device's; only a test passes others.
    init(center: NotificationCenter = .default, now: @escaping () -> Date = { Date() }) {
        self.now = now
        dayKey = DateFormatter.localDayKey(from: now())
        // iOS posts this at midnight and at a change of the clock or time zone, always on the main thread; a suspended
        // app gets it when it returns. `queue: nil` runs the block inside the post. The observer is never removed: the
        // one instance of the app lives as long as the app, and a test's goes with its own center.
        _ = center.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil,
                               queue: nil) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timeChanged()
            }
        }
    }

    /// Sets the day only when it is another one, so the same day wakes no observer.
    private func timeChanged() {
        let today = DateFormatter.localDayKey(from: now())
        guard today != dayKey else { return }
        dayKey = today
    }
}
