import Foundation

/// Validates and canonicalizes a MODEL-AUTHORED `variationKey` for `log_set` (Issue 1, step 1).
///
/// `log_set` used to store the model's key VERBATIM. Because history, progress, PRs and "last time" all match
/// on the EXACT key, a wrongly-formatted or invalid key silently split that exercise's history into phantom
/// buckets — and an invalid value could even make the confirm card show one grip while a different key was
/// stored (the card's label comes from the lenient `VariationFormatting.attributes` parse, which maps an
/// unknown value to the default). This checks the key against the exercise's ACTUAL dimensions — bundled or
/// custom, via `ExerciseCatalog.exercise(id:)`, the same source `RoutineEntryKeyBuilder` uses — and decides:
///
/// - **REFUSE when the key changes MEANING:** a dimension the exercise does not have, a value not among that
///   dimension's options, a MISSING dimension, a dimension given twice, a malformed segment, or a key that
///   names a different exercise. A zero-dimension exercise (dip) accepts ONLY its bare id.
/// - **TIDY when it differs only in FORMATTING:** dimension order and letter case (and the generator's own
///   spaces↔underscore value form, so "Low bar" and "low_bar" are the same option). The output is
///   `VariationKeyGenerator.key(…)` — byte-identical to the key the logger builds for the same choices.
///
/// **NO DEFAULT-FILLING — deliberately unlike `RoutineEntryKeyBuilder`.** A missing dimension is refused,
/// never filled: a pull-up's default "Standard · Neutral" is not what most people mean by "a pull-up", and
/// filling it silently is exactly the silent-wrong-variation this exists to stop. That, plus REFUSING (not
/// ignoring) a dip's stray attributes and naming every dimension + option in the refusal, is why this is a
/// separate validator rather than a mode flag on `RoutineEntryKeyBuilder`: its default-fill and
/// ignore-strays are steps of its one loop, and a shared flag would be one wrong argument away from
/// re-enabling silent filling for set logging. What IS shared is the generator (the canonical output) and
/// its value normalization (`VariationKeyGenerator.normalizeValue`), so "tidy" means exactly "the form the
/// generator emits".
///
/// The refusal `message` travels in a tool RESULT the model may relay verbatim, so it is DISPLAYED copy
/// (CLAUDE.md LOCKED: tool results are displayed copy) — display labels and option names, the user-facing
/// word "exercise", no internal keys. The machine-readable `dimensions` (key + label + options) ride
/// alongside it in the result so the model can correct the key and retry in the same turn.
///
/// Pure + deterministic: no store, no I/O. Unit-tested by `AgentLogSetVariationKeyTests`.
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

    /// Look the exercise up (bundled + custom, incl. archived) and validate against it.
    static func validate(_ variationKey: String, exerciseID: String) -> Outcome {
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else {
            return .refused(Refusal(message: "I don't recognize that exercise.", dimensions: []))
        }
        return validate(variationKey, for: exercise)
    }

    /// Validate `variationKey` against `exercise`'s own dimensions. Steps, in order: (1) the leading segment
    /// must be this exercise's id (letter case tidied); (2) a zero-dimension exercise accepts nothing after
    /// it; (3) each `dimension=value` segment must be well-formed, name a real dimension (once), and carry
    /// one of its options; (4) every dimension must be present — none is filled; (5) build the canonical
    /// key from the matched options.
    static func validate(_ variationKey: String, for exercise: ExerciseDefinition) -> Outcome {
        let segments = variationKey.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let dimensions = exercise.dimensions
        func refuse(_ problem: String) -> Outcome {
            .refused(Refusal(message: "\(problem) \(requirement(for: exercise))", dimensions: dimensions))
        }

        // 1. The key must name THIS exercise. Case is formatting; a different id changes meaning.
        guard let head = segments.first, head.lowercased() == exercise.id.lowercased() else {
            return refuse("That variation isn't one of \(exercise.name)'s.")
        }
        let body = segments.dropFirst()

        // 2. Zero-dimension (dip): only the bare id is valid — stray attributes are REFUSED, not ignored.
        guard !dimensions.isEmpty else {
            return body.isEmpty ? .canonical(exercise.id) : refuse("\(exercise.name) has no variations.")
        }

        // 3. Each segment: well-formed, a real dimension (given once), a real option. Compared in the
        // generator's normalized form, so order / letter case / spaces-vs-underscore are tidied, not refused.
        var chosen: [String: String] = [:]   // dimension key → the matched option (display form)
        for segment in body {
            let pair = segment.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard pair.count == 2, !pair[0].isEmpty, !pair[1].isEmpty else {
                return refuse("That variation isn't written in a form the app can read.")
            }
            let suppliedKey = VariationKeyGenerator.normalizeValue(pair[0])
            guard let dimension = dimensions.first(where: { VariationKeyGenerator.normalizeValue($0.key) == suppliedKey }) else {
                return refuse("\(exercise.name) has no “\(pair[0])” variation.")
            }
            guard chosen[dimension.key] == nil else {
                return refuse("\(dimension.label) was given more than once.")
            }
            let suppliedValue = VariationKeyGenerator.normalizeValue(pair[1])
            guard let option = dimension.options.first(where: { VariationKeyGenerator.normalizeValue($0) == suppliedValue }) else {
                return refuse("“\(pair[1])” isn't a \(dimension.label) option for \(exercise.name).")
            }
            chosen[dimension.key] = option
        }

        // 4. Every dimension must be chosen. NEVER default-filled (see the type doc).
        let missing = dimensions.filter { chosen[$0.key] == nil }
        guard missing.isEmpty else {
            return refuse("No \(joined(missing.map(\.label), conjunction: "or")) was chosen.")
        }

        // 5. The canonical key — the generator sorts by dimension key and normalizes each value.
        return .canonical(VariationKeyGenerator.key(exerciseID: exercise.id, attributes: chosen))
    }

    /// "Pull-up needs one choice for each of its variations: Grip Width (Wide, Standard, or Narrow) and Grip
    /// Direction (Overhand, Neutral, or Underhand)." — every dimension and every option, in catalog order.
    static func requirement(for exercise: ExerciseDefinition) -> String {
        guard !exercise.dimensions.isEmpty else {
            return "\(exercise.name) is logged with no variation choices."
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
