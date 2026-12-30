import Foundation

/// The routine-name matcher behind `resolve_routine` (feature "coach-finds-things-and-talks", decision 8; agent-layer
/// LOCKED A28). PURE: a name and a candidate list in, confident / ambiguous / miss out — no store, no SwiftData. SWIFT
/// decides which routine the user named; the model may ask which one was meant, but never picks.
///
/// Steps, in this order (docs/features/agent-layer.md "Read tools"):
/// 1. **The same name** — the app-wide meaning (NameRule): equal `ExerciseMatcher.normalize` forms, or equal
///    `ExerciseMatcher.joined` forms ("pullday" is "Pull Day"). One → confident; several → ambiguous.
/// 2. **By words** — a routine is a candidate when EVERY word of the input matches at least one word of its name, by
///    sound (equal, non-empty Soundex codes — a word with no letters, like "2", never sound-matches) or by spelling
///    (`ExerciseMatcher.similarity` at or above `ExerciseMatcher.confidentSimilarity`). One → confident; several →
///    ambiguous with ALL of them, in the given order — never the first; none → miss. So a word shared by several
///    routines ("day") never makes a match alone.
///
/// `nonisolated` on the type and its nested types for the reason `ExerciseMatcher` gives: the project builds under
/// default-MainActor isolation, and this matcher is pure.
nonisolated enum AgentRoutineMatcher {

    /// One stored routine: its id (a uuid string) and its name.
    nonisolated struct Candidate: Equatable {
        let id: String
        let name: String
    }

    nonisolated enum Match: Equatable {
        /// Exactly one routine.
        case confident(Candidate)
        /// More than one routine could be meant — the model must ASK, never pick (A28). In the candidates' order.
        case ambiguous([Candidate])
        /// No routine matches.
        case miss
    }

    static func match(_ raw: String, in candidates: [Candidate]) -> Match {
        let input = ExerciseMatcher.normalize(raw)
        guard !input.isEmpty else { return .miss }

        // STEP 1 — the same name.
        let inputJoined = ExerciseMatcher.joined(input)
        let sameName = candidates.filter {
            ExerciseMatcher.normalize($0.name) == input || ExerciseMatcher.joined($0.name) == inputJoined
        }
        if let decided = decision(sameName) { return decided }

        // STEP 2 — by words: every input word matches a word of the name.
        let inputWords = words(input)
        let byWords = candidates.filter { candidate in
            let nameWords = words(ExerciseMatcher.normalize(candidate.name))
            return inputWords.allSatisfy { word in nameWords.contains { wordsMatch(word, $0) } }
        }
        return decision(byWords) ?? .miss
    }

    /// One → confident; two or more → ambiguous, in order; none → nil (the next step decides).
    private static func decision(_ found: [Candidate]) -> Match? {
        if found.count == 1 { return .confident(found[0]) }
        if found.count > 1 { return .ambiguous(found) }
        return nil
    }

    private static func words(_ normalized: String) -> [String] {
        normalized.split(separator: " ").map(String.init)
    }

    /// Two words match by sound (equal Soundex codes, never an empty one) or by spelling.
    private static func wordsMatch(_ a: String, _ b: String) -> Bool {
        let code = ExerciseMatcher.soundex(a)
        if !code.isEmpty && code == ExerciseMatcher.soundex(b) { return true }
        return ExerciseMatcher.similarity(a, b) >= ExerciseMatcher.confidentSimilarity
    }
}
