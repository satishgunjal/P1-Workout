import Foundation

/// The PURE decision for the foreground rest-end cue (haptic + card pulse). Kept out of the
/// view so it is unit-testable; the haptic and animation themselves are device-only.
enum RestCue {
    /// Whether the cue should fire NOW: the countdown has reached 0, there IS a current rest
    /// period (`restEndsAt != nil`), and we have NOT already fired for THIS `restEndsAt`.
    /// Keying the "already fired" check to `restEndsAt` makes it fire exactly once per rest
    /// period and re-arm automatically when a new/adjusted rest sets a different `restEndsAt`.
    static func shouldFire(remaining: Int, restEndsAt: Date?, firedFor: Date?) -> Bool {
        guard remaining == 0, let restEndsAt else { return false }
        return firedFor != restEndsAt
    }
}
