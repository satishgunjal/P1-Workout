import Foundation

/// The words of a FINISHED workout's Coach card: the dated summary, the dated line after the tap, and the two
/// refusal lines. Pure — no context, no clock, no store — so every caller gets the same text.
///
/// WHY: a card that changes a finished workout must say WHICH workout, so its summary and the line after the
/// tap both name the workout's date. The date is a clause, so it is joined by the spaced em dash " — "
/// (U+2014), never the middle dot " · ", which joins elements within a line (CLAUDE.md Conventions).
///
/// change_set_rir, edit_set and delete_set offer a dated card for a set of a finished workout (`AgentPastWorkoutSets`),
/// and log_set for a set added to one (`AgentPastWorkoutAdds`); every other card has no date, and with none the line
/// after the tap is exactly `CoachModel.confirmedLine(verb:summary:)`.
/// See docs/features/coach.md "Confirmation cards".
enum AgentPastWorkoutWords {

    /// The workout's date label, e.g. "Mon · Nov 23" — its stored-day line, `SessionFormatting.dateLabel(for:)` of
    /// `WorkoutDay(session)`, so every caller uses the same label History shows.
    static func dateLabel(for session: WorkoutSession) -> String {
        SessionFormatting.dateLabel(for: WorkoutDay(session))
    }

    /// The card's summary for a finished workout: "{date} — {summary}", e.g.
    /// "Mon · Nov 23 — Edit Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9".
    static func datedSummary(dateLabel: String, summary: String) -> String {
        dateLabel + " — " + summary
    }

    /// The line shown after the tap. `summary` is the card's summary AS STORED on the proposal — for a dated
    /// card it begins with "{date} — ".
    ///
    /// No date: exactly `CoachModel.confirmedLine(verb:summary:)`. With a date: the leading "{date} — " is
    /// removed, `CoachModel.confirmedLine` builds its line for the undated summary (dropping the leading
    /// "Edit " / "Delete " / "Log " as it always does), and the date goes between the verb and that body:
    /// "Updated — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9".
    static func confirmedLine(verb: String, dateLabel: String?, summary: String) -> String {
        guard let dateLabel else { return CoachModel.confirmedLine(verb: verb, summary: summary) }
        let datePrefix = dateLabel + " — "
        let undated = summary.hasPrefix(datePrefix) ? String(summary.dropFirst(datePrefix.count)) : summary
        let undatedLine = CoachModel.confirmedLine(verb: verb, summary: undated)
        let verbPrefix = verb + " — "
        guard undatedLine.hasPrefix(verbPrefix) else { return verbPrefix + dateLabel }
        return verbPrefix + dateLabel + " — " + String(undatedLine.dropFirst(verbPrefix.count))
    }

    /// A set's exercise and variation as the card names them: "Bench Press · Flat · Barbell"; an exercise with
    /// no variation gives its bare name, "Dip".
    static func label(exerciseID: String, variationKey: String) -> String {
        VariationFormatting.entryLabel(exerciseID: exerciseID, variationKey: variationKey)
    }

    /// The refusal when deleting the set would leave its variation with no set in that workout. It names the way that
    /// does exist: Coach's exercise delete card (`delete_workout_exercise`, docs/features/coach.md C22).
    static func onlySetLine(label: String) -> String {
        "That is the only \(label) set in that workout, so nothing was changed. Ask Coach to delete the exercise instead."
    }

    /// The refusal when a set is to be added to a variation that workout does not have.
    static func notInWorkoutLine(label: String) -> String {
        "That workout has no \(label) set, so nothing was changed. A set can only be added to an exercise already in that workout."
    }
}
