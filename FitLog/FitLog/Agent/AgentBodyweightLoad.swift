import Foundation

/// The ONE rule for a load left out of a set Coach logs (`log_set`, `log_sets`): on a bodyweight exercise (catalog load
/// kind `externalAdded` — Pull-up, Dip, a custom exercise of that kind) no load IS bodyweight, 0 kilograms.
///
/// WHY: the tools tell the model "Omit or 0 for bodyweight" for `load`, and the app does what that says. The card's text
/// and Confirm both apply the rule to the card's own kilograms, so a card made before the rule, which holds no load, is
/// stored as a bodyweight set too. `edit_set` and `copy_workout` never use it: there an omitted load means "unchanged".
enum AgentBodyweightLoad {

    /// 0 when `loadKg` is nil and `loadKind` is `externalAdded`; otherwise `loadKg` unchanged — nil stays nil for
    /// `external`, `stack`, `band` and any unknown kind.
    static func kilograms(_ loadKg: Double?, loadKind: String) -> Double? {
        guard loadKg == nil, loadKind == LoadKind.externalAdded.rawValue else { return loadKg }
        return 0
    }
}
