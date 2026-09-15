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
    /// ONE logged set: its durable id (the set-write tools' ONLY target) + a load×reps HINT so the model can
    /// match "my 100 kg set" to the right id. The id is the target; the label is only a hint.
    struct SetRef: Equatable {
        let id: UUID
        /// Pre-rendered notation in the user's display unit (`SetFormatting.notationWithUnit`, e.g.
        /// "132.5 lbs × 8", "BW × 8"). Baked in at BUILD time so the pure formatter stays unit-agnostic.
        let label: String
    }

    /// One logged variation this session: its display name, its canonical `variationKey` (the model needs it
    /// for set writes / resolve symmetry), and its sets IN orderIndex ORDER (so "last" = the last SetRef).
    struct Entry: Equatable {
        /// Display label — the catalog exercise NAME (falls back to the raw exercise id), matching how
        /// `get_session_detail` labels a finished session's variations.
        let variation: String
        /// The canonical variation key (e.g. `bench_press|angle=flat|equipment=barbell`; dip → bare `dip`).
        let variationKey: String
        /// This variation's sets in ascending `orderIndex` — the app's display order.
        let sets: [SetRef]
        /// Derived — the number of logged sets (ALL sets, matching `get_session_detail`'s convention).
        var setCount: Int { sets.count }
    }

    let sessionID: UUID
    let startedAt: Date
    /// Variations in FIRST-APPEARANCE order (the order their earliest set appears in the session, i.e.
    /// ascending `orderIndex`), matching `get_session_detail`'s variation ordering. Grouping is by the
    /// canonical `variationKey`, so two variations of one exercise are separate entries.
    let entries: [Entry]

    /// The pure formatter → the injected block string. `nil` (no active session) → the EXACT single line
    /// "No active workout session."; otherwise the multi-line ACTIVE WORKOUT SESSION block. This is the
    /// ONLY place the block text is authored. Each variation lists its sets IN ORDER, each set's id present
    /// with a load×reps hint, so the model can target change_set_rir/edit_set/delete_set by a real id.
    static func block(for context: ActiveSessionContext?) -> String {
        guard let ctx = context else { return "No active workout session." }
        // ISO-8601 in UTC (`Date.ISO8601Format()` is a value FormatStyle — no shared mutable formatter,
        // no locale drift): a stable, machine-parseable instant, e.g. "2026-09-03T14:22:01Z".
        let header = """
        ACTIVE WORKOUT SESSION
        Session id: \(ctx.sessionID.uuidString)
        Started: \(ctx.startedAt.ISO8601Format())
        """
        guard !ctx.entries.isEmpty else { return header + "\nLogged so far: nothing logged yet" }
        var lines = [header, "Logged so far:",
                     "To change/edit/delete a set below, pass its `id:` as the setId for change_set_rir / edit_set / delete_set.",
                     "To write a note on an exercise below, pass its bracketed [variationKey] as the variationKey for write_exercise_note."]
        for entry in ctx.entries {
            let n = entry.sets.count
            lines.append("  \(entry.variation) [\(entry.variationKey)]: \(n) set\(n == 1 ? "" : "s")")
            for (i, s) in entry.sets.enumerated() {
                lines.append("    \(i + 1)) \(s.label)  id: \(s.id.uuidString)")
            }
        }
        return lines.joined(separator: "\n")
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
    /// The display unit for the per-set load×reps hint — read through the same injectable seam the tool layer
    /// uses (Build I), never `UserDefaults` directly. Default = the shipping provider; tests inject a fixed one.
    let displayUnitProvider: DisplayUnitProviding
    init(context: ModelContext, displayUnitProvider: DisplayUnitProviding = UserDefaultsDisplayUnitProvider()) {
        self.context = context
        self.displayUnitProvider = displayUnitProvider
    }

    func current() -> ActiveSessionContext? {
        guard let session = try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first else { return nil }
        let sid = session.id
        let sets = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid },
            sortBy: [SortDescriptor(\.orderIndex)]))) ?? []
        let unit = displayUnitProvider.displayUnit

        // Group by canonical variationKey in first-appearance order; the fetch is orderIndex-ascending, so the
        // per-key set lists are already in display order.
        var order: [String] = []
        var setsByKey: [String: [WorkoutSet]] = [:]
        var exerciseForKey: [String: String] = [:]
        for set in sets {
            if setsByKey[set.variationKey] == nil {
                order.append(set.variationKey)
                exerciseForKey[set.variationKey] = set.exerciseID
            }
            setsByKey[set.variationKey, default: []].append(set)
        }
        let entries = order.map { key -> ActiveSessionContext.Entry in
            let exerciseID = exerciseForKey[key] ?? key
            let name = ExerciseCatalog.exercise(id: exerciseID)?.name ?? exerciseID
            let refs = (setsByKey[key] ?? []).map { set in
                ActiveSessionContext.SetRef(
                    id: set.id, label: SetFormatting.notationWithUnit(for: set, displayUnit: unit))
            }
            return ActiveSessionContext.Entry(variation: name, variationKey: key, sets: refs)
        }
        let result = ActiveSessionContext(sessionID: session.id, startedAt: session.startedAt, entries: entries)

        #if DEBUG
        // PROBE-C (Bug C diagnostic — TEMPORARY, remove after reading). Logs the exact block the model
        // receives + an INDEPENDENT ground-truth fetch on the SAME context, so we can compare "what the
        // block rendered" against "what's actually in the store", and confirm both use the mainContext.
        // Value-side counter — the AUTHORITATIVE rendered block body is logged at the assembly point in
        // AgentLoop (PROBE-C BLOCK@turn / BLOCK-BODY). This line shows current()'s own context id + how many
        // sets the VALUE captured, a cross-check against STORE@turn's independent fetch.
        let probeCtx = ObjectIdentifier(context)
        let probeSetCount = result.entries.reduce(0) { $0 + $1.sets.count }
        print("[FitLog] PROBE-C BLOCK@current ctx=\(probeCtx) session=\(sid.uuidString) entries=\(result.entries.count) sets=\(probeSetCount)")
        let truth = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid },
            sortBy: [SortDescriptor(\.orderIndex)]))) ?? []
        print("[FitLog] PROBE-C STORE@turn ctx=\(probeCtx) count=\(truth.count)")
        for s in truth {
            print("[FitLog] PROBE-C STORE@turn   id=\(s.id.uuidString) ex=\(s.exerciseID) vk=\(s.variationKey) oi=\(s.orderIndex) \(SetFormatting.notationWithUnit(for: s, displayUnit: unit))")
        }
        #endif

        return result
    }
}
