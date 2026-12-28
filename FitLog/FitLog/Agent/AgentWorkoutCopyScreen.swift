import Foundation

/// What Coach's screen shows for a one-card copy (feature "Coach — copy a workout in one card", slice 5): the line
/// after Confirm. PURE: no store, no clock — the day is the card's own `madeAt`. `CoachView`'s confirmed note uses it;
/// every other card keeps `AgentPastWorkoutWords.confirmedLine`. It never changes a proposal's summary (the
/// continuation signal reads the summary).
enum AgentWorkoutCopyScreen {

    /// The display units a card's summary can be built in.
    private static let displayUnits = ["lbs", "kg"]

    /// For a `.copyWorkout` card: `AgentWorkoutCopyWords.confirmedText` of its plan for its `madeAt`, in the unit the
    /// card's summary was built in — "Copied — {date} — {count} · {minutes} min", an empty line, then the card's text
    /// from its first block to its end, never the saved-as line. The unit is the one whose
    /// `AgentWorkoutCopyWords.cardText` equals the summary, so the line repeats the card's own lines as they were
    /// shown even when the unit setting changed since. nil for every other card, and for a copy card whose summary
    /// `cardText` did not build in either unit — the view then keeps its usual line.
    static func confirmedLine(for proposal: WriteProposal) -> String? {
        guard case .copyWorkout(let card) = proposal.payload else { return nil }
        for unit in displayUnits
        where AgentWorkoutCopyWords.cardText(for: card.plan, today: card.madeAt, displayUnit: unit) == proposal.summary {
            return AgentWorkoutCopyWords.confirmedText(for: card.plan, today: card.madeAt, displayUnit: unit)
        }
        return nil
    }
}
