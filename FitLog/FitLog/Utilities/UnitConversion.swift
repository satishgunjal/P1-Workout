import Foundation

enum UnitConversion {
    static func toDisplay(_ kg: Double, unit: String) -> Double {
        if unit == "lbs" {
            // Round to nearest 0.5 lb — matches standard plate increments
            return (kg * 2.20462 * 2).rounded() / 2
        }
        return (kg * 4).rounded() / 4  // round kg to nearest 0.25
    }

    static func fromDisplay(_ value: Double, unit: String) -> Double {
        if unit == "lbs" {
            return value / 2.20462
        }
        return value
    }

    static func formatWeight(_ kg: Double, unit: String) -> String {
        let display = toDisplay(kg, unit: unit)
        return "\(formatValue(display)) \(unit)"
    }

    /// The text of a display value: rounded to two decimals, half away from zero, with no trailing zero and no decimal
    /// point on a whole result — "61", "61.5", "61.25", and 61.999 is "62". Always a plain ".", never localized, never
    /// grouped, never "-0". The text of a value on the quarter-kilogram or half-pound grid reads back as exactly that
    /// value.
    static func formatValue(_ value: Double) -> String {
        // A whole value is exact already; multiplying a huge one could push it past what `Int` holds.
        let rounded = value == value.rounded() ? value : (value * 100).rounded() / 100
        if rounded == rounded.rounded() {
            return "\(Int(rounded))"
        }
        let text = String(format: "%.2f", rounded)
        return text.hasSuffix("0") ? String(text.dropLast()) : text
    }

    static func stepperIncrement(_ kg: Double, unit: String) -> Double {
        toDisplay(kg, unit: unit)
    }
}
