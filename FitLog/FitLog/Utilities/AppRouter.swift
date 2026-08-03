import Foundation
import Observation

/// Minimal bridge from the UIKit `AppDelegate` (notification taps) to SwiftUI navigation
/// state. A tap bumps a monotonic token; the consumer (`TodayView`) reconciles it and opens
/// the active-workout cover **iff a session is active** (otherwise it stays on Today — no
/// competing nav path).
///
/// Route delivery is **compare-and-consume**, not edge-only: the consumer reconciles the token
/// both on change AND on appear, comparing against `lastConsumedOpenToken`. So a tap that
/// arrives while the consumer is UNMOUNTED (e.g. under the upcoming Face ID gate, which unmounts
/// the tab tree while locked) is still applied when the consumer returns, and a tap already
/// handled is not re-applied on a later unrelated re-mount.
///
/// READ-ONLY: no persistence. This exists only so the AppDelegate doesn't need to reach into
/// SwiftUI state or duplicate the session lookup.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    private init() {}

    /// Bumped each time a notification tap requests the active workout. `TodayView` reacts via
    /// `.onChange`; the monotonically-increasing token makes repeated taps distinct.
    private(set) var openActiveWorkoutToken = 0

    /// The highest token the consumer has already handled. Lives HERE (not in the consumer's
    /// `@State`) on purpose: a token bumped while the consumer is unmounted must still be
    /// reconciled when it returns, and an already-handled token must NOT re-fire on a later
    /// re-mount — a view `@State` would reset on exactly the unmount this fix targets. In-memory,
    /// the same lifetime as `openActiveWorkoutToken` (both start at 0 and reset on relaunch).
    private(set) var lastConsumedOpenToken = 0

    /// Called from the AppDelegate `didReceive` tap handler. Token-bump side ONLY — unchanged.
    func requestOpenActiveWorkout() {
        openActiveWorkoutToken += 1
    }

    /// Compare-and-consume the pending open-active-workout route. Returns true iff the consumer
    /// should open the active-workout cover NOW. Advances the consumed marker whenever the token
    /// is new (regardless of session presence), so a handled tap is never re-evaluated later.
    /// Idempotent: a second call for the same token returns false.
    func consumeOpenRoute(hasActiveSession: Bool) -> Bool {
        let decision = Self.decideOpenRoute(
            currentToken: openActiveWorkoutToken,
            lastConsumed: lastConsumedOpenToken,
            hasActiveSession: hasActiveSession)
        lastConsumedOpenToken = decision.newLastConsumed
        return decision.open
    }

    /// Pure decision (unit-testable, no view/state). A token STRICTLY greater than the last
    /// consumed is a new route → open iff a session is active; the marker advances to the new
    /// token either way. `current <= last` (already consumed, or stale) → no open, marker held.
    nonisolated static func decideOpenRoute(currentToken: Int, lastConsumed: Int, hasActiveSession: Bool)
        -> (open: Bool, newLastConsumed: Int) {
        guard currentToken > lastConsumed else { return (false, lastConsumed) }
        return (hasActiveSession, currentToken)
    }
}
