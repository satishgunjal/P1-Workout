import Foundation
import SwiftData

/// The body of the sets card's one-save write (feature "coach-cards-whole-request", decision 20), run ONLY inside
/// `WriteCommandExecutor.logSets` — that is, behind the executor's gate (`run`), which refuses an `.agent` caller
/// without a `ConfirmedAgentWrite` before any of this runs. It inserts every set, stamps the session's
/// `lastInteractionAt` once (an ACTIVE session only — a finished workout's times never change, history.md HI9, as in
/// `logSet`), then saves ONCE through `save`; when that save throws, every set it inserted is taken back out (a new,
/// unsaved model is discarded by `delete`, as `logSet` does for one) and the time is put back, and the error is
/// rethrown, so no set of the card is stored — then, or by a later save. No other pending change of the context is
/// touched.
enum WriteCommandExecutorSetsCard {

    static func logSets(_ sets: [WorkoutSet], in session: WorkoutSession, context: ModelContext,
                        save: () throws -> Void) throws {
        let stamps = session.status == "active"
        let previousInteraction = session.lastInteractionAt
        for set in sets { context.insert(set) }
        if stamps { session.lastInteractionAt = Date() }
        do {
            try save()
        } catch {
            for set in sets { context.delete(set) }
            if stamps { session.lastInteractionAt = previousInteraction }
            throw error
        }
    }
}
