import Foundation

/// Re-expresses a weight's text from one display unit in another, with the app's display rounding. The Settings Bar
/// Weight field no longer uses it: that field re-shows the bar from kilograms (`BarWeightField`,
/// docs/features/settings-export.md, "The Settings screen"). Kept with its tests (`BarWeightInputTests`).
enum BarWeightInput {

    /// `text`, read in `oldUnit`, re-expressed in `newUnit` with the app's display rounding (`UnitConversion`) — "45"
    /// lbs → "20.5" kg, "20" kg → "44" lbs. Text that isn't a number above 0 comes back unchanged, as does the same
    /// unit in and out.
    static func reexpress(_ text: String, from oldUnit: String, to newUnit: String) -> String {
        guard oldUnit != newUnit, let value = Double(text), value > 0 else { return text }
        let kg = UnitConversion.fromDisplay(value, unit: oldUnit)
        return UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: newUnit))
    }
}
