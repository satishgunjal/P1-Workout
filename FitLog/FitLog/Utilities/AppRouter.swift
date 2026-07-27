import Foundation
import Observation

/// Minimal bridge from the UIKit `AppDelegate` (notification taps) to SwiftUI navigation
/// state. A tap sets a token; `TodayView` observes it and opens the active-workout cover
/// **iff a session is active** (otherwise it stays on Today — no competing nav path).
///
/// READ-ONLY: no persistence. This exists only so the AppDelegate doesn't need to reach
/// into SwiftUI state or duplicate the session lookup.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    private init() {}

    /// Bumped each time a notification tap requests the active workout. `TodayView` reacts
    /// via `.onChange`; using a monotonically-increasing token makes repeated taps distinct.
    private(set) var openActiveWorkoutToken = 0

    /// Called from the AppDelegate `didReceive` tap handler.
    func requestOpenActiveWorkout() {
        openActiveWorkoutToken += 1
    }
}
