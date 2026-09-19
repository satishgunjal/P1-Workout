import Foundation

/// Builds the canonical routine-entry `variationKey` from AGENT-supplied option values (Family 4 B2).
///
/// `VariationKeyGenerator.key(exerciseID:attributes:)` TRUSTS its caller — it validates nothing and
/// default-fills nothing. The UI (`VariationPickerSheet`) is safe only because it (a) seeds EVERY dimension
/// at its `defaultValue` and (b) constrains values to legal `options` via Pickers. The agent has no Picker,
/// so this PURE builder reproduces both guarantees in Swift BEFORE building the key: it rejects unknown
/// exercises, unknown dimension keys, and illegal values (compared NORMALIZED, the same way the generator
/// normalizes), default-fills every unspecified dimension, and only then calls `VariationKeyGenerator`. The
/// result is byte-identical to what the UI would produce for the same choices — which is what lets the entry
/// match logged sets and render via `VariationFormatting.entryLabel`.
///
/// Pure + deterministic: no store, no I/O. Separately unit-testable (`AgentRoutineEntryWritesB2Tests`).
enum RoutineEntryKeyBuilder {

    enum BuildResult: Equatable {
        case built(String)      // the canonical variationKey
        case rejected(String)   // plain-language reason (unknown exercise / unknown dimension / illegal value)
    }

    /// The SAME normalization `VariationKeyGenerator.normalizeValue` and `VariationFormatting` use
    /// (lowercase + spaces→underscore), so a legal display value ("Low bar") matches its option regardless
    /// of case/spacing and the built key is byte-identical to the UI's.
    private static func normalize(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: " ", with: "_")
    }

    /// Steps (in order): (1) look up the exercise + its ordered dimensions; (2) zero-dimension (dip) → ignore
    /// any stray attributes, bare key; (3) reject an unknown dimension key; (4) validate each supplied value
    /// against its dimension's options (normalized), carrying the option's canonical form; (5) default-fill
    /// every unspecified dimension; (6) build the canonical key from the complete, validated dict.
    static func build(exerciseID: String, attributes: [String: String]) -> BuildResult {
        // 1. Exercise + ordered dimensions.
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else {
            return .rejected("I don't recognize that exercise.")
        }
        let dimensions = exercise.dimensions

        // 2. Zero-dimension (dip): ignore any stray attributes → bare key.
        guard !dimensions.isEmpty else {
            return .built(VariationKeyGenerator.key(exerciseID: exerciseID, attributes: [:]))
        }

        let dimByKey = Dictionary(dimensions.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        // 3. Unknown-key reject: every supplied key must be a real dimension of this exercise.
        for key in attributes.keys where dimByKey[key] == nil {
            return .rejected("“\(key)” isn't a variation option for \(exercise.name).")
        }

        // 4 + 5. Validate each supplied value against its options (normalized) and default-fill the rest,
        // producing a COMPLETE dict (every dimension present) exactly like VariationPickerSheet.init.
        var resolved: [String: String] = [:]
        for dim in dimensions {
            if let supplied = attributes[dim.key] {
                let target = normalize(supplied)
                guard let match = dim.options.first(where: { normalize($0) == target }) else {
                    return .rejected("“\(supplied)” isn't a valid \(dim.label) for \(exercise.name) — choose one of: \(dim.options.joined(separator: ", ")).")
                }
                resolved[dim.key] = match           // carry the option's canonical (display) form; the generator normalizes it
            } else {
                resolved[dim.key] = dim.defaultValue   // default-fill (mirrors VariationPickerSheet.init)
            }
        }

        // 6. Build the canonical key from the complete, validated dict.
        return .built(VariationKeyGenerator.key(exerciseID: exerciseID, attributes: resolved))
    }
}
