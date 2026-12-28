import Foundation

/// The WORDS of a one-card copy (feature "Coach — copy a workout in one card", slice 2): the card's text and the line
/// after Confirm, built from an `AgentWorkoutCopyPlan`. PURE: no store, no clock, no write — the day is always passed
/// in. Displayed copy (CLAUDE.md LOCKED): the middle dot · separates elements, the spaced em dash — separates clauses.
/// `copy_workout` uses `cardText` for the card's summary; Coach's screen shows `confirmedText` after Confirm
/// (`AgentWorkoutCopyScreen`).
///
/// The card reads: the head line; the saved-as line; an empty line; the blocks; an empty line; the note line; then the
/// "Not copied" lines, if any. The line after Confirm reads "Copied — " and the head line's summary, an empty line,
/// then the same text from the first block to the end. Both are built from the same private pieces.
enum AgentWorkoutCopyWords {

    /// "Copy of {date} — {count} · {minutes} min": the source's STORED day, the rows the copy would save (COPIED and
    /// CHANGED only), the copy's duration.
    static func headLine(for plan: AgentWorkoutCopyPlan, today: Date) -> String {
        "Copy of " + summary(for: plan, today: today)
    }

    /// "Saved as a finished workout for today ({today})." with the date line of `today`.
    static func savedAsLine(today: Date) -> String {
        "Saved as a finished workout for today (\(SessionFormatting.dateLabel(today, now: today)))."
    }

    /// The card's whole text, its lines joined by "\n".
    static func cardText(for plan: AgentWorkoutCopyPlan, today: Date, displayUnit: String) -> String {
        ([headLine(for: plan, today: today), savedAsLine(today: today), ""]
            + bodyLines(for: plan, displayUnit: displayUnit)).joined(separator: "\n")
    }

    /// The line after Confirm: "Copied — {date} — {count} · {minutes} min", an empty line, then the card's text from
    /// its first block to its end. Never the saved-as line.
    static func confirmedText(for plan: AgentWorkoutCopyPlan, today: Date, displayUnit: String) -> String {
        (["Copied — " + summary(for: plan, today: today), ""]
            + bodyLines(for: plan, displayUnit: displayUnit)).joined(separator: "\n")
    }

    // MARK: - Pieces

    /// "{date} — {count} · {minutes} min" — the head line without "Copy of ".
    private static func summary(for plan: AgentWorkoutCopyPlan, today: Date) -> String {
        let date = SessionFormatting.dateLabel(for: plan.sourceDay, now: today)
        return "\(date) — \(SetFormatting.setCountLabel(plan.rowsToSave.count)) · \(plan.durationMinutes) min"
    }

    /// The card from its first block to its end: the blocks, an empty line, the note line, the "Not copied" lines.
    private static func bodyLines(for plan: AgentWorkoutCopyPlan, displayUnit: String) -> [String] {
        blockLines(for: plan, displayUnit: displayUnit) + ["", noteLine(plan.note)] + notCopiedLines(for: plan)
    }

    /// One block per variation that has a COPIED, CHANGED or LEFT OUT row, in the order the variations first appear
    /// in the plan, an empty line between two blocks: the variation's label, then one line per row in plan order.
    /// NOT COPIED rows are never in a block.
    private static func blockLines(for plan: AgentWorkoutCopyPlan, displayUnit: String) -> [String] {
        var order: [String] = []
        var rowsByKey: [String: [AgentWorkoutCopyRow]] = [:]
        for row in plan.rows where !row.isNotCopied {
            if rowsByKey[row.variationKey] == nil { order.append(row.variationKey) }
            rowsByKey[row.variationKey, default: []].append(row)
        }
        var lines: [String] = []
        for key in order {
            guard let rows = rowsByKey[key], let first = rows.first else { continue }
            if !lines.isEmpty { lines.append("") }
            lines.append(VariationFormatting.entryLabel(exerciseID: first.exerciseID, variationKey: key))
            lines += rows.map { rowLine($0, sessionID: plan.sourceSessionID, displayUnit: displayUnit) }
        }
        return lines
    }

    /// "{position}. {set}"; a CHANGED row "{position}. {old set} → {new set}"; a LEFT OUT row "{position}. {set} —
    /// left out". The number is the row's position within its variation in the source.
    private static func rowLine(_ row: AgentWorkoutCopyRow, sessionID: UUID, displayUnit: String) -> String {
        let set = setLine(row.values, of: row, sessionID: sessionID, displayUnit: displayUnit)
        switch row.state {
        case .changed:
            guard let old = row.old else { return "\(row.position). \(set)" }
            return "\(row.position). \(setLine(old, of: row, sessionID: sessionID, displayUnit: displayUnit)) → \(set)"
        case .leftOut:
            return "\(row.position). \(set) — left out"
        case .copied, .notCopied:
            return "\(row.position). \(set)"
        }
    }

    /// `SetFormatting.agentSetLine` for a set of the row's exercise and variation with `values` — a transient
    /// `WorkoutSet`, never inserted, so every load mode reads as everywhere else.
    private static func setLine(_ values: AgentWorkoutCopySetValues, of row: AgentWorkoutCopyRow, sessionID: UUID,
                                displayUnit: String) -> String {
        let set = WorkoutSet(id: row.sourceSetID, sessionID: sessionID, exerciseID: row.exerciseID,
                             variationKey: row.variationKey, externalLoadKg: values.externalLoadKg, reps: values.reps,
                             rir: values.rir, orderIndex: 0, setKind: values.setKind, loggedAt: .distantPast,
                             loadMode: values.loadMode, stackPosition: values.stackPosition,
                             bandLabel: values.bandLabel)
        return SetFormatting.agentSetLine(for: set, displayUnit: displayUnit)
    }

    /// "Note: “{note}”" with the curly quotes; "No note." when there is none.
    private static func noteLine(_ note: String?) -> String {
        guard let note else { return "No note." }
        return "Note: “\(note)”"
    }

    /// First ONE line for every set of a missing exercise; then one line per exercise with sets whose variation is
    /// refused, in the order those exercises first appear in the plan.
    private static func notCopiedLines(for plan: AgentWorkoutCopyPlan) -> [String] {
        var lines: [String] = []
        let missing = plan.rows.filter { $0.state == .notCopied(.exerciseMissing) }.count
        if missing > 0 {
            lines.append("Not copied: \(SetFormatting.setCountLabel(missing)) of an exercise that no longer exists.")
        }
        var order: [String] = []
        var counts: [String: Int] = [:]
        for row in plan.rows where row.state == .notCopied(.variationRefused) {
            if counts[row.exerciseID] == nil { order.append(row.exerciseID) }
            counts[row.exerciseID, default: 0] += 1
        }
        for exerciseID in order {
            let count = counts[exerciseID] ?? 0
            let name = VariationFormatting.exerciseName(exerciseID)
            lines.append("Not copied: \(count) \(name) \(count == 1 ? "set" : "sets") whose variation is no longer valid.")
        }
        return lines
    }
}
