import Foundation

/// The values of History's set sheet while a set of a FINISHED workout is being edited (docs/features/history.md,
/// "Editing a finished workout"). Pure: no context, no catalog read, no clock — the caller passes the exercise's
/// catalog `loadKind` and `loadType` and the display unit. It holds the set's kind, reps, RIR and its load in the
/// display unit, and gives back the seven stored fields with `storedFields()`.
///
/// THE UNTOUCHED LOAD: until a load mutator really changes the load (`loadTouched`), `storedFields()` gives the set's
/// four ORIGINAL load values exactly — an untouched 61.2 kg stays 61.2, never re-read from its rounded "135" lbs.
/// Once touched, the load is computed the logger's way (`ActiveWorkoutView.logSet`): display → kg with
/// `UnitConversion.fromDisplay`, the mode from `resolveLoadMode(loadKind:externalLoadKg:)`, then
/// `normalizedLoadFields` with only the entry style's own field. The bodyweight sign comes ONLY from the mode
/// (`BodyweightLoadInput`, LG16): the magnitude is never negative and a typed "-" is refused.
struct FinishedWorkoutEditDraft {

    /// The seven values an Update writes through `WriteCommandExecutor.updateSet`.
    struct StoredFields: Equatable {
        let loadMode: String
        let externalLoadKg: Double?
        let stackPosition: Int?
        let bandLabel: String?
        let reps: Int
        let setKind: String
        let rir: Int?
    }

    /// The entry style for a set: the logger's `LoadEntryStyle.resolve`, with Dumbbell read from the set's
    /// `variationKey` (CLAUDE.md architecture #3) — never from `set.attributes`, which can be empty or stale.
    static func entryStyle(loadKind: String, loadType: String, variationKey: String) -> LoadEntryStyle {
        LoadEntryStyle.resolve(loadKind: loadKind, loadType: loadType,
                               isDumbbellSelected: variationKey.contains("equipment=dumbbell"))
    }

    // MARK: State

    let style: LoadEntryStyle
    let displayUnit: String
    private let loadKind: String

    var setKind: String
    private(set) var reps: Int
    private(set) var rir: Int?
    /// Barbell / dumbbell: the load in the display unit (never below 0).
    private(set) var weightDisplay: Double
    /// Bodyweight: the mode (BW / Added / Assisted) — the ONLY source of the sign.
    private(set) var bodyweightMode: BodyweightLoadInput.Mode
    /// Bodyweight: the positive magnitude in the display unit.
    private(set) var magnitudeDisplay: Double
    /// Stack: the pin position (never below 1).
    private(set) var stackPosition: Int
    /// Band: the label as typed (trimmed when stored).
    private(set) var bandLabel: String
    /// False until a load mutator really changes the load.
    private(set) var loadTouched = false

    /// The set's four stored load values, given back exactly while the load is untouched.
    private let originalLoadMode: String
    private let originalExternalLoadKg: Double?
    private let originalStackPosition: Int?
    private let originalBandLabel: String?

    // MARK: Building

    /// Edit: the draft of `set` — its kind, reps, RIR and load.
    init(set: WorkoutSet, displayUnit: String, loadKind: String, loadType: String) {
        self.init(set: set, displayUnit: displayUnit, loadKind: loadKind, loadType: loadType, rir: set.rir)
    }

    /// Add (a later slice): the same values as `set` — the variation's last set — with no RIR.
    init(addingAfter set: WorkoutSet, displayUnit: String, loadKind: String, loadType: String) {
        self.init(set: set, displayUnit: displayUnit, loadKind: loadKind, loadType: loadType, rir: nil)
    }

    private init(set: WorkoutSet, displayUnit: String, loadKind: String, loadType: String, rir: Int?) {
        self.style = Self.entryStyle(loadKind: loadKind, loadType: loadType, variationKey: set.variationKey)
        self.displayUnit = displayUnit
        self.loadKind = loadKind
        self.setKind = set.setKind
        self.reps = set.reps
        self.rir = rir
        let kg = set.externalLoadKg ?? 0
        self.weightDisplay = UnitConversion.toDisplay(kg, unit: displayUnit)
        self.bodyweightMode = BodyweightLoadInput.decompose(signedValue: kg).mode
        self.magnitudeDisplay = UnitConversion.toDisplay(abs(kg), unit: displayUnit)
        self.stackPosition = set.stackPosition ?? 1
        self.bandLabel = set.bandLabel ?? ""
        self.originalLoadMode = set.loadMode
            ?? resolveLoadMode(loadKind: loadKind, externalLoadKg: set.externalLoadKg).rawValue
        self.originalExternalLoadKg = set.externalLoadKg
        self.originalStackPosition = set.stackPosition
        self.originalBandLabel = set.bandLabel
    }

    // MARK: Reading

    /// The weight stepper's step: 0.5 lbs or 0.25 kg, as the logger.
    var weightStep: Double { displayUnit == "lbs" ? 0.5 : 0.25 }

    /// The weight field's text.
    var weightText: String { UnitConversion.formatValue(weightDisplay) }

    /// The magnitude field's text — empty when 0, so the field shows its "0" hint.
    var magnitudeText: String { magnitudeDisplay == 0 ? "" : UnitConversion.formatValue(magnitudeDisplay) }

    /// Update is allowed unless a band set has no label (empty or spaces only), as the logger's Log Set.
    var canSave: Bool { style != .band || trimmedBandLabel != nil }

    private var trimmedBandLabel: String? {
        let t = bandLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    // MARK: Changing it

    /// Barbell / dumbbell: the weight up or down by `delta`, never below 0.
    mutating func stepWeight(by delta: Double) {
        setWeight(max(0, weightDisplay + delta))
    }

    /// Barbell / dumbbell: the typed weight — a comma reads as a point; a text that is not a number ≥ 0, or that is
    /// the field's own text, changes nothing.
    mutating func setWeightText(_ text: String) {
        guard text != weightText, let value = Self.parse(text) else { return }
        setWeight(value)
    }

    /// Bodyweight: BW, Added or Assisted. The magnitude is kept, so switching back restores it.
    mutating func setBodyweightMode(_ mode: BodyweightLoadInput.Mode) {
        guard mode != bodyweightMode else { return }
        bodyweightMode = mode
        loadTouched = true
    }

    /// Bodyweight: the typed magnitude — a comma reads as a point; it must be a number ≥ 0 (so "-10" is refused: the
    /// sign comes only from the mode); a text that is the field's own text changes nothing.
    mutating func setMagnitudeText(_ text: String) {
        guard text != magnitudeText, let value = Self.parse(text), value != magnitudeDisplay else { return }
        magnitudeDisplay = value
        loadTouched = true
    }

    /// Stack: the position up or down by `delta`, never below 1.
    mutating func stepStack(by delta: Int) {
        let value = max(1, stackPosition + delta)
        guard value != stackPosition else { return }
        stackPosition = value
        loadTouched = true
    }

    /// Band: the label as typed.
    mutating func setBandLabel(_ text: String) {
        guard text != bandLabel else { return }
        bandLabel = text
        loadTouched = true
    }

    /// The reps up or down by `delta`, never below 1.
    mutating func stepReps(by delta: Int) {
        reps = max(1, reps + delta)
    }

    /// RIR: tapping the selected value clears it (LG8), any other selects it.
    mutating func toggleRIR(_ value: Int) {
        rir = (rir == value) ? nil : value
    }

    private mutating func setWeight(_ value: Double) {
        guard value != weightDisplay else { return }
        weightDisplay = value
        loadTouched = true
    }

    /// The logger's `commitWeightText` reading: a comma is a point, and only a number ≥ 0 counts.
    private static func parse(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value >= 0 else { return nil }
        return value
    }

    // MARK: Storing

    /// The seven values to store. An untouched load gives the set's four original load values exactly.
    func storedFields() -> StoredFields {
        let load = loadTouched ? computedLoad() : (originalLoadMode, originalExternalLoadKg,
                                                   originalStackPosition, originalBandLabel)
        return StoredFields(loadMode: load.0, externalLoadKg: load.1, stackPosition: load.2, bandLabel: load.3,
                            reps: reps, setKind: setKind, rir: rir)
    }

    /// The logger's way: display → kg → `resolveLoadMode` → `normalizedLoadFields`, with only the style's field.
    private func computedLoad() -> (String, Double?, Int?, String?) {
        switch style {
        case .stack:
            let mode = resolveLoadMode(loadKind: loadKind, externalLoadKg: nil)
            let f = mode.normalizedLoadFields(externalLoadKg: nil, stackPosition: stackPosition, bandLabel: nil)
            return (mode.rawValue, f.externalLoadKg, f.stackPosition, f.bandLabel)
        case .band:
            let mode = resolveLoadMode(loadKind: loadKind, externalLoadKg: nil)
            let f = mode.normalizedLoadFields(externalLoadKg: nil, stackPosition: nil, bandLabel: trimmedBandLabel)
            return (mode.rawValue, f.externalLoadKg, f.stackPosition, f.bandLabel)
        case .barbell, .dumbbell, .bodyweight:
            let display = style == .bodyweight
                ? BodyweightLoadInput.signedValue(mode: bodyweightMode, magnitude: magnitudeDisplay)
                : weightDisplay
            let converted = UnitConversion.fromDisplay(display, unit: displayUnit)
            let kg = converted == 0 ? 0 : converted   // never store −0 (Assisted with 0)
            let mode = resolveLoadMode(loadKind: loadKind, externalLoadKg: kg)
            let f = mode.normalizedLoadFields(externalLoadKg: kg, stackPosition: nil, bandLabel: nil)
            return (mode.rawValue, f.externalLoadKg, f.stackPosition, f.bandLabel)
        }
    }
}
