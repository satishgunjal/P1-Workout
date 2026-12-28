import Foundation

/// When the cards note (`CoachCardsNote`, agent-layer.md A50) is sent: on EVERY turn `CoachModel.beginRun` starts,
/// read from `thread` at the moment the turn starts.
/// - A typed message: the note rides `AgentLoop.perform(userText:statusNote:)` as the one system message after the
///   user's message. No note → no system message, exactly as before.
/// - Every continuation (a confirmed card, Allow on the Health data card, a re-read of Apple Health — all reach
///   `beginRun`): the one system message is the signal, an empty line, then the note. No note → the signal alone.
/// The note is never stored (the stored `userText` stays the typed text, or empty for a continuation) and never shown.
extension CoachModel {

    /// The cards note for the thread as it stands now, over the last `window` exchanges — the loop's
    /// `historyExchangeLimit` (nil → `AgentConfiguration()`'s, 10). nil when those exchanges hold no write card.
    func cardsNote(window: Int?) -> String? {
        CoachCardsNote.text(for: thread, window: window ?? AgentConfiguration().historyExchangeLimit)
    }

    /// A continuation's one system message: `signal`, then an empty line and `note`; the signal alone with no note.
    static func continuationMessage(signal: String, cardsNote note: String?) -> String {
        guard let note else { return signal }
        return signal + "\n\n" + note
    }
}
