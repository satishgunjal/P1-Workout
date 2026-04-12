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

    static func formatValue(_ value: Double) -> String {
        if value == value.rounded() {
            return "\(Int(value))"
        }
        return String(format: "%.1f", value)
    }

    static func stepperIncrement(_ kg: Double, unit: String) -> Double {
        toDisplay(kg, unit: unit)
    }
}
