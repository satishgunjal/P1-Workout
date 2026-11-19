import Foundation

/// The Settings Bar Weight field's logic (docs/features/settings-export.md, "The Settings screen"), without a view.
/// It shows the SAVED bar weight (`barWeightKg`, or the default) in the current unit with the app's display rounding,
/// and writes `barWeightKg` only when the user typed a usable new number. A unit change re-shows the bar from
/// kilograms — the saved ones, or a typed number converted once — never from the text on screen, so the bar never
/// drifts. Every read and write goes through the `defaults` it was given: the app passes `.standard`, a test its own
/// suite ((ga)).
struct BarWeightField {

    /// Where the text came from.
    private enum Source {
        /// Nothing typed since the field opened, last saved or last reloaded: the text shows the saved bar.
        case untouched
        /// The user changed the text; it is theirs, in `unit`.
        case typed
        /// A typed usable number, converted to kilograms once and carried through a unit change.
        case kept(Double)
    }

    /// The defaults the bar weight and the unit are read from and the bar weight is written to.
    private let defaults: UserDefaults
    /// What the field shows.
    private(set) var text: String
    /// The unit `text` is in.
    private(set) var unit: String
    /// Where `text` came from.
    private var state: Source = .untouched

    /// Opens the field on `defaults`: the saved bar weight in the saved unit, nothing typed.
    init(defaults: UserDefaults) {
        self.defaults = defaults
        self.unit = ""
        self.text = ""
        reload()
    }

    /// The grey hint of the empty field: "45" in lbs, "20" in kg. Only a hint — the default bar stays 20.41 kg.
    static func hint(unit: String) -> String {
        unit == "lbs" ? "45" : "20"
    }

    /// The hint for the unit the field is in now.
    var hint: String { Self.hint(unit: unit) }

    /// A number above 0, with "." or "," as the decimal separator and spaces around it ignored; else nil.
    static func usableNumber(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite, value > 0 else { return nil }
        return value
    }

    /// The user's edit (the text binding's setter). The same text written back changes nothing; new text becomes
    /// the user's and drops any kept kilograms.
    mutating func userTyped(_ newText: String) {
        guard newText != text else { return }
        text = newText
        state = .typed
    }

    /// The display unit changed to `newUnit`. Nothing typed → the saved bar in the new unit; a typed usable number →
    /// converted once, from the old unit, and kept in kilograms; kept kilograms → re-shown; an unusable entry → left
    /// as typed. Nothing is saved.
    mutating func unitChanged(to newUnit: String) {
        guard newUnit != unit else { return }
        switch state {
        case .untouched:
            text = Self.display(savedKg(), unit: newUnit)
        case .typed:
            if let number = Self.usableNumber(text) {
                let kg = UnitConversion.fromDisplay(number, unit: unit)
                state = .kept(kg)
                text = Self.display(kg, unit: newUnit)
            }
        case .kept(let kg):
            text = Self.display(kg, unit: newUnit)
        }
        unit = newUnit
    }

    /// Writes the typed bar weight, once: a usable typed number in `unit`, or the kept kilograms. Nothing typed, or an
    /// unusable entry, writes nothing. After a write the field is untouched again, so a second call writes nothing.
    mutating func save() {
        guard let kg = kgToSave() else { return }
        defaults.set(kg, forKey: UserDefaultsKeys.barWeightKg)
        state = .untouched
    }

    /// Re-reads the unit and the saved bar weight from `defaults` and shows them, dropping any typed or kept number —
    /// called after a successful restore or import, so the old value is never written back over the new one.
    mutating func reload() {
        unit = defaults.string(forKey: UserDefaultsKeys.displayUnit) ?? "lbs"
        text = Self.display(savedKg(), unit: unit)
        state = .untouched
    }

    /// The kilograms `save()` would write, or nil when there is nothing to write.
    private func kgToSave() -> Double? {
        switch state {
        case .untouched: return nil
        case .typed: return Self.usableNumber(text).map { UnitConversion.fromDisplay($0, unit: unit) }
        case .kept(let kg): return kg
        }
    }

    /// The saved bar weight in kilograms, or the default when none is saved.
    private func savedKg() -> Double {
        defaults.object(forKey: UserDefaultsKeys.barWeightKg) as? Double ?? UserDefaultsKeys.defaultBarWeightKg
    }

    /// `kg` in `unit`, with the app's display rounding.
    private static func display(_ kg: Double, unit: String) -> String {
        UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: unit))
    }
}
