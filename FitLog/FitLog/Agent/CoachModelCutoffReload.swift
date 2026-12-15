import Foundation

/// Coach's screen follows the conversation cutoff (feature "coach-health-readiness", decision 36; coach.md "Clear
/// Conversation").
///
/// The model outlives the Coach cover (L17), so its thread, loaded once at init, could show turns that a cutoff set
/// since has hidden — Clear Conversation and the Health switch's Turn Off on Settings → Coach, or the model's own A49
/// cutoffs. So each time the cover appears, `CoachView` calls `screenAppeared()`:
///
/// - **The stored cutoff differs from the one the thread was loaded under** (`loadedCutoff`) → the thread is reloaded
///   through `loadThread`, the one visibility rule, so turns at or before the cutoff leave the screen — and with them
///   every in-memory card and line of theirs (the Health card, the re-read line, write proposals, memory offers). When
///   no turn is running and the consent prompt is not showing, the screen also returns to rest (`phase` `.idle`, the
///   answer buffer and reason lines cleared), so an empty thread shows the empty state. A running turn is left to
///   finish: it is not cancelled, and its question and streaming answer stay.
/// - **The same cutoff** → nothing at all: the thread, its cards and its lines stay exactly as they are.
extension CoachModel {

    /// The Coach cover appeared.
    func screenAppeared() {
        guard conversationCutoffStore.cutoff() != loadedCutoff else { return }
        loadThread()
        guard phase != .running, phase != .consentPrompt else { return }
        returnToRestingState()
    }
}
