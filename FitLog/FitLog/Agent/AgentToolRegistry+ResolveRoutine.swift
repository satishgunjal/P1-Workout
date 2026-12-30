import Foundation

// MARK: - resolve_routine(name) (feature "coach-finds-things-and-talks", decision 8)
//
// docs/features/agent-layer.md "Read tools". The APP matches a routine's name as the user said it (A28): the matching
// is `AgentRoutineMatcher` (pure); this extension reads the stored routines and builds the result. A confident match
// is the routine's object exactly as `list_routines` gives it (`agentRoutine(_:)`, shared), so the two never differ.
extension AgentToolRegistry {

    /// `resolve_routine`: no name → `unavailable`; no routine stored → `empty`; then one routine → `data` confident
    /// with its `match`; several → `data` ambiguous with `candidates` (id and name only) and the ask note; none →
    /// `empty` naming the name as passed (trimmed).
    func resolveRoutineOutcome(_ args: [String: Any]) throws -> AgentReadOutcome {
        let name = (args["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return .unavailable("Provide the routine name to resolve (the word the user used).")
        }
        let routines = try repo.allRoutines()   // sortOrder, then createdAt — list_routines' order
        guard !routines.isEmpty else { return .empty("No routines saved yet.") }

        let candidates = routines.map { AgentRoutineMatcher.Candidate(id: $0.id.uuidString, name: $0.name) }
        switch AgentRoutineMatcher.match(name, in: candidates) {
        case .confident(let candidate):
            guard let routine = routines.first(where: { $0.id.uuidString == candidate.id }) else {
                return .empty("No routine matches '\(name)'.")
            }
            return .data(["resolution": "confident", "match": try agentRoutine(routine).jsonObject])
        case .ambiguous(let found):
            return .data([
                "resolution": "ambiguous",
                "candidates": found.map { ["id": $0.id, "name": $0.name] },
                "note": "Ambiguous — ASK the user which routine they mean; do not pick one yourself.",
            ])
        case .miss:
            return .empty("No routine matches '\(name)'.")
        }
    }
}
