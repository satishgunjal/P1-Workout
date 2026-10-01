import Foundation

/// Validates and canonicalizes a MODEL-AUTHORED variation for EVERY agent write path that takes one — the ONE set
/// of rules, so the paths cannot drift. Two input shapes, one core (`validateChoices`):
/// - a KEY STRING (`log_set`, Issue 1 step 1, 2026-09-30) — `validate(_:exerciseID:)`;
/// - CHOSEN OPTIONS, dimension key → value (`add_entry`, via `RoutineEntryKeyBuilder`, 2026-09-30) —
///   `validate(attributes:exerciseID:)`.
///
/// `log_set` used to store the model's key VERBATIM. Because history, progress, PRs and "last time" all match
/// on the EXACT key, a wrongly-formatted or invalid key silently split that exercise's history into phantom
/// buckets — and an invalid value could even make the confirm card show one grip while a different key was
/// stored (the card's label comes from the lenient `VariationFormatting.attributes` parse, which maps an
/// unknown value to the default). This checks the choice against the exercise's ACTUAL dimensions — bundled
/// or custom, via `ExerciseCatalog.exercise(id:)` — and decides:
///
/// - **REFUSE when the choice changes MEANING:** a dimension the exercise does not have, a value not among that
///   dimension's options, a MISSING dimension, a dimension given twice — plus, for a key string, a malformed
///   segment or a key that names a different exercise. A zero-dimension exercise (dip) accepts ONLY no choices
///   (its bare id / an empty set); a stray attribute is refused, not ignored.
/// - **TIDY when it differs only in FORMATTING:** dimension order and letter case (and the generator's own
///   spaces↔underscore value form, so "Low bar" and "low_bar" are the same option). The output is
///   `VariationKeyGenerator.key(…)` — byte-identical to the key the logger builds for the same choices.
///
/// **NO DEFAULT-FILLING — the LOCKED rule (docs/features/exercise-catalog.md, amended 2026-09-30): an agent write
/// path must refuse an incomplete or invalid set rather than fill it, because no one sees a silently-filled
/// default.** A pull-up's default "Standard · Neutral" is not what most people mean by "a pull-up". (Screens
/// that SHOW the choice — the logger and routine pickers — may fill defaults; they do not use this.)
/// `RoutineEntryKeyBuilder` used to default-fill and ignore dip's strays inside its own loop; it now delegates
/// here, so there is no second copy of the rules and no mode flag that could re-enable filling.
///
/// The refusal `message` is DISPLAYED copy (CLAUDE.md LOCKED: tool results are displayed copy; add_entry also
/// renders it on a rejected card) — display labels and option names, the user-facing word "exercise", no
/// internal keys, and NO a/an article before a label (a user-defined custom label makes a vowel check
/// unreliable). log_set's result also carries the machine-readable `dimensions` so the model can retry.
///
/// Pure + deterministic: no store, no I/O. Unit-tested by `AgentLogSetVariationKeyTests` and
/// `AgentRoutineEntryWritesB2Tests`.
enum VariationKeyValidator {

    enum Outcome: Equatable {
        case canonical(String)   // the generator-canonical key to record and store
        case refused(Refusal)
    }

    struct Refusal: Equatable {
        /// Plain-language reason + every dimension with its valid options (displayed copy).
        let message: String
        /// The exercise's real dimensions, in catalog order (empty for a zero-dimension exercise).
        let dimensions: [Dimension]
    }

    /// Look the exercise up (bundled + custom, incl. archived) and validate a KEY STRING against it (`log_set`).
    static func validate(_ variationKey: String, exerciseID: String) -> Outcome {
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else { return unknownExercise }
        return validate(variationKey, for: exercise)
    }

    /// Look the exercise up and validate a set of CHOSEN OPTIONS against it (`add_entry`, via
    /// `RoutineEntryKeyBuilder`) — the SAME rules as the key path, so the two agent write paths cannot drift.
    static func validate(attributes: [String: String], exerciseID: String) -> Outcome {
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else { return unknownExercise }
        return validate(attributes: attributes, for: exercise)
    }

    private static let unknownExercise = Outcome.refused(Refusal(message: "I don't recognize that exercise.", dimensions: []))

    /// Validate a KEY STRING (`exercise_id|dim=value|…`) against `exercise`'s own dimensions. Key-only steps:
    /// (1) the leading segment must be this exercise's id (letter case tidied); (2) each `dimension=value`
    /// segment must be well-formed. Then the shared rules (`validateChoices`).
    static func validate(_ variationKey: String, for exercise: ExerciseDefinition) -> Outcome {
        let segments = variationKey.split(separator: "|", omittingEmptySubsequences: false).map(String.init)

        // 1. The key must name THIS exercise. Case is formatting; a different id changes meaning.
        guard let head = segments.first, head.lowercased() == exercise.id.lowercased() else {
            return refuse("That variation isn't one of \(exercise.name)'s.", for: exercise)
        }

        // 2. Each segment must be `dimension=value` — anything else has no readable meaning.
        var choices: [(key: String, value: String)] = []
        for segment in segments.dropFirst() {
            let pair = segment.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard pair.count == 2, !pair[0].isEmpty, !pair[1].isEmpty else {
                return refuse("That variation isn't written in a form the app can read.", for: exercise)
            }
            choices.append((key: pair[0], value: pair[1]))
        }
        return validateChoices(choices, for: exercise)
    }

    /// Validate CHOSEN OPTIONS (dimension key → option value) against `exercise`'s own dimensions — the shape
    /// `add_entry` takes. A dictionary has no order, so the choices are checked in sorted-key order (the
    /// refusal reason is deterministic). An empty set is valid ONLY for a zero-dimension exercise (dip).
    static func validate(attributes: [String: String], for exercise: ExerciseDefinition) -> Outcome {
        let choices = attributes.map { (key: $0.key, value: $0.value) }.sorted { $0.key < $1.key }
        return validateChoices(choices, for: exercise)
    }

    /// THE shared rules, for both shapes. (a) A zero-dimension exercise (dip) accepts NO choices — a stray
    /// attribute is REFUSED, not ignored. (b) Each choice must name a real dimension (once) and carry one of its
    /// options — compared in the generator's normalized form, so letter case and spaces-vs-underscore are tidied,
    /// not refused. (c) Every dimension must be chosen — NONE is filled (see the type doc). (d) Build the
    /// canonical key from the matched options.
    private static func validateChoices(_ choices: [(key: String, value: String)],
                                        for exercise: ExerciseDefinition) -> Outcome {
        let dimensions = exercise.dimensions

        // (a) Zero-dimension (dip): only "no choices" is valid.
        guard !dimensions.isEmpty else {
            return choices.isEmpty ? .canonical(exercise.id) : refuse("\(exercise.name) has no variations.", for: exercise)
        }

        // (b) Each choice: a real dimension (given once), a real option.
        var chosen: [String: String] = [:]   // dimension key → the matched option (display form)
        for choice in choices {
            let suppliedKey = VariationKeyGenerator.normalizeValue(choice.key)
            guard let dimension = dimensions.first(where: { VariationKeyGenerator.normalizeValue($0.key) == suppliedKey }) else {
                return refuse("\(exercise.name) has no “\(choice.key)” variation.", for: exercise)
            }
            guard chosen[dimension.key] == nil else {
                return refuse("\(dimension.label) was given more than once.", for: exercise)
            }
            let suppliedValue = VariationKeyGenerator.normalizeValue(choice.value)
            guard let option = dimension.options.first(where: { VariationKeyGenerator.normalizeValue($0) == suppliedValue }) else {
                // Article-free on purpose: a/an can't be chosen reliably for a user-defined (custom) label.
                return refuse("\(dimension.label) can't be “\(choice.value)” for \(exercise.name).", for: exercise)
            }
            chosen[dimension.key] = option
        }

        // (c) Every dimension must be chosen. NEVER default-filled (see the type doc).
        let missing = dimensions.filter { chosen[$0.key] == nil }
        guard missing.isEmpty else {
            return refuse("No \(joined(missing.map(\.label), conjunction: "or")) was chosen.", for: exercise)
        }

        // (d) The canonical key — the generator sorts by dimension key and normalizes each value.
        return .canonical(VariationKeyGenerator.key(exerciseID: exercise.id, attributes: chosen))
    }

    /// A refusal: the specific problem, then every dimension with its valid options.
    private static func refuse(_ problem: String, for exercise: ExerciseDefinition) -> Outcome {
        .refused(Refusal(message: "\(problem) \(requirement(for: exercise))", dimensions: exercise.dimensions))
    }

    /// "Pull-up needs one choice for each of its variations: Grip Width (Wide, Standard, or Narrow) and Grip
    /// Direction (Overhand, Neutral, or Underhand)." — every dimension and every option, in catalog order.
    static func requirement(for exercise: ExerciseDefinition) -> String {
        guard !exercise.dimensions.isEmpty else {
            return "\(exercise.name) takes no variation choices."
        }
        let each = exercise.dimensions.map { "\($0.label) (\(joined($0.options, conjunction: "or")))" }
        return "\(exercise.name) needs one choice for each of its variations: \(joined(each, conjunction: "and"))."
    }

    /// "A", "A or B", "A, B, or C".
    private static func joined(_ items: [String], conjunction: String) -> String {
        switch items.count {
        case 0:  return ""
        case 1:  return items[0]
        case 2:  return "\(items[0]) \(conjunction) \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + ", \(conjunction) " + (items.last ?? "")
        }
    }
}
