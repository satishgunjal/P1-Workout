import Foundation
import SwiftData

/// Turn-log retention pruning — agent-layer LOCKED #4, finally implemented (Phase 5.2 Build 9d). Until now
/// nothing pruned anything, so every turn was kept in full; "rated negatives kept indefinitely" described a
/// set that could never be non-empty. This makes the rule real.
///
/// **The rule, exactly as LOCKED #4 writes it:**
/// - **Rated negative (`-1`)** — kept in FULL, indefinitely. The diagnostic gold; never touched.
/// - **Rated positive (`+1`)** — kept as the rating plus a SHORT TRACE; the bulk dropped (see below).
/// - **Unrated (`nil`)** — pruned at **90 days OR 500 turns**, whichever comes first (both bounds applied).
///
/// **THE SHORT TRACE — the build's main decision (`docs/decisions.md` 9d).** On a positive turn, everything
/// is kept EXCEPT `toolCallsJSON`, which is reset to `"[]"`. The question (`userText`) and answer
/// (`responseText`) are what make a positive useful later — the raw material a future golden-set promotion
/// reads — and the rating + stamps (modelId / reasoningEffort / promptVersion / tokens / durationMs /
/// status / createdAt) are tiny. `toolCallsJSON` (tool names + arguments + truncated results) is the bulk,
/// and it is what LOCKED #4 means by "the bulk dropped". So: Q + A + rating + stamps survive; the tool-call
/// blob does not.
///
/// **UNRATED, both bounds:** delete any unrated turn older than 90 days; then, if more than 500 unrated
/// remain, delete oldest-first down to 500. "Whichever comes first" = enforce both, so the log is bounded
/// by age AND by count.
///
/// **Negatives and positives are NEVER deleted by age or count** — only their bulk is trimmed (positives)
/// or nothing (negatives). Only unrated turns are deleted.
///
/// Idempotent (a second run trims/deletes nothing new) and a no-op on an empty log. `@MainActor` because it
/// reads/writes a SwiftData `ModelContext`, like every other store reader.
@MainActor
struct AgentRetentionPruner {
    /// Unrated turns older than this are deleted.
    static let unratedMaxAgeDays = 90
    /// At most this many unrated turns are kept (oldest deleted first beyond it).
    static let unratedMaxCount = 500

    let context: ModelContext
    var now: () -> Date = Date.init

    /// Apply LOCKED #4. Returns `(trimmed, deleted)` counts for logging.
    @discardableResult
    func prune() throws -> (trimmed: Int, deleted: Int) {
        // Oldest first, so the unrated count-cap deletes the oldest.
        let all = try context.fetch(FetchDescriptor<AgentTurn>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]))
        var trimmed = 0, deleted = 0

        // Positives: drop the bulk (toolCallsJSON), keeping the rating + Q/A + stamps. Skip already-trimmed
        // and no-tool-call turns so the pass is idempotent.
        for turn in all where turn.rating == 1 && turn.toolCallsJSON != "[]" {
            turn.toolCallsJSON = "[]"
            trimmed += 1
        }

        // Unrated: age bound, then count bound (oldest first). Negatives/positives are never deleted here.
        let ageCutoff = Calendar.current.date(byAdding: .day, value: -Self.unratedMaxAgeDays, to: now())
            ?? now()
        var survivingUnrated: [AgentTurn] = []
        for turn in all where turn.rating == nil {
            if turn.createdAt < ageCutoff {
                context.delete(turn); deleted += 1
            } else {
                survivingUnrated.append(turn)   // still ascending by createdAt
            }
        }
        if survivingUnrated.count > Self.unratedMaxCount {
            let overflow = survivingUnrated.count - Self.unratedMaxCount
            for turn in survivingUnrated.prefix(overflow) { context.delete(turn); deleted += 1 }
        }

        if trimmed > 0 || deleted > 0 { try context.save() }
        return (trimmed, deleted)
    }
}
