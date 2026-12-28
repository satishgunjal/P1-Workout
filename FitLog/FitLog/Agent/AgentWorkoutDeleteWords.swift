import Foundation

/// The delete cards' words (feature "coach-cards-whole-request", decision 24; coach.md C22) — DISPLAYED COPY, owned by
/// docs/features/coach.md "Confirmation cards", character for character. Pure: no store, no clock, no write. The facts
/// they read come from `AgentWorkoutDeleteFacts`.
///
/// {date} is the workout's stored-day line (`AgentPastWorkoutWords.dateLabel(for:)`); {count} is "1 set" / "{n} sets"
/// (`SetFormatting.setCountLabel`). A card's two lines are joined by "\n". Clauses are joined by the spaced em dash
/// " — " (U+2014), elements by the middle dot " · " (U+00B7) (CLAUDE.md Conventions).
enum AgentWorkoutDeleteWords {

    /// {count}: "1 set", "{n} sets".
    static func count(_ sets: Int) -> String { SetFormatting.setCountLabel(sets) }

    /// The workout card's first line: "{date} — {exercises}", the exercise names joined by ", " and never cut short; a
    /// workout with no set: "{date}" alone.
    static func workoutHead(date: String, exercises: [String]) -> String {
        exercises.isEmpty ? date : "\(date) — \(exercises.joined(separator: ", "))"
    }

    /// The workout card's text: its first line, then "This workout and its {count} will be permanently deleted" ("This
    /// workout will be permanently deleted" with no set), the notes/recordings words, ". This cannot be undone."
    static func workoutCardText(date: String, exercises: [String], sets: Int,
                                hasNotes: Bool, hasRecordings: Bool) -> String {
        let subject = sets == 0 ? "This workout" : "This workout and its \(count(sets))"
        let with: String
        switch (hasNotes, hasRecordings) {
        case (true, true):   with = ", with its notes and voice recordings"
        case (true, false):  with = ", with its notes"
        case (false, true):  with = ", with its voice recordings"
        case (false, false): with = ""
        }
        return workoutHead(date: date, exercises: exercises) + "\n"
            + "\(subject) will be permanently deleted\(with). This cannot be undone."
    }

    /// The workout card's line after Confirm: "Deleted — {date} — {exercises} · {count}"; no set: "Deleted — {date}".
    static func workoutConfirmedLine(date: String, exercises: [String], sets: Int) -> String {
        sets == 0 ? "Deleted — \(date)"
            : "Deleted — \(date) — \(exercises.joined(separator: ", ")) · \(count(sets))"
    }

    /// The exercise card's text: "{date} — {label}", then "Its {count} will be permanently deleted", the note/recording
    /// words (of that variation's notes only), ". This cannot be undone."
    static func exerciseCardText(date: String, label: String, sets: Int,
                                 hasNote: Bool, hasRecording: Bool) -> String {
        let with: String
        switch (hasNote, hasRecording) {
        case (true, true):   with = ", with its note and voice recording"
        case (true, false):  with = ", with its note"
        case (false, true):  with = ", with its voice recording"
        case (false, false): with = ""
        }
        return "\(date) — \(label)\n"
            + "Its \(count(sets)) will be permanently deleted\(with). This cannot be undone."
    }

    /// The exercise card's line after Confirm: "Deleted — {date} — {label}: {count}".
    static func exerciseConfirmedLine(date: String, label: String, sets: Int) -> String {
        "Deleted — \(date) — \(label): \(count(sets))"
    }

    /// The line after Confirm of a delete card — built at propose, it rides on the payload. nil for every other card:
    /// the view keeps its usual line.
    static func confirmedLine(for proposal: WriteProposal) -> String? {
        if case .deleteWorkout(let args) = proposal.payload { return args.confirmedLine }
        if case .deleteWorkoutExercise(let args) = proposal.payload { return args.confirmedLine }
        return nil
    }
}
