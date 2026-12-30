import Foundation

/// Phonetic exercise-name matcher — agent-layer LOCKED #6, finally built (Phase 5.2 Build 7e). PURE: no
/// store, no SwiftData, no network. Deterministic and unit-testable, which is exactly what #6 requires:
/// *"Fuzzy exercise matching stays in Swift … the model may ask a disambiguating question but NEVER picks
/// the match itself."*
///
/// **WHY IT EXISTS — the measured failure.** The operator DICTATES: "How has my deep changed?" is "dip".
/// Until now no matcher existed, so the model read ids from `list_exercises` and PICKED one — and "deep"
/// resolved to a VALID `deadlift` id, so no `unavailable` fired and a confidently-wrong answer looked
/// right. No algorithm produces that answer (Soundex maps deep→dip uniquely); the defect was the ABSENCE
/// of a matcher. Swift decides confident / ambiguous / miss here; the model never picks.
///
/// **ALGORITHM — chosen on the 7e investigation's measurements (`docs/decisions.md` 2026-08-27):**
/// - **Soundex primary** — maps deep→dip (unique D100) and squad/Scott→squat (S300), where edit distance
///   is weak (Scott→squat only 0.40) or would tie.
/// - **Levenshtein backstop** — catches deadly→deadlift (similarity 0.62, wide gap) which Soundex misses
///   by ONE digit (D340 vs D341).
/// - **Exact normalized-name gate FIRST** — added here beyond the two measured algorithms because a
///   correct multi-word name ("pull up", "bench press") must resolve to ITSELF: token-Soundex alone ties
///   "pull up" between Pull-up and the custom "Pull-up Assist Band" (both contain pull+up), and would call
///   "bench press" ambiguous via the shared "press" token. An exact normalized match settles those; it is
///   a strict superset of "unique match", not a new heuristic. A joined (space-insensitive) exact step follows it.
/// - **Nickname step, after both exact steps and before Soundex** — a candidate's catalog nicknames
///   (`Candidate.aliases`: "ohp", "chins", "bench") matched exactly, normalized then joined, reported as `.exact`.
///   After the exact name steps, so an exercise's own name always beats a nickname; before Soundex, so a nickname is
///   never a sound match. Nicknames take part in no other layer (docs/features/agent-layer.md "Exercise matching").
/// - **Jaro-Winkler REJECTED** — its prefix bonus scored deep~deadlift 0.67 against dip's 0.75, nearly
///   reproducing the very failure this fixes; recorded because it is the algorithm one reaches for first.
///
/// Zero dependencies (Foundation offers nothing phonetic — no Soundex/Metaphone, `NaturalLanguage` has no
/// phonetic key). Double Metaphone rejected: ~800 lines for no measured gain over Soundex+Levenshtein on
/// this workload. `nonisolated` pure functions — callable from the `@MainActor` registry and from tests.
///
/// **`nonisolated` on the type is LOAD-BEARING (Build 7e-fix), not decoration.** The project builds under
/// default-MainActor isolation, so an unannotated `enum` here would be main-actor-isolated — and so would
/// `Match`'s synthesized `Equatable` conformance, which the nonisolated test suite compares (a
/// "cannot be used in nonisolated context; error in Swift 6 mode" warning at the comparison sites). The
/// matcher is PURE (a name + a candidate list, no actor state), so nonisolated is correct on its own terms;
/// the annotation makes the code match this doc's long-standing claim. NOT suppressed (Build 6b's rule) —
/// the nested value types (`Candidate`/`Layer`/`Match`) carry it too, since nested-type isolation does not
/// inherit the enclosing `nonisolated`.
nonisolated enum ExerciseMatcher {

    // MARK: - Boundaries (grounded in the 7e measured table, not guessed)

    /// A Levenshtein-similarity floor for a confident (non-Soundex) match. `deadly→deadlift` = 0.62 clears
    /// it; the non-exercise `rap`/`rape` (0.33 / 0.29) do not.
    static let confidentSimilarity = 0.60
    /// The gap the top match must lead the runner-up by to be confident. `deadly→deadlift` leads by 0.45.
    static let confidentGap = 0.20
    /// Below this (with no Soundex match) is a MISS. `rap` 0.33 / `rape` 0.29 sit well under it; `deadly`
    /// 0.62 sits well over — a safe band, clean ONLY because Jaro-Winkler (which scored `rape`~"press" 0.63)
    /// is not used.
    static let missSimilarityCeiling = 0.55
    /// Two similarities within this window near the threshold are ambiguous rather than a confident pick.
    static let ambiguousWindow = 0.10

    // MARK: - Result types

    nonisolated struct Candidate: Equatable {
        let id: String
        let name: String
        let isArchived: Bool
        /// The exercise's catalog nicknames (`ExerciseDefinition.aliases`); a custom exercise has none. Read ONLY by
        /// the nickname step — never by the Soundex or Levenshtein layers.
        let aliases: [String]

        init(id: String, name: String, isArchived: Bool, aliases: [String] = []) {
            self.id = id
            self.name = name
            self.isArchived = isArchived
            self.aliases = aliases
        }
    }

    /// Which layer produced a confident match — so a test (and a future regression) can attribute it.
    nonisolated enum Layer: String, Equatable { case exact, soundex, levenshtein }

    nonisolated enum Match: Equatable {
        /// Exactly one exercise. `via` names the layer that decided it.
        case confident(Candidate, via: Layer)
        /// More than one plausible exercise — the model must ASK, never pick (LOCKED #6).
        case ambiguous([Candidate])
        /// No exercise matches (e.g. "rep range" is not an exercise).
        case miss
    }

    // MARK: - Match

    static func match(_ rawInput: String, in candidates: [Candidate]) -> Match {
        let input = normalize(rawInput)
        guard !input.isEmpty, !candidates.isEmpty else { return .miss }

        // LAYER 0 — exact normalized full-name match. Resolves every correct name to itself and settles
        // the superset ties token-Soundex cannot (pull-up vs "Pull-up Assist Band"; bench press vs the
        // shared "press"). Two candidates with the SAME name (two customs) → ambiguous, not a coin flip.
        let exact = candidates.filter { normalize($0.name) == input }
        if exact.count == 1 { return .confident(exact[0], via: .exact) }
        if exact.count > 1 { return .ambiguous(exact) }

        // LAYER 0b — JOINED-exact match (space-insensitive). normalize() is SPACE-PRESERVING, so a
        // single-token catalog name ("Deadlift") is unreachable by a spaced input ("dead lift") at any layer.
        // Comparing the space-STRIPPED joined forms catches that spacing class ("dead lift" / "DeadLift" /
        // "dead-lift" → deadlift) as a high-confidence gate BEFORE the fuzzy Soundex/Levenshtein layers. The
        // six joined names are distinct, so over-match risk is low; a tie (a custom joining to the same string)
        // is AMBIGUOUS, never a wrong confident pick. Runs after Layer 0 (so a correct multi-word name still
        // resolves via exact), so a name that already matched there never reaches here.
        let inputJoined = joined(input)
        let joinedMatches = candidates.filter { joined($0.name) == inputJoined }
        if joinedMatches.count == 1 { return .confident(joinedMatches[0], via: .exact) }
        if joinedMatches.count > 1 { return .ambiguous(joinedMatches) }

        // LAYER 0c — NICKNAME match ("ohp", "chins", "bench"). AFTER both exact steps over the NAMES, so an
        // exercise's own name always beats another's nickname (a custom named "Chins" wins "chins"); BEFORE Soundex,
        // so a nickname is an exact match, never a sound match. Normalized first, then joined; a nickname shared by
        // two candidates is ambiguous. Nicknames take part in NO other layer.
        let byNickname = candidates.filter { c in c.aliases.contains { normalize($0) == input } }
        if byNickname.count == 1 { return .confident(byNickname[0], via: .exact) }
        if byNickname.count > 1 { return .ambiguous(byNickname) }
        let byJoinedNickname = candidates.filter { c in c.aliases.contains { joined($0) == inputJoined } }
        if byJoinedNickname.count == 1 { return .confident(byJoinedNickname[0], via: .exact) }
        if byJoinedNickname.count > 1 { return .ambiguous(byJoinedNickname) }

        let inputTokens = input.split(separator: " ").map(String.init)
        let inputCodes = Set(inputTokens.map(soundex).filter { !$0.isEmpty })

        // LAYER 1 — Soundex. Per candidate, how many of ITS name-tokens share a code with an input token;
        // the candidate matched by the MOST input tokens wins (so "bench press" beats "overhead press" on
        // bench+press vs press-only). A unique maximum is confident; a tie at the maximum is ambiguous
        // (measured: "pull" ties Pull-up and Pull-up Assist Band, both P400).
        let sxScored = candidates
            .map { (c: $0, n: soundexMatchCount($0, inputCodes: inputCodes)) }
            .filter { $0.n > 0 }
        if let maxN = sxScored.map(\.n).max() {
            let top = sxScored.filter { $0.n == maxN }.map(\.c)
            return top.count == 1 ? .confident(top[0], via: .soundex) : .ambiguous(top)
        }

        // LAYER 2 — Levenshtein backstop (best input-token × name-token similarity per candidate).
        let ranked = candidates
            .map { (c: $0, sim: bestSimilarity($0, inputTokens: inputTokens)) }
            .sorted { $0.sim > $1.sim }
        guard let top = ranked.first else { return .miss }
        let secondSim = ranked.dropFirst().first?.sim ?? 0
        if top.sim >= confidentSimilarity && (top.sim - secondSim) >= confidentGap {
            return .confident(top.c, via: .levenshtein)
        }
        if top.sim >= missSimilarityCeiling {
            let contenders = ranked.filter { top.sim - $0.sim <= ambiguousWindow }.map(\.c)
            return contenders.count == 1 ? .confident(contenders[0], via: .levenshtein) : .ambiguous(contenders)
        }
        return .miss
    }

    // MARK: - Per-candidate scoring

    private static func soundexMatchCount(_ c: Candidate, inputCodes: Set<String>) -> Int {
        normalize(c.name).split(separator: " ")
            .map { soundex(String($0)) }
            .filter { !$0.isEmpty && inputCodes.contains($0) }
            .count
    }

    private static func bestSimilarity(_ c: Candidate, inputTokens: [String]) -> Double {
        let nameTokens = normalize(c.name).split(separator: " ").map(String.init)
        var best = 0.0
        for it in inputTokens { for nt in nameTokens { best = Swift.max(best, similarity(it, nt)) } }
        return best
    }

    // MARK: - Normalization

    /// Lowercase, non-alphanumerics → spaces, collapse runs. "Pull-up" and "pull up" both → "pull up".
    static func normalize(_ s: String) -> String {
        String(s.lowercased().map { ($0.isLetter || $0.isNumber) ? $0 : " " })
            .split(separator: " ").joined(separator: " ")
    }

    /// The space-STRIPPED normalized form — a single lowercase alphanumeric string. "dead lift", "DeadLift",
    /// and "dead-lift" all → "deadlift". Used by the joined-exact layer so a spaced input can reach a
    /// single-token catalog name.
    static func joined(_ s: String) -> String {
        normalize(s).split(separator: " ").joined()
    }

    // MARK: - Soundex (classic algorithm; ~one screen, zero deps)

    private static func soundexCode(_ c: Character) -> Character? {
        switch c {
        case "b", "f", "p", "v":                     return "1"
        case "c", "g", "j", "k", "q", "s", "x", "z": return "2"
        case "d", "t":                               return "3"
        case "l":                                    return "4"
        case "m", "n":                               return "5"
        case "r":                                    return "6"
        default:                                     return nil   // vowels + h/w have no code
        }
    }

    /// The classic 4-char Soundex key (letter + 3 digits). Adjacent same-code letters collapse; h/w are
    /// transparent (do not reset the run); vowels reset it. Verified by hand for the workload's short words
    /// (deep=D100=dip, squat=squad=Scott=S300, deadlift=D341 vs deadly=D340) — see `docs/decisions.md`.
    static func soundex(_ s: String) -> String {
        let letters = Array(s.lowercased().filter { $0.isLetter && $0.isASCII })
        guard let first = letters.first else { return "" }
        var result = String(first).uppercased()
        var prev = soundexCode(first)
        for ch in letters.dropFirst() {
            if let code = soundexCode(ch), code != prev { result.append(code) }
            if ch != "h" && ch != "w" { prev = soundexCode(ch) }   // vowels reset; h/w keep the run
            if result.count == 4 { break }
        }
        return String((result + "000").prefix(4))
    }

    // MARK: - Levenshtein (two-row DP, zero deps)

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let x = Array(a.lowercased()), y = Array(b.lowercased())
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                cur[j] = Swift.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }

    /// 0…1 similarity: `1 − distance / max(len)`. Length-penalised, so it favours the shorter true match
    /// (deep→dip 0.50) over a long near-prefix (deep→deadlift 0.25) — the opposite bias to Jaro-Winkler.
    static func similarity(_ a: String, _ b: String) -> Double {
        let maxLen = Swift.max(a.count, b.count)
        guard maxLen > 0 else { return 1 }
        return 1 - Double(levenshtein(a, b)) / Double(maxLen)
    }
}
