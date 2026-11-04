import Foundation

/// The Settings bar-weight field's text across a display-unit flip (docs/features/settings-export.md, "The Settings
/// screen"). The field holds the bar weight as typed, in the display unit, and Done saves it in the unit shown AT
/// SAVE TIME — so when the unit flips, the text must be re-expressed in the new unit, or "45" lbs would be saved as
/// 45 kg.
enum BarWeightInput {

    /// `text`, read in `oldUnit`, re-expressed in `newUnit` with the app's display rounding (`UnitConversion`) — "45"
    /// lbs → "20.5" kg, "20" kg → "44" lbs. Text that isn't a number above 0 comes back unchanged (Done saves nothing
    /// from it either), as does the same unit in and out.
    static func reexpress(_ text: String, from oldUnit: String, to newUnit: String) -> String {
        guard oldUnit != newUnit, let value = Double(text), value > 0 else { return text }
        let kg = UnitConversion.fromDisplay(value, unit: oldUnit)
        return UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: newUnit))
    }
}
