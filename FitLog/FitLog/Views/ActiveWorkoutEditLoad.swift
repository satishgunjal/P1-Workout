import Foundation

/// The load the logger's Update stores (docs/features/logger.md, "Editing and deleting a set"). Pure: no view, no store,
/// no context. Guarded by `WrongNumbersEditLoadTests`; `ActiveWorkoutView.logSet` calls it for an edit only — Log Set
/// works its load out itself.
enum LoggerEditLoad {

    /// The mode and the three load fields that go to `WriteCommandExecutor.updateSet`.
    ///
    /// AN UNTOUCHED WEIGHT: a kg-bearing set whose field still holds the value the edit card opened with
    /// (`UnitConversion.toDisplay` of the stored kilograms) gives its stored kilograms and mode back exactly — 61.25 kg
    /// shown as "135" lbs stays 61.25, never re-read from the rounded figure.
    ///
    /// Every other case — the weight changed, a stack or band set, no stored kilograms — is worked out from the inputs:
    /// display → kg, `resolveLoadMode`, then `normalizedLoadFields`.
    static func storedLoad(storedKg: Double?, storedMode: LoadMode, loadKind: String, inputDisplay: Double,
                           displayUnit: String, inputStackPosition: Int, trimmedBandLabel: String?)
        -> (mode: LoadMode, externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?) {
        if let storedKg, storedMode.isKgBearing,
           inputDisplay == UnitConversion.toDisplay(storedKg, unit: displayUnit) {
            return (storedMode, storedKg, nil, nil)
        }
        let kg = UnitConversion.fromDisplay(inputDisplay, unit: displayUnit)
        let mode = resolveLoadMode(loadKind: loadKind, externalLoadKg: kg)
        let fields = mode.normalizedLoadFields(
            externalLoadKg: kg, stackPosition: inputStackPosition, bandLabel: trimmedBandLabel)
        return (mode, fields.externalLoadKg, fields.stackPosition, fields.bandLabel)
    }
}
