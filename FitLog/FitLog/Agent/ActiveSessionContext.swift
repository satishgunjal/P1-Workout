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
        /// Never carries the new-PR mark — `block(for:)` adds that from `newPRKinds`.
        let label: String
        /// The record kinds this set newly sets (`WorkoutRepository.newPRs(for:)`: strictly greater than every
        /// finished working set of its variation and every earlier working set of this workout — a tie never).
        /// Empty for a warm-up and for a set that sets none. Rendered by `block(for:)` as " · new PR: …".
        let newPRKinds: [PRKind]

        init(id: UUID, label: String, newPRKinds: [PRKind] = []) {
            self.id = id
            self.label = label
            self.newPRKinds = newPRKinds
        }
    }

    /// The words of the new-PR mark, in the fixed order best e1RM, heaviest, best volume, most reps — approved text.
    static func newPRWord(_ kind: PRKind) -> String {
        switch kind {
        case .e1RM: return "best e1RM"
        case .heaviest: return "heaviest"
        case .volume: return "best volume"
        case .reps: return "most reps"
        }
    }

    /// The mark a set line carries before its id: "" for no kinds, otherwise " · new PR: " and the kinds' words
    /// joined by ", " in `PRKind.allCases` order (e1RM, heaviest, volume, reps), whatever order they are given in.
    static func newPRMark(_ kinds: [PRKind]) -> String {
        let ordered = PRKind.allCases.filter { kinds.contains($0) }
        guard !ordered.isEmpty else { return "" }
        return " · new PR: " + ordered.map { newPRWord($0) }.joined(separator: ", ")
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

    /// One EXERCISE's totals (all its variations together — what the logger's strip sums for that exercise): its
    /// display name (the same name the entries use) and the shared `WorkoutTotals` of its sets.
    struct ExerciseTotals: Equatable {
        let exercise: String
        let totals: WorkoutTotals
    }

    let sessionID: UUID
    let startedAt: Date
    /// Variations in FIRST-APPEARANCE order (the order their earliest set appears in the session, i.e.
    /// ascending `orderIndex`), matching `get_session_detail`'s variation ordering. Grouping is by the
    /// canonical `variationKey`, so two variations of one exercise are separate entries.
    let entries: [Entry]
    /// The whole workout's totals (`WorkoutTotals.of` over all its sets) — nil renders no totals lines.
    let totals: WorkoutTotals?
    /// Per-exercise totals, exercises in the order of their first set (lowest `orderIndex`).
    let exerciseTotals: [ExerciseTotals]
    /// The display unit the totals' volumes are written in.
    let displayUnit: String

    init(sessionID: UUID, startedAt: Date, entries: [Entry], totals: WorkoutTotals? = nil,
         exerciseTotals: [ExerciseTotals] = [], displayUnit: String = "kg") {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.entries = entries
        self.totals = totals
        self.exerciseTotals = exerciseTotals
        self.displayUnit = displayUnit
    }

    /// The totals lines between "Started:" and "Logged so far:" (decision 26) — every figure from the logger's own
    /// functions: "Totals so far: {set count} · {volume} · {m} min" (the volume left out with its separator exactly
    /// when `ActiveWorkoutTotalsLine.volumeText` is nil; m = whole minutes from the start to `now`), the
    /// excluded-volume note when stack/band working sets are left out, "By exercise:", and per exercise two spaces
    /// and `ActiveWorkoutTotalsLine.line`. None without totals.
    private func totalsLines(now: Date) -> [String] {
        guard let t = totals else { return [] }
        let volume = ActiveWorkoutTotalsLine.volumeText(volumeKg: t.volumeKg, hadUnweighted: t.hadUnweighted,
                                                        workingCount: t.workingCount, displayUnit: displayUnit)
        let minutes = Int(now.timeIntervalSince(startedAt)) / 60
        let parts = [ActiveWorkoutTotalsLine.countText(working: t.workingCount, warmup: t.warmupCount)]
            + [volume].compactMap { $0 } + ["\(minutes) min"]
        var lines = ["Totals so far: " + parts.joined(separator: " \u{00B7} ")]
        if let note = SetFormatting.excludedVolumeNote(t.excludedCount) { lines.append(note) }
        lines.append("By exercise:")
        for e in exerciseTotals {
            lines.append("  " + ActiveWorkoutTotalsLine.line(
                exercise: e.exercise, working: e.totals.workingCount, warmup: e.totals.warmupCount,
                volumeKg: e.totals.volumeKg, hadUnweighted: e.totals.hadUnweighted, displayUnit: displayUnit))
        }
        return lines
    }

    /// The pure formatter → the injected block string. `nil` (no active session) → the EXACT single line
    /// "No active workout session."; otherwise the multi-line ACTIVE WORKOUT SESSION block. This is the
    /// ONLY place the block text is authored. Each variation lists its sets IN ORDER, each set's id present
    /// with a load×reps hint, so the model can target change_set_rir/edit_set/delete_set by a real id. A set that
    /// newly sets records carries " · new PR: {kinds}" after its label and before its id (`newPRMark`). A workout with
    /// sets and totals gains the totals lines (`totalsLines(now:)`) between "Started:" and "Logged so far:".
    ///
    /// "Started:" is the user's LOCAL start time, through the same helper as the "already active" card
    /// (`SessionFormatting.startTimeLabel`, follow-up bh): the model copies this line into answers the user reads, so it
    /// is displayed copy — a raw UTC instant was the wrong hour for the user. `now`, `timeZone` and `locale` are
    /// injectable for tests; production passes none.
    static func block(for context: ActiveSessionContext?, now: Date = Date(),
                      timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent) -> String {
        guard let ctx = context else { return "No active workout session." }
        let header = """
        ACTIVE WORKOUT SESSION
        Session id: \(ctx.sessionID.uuidString)
        Started: \(SessionFormatting.startTimeLabel(ctx.startedAt, now: now, timeZone: timeZone, locale: locale))
        """
        guard !ctx.entries.isEmpty else { return header + "\nLogged so far: nothing logged yet" }
        var lines = [header] + ctx.totalsLines(now: now)
        lines += ["Logged so far:",
                  "To change/edit/delete a set below, pass its `id:` as the setId for change_set_rir / edit_set / delete_set.",
                  "To write a note on an exercise below, pass its bracketed [variationKey] as the variationKey for write_exercise_note."]
        for entry in ctx.entries {
            let n = entry.sets.count
            lines.append("  \(entry.variation) [\(entry.variationKey)]: \(n) set\(n == 1 ? "" : "s")")
            for (i, s) in entry.sets.enumerated() {
                lines.append("    \(i + 1)) \(s.label)\(newPRMark(s.newPRKinds))  id: \(s.id.uuidString)")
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
        let repo = WorkoutRepository(context: context)
        let sets = (try? repo.orderedSets(forSessionID: sid)) ?? []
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
            let refs = (setsByKey[key] ?? []).map { set -> ActiveSessionContext.SetRef in
                // Read-parity (Phase 5.3c): the per-set hint now carries set-TYPE (warmup) + RIR, so the
                // model sees the active workout's warmups and per-set RIR, not just load × reps. The id
                // (the set-write target) is unchanged; `block(for:)` renders whatever label it is given.
                // The new-PR kinds: WORKING sets only (a warm-up never gets any), from the repository's live PR
                // check; a failing read gives none, never a crash.
                let kinds: Set<PRKind> = set.setKind == "working" ? ((try? repo.newPRs(for: set)) ?? []) : []
                return ActiveSessionContext.SetRef(
                    id: set.id, label: SetFormatting.agentSetLine(for: set, displayUnit: unit),
                    newPRKinds: PRKind.allCases.filter { kinds.contains($0) })
            }
            return ActiveSessionContext.Entry(variation: name, variationKey: key, sets: refs)
        }

        // The totals lines: the logger's shared function over all the sets (the whole workout) and over each
        // exercise's sets (every variation together), exercises in the order of their first set.
        var exerciseOrder: [String] = []
        var setsByExercise: [String: [WorkoutSet]] = [:]
        for set in sets {
            if setsByExercise[set.exerciseID] == nil { exerciseOrder.append(set.exerciseID) }
            setsByExercise[set.exerciseID, default: []].append(set)
        }
        let bodyweight = session.bodyweightKg
        let exerciseTotals = exerciseOrder.map { id in
            ActiveSessionContext.ExerciseTotals(
                exercise: ExerciseCatalog.exercise(id: id)?.name ?? id,
                totals: WorkoutTotals.of(setsByExercise[id] ?? [], bodyweightKg: bodyweight, repo: repo))
        }
        return ActiveSessionContext(sessionID: session.id, startedAt: session.startedAt, entries: entries,
                                    totals: WorkoutTotals.of(sets, bodyweightKg: bodyweight, repo: repo),
                                    exerciseTotals: exerciseTotals, displayUnit: unit)
    }
}
