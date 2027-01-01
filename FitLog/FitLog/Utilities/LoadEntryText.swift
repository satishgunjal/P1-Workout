import Foundation

/// The ONE home of the load card's title and caption for each `LoadEntryStyle`, and of the line that says why a band
/// set's button is disabled — the logger's input card (`ActiveWorkoutView`) and History's set sheet
/// (`SessionDetailSetSheet`) both read them here. Pure: no SwiftUI, no UserDefaults; the caller passes the display unit
/// ("lbs" / "kg") and the bar-weight setting in kg. Guarded character for character by `LoadEntryTextTests` and
/// `BandLabelReasonTests` (docs/features/logger.md "Load entry", docs/features/load-model.md "Entering a load").
enum LoadEntryText {

    /// What the button that needs the band label does: the logger's Log Set, an Update, or the Add Set sheet's Add.
    enum BandLabelAction {
        case log
        case update
        case add
    }

    /// The load card's title.
    static func title(style: LoadEntryStyle, displayUnit: String) -> String {
        switch style {
        case .bodyweight: return "Load"
        case .dumbbell:   return "Per hand (\(displayUnit))"
        case .barbell:    return "Weight (\(displayUnit))"
        case .stack:      return "Stack position"
        case .band:       return "Band"
        }
    }

    /// The caption under the load control. The bodyweight caption's separator is the middle dot (U+00B7)
    /// and its minus the real minus sign (U+2212).
    static func caption(style: LoadEntryStyle, displayUnit: String, barWeightKg: Double) -> String? {
        switch style {
        case .bodyweight: return "BW = bodyweight · + added · − assisted"
        case .dumbbell:   return "Per hand · both arms count toward volume"
        case .barbell:    return barbellHint(displayUnit: displayUnit, barWeightKg: barWeightKg)
        case .stack:      return "Machine pin/plate position (not counted in volume)"
        case .band:       return "Name or colour (not counted in volume)"
        }
    }

    /// Why the button is disabled: the action's text for a band set whose label is empty or spaces only, nil for a band
    /// set with a label and for every other style. It only SAYS why — the rules that disable the buttons are
    /// `ActiveWorkoutView.canLog` and `FinishedWorkoutEditDraft.canSave`, which trim the label the same way.
    static func bandLabelReason(_ action: BandLabelAction, style: LoadEntryStyle, label: String) -> String? {
        guard style == .band, label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        switch action {
        case .log:
            return "Enter a band label to log this set"
        case .update:
            return "Enter a band label to update this set"
        case .add:
            return "Enter a band label to add this set"
        }
    }

    // LOCKED (docs/features/logger.md): a STATIC reminder to enter the TOTAL weight
    // including the bar. barWeightKg is the displayed bar figure only — there is no
    // per-side calculation (that requirement was reverted, see docs/decisions.md).
    private static func barbellHint(displayUnit: String, barWeightKg: Double) -> String {
        let bar = UnitConversion.formatValue(UnitConversion.toDisplay(barWeightKg, unit: displayUnit))
        return "Enter total incl. \(bar) \(displayUnit) bar"
    }
}
