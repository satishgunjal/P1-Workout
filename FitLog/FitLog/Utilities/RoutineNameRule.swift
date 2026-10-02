import Foundation

/// THE routine-name uniqueness rule (LOCKED, operator decision 2026-10-01 — docs/features/routines.md LOCKED #13):
/// no two routines may share a name, whether created or renamed through Coach or on the routines screen. This is
/// the ONE place the rule lives — the agent's create/rename handlers (propose), the agent's confirm-time re-check,
/// and the routines screen's create/rename sheets all call it, so they cannot disagree.
///
/// WHY it exists: on device Coach created "Push Day" twice — confirmed writes are not visible to Coach on later
/// turns, so it lost track that the routine existed. The app knows the name is taken, so it must not depend on Coach
/// remembering. Enforced in the APP, not the store: no `@Attribute(.unique)` (that is a schema change needing a
/// migration, and it could fail on duplicates already stored). Existing duplicates are not repaired.
///
/// Pure + deterministic over the routines it is given. Unit-tested by `RoutineNameRuleTests`.
enum RoutineNameRule {

    /// The comparison form: leading/trailing whitespace trimmed, every internal run of whitespace collapsed to one
    /// space, then lowercased — so "Push Day", "push day" and "  Push   Day " are the same name. (The custom-exercise
    /// precedent only TRIMS, and allows duplicates; there was no stricter precedent to follow.)
    static func key(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    /// The routine — other than `excludingID` — whose name matches `name` under `key`, else nil. Excluding the
    /// routine being renamed is what lets a case-only rename of its OWN name ("push day" → "Push Day") through.
    static func conflict(for name: String, excludingID: UUID? = nil, among routines: [Routine]) -> Routine? {
        let k = key(name)
        return routines.first { $0.id != excludingID && key($0.name) == k }
    }

    /// The outcome for a name the user (or Coach) is about to save.
    enum Decision: Equatable {
        case empty                  // nothing but whitespace — Save stays disabled, no message
        case taken(existing: String)   // another routine already has this name — Save disabled, message shown
        case available(name: String)   // the trimmed name to save

        /// Save / Create is enabled ONLY for an available name.
        var canSave: Bool { if case .available = self { return true }; return false }
    }

    /// The single decision every caller uses. `excludingID` = the routine being renamed (nil for a create).
    static func decision(for rawName: String, excludingID: UUID? = nil, among routines: [Routine]) -> Decision {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        if let existing = conflict(for: trimmed, excludingID: excludingID, among: routines) {
            return .taken(existing: existing.name)
        }
        return .available(name: trimmed)
    }

    /// The screen's inline message (displayed copy). Coach's refusals extend this same sentence.
    static func takenMessage(existing: String) -> String {
        "A routine called “\(existing)” already exists."
    }

    /// Coach's create_routine refusal — returned to the model at propose, or shown on a rejected card at confirm.
    static func agentCreateTakenMessage(existing: String) -> String {
        takenMessage(existing: existing) + " Coach can add exercises to it instead of creating another."
    }

    /// Coach's rename_routine refusal (ANOTHER routine has the name).
    static func agentRenameTakenMessage(existing: String) -> String {
        takenMessage(existing: existing) + " Choose a different name, or Coach can add exercises to that routine instead."
    }
}
