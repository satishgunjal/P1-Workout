import Foundation

/// The routine cards' words (feature "coach-cards-whole-request", decision 15) — DISPLAYED COPY, owned by
/// docs/features/coach.md "Confirmation cards", character for character. Pure: no store, no clock, no write.
/// {label} is `VariationFormatting.entryLabel` of the key the builder built ("Bench Press · Flat · Barbell", "Dip").
/// After Confirm the existing `CoachModel.confirmedLine(verb:summary:)` turns these into "Created — routine “{name}”
/// with {count}" / "Added — to “{routine}”: {count}", the empty line and the numbered lines kept under it.
enum AgentRoutineCardWords {

    /// "1 exercise" or "{n} exercises".
    static func count(_ n: Int) -> String {
        n == 1 ? "1 exercise" : "\(n) exercises"
    }

    /// "{i}. {label}" per entry, in the given order, {i} from 1.
    static func numberedLines(_ entries: [AgentRoutineCardKeyedEntry]) -> [String] {
        entries.enumerated().map { index, entry in
            "\(index + 1). \(VariationFormatting.entryLabel(exerciseID: entry.exerciseID, variationKey: entry.variationKey))"
        }
    }

    /// The routine card: "Create routine “{name}” with {count}", an empty line, then the numbered lines.
    static func routineCardText(name: String, entries: [AgentRoutineCardKeyedEntry]) -> String {
        (["Create routine “\(name)” with \(count(entries.count))", ""] + numberedLines(entries)).joined(separator: "\n")
    }

    /// The add-exercises card: "Add to “{routine}”: {count}", an empty line, then the numbered lines.
    static func addCardText(routine: String, entries: [AgentRoutineCardKeyedEntry]) -> String {
        (["Add to “\(routine)”: \(count(entries.count))", ""] + numberedLines(entries)).joined(separator: "\n")
    }
}
