import Foundation

/// Builds the canonical routine-entry `variationKey` from AGENT-supplied option values (Family 4 B2).
///
/// `VariationKeyGenerator.key(exerciseID:attributes:)` TRUSTS its caller — it validates nothing and
/// default-fills nothing. The UI (`VariationPickerSheet`) may seed every dimension at its `defaultValue`
/// because the user SEES the pickers and can change them. The agent has no picker, so under the LOCKED rule
/// (docs/features/exercise-catalog.md, amended 2026-09-30) an agent write path must REFUSE an incomplete or
/// invalid set rather than fill it — no one sees a silently-filled default.
///
/// **Delegates to `VariationKeyValidator.validate(attributes:exerciseID:)` (2026-09-30)** — the SAME rules
/// `log_set` uses, so the two agent write paths cannot drift. Until 2026-09-30 this builder kept its own
/// loop that DEFAULT-FILLED a missing dimension and IGNORED a dip's stray attributes; both are now refused.
/// It keeps its `BuildResult` shape so `add_entry`'s propose + confirm paths (a `.rejected` card + the
/// message back to the model) are unchanged. The canonical key is byte-identical to the UI's for the same
/// complete choices, which is what lets the entry match logged sets and render via `entryLabel`.
///
/// Pure + deterministic: no store, no I/O. Unit-tested by `AgentRoutineEntryWritesB2Tests`.
enum RoutineEntryKeyBuilder {

    enum BuildResult: Equatable {
        case built(String)      // the canonical variationKey
        case rejected(String)   // plain-language reason (unknown exercise / dimension, illegal value, MISSING dimension)
    }

    static func build(exerciseID: String, attributes: [String: String]) -> BuildResult {
        switch VariationKeyValidator.validate(attributes: attributes, exerciseID: exerciseID) {
        case .canonical(let key):   return .built(key)
        case .refused(let refusal): return .rejected(refusal.message)
        }
    }
}
