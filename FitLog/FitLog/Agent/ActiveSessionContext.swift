import Foundation
import SwiftData

/// Ambient active-session context for one agent turn (component #11, Phase 5.3 Slice 3a).
///
/// A pure value type describing the CURRENT in-progress workout so the model can target a write at it
/// with NO round-trip. It is built fresh EVERY turn from `ModelContext` (the single `WorkoutSession`
/// with `status == "active"` — the one-active-max invariant), injected as a SEPARATE system message at
/// INDEX 1 (after the static system prompt at index 0, before history), and NEVER persisted to the turn
/// log — it lives only in the per-turn message array. Because it is a second message, index 0 stays
/// byte-identical, so the provider prefix cache still hits. See docs/features/agent-layer.md (#11) and
/// docs/decisions.md 2026-09-03.
struct ActiveSessionContext: Equatable {
    /// One logged variation this session, and how many sets it carries.
    struct Entry: Equatable {
        /// Display label — the catalog exercise NAME (falls back to the raw exercise id), matching how
        /// `get_session_detail` labels a finished session's variations.
        let variation: String
        let setCount: Int
    }

    let sessionID: UUID
    let startedAt: Date
    /// Variations in FIRST-APPEARANCE order (the order their earliest set appears in the session, i.e.
    /// ascending `orderIndex`), matching `get_session_detail`'s variation ordering. Grouping is by the
    /// canonical `variationKey`, so two variations of one exercise are separate entries.
    let entries: [Entry]

    /// The pure formatter → the injected block string. `nil` (no active session) → the EXACT single line
    /// "No active workout session."; otherwise the multi-line ACTIVE WORKOUT SESSION block. This is the
    /// ONLY place the block text is authored.
    static func block(for context: ActiveSessionContext?) -> String {
        guard let ctx = context else { return "No active workout session." }
        let logged: String
        if ctx.entries.isEmpty {
            logged = "nothing logged yet"
        } else {
            logged = ctx.entries.map { "\($0.variation) (\($0.setCount) sets)" }.joined(separator: ", ")
        }
        // ISO-8601 in UTC (`Date.ISO8601Format()` is a value FormatStyle — no shared mutable formatter,
        // no locale drift): a stable, machine-parseable instant, e.g. "2026-09-03T14:22:01Z".
        return """
        ACTIVE WORKOUT SESSION
        Session id: \(ctx.sessionID.uuidString)
        Started: \(ctx.startedAt.ISO8601Format())
        Logged so far: \(logged)
        """
    }
}

/// Reads the current active-session context for a turn. Injected into `AgentLoop` (like the history and
/// memory providers) so tests pass a fake; the live path wires `StoreActiveSessionContext`.
protocol ActiveSessionContextProviding {
    func current() -> ActiveSessionContext?
}

/// The live provider (Slice 3a): one active-session fetch + its sets, grouped by `variationKey`, counted.
/// Returns `nil` when no session is active. Main-actor like the other store-backed providers
/// (`StoreConversationHistory`, `StoreAgentMemory`) — it performs synchronous `ModelContext` reads from
/// the loop's main-actor context. A fetch failure degrades to `nil` (a missing block, never a crash).
@MainActor
struct StoreActiveSessionContext: ActiveSessionContextProviding {
    let context: ModelContext
    init(context: ModelContext) { self.context = context }

    func current() -> ActiveSessionContext? {
        guard let session = try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first else { return nil }
        let sid = session.id
        let sets = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid },
            sortBy: [SortDescriptor(\.orderIndex)]))) ?? []

        // Group by canonical variationKey in first-appearance order; label with the catalog exercise name.
        var order: [String] = []
        var counts: [String: Int] = [:]
        var exerciseForKey: [String: String] = [:]
        for set in sets {
            if counts[set.variationKey] == nil {
                order.append(set.variationKey)
                exerciseForKey[set.variationKey] = set.exerciseID
            }
            counts[set.variationKey, default: 0] += 1
        }
        let entries = order.map { key -> ActiveSessionContext.Entry in
            let exerciseID = exerciseForKey[key] ?? key
            let name = ExerciseCatalog.exercise(id: exerciseID)?.name ?? exerciseID
            return ActiveSessionContext.Entry(variation: name, setCount: counts[key] ?? 0)
        }
        return ActiveSessionContext(sessionID: session.id, startedAt: session.startedAt, entries: entries)
    }
}
