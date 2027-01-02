import Foundation

/// Validates + assembles a `create_custom_exercise` payload from AGENT input (Family 4 B3).
///
/// `WorkoutRepository.createCustomExercise` TRUSTS its caller — it validates nothing. The UI is safe only
/// because `CustomExerciseEditView` runs the pure validators in `CustomExerciseInput` / `LoadKindOption`
/// first. The agent has no such screen, so this pure helper reproduces the UI's guarantees, REUSING the
/// same validators (never hand-rolling): it trims the name, validates `loadKind` against the vocabulary,
/// DERIVES `loadType` from `loadKind`, builds the ordered `[Dimension]` via
/// `CustomExerciseInput.resolveDimensions` (which does the label→key slug + first-option-default +
/// label-without-options and same-name rejects), and guards the optional defaults — given in the user's display unit,
/// checked against the screen's ranges, and converted to kg the way the screen converts them. The result is byte-identical to a
/// UI-created exercise (same dimensionsJSON, same dimension keys) so its future variationKeys match what
/// the picker builds. Pure + deterministic; no store, no I/O; separately unit-testable.
enum CustomExerciseCreateValidator {

    /// One agent-supplied variation row: a label + its option values (first = default). Mirrors the UI's
    /// (label, optionsRaw) row; the options are joined for `CustomExerciseInput.resolveDimensions`.
    struct DimRow: Codable, Equatable {
        let label: String
        let options: [String]
    }

    /// The validated, ready-to-insert create payload (loadType DERIVED, dimensions built, defaults filled).
    struct ValidatedCreate: Equatable {
        let name: String
        let loadKind: String
        let loadType: String
        let dimensions: [Dimension]
        let incrementKg: Double
        let restSeconds: Int
    }

    enum Outcome: Equatable {
        case valid(ValidatedCreate)
        case rejected(String)
    }

    static let emptyNameMessage = "An exercise needs a name."

    /// The refusal line for variation rows that can't be used (DISPLAYED COPY) — the one source for both tools, create
    /// and set-dimensions, at propose and at confirm. Rows are counted from 1.
    static func dimensionRefusal(_ error: CustomExerciseInput.DimensionInputError) -> String {
        switch error {
        case .labelWithoutOptions(let row):
            return "Variation \(row + 1) has a name but no options — give it at least one option, or remove it."
        case .sameName(let first, let second):
            return "Variations \(first + 1) and \(second + 1) have the same name — give each its own name."
        }
    }

    // MARK: - Defaults: the screen's ranges, in the user's display unit (follow-up bg, 2026-10-06)

    /// Refusal lines (DISPLAYED COPY, operator-approved 2026-10-06). They state the custom-exercise screen's own
    /// stepper ranges (`CustomExerciseEditView`: 1–100 lb in steps of 1, or 0.5–45 kg in steps of 0.5; rest 30–600 s in
    /// steps of 15), so Coach can save only what the screen allows.
    static let lbsIncrementRangeMessage = "The weight increment must be a whole number from 1 to 100 lbs."
    static let kgIncrementRangeMessage = "The weight increment must be from 0.5 to 45 kg, in steps of 0.5."
    static let restRangeMessage = "The rest timer must be 30 to 600 seconds, in steps of 15."

    /// The refusal line for an increment given in `displayUnit` ("lbs" or "kg", as `UnitConversion` reads it), or nil
    /// when the screen would allow it.
    static func incrementRefusal(_ value: Double, displayUnit: String) -> String? {
        if displayUnit == "lbs" {
            return (1...100).contains(value) && value == value.rounded() ? nil : lbsIncrementRangeMessage
        }
        let halves = value * 2
        return (0.5...45).contains(value) && halves == halves.rounded() ? nil : kgIncrementRangeMessage
    }

    /// The refusal line for a rest in seconds, or nil when the screen would allow it.
    static func restRefusal(_ seconds: Int) -> String? {
        (30...600).contains(seconds) && seconds % 15 == 0 ? nil : restRangeMessage
    }

    /// `increment` is in the user's DISPLAY unit (`displayUnit`) and is converted to the stored kg with
    /// `UnitConversion.fromDisplay` — the same function the custom-exercise screen uses — so Coach and the screen store
    /// the same value. Omitted defaults fall back to the repository's (2.5 kg, 120 s).
    static func validate(name rawName: String, loadKind: String, dimensions rows: [DimRow],
                         increment: Double?, restSeconds: Int?, displayUnit: String) -> Outcome {
        // a. name
        guard let name = CustomExerciseInput.trimmedName(rawName) else { return .rejected(emptyNameMessage) }
        // b. loadKind — the repo's .invalidLoadKind only fires on the FROZEN setter, which create never calls.
        guard LoadKind.isValid(loadKind), let option = LoadKindOption(rawValue: loadKind) else {
            return .rejected("“\(loadKind)” isn't a valid load type — use one of: external, externalAdded, stack, band.")
        }
        let loadType = option.loadType   // e. DERIVED, never model-supplied (external → barbell, else → bodyweight)
        // c. dimensions — reuse the UI's pure resolver (label→key slug, first-option-default, zero-dims valid).
        let inputRows = rows.map { (label: $0.label, optionsRaw: $0.options.joined(separator: "\n")) }
        let dimensions: [Dimension]
        switch CustomExerciseInput.resolveDimensions(inputRows) {
        case .success(let dims):
            dimensions = dims
        case .failure(let error):
            return .rejected(dimensionRefusal(error))
        }
        // d. defaults — omitted → repo defaults (2.5 kg / 120 s); supplied → within the screen's ranges, in the display
        //    unit, then converted to kg exactly as the screen converts it.
        let incrementKg: Double
        if let inc = increment {
            if let refusal = incrementRefusal(inc, displayUnit: displayUnit) { return .rejected(refusal) }
            incrementKg = UnitConversion.fromDisplay(inc, unit: displayUnit)
        } else { incrementKg = 2.5 }
        let rest: Int
        if let r = restSeconds {
            if let refusal = restRefusal(r) { return .rejected(refusal) }
            rest = r
        } else { rest = 120 }

        return .valid(ValidatedCreate(name: name, loadKind: loadKind, loadType: loadType,
                                      dimensions: dimensions, incrementKg: incrementKg, restSeconds: rest))
    }
}
