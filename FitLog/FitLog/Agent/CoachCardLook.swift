import Foundation

/// Which confirmation cards are drawn red (feature "coach-cards-whole-request", decision 28; docs/features/coach.md C22
/// and "Confirmation cards"): a pure function of the card's title (`CoachCardTitle.title(for:)`), read by `CoachView`'s
/// pending card and by `CoachWriteCardCancelled`, so the two can never disagree.
///
/// WHY: a card that deletes or discards cannot be undone, so it looks different from every other card before the one
/// tap — a red trash icon (`CoachWriteCardIcon`) and a red Confirm button.
enum CoachCardLook {
    /// True exactly when `title` begins with "Delete" or "Discard": "Delete this set?", "Discard this workout?", "Delete
    /// this workout?", "Delete this exercise from the workout?", "Delete this routine?", "Delete this exercise?". Every
    /// other title — "Remove this exercise?", "Clear this note?", "Archive this exercise?" among them — is not red.
    static func isDestructive(title: String) -> Bool {
        title.hasPrefix("Delete") || title.hasPrefix("Discard")
    }
}
