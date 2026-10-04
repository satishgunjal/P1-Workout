import Foundation

/// THE routine-name uniqueness rule (LOCKED, operator decision 2026-10-01 — docs/features/routines.md LOCKED #13,
/// matching AMENDED 2026-10-02): no two routines may share a name, whether created or renamed through Coach or on the
/// routines screen. This is the ONE place the routine side of the rule lives — the agent's create/rename handlers
/// (propose), the agent's confirm-time re-check, and the routines screen's create/rename sheets all call it, so they
/// cannot disagree.
///
/// WHY it exists: on device Coach created "Push Day" twice — confirmed writes are not visible to Coach on later
/// turns, so it lost track that the routine existed. The app knows the name is taken, so it must not depend on Coach
/// remembering. Enforced in the APP, not the store: no `@Attribute(.unique)` (that is a schema change needing a
/// migration, and it could fail on duplicates already stored). Existing duplicates are not repaired.
///
/// MATCHING is the app-wide `NameRule` (2026-10-02 amendment): the same name ignoring letter case, spaces AND
/// punctuation — "Push Day" = "Push-Day" = "push day". (Originally: trim + collapse whitespace + lowercase, which kept
/// punctuation significant.) This type is a thin routine adapter over it: Routine values in, routine wording out.
///
/// Pure + deterministic over the routines it is given. Unit-tested by `RoutineNameRuleTests` (+ `NameRuleTests`).
enum RoutineNameRule {

    /// The comparison form — the shared `NameRule.key`.
    static func key(_ name: String) -> String {
        NameRule.key(name)
    }

    /// The routine — other than `excludingID` — whose name is the same as `name`, else nil. Excluding the routine
    /// being renamed is what lets a case-only rename of its OWN name ("push day" → "Push Day") through.
    static func conflict(for name: String, excludingID: UUID? = nil, among routines: [Routine]) -> Routine? {
        guard let hit = NameRule.conflict(for: name, excludingID: excludingID?.uuidString,
                                          among: candidates(routines)) else { return nil }
        return routines.first { $0.id.uuidString == hit.id }
    }

    /// The outcome for a name the user (or Coach) is about to save — the shared decision type.
    typealias Decision = NameRule.Decision

    /// The single decision every caller uses. `excludingID` = the routine being renamed (nil for a create).
    static func decision(for rawName: String, excludingID: UUID? = nil, among routines: [Routine]) -> Decision {
        NameRule.decision(for: rawName, excludingID: excludingID?.uuidString, among: candidates(routines))
    }

    private static func candidates(_ routines: [Routine]) -> [NameRule.Candidate] {
        routines.map { NameRule.Candidate(id: $0.id.uuidString, name: $0.name) }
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
