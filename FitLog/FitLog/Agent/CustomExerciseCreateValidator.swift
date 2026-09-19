import Foundation

/// Validates + assembles a `create_custom_exercise` payload from AGENT input (Family 4 B3).
///
/// `WorkoutRepository.createCustomExercise` TRUSTS its caller — it validates nothing. The UI is safe only
/// because `CustomExerciseEditView` runs the pure validators in `CustomExerciseInput` / `LoadKindOption`
/// first. The agent has no such screen, so this pure helper reproduces the UI's guarantees, REUSING the
/// same validators (never hand-rolling): it trims the name, validates `loadKind` against the vocabulary,
/// DERIVES `loadType` from `loadKind`, builds the ordered `[Dimension]` via
/// `CustomExerciseInput.resolveDimensions` (which does the label→key slug + first-option-default +
/// label-without-options reject), and guards the optional defaults. The result is byte-identical to a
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

    static func validate(name rawName: String, loadKind: String, dimensions rows: [DimRow],
                         incrementKg: Double?, restSeconds: Int?) -> Outcome {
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
        case .failure(.labelWithoutOptions(let row)):
            return .rejected("Variation \(row + 1) has a name but no options — give it at least one option, or remove it.")
        }
        // d. defaults — omitted → repo defaults (2.5 / 120); supplied → must be > 0.
        let increment: Double
        if let inc = incrementKg {
            guard inc > 0 else { return .rejected("The weight increment must be greater than 0.") }
            increment = inc
        } else { increment = 2.5 }
        let rest: Int
        if let r = restSeconds {
            guard r > 0 else { return .rejected("The rest timer must be greater than 0 seconds.") }
            rest = r
        } else { rest = 120 }

        return .valid(ValidatedCreate(name: name, loadKind: loadKind, loadType: loadType,
                                      dimensions: dimensions, incrementKg: increment, restSeconds: rest))
    }
}
