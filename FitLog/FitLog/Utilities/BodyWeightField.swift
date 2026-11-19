import Foundation

/// The Settings Body Weight field's logic (docs/features/settings-export.md, "The Settings screen"), without a view.
/// Log is enabled for a usable number — the bar weight's rule, `BarWeightField.usableNumber`: above 0, "." or ",",
/// spaces ignored — and logs it in kilograms. A unit change with a usable typed number converts it to kilograms once,
/// from the unit shown while it was typed, keeps those kilograms, and re-shows them in the new unit, so a number typed
/// in lbs is never logged as kilograms. An unusable entry is left as typed. It reads the unit from the `defaults` it
/// was given (the app passes `.standard`, a test its own suite, (ga)) and writes nothing to them.
struct BodyWeightField {

    /// What the field shows.
    private(set) var text: String = ""
    /// The unit `text` is in.
    private(set) var unit: String
    /// A typed usable number, converted to kilograms once and carried through a unit change.
    private var keptKg: Double?

    /// Opens the field empty, in the saved display unit (lbs when none is saved).
    init(defaults: UserDefaults) {
        unit = defaults.string(forKey: UserDefaultsKeys.displayUnit) ?? "lbs"
    }

    /// True when the field holds a number Log can save.
    var canLog: Bool { kilograms != nil }

    /// The user's edit (the text binding's setter). The same text written back changes nothing; new text is the
    /// user's and replaces a kept number.
    mutating func userTyped(_ newText: String) {
        guard newText != text else { return }
        text = newText
        keptKg = nil
    }

    /// The display unit changed to `newUnit`. A usable number is converted once, from the old unit, kept in
    /// kilograms and shown in the new unit with the display rounding; an unusable entry is left as typed.
    mutating func unitChanged(to newUnit: String) {
        guard newUnit != unit else { return }
        if let kg = kilograms {
            keptKg = kg
            text = UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: newUnit))
        }
        unit = newUnit
    }

    /// The kilograms Log saves, or nil when nothing usable is typed (the field is then left as it is). After a
    /// number is taken the field is empty, so a second call returns nil.
    mutating func takeKilogramsToLog() -> Double? {
        guard let kg = kilograms else { return nil }
        text = ""
        keptKg = nil
        return kg
    }

    /// The kilograms the field stands for: the kept number, else the typed text read in `unit`; nil when unusable.
    /// The one place typed text is read.
    private var kilograms: Double? {
        if let keptKg { return keptKg }
        return BarWeightField.usableNumber(text).map { UnitConversion.fromDisplay($0, unit: unit) }
    }
}
