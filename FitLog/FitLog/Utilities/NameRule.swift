import Foundation

/// THE app-wide meaning of "the same name" (operator decision 2026-10-02) — ONE rule shared by routine names
/// (`RoutineNameRule`, LOCKED #13, amended) and custom-exercise names (`CustomExerciseNameRule`). Two names are the
/// same when they match ignoring letter case, spaces AND punctuation: "Pull-up" = "Pullup" = "pull up", and
/// "Push Day" = "Push-Day" = "push day". A name that merely CONTAINS another ("Pull-up Assist Band") is different.
///
/// The key is DERIVED from Coach's exercise matcher (`ExerciseMatcher.joined` — its exact + joined layers), not
/// re-implemented, so "the same name" for uniqueness and "the same name" for Coach's name lookup cannot drift apart.
///
/// Pure + deterministic over the (id, name) pairs it is given; knows nothing about routines or exercises. Unit-tested
/// by `NameRuleTests`.
nonisolated enum NameRule {

    /// The comparison form: lowercased, every non-letter/non-digit dropped (spaces and punctuation alike). "Pull-up"
    /// → "pullup". Delegates to the matcher on purpose — see the type comment.
    static func key(_ name: String) -> String {
        ExerciseMatcher.joined(name)
    }

    /// True when `name` has nothing to compare — no letter or digit ("", "   ", "---"). Such a name is treated as NO
    /// name and refused everywhere (a small 2026-10-02 change for routines too: "---" used to be a valid routine name).
    static func isBlank(_ name: String) -> Bool {
        key(name).isEmpty
    }

    /// One existing named thing. String ids so routines (UUID) and exercises ("custom_<uuid>" / bundled ids) share it.
    struct Candidate: Equatable {
        let id: String
        let name: String
    }

    /// The candidate — other than `excludingID` — whose name is the same as `name`, else nil (also nil for a blank
    /// name). Excluding the item being renamed is what lets a case- or punctuation-only change of its OWN name through.
    static func conflict(for name: String, excludingID: String? = nil, among candidates: [Candidate]) -> Candidate? {
        let k = key(name)
        guard !k.isEmpty else { return nil }
        return candidates.first { $0.id != excludingID && key($0.name) == k }
    }

    /// The outcome for a name the user (or Coach) is about to save.
    enum Decision: Equatable {
        case empty                     // no letter or digit — Save stays disabled, no message
        case taken(existing: String)   // another item already has this name — Save disabled, message shown
        case available(name: String)   // the trimmed name to save

        /// Save / Create is enabled ONLY for an available name.
        var canSave: Bool { if case .available = self { return true }; return false }
    }

    /// The single decision every caller uses. `excludingID` = the item being renamed (nil for a create).
    static func decision(for rawName: String, excludingID: String? = nil, among candidates: [Candidate]) -> Decision {
        guard !isBlank(rawName) else { return .empty }
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = conflict(for: trimmed, excludingID: excludingID, among: candidates) {
            return .taken(existing: existing.name)
        }
        return .available(name: trimmed)
    }
}
