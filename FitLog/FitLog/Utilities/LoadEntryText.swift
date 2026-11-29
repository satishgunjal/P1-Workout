import Foundation

/// The ONE home of the load card's title and caption for each `LoadEntryStyle` — the logger's input card
/// (`ActiveWorkoutView`) reads them here, and History's set sheet will share them. Pure: no SwiftUI, no
/// UserDefaults; the caller passes the display unit ("lbs" / "kg") and the bar-weight setting in kg.
/// Guarded character for character by `LoadEntryTextTests` (docs/features/logger.md "Load entry").
enum LoadEntryText {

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

    // LOCKED (docs/features/logger.md): a STATIC reminder to enter the TOTAL weight
    // including the bar. barWeightKg is the displayed bar figure only — there is no
    // per-side calculation (that requirement was reverted, see docs/decisions.md).
    private static func barbellHint(displayUnit: String, barWeightKg: Double) -> String {
        let bar = UnitConversion.formatValue(UnitConversion.toDisplay(barWeightKg, unit: displayUnit))
        return "Enter total incl. \(bar) \(displayUnit) bar"
    }
}
