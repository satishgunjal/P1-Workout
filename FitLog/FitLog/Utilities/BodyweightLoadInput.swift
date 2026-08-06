import Foundation

/// Pure mapping between a bodyweight-lift load editor's (mode, positive magnitude) and the SIGNED
/// load value the app stores (`WorkoutSet.externalLoadKg` for bodyweight lifts: `0` = BW,
/// `> 0` = added, `< 0` = assisted — see docs/data-model.md).
///
/// The whole point of the mode selector is that the SIGN comes from the MODE, never from a typed
/// character — so a user can't "forget the sign." Magnitude is always treated as POSITIVE (`abs`);
/// a stray negative is ignored, not stored. Unit-agnostic: callers apply it in whatever unit the
/// editor holds (the logger uses display units, then converts to kg on the existing log path).
enum BodyweightLoadInput {
    enum Mode: String, CaseIterable, Identifiable {
        case bodyweight   // BW  → 0
        case added        // +N  → +magnitude
        case assisted     // −N  → −magnitude
        var id: String { rawValue }
    }

    /// (mode, positive magnitude) → signed value. Magnitude is forced positive (`abs`); BW ignores it.
    static func signedValue(mode: Mode, magnitude: Double) -> Double {
        let m = abs(magnitude)
        switch mode {
        case .bodyweight: return 0
        case .added:      return m
        case .assisted:   return -m
        }
    }

    /// Reverse: a signed value → the editor's (mode, positive magnitude) for pre-selection on open.
    /// `> 0` → (.added, value); `< 0` → (.assisted, |value|); `0` → (.bodyweight, 0).
    static func decompose(signedValue value: Double) -> (mode: Mode, magnitude: Double) {
        if value > 0 { return (.added, value) }
        if value < 0 { return (.assisted, -value) }
        return (.bodyweight, 0)
    }
}
