import Foundation
import SwiftData

/// The ONE place a new active `WorkoutSession` is built (Phase 5.3 Family 2, Build 2a). BOTH the Today UI
/// start path and the agent's `start_session` tool call this, so the two clients cannot diverge on what a
/// fresh session looks like — it stamps today's `dayKey` and snapshots the most-recent bodyweight; `status`
/// defaults to `"active"` from the model init.
///
/// It does NOT insert or save: the caller routes the returned session through
/// `WriteCommandExecutor.startSession(_:origin:)` (the R6 chokepoint), so the write and its origin gate stay
/// in one place.
enum SessionFactory {
    /// Build (but do not persist) a fresh active session for `now` (defaulted; injectable for tests).
    static func newSession(in context: ModelContext, now: Date = Date()) -> WorkoutSession {
        WorkoutSession(dayKey: DateFormatter.localDayKey(from: now),
                       bodyweightKg: mostRecentBodyweightKg(in: context))
    }

    /// Snapshot weight for a new session's lift math: the most-recent logged `BodyweightEntry` by `loggedAt`,
    /// or `nil` when none exists (same empty-field behavior the Today start path had inline).
    static func mostRecentBodyweightKg(in context: ModelContext) -> Double? {
        var descriptor = FetchDescriptor<BodyweightEntry>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.weightKg
    }
}
