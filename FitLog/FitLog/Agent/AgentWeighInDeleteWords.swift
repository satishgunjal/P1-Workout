import Foundation

/// The weigh-in delete card's words (feature "coach-figures-from-the-app", decisions 32–33) — DISPLAYED COPY, owned by
/// docs/features/coach.md "Confirmation cards", character for character. Pure: no store, no write; the clock, zone and
/// locale come in as arguments.
///
/// {weight} is `UnitConversion.formatWeight` in the display unit (the Analytics weigh-in log's own text); {date} is
/// `SessionFormatting.dateLabel` of `loggedAt` ("Mon · Dec 21", with ", 2025" when not this year); {time} is the short
/// time of day of `loggedAt`, formed as `get_body_weight` forms its `time`. Elements are joined by the middle dot " · "
/// (U+00B7), the verb from its line by the spaced em dash " — " (U+2014) (CLAUDE.md Conventions).
enum AgentWeighInDeleteWords {

    /// The refusal when the weigh-in is gone — at propose (`unavailable`, no card) and at Confirm (the card refused).
    static let goneLine = "That weigh-in no longer exists, so nothing was changed."

    /// The card's second line.
    static let permanentLine = "This weigh-in will be permanently deleted. This cannot be undone."

    /// "{weight} · {date} · {time}" — the card's first line, and the body of the line after Confirm.
    static func head(weightKg: Double, loggedAt: Date, displayUnit: String, timeZone: TimeZone, locale: Locale,
                     now: Date) -> String {
        let weight = UnitConversion.formatWeight(weightKg, unit: displayUnit)
        let date = SessionFormatting.dateLabel(loggedAt, timeZone: timeZone, locale: locale, now: now)
        return "\(weight) · \(date) · \(timeOfDay(loggedAt, timeZone: timeZone, locale: locale))"
    }

    /// The short time of day of `date` in `timeZone` and `locale` — date style none, time style short.
    static func timeOfDay(_ date: Date, timeZone: TimeZone, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = timeZone
        formatter.locale = locale
        return formatter.string(from: date)
    }

    /// The card's text: exactly two lines, "{weight} · {date} · {time}" and the permanent line, joined by "\n".
    static func cardText(head: String) -> String { head + "\n" + permanentLine }

    /// The line after Confirm: "Deleted — weigh-in: {weight} · {date} · {time}".
    static func confirmedLine(head: String) -> String { "Deleted — weigh-in: " + head }

    /// The line after Confirm of a weigh-in delete card — built at propose, it rides on the payload; the ONE function
    /// `CoachView`'s confirmed note reads. nil for every other card: the view keeps its usual line.
    static func confirmedLine(for proposal: WriteProposal) -> String? {
        if case .deleteWeighIn(let args) = proposal.payload { return args.confirmedLine }
        return nil
    }
}
