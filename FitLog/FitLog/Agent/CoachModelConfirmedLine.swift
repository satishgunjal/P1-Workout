import Foundation

extension CoachModel {
    /// The confirmed-row line: the past-tense verb PLUS the same summary the pending card showed, so a
    /// scrolled-back transcript states WHAT was approved instead of a row of bare checkmarks (follow-up c,
    /// confirmed half). Applied at the SINGLE shared render site — every write type benefits, no special-casing.
    ///
    /// **Duplication guard.** Several summaries LEAD with an imperative that is the present tense of `verb`
    /// ("Log …" under "Logged", "Delete …" under "Deleted", "Start workout …" under "Started", "Edit …" under
    /// "Updated"), so a naive "verb — summary" would stutter ("Logged — Log …"). We strip that duplicate
    /// leading imperative; every summary that does NOT lead with the verb ("Copy of …", "Pull-up: … RIR 1 → 2",
    /// "New order: …", "Add weigh-in: …") is appended verbatim.
    ///
    /// **Joiner.** The spaced em-dash `—` (U+2014) — the SAME clause separator the summaries already use
    /// internally ("Copy of Sep 20 — …"). NOT the middle-dot `·`: that is the in-line element separator
    /// (`BW × 8 · +25 × 5`) and between verb and summary it would read as one more set field.
    static func confirmedLine(verb: String, summary: String) -> String {
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = stripLeadingImperative(matching: verb, from: trimmed)
        return body.isEmpty ? verb : "\(verb) — \(body)"
    }

    /// The present-tense imperative each confirmed verb would duplicate at the FRONT of a summary, keyed by the
    /// exact `confirmedVerb` output. Only these summaries lead with their action word; every other verb has no
    /// entry and its summary is appended unchanged.
    private static let leadingImperativeToStrip: [String: String] = [
        "Logged": "Log", "Deleted": "Delete", "Started": "Start", "Finished": "Finish",
        "Updated": "Edit", "Created": "Create", "Renamed": "Rename", "Added": "Add", "Removed": "Remove"
    ]

    private static func stripLeadingImperative(matching verb: String, from summary: String) -> String {
        guard let imperative = Self.leadingImperativeToStrip[verb] else { return summary }
        let prefix = imperative + " "
        guard summary.lowercased().hasPrefix(prefix.lowercased()) else { return summary }
        return String(summary.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }
}
