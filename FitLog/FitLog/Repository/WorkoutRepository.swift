import Foundation
import SwiftData

struct WorkoutRepository {
    private let context: ModelContext
    /// Recording-folder override for `deleteSession`/`deleteVariation` — for tests only, so they never touch
    /// the real `Application Support/VoiceNotes/`. nil in production → `VoiceNoteStore.directory()`.
    var audioDirectoryOverride: URL? = nil
    /// TEST SEAM — a delete's ONE save failing (the `BackupService.saveFault` pattern): asked just before that
    /// save; a non-nil error is thrown in its place. A real SwiftData save error can't be forced in a test.
    /// nil in production.
    var deleteSaveFault: (() -> Error?)? = nil
    /// TEST SEAM — a delete's fetch failing (the `BackupService.fetchFault` pattern): asked before every fetch
    /// `deleteSession`/`deleteVariation` make, with the model fetched; a non-nil error is thrown in place of that
    /// fetch. nil in production.
    var deleteFetchFault: ((_ model: any PersistentModel.Type) -> Error?)? = nil
    /// TEST SEAM — the store file beside which a delete looks for a store recovery's lists and copies ((dm)). nil in
    /// production → the context's own store (`RecoveryRecordingsList.RecoveryStore.of`).
    var recoveryStoreURLOverride: URL? = nil
    /// TEST SEAM — the file operations that clone a recording beside a set-aside store. Production uses `.live`.
    var recoveryListIO: RecoveryRecordingsList.IO = .live

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Query 1: Previous Workout Context Card

    /// Returns working sets from the most recent finished session before `beforeDayKey`
    /// that contains sets matching `variationKey`, ordered by orderIndex.
    func previousWorkoutSets(variationKey: String, beforeDayKey: String) throws -> [WorkoutSet] {
        let vk = variationKey
        let bdk = beforeDayKey

        // Fetch all working sets matching this variation
        let setDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
        )
        let candidateSets = try context.fetch(setDescriptor)

        // Fetch finished sessions up to and including the given dayKey
        // (current session is "active" so status=="finished" already excludes it)
        let sessionDescriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" && $0.dayKey <= bdk }
        )
        let eligibleSessions = try context.fetch(sessionDescriptor)
        guard !eligibleSessions.isEmpty else { return [] }

        let eligibleSessionIDs = Set(eligibleSessions.map { $0.id })
        let filteredSets = candidateSets.filter { eligibleSessionIDs.contains($0.sessionID) }
        guard !filteredSets.isEmpty else { return [] }

        // Find the session with the highest dayKey that has matching sets — two on one day: the later START wins
        // (`isOlderSession`; the fetch is unsorted, so `max` alone would pick either).
        let sessionIDsWithSets = Set(filteredSets.map { $0.sessionID })
        guard let bestSession = eligibleSessions
            .filter({ sessionIDsWithSets.contains($0.id) })
            .max(by: Self.isOlderSession) else {
            return []
        }

        return filteredSets
            .filter { $0.sessionID == bestSession.id }
            .sorted { $0.orderIndex < $1.orderIndex }
    }

    /// Orders sessions oldest → newest for "the most recent finished session": by `dayKey`, and on the same day by
    /// `startedAt` (the later start wins). Used by `previousWorkoutSets` and `lastWorkingSet`.
    nonisolated static func isOlderSession(_ a: WorkoutSession, _ b: WorkoutSession) -> Bool {
        a.dayKey != b.dayKey ? a.dayKey < b.dayKey : a.startedAt < b.startedAt
    }

    // MARK: - Query 2: Smart Default

    /// Returns (externalLoadKg, reps) for the last working set matching `variationKey`.
    /// Prefers current session; falls back to the most recent finished session.
    /// "Last performed" = highest orderIndex. Returns nil if no history.
    /// The last working set for a variation used for carry-forward (Priority 1: latest in the current
    /// session; Priority 2: latest in the most-recent finished session). Load-mode-AGNOSTIC — the
    /// caller reads whichever of externalLoadKg / stackPosition / bandLabel applies (Build 3d, so
    /// stack/band carry forward too, not just kg). Returns nil when there is no history.
    func lastWorkingSet(variationKey: String, currentSessionID: UUID) throws -> WorkoutSet? {
        let vk = variationKey
        let csid = currentSessionID

        // Priority 1: last working set in the current session.
        let currentSets = try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == csid && $0.variationKey == vk && $0.setKind == "working" }))
        if let lastSet = currentSets.max(by: { $0.orderIndex < $1.orderIndex }) { return lastSet }

        // Priority 2: last working set in the most-recent finished session.
        let allWorking = try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }))
        let finishedSessions = try context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }))
        let finishedSessionIDs = Set(finishedSessions.map { $0.id })
        let historySets = allWorking.filter { finishedSessionIDs.contains($0.sessionID) }
        guard !historySets.isEmpty else { return nil }
        let sessionIDsWithHistory = Set(historySets.map { $0.sessionID })
        guard let bestSession = finishedSessions
            .filter({ sessionIDsWithHistory.contains($0.id) })
            .max(by: Self.isOlderSession) else { return nil }
        return historySets
            .filter { $0.sessionID == bestSession.id }
            .max(by: { $0.orderIndex < $1.orderIndex })
    }

    /// The set the logger's inputs pre-fill from (CLAUDE.md #5, docs/features/logger.md "Load entry"): last time's
    /// matching set — the (N+1)th working set of the last finished session of this variation (`previousWorkoutSets`,
    /// the "Last time" block's source), N being this session's WORKING sets of the key — the set the block
    /// highlights. Past last time's count, or with no history, `lastWorkingSet`. N is a STORE FETCH, never the view's
    /// set query, so a seed right after an exercise change can't read the previous exercise's sets.
    func inputSeedSet(variationKey: String, currentSessionID: UUID, dayKey: String) throws -> WorkoutSet? {
        let last = try previousWorkoutSets(variationKey: variationKey, beforeDayKey: dayKey)
        let vk = variationKey
        let csid = currentSessionID
        let done = try context.fetchCount(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == csid && $0.variationKey == vk && $0.setKind == "working" }))
        if done < last.count { return last[done] }
        return try lastWorkingSet(variationKey: variationKey, currentSessionID: currentSessionID)
    }

    /// kg-only smart default (unchanged API) — delegates to `lastWorkingSet` and returns its kg load.
    /// nil when there is no history OR the last set carries no kg (stack/band): kg callers use this;
    /// stack/band carry-forward reads `lastWorkingSet` directly.
    func smartDefault(variationKey: String, currentSessionID: UUID) throws -> (externalLoadKg: Double, reps: Int)? {
        guard let last = try lastWorkingSet(variationKey: variationKey, currentSessionID: currentSessionID),
              let load = last.externalLoadKg else { return nil }
        return (load, last.reps)
    }

    /// Distinct band labels previously used FOR AN EXERCISE (quick-pick chips, Build 3d) — most-recent
    /// first, de-duplicated CASE-INSENSITIVELY (so "Green"/"green" surface once, keeping the most
    /// recent spelling) but NOT case-normalized on save. Queried from existing sets; no new storage.
    func distinctBandLabels(exerciseID: String) throws -> [String] {
        let eid = exerciseID
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.exerciseID == eid }))
            .sorted { $0.loggedAt > $1.loggedAt }   // most-recent first
        var seen = Set<String>()
        var labels: [String] = []
        for s in sets {
            guard let raw = s.bandLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { continue }
            if seen.insert(raw.lowercased()).inserted { labels.append(raw) }
        }
        return labels
    }

    // MARK: - Query 3: Filtered Logged Sets

    /// Returns all sets (warmup + working, all variations) for `exerciseID` in the given session,
    /// ordered by orderIndex.
    func loggedSets(exerciseID: String, sessionID: UUID) throws -> [WorkoutSet] {
        let eid = exerciseID
        let sid = sessionID
        let descriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.exerciseID == eid && $0.sessionID == sid },
            sortBy: [SortDescriptor(\.orderIndex)]
        )
        return try context.fetch(descriptor)
    }

    // MARK: - Query 4: Progress Chart

    /// Returns working sets from finished sessions matching `variationKey`,
    /// grouped by the session's dayKey and sorted chronologically.
    func progressSets(variationKey: String) throws -> [(dayKey: String, sets: [WorkoutSet])] {
        let vk = variationKey
        let setDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
        )
        let allSets = try context.fetch(setDescriptor)

        let sessionDescriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }
        )
        let finishedSessions = try context.fetch(sessionDescriptor)
        let finishedSessionMap = Dictionary(uniqueKeysWithValues: finishedSessions.map { ($0.id, $0.dayKey) })

        // Pair each working set with its finished-session dayKey. A set whose
        // session isn't finished (active/discarded → absent from the map) is
        // skipped via compactMap — mirrors the nil-drop style used elsewhere
        // (e.g. sessionVolume) and avoids a force-unwrap.
        let setsByDayKey = allSets.compactMap { set -> (dayKey: String, set: WorkoutSet)? in
            guard let dayKey = finishedSessionMap[set.sessionID] else { return nil }
            return (dayKey, set)
        }
        guard !setsByDayKey.isEmpty else { return [] }

        let grouped = Dictionary(grouping: setsByDayKey, by: { $0.dayKey })

        return grouped
            .map { (dayKey, pairs) in
                (dayKey: dayKey, sets: pairs.map { $0.set }.sorted { $0.orderIndex < $1.orderIndex })
            }
            .sorted { $0.dayKey < $1.dayKey }
    }

    // MARK: - Load model helper

    /// The kg of load actually "moved" for one set, accounting for the load model:
    /// - barbell / single-implement external: the entered load.
    /// - dumbbell (equipment == "Dumbbell"): per-hand load × 2 (counts both dumbbells).
    /// - bodyweight: bodyweightKg + signed externalLoadKg (0 = BW, + added, − assisted).
    /// Returns nil when it cannot be computed (bodyweight lift with no bodyweight, or
    /// a loaded set with nil load) — callers must never substitute 0.
    func movedLoadKg(for set: WorkoutSet, bodyweightKg: Double?) -> Double? {
        // stack / band carry NO kilograms (LOCKED v9): they contribute nothing to volume. Excluded
        // centrally here so every kg consumer (sessionVolume, personalRecords, newPRs) inherits it.
        guard set.resolvedLoadMode.isKgBearing else { return nil }
        // "Does this lift add to bodyweight?" is a LOAD-SEMANTICS question → key off loadKind, NOT
        // loadType (equipment) — Build 3e audit. For every real exercise loadKind "externalAdded"
        // ⟺ loadType "bodyweight", so this is a no-op today and only diverges for a future custom
        // exercise whose equipment/loadKind pairing differs. The dumbbell ×2 below stays on equipment.
        let loadKind = ExerciseCatalog.exercise(id: set.exerciseID)?.loadKind
        if loadKind == "externalAdded" {
            guard let bw = bodyweightKg else { return nil }
            return bw + (set.externalLoadKg ?? 0)
        }
        guard let load = set.externalLoadKg else { return nil }
        let isDumbbell = set.attributes["equipment"] == "Dumbbell"
        return isDumbbell ? load * 2 : load
    }

    // MARK: - Session volume

    /// Total working-set volume for a session: Σ (movedLoad × reps).
    /// `usedRepsOnlyFallback` is true if any working set could not be weighted
    /// (bodyweight lift with no `bodyweightKg`) — those sets are excluded from
    /// `volumeKg` rather than counted against 0.
    /// `excludedNonKgSetCount` is how many working sets were `.stack`/`.band` (v9) — NON-kg by
    /// design, so they contribute nothing to `volumeKg`. A caller must NOT present `volumeKg` as a
    /// complete total when this is > 0 (the UI wording is a later build); the signal exists now so a
    /// mixed kg+stack/band session never reports a silently-incomplete volume. Distinct from
    /// `usedRepsOnlyFallback` (a kg-bearing set that merely lacked a bodyweight to weight it).
    func sessionVolume(sessionID: UUID) throws
        -> (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int) {
        let sid = sessionID
        let session = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == sid })
        ).first
        let bodyweight = session?.bodyweightKg

        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.sessionID == sid && $0.setKind == "working" }
            )
        )

        var volume = 0.0
        var fallback = false
        var excludedNonKg = 0
        for set in sets {
            if !set.resolvedLoadMode.isKgBearing {
                excludedNonKg += 1                       // stack/band: non-kg, not a fallback
            } else if let moved = movedLoadKg(for: set, bodyweightKg: bodyweight) {
                volume += moved * Double(set.reps)
            } else {
                fallback = true                          // kg-bearing but unweightable (no bodyweight)
            }
        }
        return (volume, fallback, excludedNonKg)
    }

    /// How many WORKING sets in `sets` are STACK/BAND — NON-kg by design, omitted from the kg volume total.
    /// IDENTICAL in DEFINITION to `sessionVolume`'s `excludedNonKgSetCount` (the `!resolvedLoadMode.isKgBearing`
    /// rule), just scoped PER-EXERCISE (the caller passes ONE exercise's sets, any kinds — this filters to
    /// working). ONE source of truth for "excluded (stack/band)"; feeds `SetFormatting.excludedVolumeNote`.
    /// Deliberately does NOT count the reps-only fallback (a kg-bearing bodyweight set with no `bodyweightKg`) —
    /// that is not a stack/band exclusion and stays handled by the volume label's "—" fallback alone.
    func excludedWorkingSetCount(_ sets: [WorkoutSet]) -> Int {
        sets.filter { $0.setKind == "working" && !$0.resolvedLoadMode.isKgBearing }.count
    }

    // MARK: - e1RM (loaded lifts only)

    /// Epley estimated 1RM `weight × (1 + reps/30)`. Loaded lifts only — returns nil
    /// for bodyweight lifts (pull-up/dip) and for non-positive load/reps. Dumbbell uses
    /// per-hand weight (D7), never doubled.
    func e1RM(for set: WorkoutSet) -> Double? {
        // Never for stack/band (no kilograms). Also nil for bodyweight lifts and non-positive load.
        // "Is this a bodyweight lift?" keys off loadKind, NOT loadType (Build 3e audit); `!= externalAdded`
        // mirrors the old `!= "bodyweight"` exactly for every kg-bearing set (nil catalog → proceeds, as before).
        guard set.resolvedLoadMode.isKgBearing else { return nil }
        guard ExerciseCatalog.exercise(id: set.exerciseID)?.loadKind != "externalAdded" else { return nil }
        guard let w = set.externalLoadKg, w > 0, set.reps > 0 else { return nil }
        return w * (1 + Double(set.reps) / 30.0)
    }

    // MARK: - Heaviest magnitude (mode-aware, for the "heaviest" PR)

    /// The comparable "heaviest" magnitude for one set, aware of its load mode (v9):
    /// - `.stack` → the ordinal `stackPosition` as a Double (ordered WITHIN the exercise only —
    ///   safe because "heaviest" is always computed per `variationKey`, i.e. one exercise+variation).
    /// - `.band`  → nil: band labels have NO inherent order, so there is no meaningful "heaviest".
    /// - kg-bearing modes → `externalLoadKg` (unchanged pre-v9 behaviour).
    /// NEVER compare across exercises (a stackPosition and a kg are different units) — the
    /// per-variation scoping of every PR query already guarantees that.
    func heaviestMagnitude(for set: WorkoutSet) -> Double? {
        switch set.resolvedLoadMode {
        case .stack: return set.stackPosition.map(Double.init)
        case .band:  return nil
        case .external, .bodyweight, .added, .assisted: return set.externalLoadKg
        }
    }

    /// Best (max) e1RM across finished-session working sets matching `variationKey`.
    func bestE1RM(variationKey: String) throws -> Double? {
        try finishedWorkingSets(variationKey: variationKey)
            .compactMap { e1RM(for: $0) }
            .max()
    }

    // MARK: - Personal records

    /// PR summary for a variation, computed over finished-session working sets.
    /// Pass `excludingSetID` to compute the records that existed *before* a given set
    /// (used by `newPRs`).
    func personalRecords(variationKey: String, excludingSetID: UUID? = nil) throws -> PRSummary {
        let map = try finishedSessionsMap()
        var sets = try finishedWorkingSets(variationKey: variationKey)
        if let exclude = excludingSetID {
            sets = sets.filter { $0.id != exclude }
        }

        var bestE1RM: PRRecord?
        var heaviest: PRRecord?
        var bestVolume: PRRecord?
        var mostReps: PRRecord?

        for set in sets {
            let dayKey = map[set.sessionID]?.dayKey ?? ""
            let bw = map[set.sessionID]?.bodyweightKg

            if let e = e1RM(for: set), e > (bestE1RM?.value ?? -.infinity) {
                bestE1RM = PRRecord(value: e, set: set, dayKey: dayKey)
            }
            if let mag = heaviestMagnitude(for: set), mag > (heaviest?.value ?? -.infinity) {
                heaviest = PRRecord(value: mag, set: set, dayKey: dayKey)
            }
            if let moved = movedLoadKg(for: set, bodyweightKg: bw) {
                let vol = moved * Double(set.reps)
                if vol > (bestVolume?.value ?? -.infinity) {
                    bestVolume = PRRecord(value: vol, set: set, dayKey: dayKey)
                }
            }
            if Double(set.reps) > (mostReps?.value ?? -.infinity) {
                mostReps = PRRecord(value: Double(set.reps), set: set, dayKey: dayKey)
            }
        }

        return PRSummary(bestE1RM: bestE1RM, heaviest: heaviest, bestVolume: bestVolume, mostReps: mostReps)
    }

    /// Which PR categories `set` newly establishes. Prior performances to beat are the
    /// finished-session working sets for this variation PLUS earlier working sets within
    /// `set`'s own (possibly active) session, so a PR registers live during the workout.
    /// The set is never compared against itself; detection is strictly-greater, so an
    /// equal-value set does not re-trigger. A first-ever loaded set returns all four kinds.
    func newPRs(for set: WorkoutSet) throws -> Set<PRKind> {
        let vk = set.variationKey
        let allMatching = try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
            )
        )
        let finishedMap = try finishedSessionsMap()
        let finishedIDs = Set(finishedMap.keys)
        let ownSessionID = set.sessionID
        let ownOrderIndex = set.orderIndex
        let setID = set.id
        let ownBodyweight = sessionBodyweight(ownSessionID)

        // Prior sets: finished history, or strictly-earlier sets in the same session.
        let prior = allMatching.filter { candidate in
            guard candidate.id != setID else { return false }
            if finishedIDs.contains(candidate.sessionID) { return true }
            return candidate.sessionID == ownSessionID && candidate.orderIndex < ownOrderIndex
        }

        func bodyweight(for sessionID: UUID) -> Double? {
            finishedMap[sessionID]?.bodyweightKg ?? (sessionID == ownSessionID ? ownBodyweight : nil)
        }

        let priorBestE1RM = prior.compactMap { e1RM(for: $0) }.max()
        let priorHeaviest = prior.compactMap { heaviestMagnitude(for: $0) }.max()
        let priorBestVolume = prior.compactMap { candidate -> Double? in
            movedLoadKg(for: candidate, bodyweightKg: bodyweight(for: candidate.sessionID))
                .map { $0 * Double(candidate.reps) }
        }.max()
        let priorMostReps = prior.map { $0.reps }.max()

        var result: Set<PRKind> = []
        if let e = e1RM(for: set), e > (priorBestE1RM ?? -.infinity) {
            result.insert(.e1RM)
        }
        if let mag = heaviestMagnitude(for: set), mag > (priorHeaviest ?? -.infinity) {
            result.insert(.heaviest)
        }
        if let moved = movedLoadKg(for: set, bodyweightKg: ownBodyweight) {
            let vol = moved * Double(set.reps)
            if vol > (priorBestVolume ?? -.infinity) { result.insert(.volume) }
        }
        if set.reps > (priorMostReps ?? Int.min) {
            result.insert(.reps)
        }
        return result
    }

    // MARK: - Progress metric series

    /// Per-day metric values across finished sessions matching `variationKey`, sorted
    /// chronologically. `range` filters by `loggedAt`. e1RM yields an empty series for
    /// bodyweight variations — callers use `.addedLoad` / `.topReps` instead.
    func progressSeries(
        variationKey: String,
        metric: ProgressMetric,
        range: DateInterval? = nil
    ) throws -> [(dayKey: String, value: Double)] {
        let map = try finishedSessionsMap()
        var sets = try finishedWorkingSets(variationKey: variationKey)
        if let range = range {
            sets = sets.filter { range.contains($0.loggedAt) }
        }
        guard !sets.isEmpty else { return [] }

        let grouped = Dictionary(grouping: sets) { map[$0.sessionID]?.dayKey ?? "" }

        var series: [(dayKey: String, value: Double)] = []
        for (dayKey, daySets) in grouped {
            let bw = daySets.first.flatMap { map[$0.sessionID]?.bodyweightKg }
            let value: Double?
            switch metric {
            case .e1RM:
                value = daySets.compactMap { e1RM(for: $0) }.max()
            case .topSet, .addedLoad:
                value = daySets.compactMap { $0.externalLoadKg }.max()
            case .topReps:
                value = daySets.map { Double($0.reps) }.max()
            case .volume:
                let vols = daySets.compactMap { set -> Double? in
                    movedLoadKg(for: set, bodyweightKg: bw).map { $0 * Double(set.reps) }
                }
                value = vols.isEmpty ? nil : vols.reduce(0, +)
            }
            if let value = value {
                series.append((dayKey: dayKey, value: value))
            }
        }
        return series.sorted { $0.dayKey < $1.dayKey }
    }

    // MARK: - Progress: window delta, range summary, headline

    /// Change in a metric over a window: last-in-window value − first-in-window value
    /// (chronological), for one `variationKey`. Returns nil when the window has fewer
    /// than 2 data points — callers show no delta chip. The delta reflects the passed
    /// `range` (in-window), not all-time, so it changes as the range changes.
    func windowDelta(
        variationKey: String,
        metric: ProgressMetric,
        range: DateInterval? = nil
    ) throws -> Double? {
        let series = try progressSeries(variationKey: variationKey, metric: metric, range: range)
        guard series.count >= 2, let first = series.first, let last = series.last else { return nil }
        return last.value - first.value
    }

    /// The most recent day's value for a metric within the window (the "current"
    /// headline number). nil when the window has no qualifying data.
    func currentValue(
        variationKey: String,
        metric: ProgressMetric,
        range: DateInterval? = nil
    ) throws -> Double? {
        try progressSeries(variationKey: variationKey, metric: metric, range: range).last?.value
    }

    /// The heaviest added-load working set for `variationKey` within the window — the
    /// source of a bodyweight lift's headline (e.g. "+45 × 6"). Ties broken by most
    /// recent. nil when there are no qualifying sets.
    func topAddedLoadSet(variationKey: String, range: DateInterval? = nil) throws -> WorkoutSet? {
        var sets = try finishedWorkingSets(variationKey: variationKey)
        if let range = range { sets = sets.filter { range.contains($0.loggedAt) } }
        return sets
            .filter { $0.externalLoadKg != nil }
            .max { a, b in
                let (la, lb) = (a.externalLoadKg ?? 0, b.externalLoadKg ?? 0)
                return la == lb ? a.loggedAt < b.loggedAt : la < lb
            }
    }

    /// Total working-set volume across all variations within the window: Σ movedLoad×reps.
    /// `usedRepsOnlyFallback` true if any set couldn't be weighted (bodyweight lift with
    /// no session bodyweight) — excluded, never counted against 0.
    /// `excludedNonKgSetCount` (2026-10-10) is how many of the window's working sets are stack/band — the SAME
    /// `!resolvedLoadMode.isKgBearing` rule as `sessionVolume`, counted in the same pass that sums the total, so the
    /// Progress strip's "N sets not counted (stack/band)" note can never disagree with its Volume figure. Adding it
    /// changes neither `volumeKg` nor `usedRepsOnlyFallback` (a stack/band set still sets the fallback here, as before).
    func totalVolume(range: DateInterval? = nil) throws
        -> (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int) {
        let map = try finishedSessionsMap()
        let finishedIDs = Set(map.keys)
        var sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        ).filter { finishedIDs.contains($0.sessionID) }
        if let range = range { sets = sets.filter { range.contains($0.loggedAt) } }

        var volume = 0.0
        var fallback = false
        var excludedNonKg = 0
        for set in sets {
            if !set.resolvedLoadMode.isKgBearing { excludedNonKg += 1 }   // stack/band: counted for the note
            if let moved = movedLoadKg(for: set, bodyweightKg: map[set.sessionID]?.bodyweightKg) {
                volume += moved * Double(set.reps)
            } else {
                fallback = true
            }
        }
        return (volume, fallback, excludedNonKg)
    }

    // MARK: - Training load rows (docs/metrics.md "Training load", LOCKED 2026-10-25)

    /// Every set — warm-ups included, flagged — of every FINISHED session that started at or after `since`, as
    /// `LoadSetRow`s for `TrainingLoadLogic`, keyed by the workout's day: its stored day, as the first moment of that
    /// day in `calendar`, or for an unreadable one `calendar.startOfDay` of the start — never the set's own time.
    /// Its kg is `movedLoadKg` (the locked volume rules: the dumbbell ×2, bodyweight + added, nil for stack/band and
    /// an unweightable set), its kg-bearing flag `resolvedLoadMode.isKgBearing`. A missing RIR stays nil. No e1RM.
    func loadSetRows(since: Date, calendar: Calendar) throws -> [LoadSetRow] {
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        ).filter { $0.startedAt >= since }
        guard !sessions.isEmpty else { return [] }
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return try context.fetch(FetchDescriptor<WorkoutSet>()).compactMap { set in
            guard let session = byID[set.sessionID] else { return nil }
            return LoadSetRow(
                sessionID: session.id,
                day: WorkoutDay.startOfDay(of: session, in: calendar),
                isWorking: set.setKind == "working",
                movedKg: movedLoadKg(for: set, bodyweightKg: session.bodyweightKg),
                reps: set.reps,
                rir: set.rir,
                isKgBearing: set.resolvedLoadMode.isKgBearing
            )
        }
    }

    /// Count of finished sessions whose `startedAt` falls within the window.
    func finishedSessionCount(range: DateInterval? = nil) throws -> Int {
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        guard let range = range else { return sessions.count }
        return sessions.filter { range.contains($0.startedAt) }.count
    }

    /// Number of PR events achieved within the window, across all variations. A set is a
    /// PR when it strictly beats the running best of its category (computed over ALL prior
    /// history, so records are relative to everything before, not just the window); it is
    /// counted only when its `loggedAt` falls inside `range`. e1RM is skipped for
    /// bodyweight lifts. A first-ever set in a category counts (it beats -infinity).
    /// "Heaviest" uses the same mode-aware `heaviestMagnitude(for:)` as `personalRecords` and `newPRs`
    /// (docs/metrics.md, per load mode): a stack set by its `stackPosition`, within its variation; a band
    /// set never.
    func newPRCount(range: DateInterval? = nil) throws -> Int {
        let map = try finishedSessionsMap()
        let finishedIDs = Set(map.keys)
        let finishedSets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        ).filter { finishedIDs.contains($0.sessionID) }

        let byVariation = Dictionary(grouping: finishedSets) { $0.variationKey }
        var count = 0
        for (_, sets) in byVariation {
            let ordered = sets.sorted {
                $0.loggedAt == $1.loggedAt ? $0.orderIndex < $1.orderIndex : $0.loggedAt < $1.loggedAt
            }
            var bestE1RM = -Double.infinity
            var bestHeaviest = -Double.infinity
            var bestVolume = -Double.infinity
            var bestReps = Int.min
            for set in ordered {
                let inWindow = range?.contains(set.loggedAt) ?? true
                let bw = map[set.sessionID]?.bodyweightKg
                if let e = e1RM(for: set), e > bestE1RM { if inWindow { count += 1 }; bestE1RM = e }
                if let mag = heaviestMagnitude(for: set), mag > bestHeaviest { if inWindow { count += 1 }; bestHeaviest = mag }
                if let moved = movedLoadKg(for: set, bodyweightKg: bw) {
                    let vol = moved * Double(set.reps)
                    if vol > bestVolume { if inWindow { count += 1 }; bestVolume = vol }
                }
                if set.reps > bestReps { if inWindow { count += 1 }; bestReps = set.reps }
            }
        }
        return count
    }

    // MARK: - Analytics: rest time (per-exercise average)

    /// Average rest between CONSECUTIVE WORKING sets of the SAME exercise within the
    /// SAME finished session. Rest = `loggedAt(next) − loggedAt(previous)`.
    ///
    /// Rules (all LOCKED — see docs/features/analytics.md):
    /// - Working sets only: filter to `setKind == "working"` FIRST, so warmups are
    ///   removed before gaps are taken and thus never break a chain.
    /// - Clamp: a gap counts only if `15s ≤ gap ≤ 480s` (8 min). Out-of-range gaps are
    ///   silently dropped (v1 — no UI indication).
    /// - Never across sessions: gaps are computed strictly within one (session, exercise).
    /// - Finished sessions only (`status == "finished"`); abandoned/active excluded.
    /// - `range` scopes by each set's own `loggedAt` (consistent with progressSeries).
    ///
    /// Returns one entry per exercise that was a REST CANDIDATE in range (had ≥2 working
    /// sets in at least one finished session, so a gap was computable), ordered by catalog
    /// sortOrder. `sampleCount` is the number of valid clamped gaps (may be 0 when every
    /// gap fell outside the clamp) — the UI shows the average only when `sampleCount ≥ 1`
    /// and a "not enough data" low-data state otherwise. An exercise never trained with ≥2
    /// sets in a session does not appear at all (it genuinely cannot have rest).
    func averageRestByExercise(range: DateInterval? = nil) throws -> [ExerciseRestAverage] {
        let finishedIDs = Set(try finishedSessionsMap().keys)
        var sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        ).filter { finishedIDs.contains($0.sessionID) }
        if let range = range { sets = sets.filter { range.contains($0.loggedAt) } }

        struct GroupKey: Hashable { let session: UUID; let exercise: String }
        let grouped = Dictionary(grouping: sets) { GroupKey(session: $0.sessionID, exercise: $0.exerciseID) }

        var gapsByExercise: [String: [Double]] = [:]
        var candidates: Set<String> = []   // exercises with ≥2 working sets in some session
        for (key, groupSets) in grouped {
            let ordered = groupSets.sorted {
                $0.loggedAt == $1.loggedAt ? $0.orderIndex < $1.orderIndex : $0.loggedAt < $1.loggedAt
            }
            guard ordered.count >= 2 else { continue }
            candidates.insert(key.exercise)
            for i in 1..<ordered.count {
                let gap = ordered[i].loggedAt.timeIntervalSince(ordered[i - 1].loggedAt)
                if gap >= 15, gap <= 480 {
                    gapsByExercise[key.exercise, default: []].append(gap)
                }
            }
        }

        return candidates
            .map { exerciseID -> ExerciseRestAverage in
                let gaps = gapsByExercise[exerciseID] ?? []
                return ExerciseRestAverage(
                    exerciseID: exerciseID,
                    averageSeconds: gaps.isEmpty ? 0 : gaps.reduce(0, +) / Double(gaps.count),
                    sampleCount: gaps.count
                )
            }
            .sorted {
                let a = ExerciseCatalog.exercise(id: $0.exerciseID)?.sortOrder ?? Int.max
                let b = ExerciseCatalog.exercise(id: $1.exerciseID)?.sortOrder ?? Int.max
                return a == b ? $0.exerciseID < $1.exerciseID : a < b
            }
    }

    // MARK: - Analytics: workout duration & density (per finished session)

    /// Finished sessions for the per-session analytics charts: `status == "finished"`
    /// AND `finishedAt != nil`, with `startedAt` in `range`. Active/abandoned and any
    /// session missing a finish time are excluded.
    private func finishedSessionsForAnalytics(range: DateInterval?) throws -> [WorkoutSession] {
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        return sessions.filter { $0.finishedAt != nil && (range?.contains($0.startedAt) ?? true) }
    }

    /// Wall-clock duration (minutes) per finished session, plotted at `startedAt`.
    /// Duration = `finishedAt − startedAt` — INTENTIONALLY includes rest/idle time
    /// (not "active time"). One point per finished session, chronological.
    func sessionDurationSeries(range: DateInterval? = nil) throws -> [SessionMetricPoint] {
        try finishedSessionsForAnalytics(range: range)
            .compactMap { session -> SessionMetricPoint? in
                guard let end = session.finishedAt else { return nil }
                let minutes = end.timeIntervalSince(session.startedAt) / 60.0
                return SessionMetricPoint(id: session.id, date: session.startedAt, value: minutes)
            }
            .sorted { $0.date < $1.date }
    }

    /// Session density = total working-set volume (kg) ÷ duration-in-minutes → kg/min,
    /// per finished session at `startedAt`. Volume comes from the EXISTING `sessionVolume`
    /// (incl. its bodyweight-nil → reps-only fallback); a session that falls back is
    /// intentionally slightly UNDERSTATED, not zeroed — consistent with volume everywhere
    /// (see docs/features/analytics.md). GUARD: sessions shorter than 60s are excluded
    /// (avoid divide-by-tiny); a session with 0 computed volume is also skipped (never
    /// plot 0). Such sessions may still appear on the duration chart.
    func sessionDensitySeries(range: DateInterval? = nil) throws -> [SessionMetricPoint] {
        var out: [SessionMetricPoint] = []
        for session in try finishedSessionsForAnalytics(range: range) {
            guard let end = session.finishedAt else { continue }
            let seconds = end.timeIntervalSince(session.startedAt)
            guard seconds >= 60 else { continue }               // 60s floor
            let volumeKg = try sessionVolume(sessionID: session.id).volumeKg
            guard volumeKg > 0 else { continue }                // never plot 0
            out.append(SessionMetricPoint(
                id: session.id, date: session.startedAt, value: volumeKg / (seconds / 60.0)
            ))
        }
        return out.sorted { $0.date < $1.date }
    }

    // MARK: - Analytics: RIR trend (session-average over time)

    /// Session-average RIR per finished session, plotted at `startedAt`. Average is
    /// over WORKING sets that have a NON-NIL `rir` only — sets with `nil` rir are
    /// excluded entirely (nil = "not logged" ≠ 0 = "max effort"; never conflate them).
    /// A logged `rir == 0` IS included. A finished session with no rir on any working
    /// set produces NO point (gap). `range` filters by `startedAt`.
    func sessionAverageRIRSeries(range: DateInterval? = nil) throws -> [SessionMetricPoint] {
        let finished = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        ).filter { range?.contains($0.startedAt) ?? true }
        guard !finished.isEmpty else { return [] }

        let startByID = Dictionary(uniqueKeysWithValues: finished.map { ($0.id, $0.startedAt) })
        let finishedIDs = Set(startByID.keys)

        let workingSets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        ).filter { finishedIDs.contains($0.sessionID) }

        var rirsBySession: [UUID: [Int]] = [:]
        for set in workingSets {
            guard let rir = set.rir else { continue }   // nil excluded; rir == 0 kept
            rirsBySession[set.sessionID, default: []].append(rir)
        }

        return rirsBySession
            .compactMap { sessionID, rirs -> SessionMetricPoint? in
                guard !rirs.isEmpty, let start = startByID[sessionID] else { return nil }
                let avg = Double(rirs.reduce(0, +)) / Double(rirs.count)
                return SessionMetricPoint(id: sessionID, date: start, value: avg)
            }
            .sorted { $0.date < $1.date }
    }

    // MARK: - Analytics: note ↔ performance (simple pairing)

    /// Finished sessions with a non-empty note, newest first by `startedAt`, each with its stored day (`dayKey`,
    /// unchanged) and its TOTAL working-set volume via the EXISTING `sessionVolume` (incl. the bodyweight-nil →
    /// reps-only fallback; never computed against 0). A plain pairing — no sentiment, no keyword tagging, no computer
    /// judgment (LLM note analysis is the agent layer's). `range` filters by `startedAt`.
    func notedSessionsWithVolume(range: DateInterval? = nil) throws -> [NotedSession] {
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        ).filter { range?.contains($0.startedAt) ?? true }

        var out: [NotedSession] = []
        for session in sessions {
            let note = session.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !note.isEmpty else { continue }   // nil or empty/whitespace → excluded
            let vol = try sessionVolume(sessionID: session.id)
            out.append(NotedSession(
                id: session.id, date: session.startedAt, dayKey: session.dayKey, note: note,
                volumeKg: vol.volumeKg, usedRepsOnlyFallback: vol.usedRepsOnlyFallback,
                excludedNonKgSetCount: vol.excludedNonKgSetCount
            ))
        }
        return out.sorted { $0.date > $1.date }   // most recent first
    }

    // MARK: - History: month scoping

    /// Finished sessions whose local `dayKey` falls in the given year/month,
    /// newest first. Powers the History calendar + eyebrow count for a viewed month.
    /// dayKey is stored as local "yyyy-MM-dd", so a string prefix is timezone-safe.
    func finishedSessions(year: Int, month: Int) throws -> [WorkoutSession] {
        let prefix = String(format: "%04d-%02d", year, month)
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        return sessions
            .filter { $0.dayKey.hasPrefix(prefix) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// Day-of-month numbers with at least one finished session in the given month
    /// (for the calendar's "trained" dots).
    func trainedDays(year: Int, month: Int) throws -> Set<Int> {
        Set(try finishedSessions(year: year, month: month).compactMap { Int($0.dayKey.suffix(2)) })
    }

    // MARK: - Home: streak, current week, stale active session

    /// Consecutive-day training streak over FINISHED sessions. Anchors on today if a
    /// session exists today, otherwise on yesterday (so a not-yet-trained today doesn't
    /// break a run), then walks back through finished `dayKey`s. `now` is injectable for
    /// testing. Ported verbatim from TodayView.
    func currentStreak(now: Date = Date()) throws -> Int {
        let finished = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        let dayKeys = Set(finished.map { $0.dayKey })
        var streak = 0
        var date = now
        let todayKey = DateFormatter.localDayKey(from: date)

        if !dayKeys.contains(todayKey) {
            guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: date) else {
                return 0
            }
            date = yesterday
        }

        while true {
            let key = DateFormatter.localDayKey(from: date)
            if dayKeys.contains(key) {
                streak += 1
                guard let prev = Calendar.current.date(byAdding: .day, value: -1, to: date) else { break }
                date = prev
            } else {
                break
            }
        }
        return streak
    }

    /// dayKeys within the current week (per the calendar's first weekday) that have a
    /// finished session — drives Home's week dots. Week-scoped mirror of `trainedDays`.
    func trainedDaysThisWeek(now: Date = Date()) throws -> Set<String> {
        let cal = Calendar.current
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) else {
            return []
        }
        let weekDayKeys = Set((0..<7).compactMap { offset -> String? in
            cal.date(byAdding: .day, value: offset, to: weekStart).map { DateFormatter.localDayKey(from: $0) }
        })
        let finished = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        return weekDayKeys.intersection(Set(finished.map { $0.dayKey }))
    }

    /// Total working-set count (warmups excluded) across the FINISHED sessions whose workout's day (`WorkoutDay`: the
    /// stored day, or for an unreadable one the moment's day in the calendar's zone) is in the phone's week
    /// (`WorkoutDay.weekPlace`) — never scoped by `startedAt`; matches Home's week-workout count.
    func workingSetsThisWeek(now: Date = Date(), calendar: Calendar = .current) throws -> Int {
        let finished = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        let weekSessionIDs = Set(finished.filter {
            WorkoutDay($0, timeZone: calendar.timeZone).weekPlace(now: now, calendar: calendar) == .thisWeek
        }.map { $0.id })
        guard !weekSessionIDs.isEmpty else { return 0 }
        let workingSets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        )
        return workingSets.filter { weekSessionIDs.contains($0.sessionID) }.count
    }

    /// Single source of truth for the stale-session threshold.
    /// `NotificationService` references this directly — change here to change both.
    static let staleActiveSessionThreshold: TimeInterval = 2 * 60 * 60

    /// Whether an active session has gone stale — 2h+ since its last interaction.
    /// Uses `lastInteractionAt` (bumped on each logSet), NOT `startedAt`.
    func isSessionStale(_ session: WorkoutSession, now: Date = Date()) -> Bool {
        now.timeIntervalSince(session.lastInteractionAt) >= Self.staleActiveSessionThreshold
    }

    // MARK: - History: per-session derivations

    /// Count of working sets in a session (warmups excluded). Centralized so views
    /// don't re-derive it inline.
    func workingSetCount(sessionID: UUID) throws -> Int {
        let sid = sessionID
        return try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.sessionID == sid && $0.setKind == "working" }
            )
        ).count
    }

    /// Whole-minute duration of a finished session (finishedAt − startedAt); nil while
    /// unfinished. Centralized so views don't re-derive it inline.
    func durationMinutes(for session: WorkoutSession) -> Int? {
        guard let end = session.finishedAt else { return nil }
        return Int(end.timeIntervalSince(session.startedAt)) / 60
    }

    /// ALL of a session's sets in display order (ascending `orderIndex`), ALL kinds (working + warmup).
    /// The single named home for the "whole session, ordered" fetch that was previously duplicated inline
    /// (get_session_detail, the ambient active-session block, `exerciseNames`); the Phase 5.3c copy-ledger
    /// reads the SOURCE session through this to build faithful per-set targets. WorkoutSet is ground truth,
    /// so callers get variationKey / setKind / rir / load / reps at full fidelity — no model extraction.
    func orderedSets(forSessionID sessionID: UUID) throws -> [WorkoutSet] {
        let sid = sessionID
        return try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.sessionID == sid },
                sortBy: [SortDescriptor(\.orderIndex)]))
    }

    /// A session's exercises as its title names them, from ALL its sets (working + warm-up), ordered by first
    /// appearance (lowest orderIndex): each name followed by the variation parts all its sets share
    /// (`VariationFormatting.sessionExerciseEntries`, HI7) — "Pull-up", "Bench Press · Dumbbell". Drives the derived
    /// exercise line ("Pull-up, Bench Press · Dumbbell").
    func exerciseNames(sessionID: UUID) throws -> [String] {
        VariationFormatting.sessionExerciseEntries(try orderedSets(forSessionID: sessionID)).map(\.label)
    }

    /// Number of distinct exercises trained in a session.
    func distinctLiftCount(sessionID: UUID) throws -> Int {
        let sid = sessionID
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid })
        )
        return Set(sets.map { $0.exerciseID }).count
    }

    // MARK: - History: per-variation-in-a-session derivations

    /// Best (max) e1RM among a single session's working sets for `variationKey`.
    /// nil for bodyweight variations (e1RM not applicable) or when none qualify —
    /// so the session-detail card omits e1RM for pull-up/dip automatically.
    func bestE1RM(variationKey: String, sessionID: UUID) throws -> Double? {
        let vk = variationKey
        let sid = sessionID
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.variationKey == vk && $0.sessionID == sid && $0.setKind == "working" }
            )
        )
        return sets.compactMap { e1RM(for: $0) }.max()
    }

    /// Working-set volume for one variation within a session: Σ (movedLoad × reps).
    /// Reads the session's own `bodyweightKg` (historically correct). `usedRepsOnlyFallback`
    /// is true if any qualifying set could not be weighted (bodyweight lift with no
    /// session bodyweight) — those sets are excluded rather than counted against 0.
    func variationVolume(variationKey: String, sessionID: UUID) throws -> (volumeKg: Double, usedRepsOnlyFallback: Bool) {
        let vk = variationKey
        let sid = sessionID
        let bodyweight = sessionBodyweight(sid)
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.variationKey == vk && $0.sessionID == sid && $0.setKind == "working" }
            )
        )
        var volume = 0.0
        var fallback = false
        for set in sets {
            if let moved = movedLoadKg(for: set, bodyweightKg: bodyweight) {
                volume += moved * Double(set.reps)
            } else {
                fallback = true
            }
        }
        return (volume, fallback)
    }

    // MARK: - Delete operations

    /// Number of sets (ALL kinds — working + warmup) logged in a session. The count `summaryForFinish` shows and
    /// the finish/discard surfaces gate on. `0` = an EMPTY workout.
    func loggedSetCount(forSessionID sid: UUID) -> Int {
        (try? context.fetchCount(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid }))) ?? 0
    }

    /// The SHARED empty-workout signal for the SOFT empty-finish rule — true when a session has ZERO logged sets.
    /// One helper for all three finish surfaces (agent `finish_session`, Today "Finish", the finish sheet "Save")
    /// so the empty check never diverges. See docs/decisions.md 2026-09-16 (empty-finish rule).
    func isSessionEmpty(_ session: WorkoutSession) -> Bool { loggedSetCount(forSessionID: session.id) == 0 }

    /// Deletes all sets, all notes, and the session itself — no cascade, explicit cleanup — in ONE
    /// all-or-nothing save (`commitDeletion`). Only once that save has succeeded are the recordings
    /// removed: each note's, and the session's own (keyed by session id, so a session recording is
    /// removed even when its `audioPath` was never saved). A failure leaves every row and every file.
    func deleteSession(_ session: WorkoutSession) throws {
        let sid = session.id
        var recordingOwners: [UUID] = []
        var plan = try commitDeletion(recordingOwners: { recordingOwners }) {
            try deletionFetch(FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.sessionID == sid }
            )).forEach { context.delete($0) }
            try deletionFetch(FetchDescriptor<ExerciseNote>(
                predicate: #Predicate { $0.sessionID == sid }
            )).forEach { recordingOwners.append($0.id); context.delete($0) }
            recordingOwners.append(sid)
            context.delete(session)
        }
        removeRecordings(ownedBy: recordingOwners, plan: &plan)
    }

    /// Deletes sets and the note for one variation in `session`.
    /// If no sets remain afterwards, also deletes the session (+ any orphan notes)
    /// and returns true — callers should dismiss their view when true is returned.
    /// The variation AND, on that cascade, the whole session go in ONE all-or-nothing save
    /// (`commitDeletion`); the recordings are removed only after it. A failure leaves every row and file.
    @discardableResult
    func deleteVariation(variationKey vk: String, from session: WorkoutSession) throws -> Bool {
        let sid = session.id
        var recordingOwners: [UUID] = []
        var sessionDeleted = false
        var plan = try commitDeletion(recordingOwners: { recordingOwners }) {
            // The session's rows are read once, BEFORE anything is marked deleted, so "no sets remain"
            // is decided from the rows themselves, never from how a fetch treats pending deletes.
            let sets = try deletionFetch(FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.sessionID == sid }
            ))
            let notes = try deletionFetch(FetchDescriptor<ExerciseNote>(
                predicate: #Predicate { $0.sessionID == sid }
            ))
            sets.filter { $0.variationKey == vk }.forEach { context.delete($0) }
            sessionDeleted = sets.allSatisfy { $0.variationKey == vk }
            // The variation's notes; on the last-variation cascade, every note of the session (orphans too).
            for note in notes where sessionDeleted || note.variationKey == vk {
                recordingOwners.append(note.id)
                context.delete(note)
            }
            if sessionDeleted {
                recordingOwners.append(sid)   // the session-level voice note (parity with deleteSession)
                context.delete(session)
            }
        }
        removeRecordings(ownedBy: recordingOwners, plan: &plan)
        return sessionDeleted
    }

    /// A delete's rows, committed by ONE save — ALL OR NOTHING (docs/features/history.md, "Deleting").
    /// `markDeleted` marks every row; then the one save. On ANY throw — a fetch inside `markDeleted`, or
    /// the save — `context.rollback()` drops every pending delete before rethrowing, so the main
    /// context's autosave has nothing left to commit after the caller has shown its failure message.
    /// (This also discards any other unsaved edit in the context — accepted, operator decision
    /// 2026-10-17: FitLog saves almost everything immediately.) No recording file is deleted or moved before the
    /// save — but (operator decisions 2026-10-19, VN6) before it, each of `recordingOwners`' recordings that the
    /// set-aside store may own is CLONED beside it (`RecoveryRecordingsList.cloneBeforeDestroying`): one a recovery's
    /// list names with no copy yet, or any recording while a set-aside store has no usable list. If a clone can't be
    /// made, the delete fails like any other throw — rolled back, nothing deleted, the user told. A clone kept after a
    /// failed save needs no undo: it is the copy that recovery should have made. Returns the plan, read once, for
    /// `removeRecordings`.
    private func commitDeletion(recordingOwners: () -> [UUID],
                                _ markDeleted: () throws -> Void) throws -> RecoveryRecordingsList.ClonePlan {
        do {
            try markDeleted()
            let plan = try RecoveryRecordingsList.cloneBeforeDestroying(
                recordingOwners().map { VoiceNoteStore.filename(for: $0) }, in: recordingsDirectory(),
                store: recoveryStore(), io: recoveryListIO)
            if let fault = deleteSaveFault?() { throw fault }
            try context.save()
            return plan
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Where a store recovery's lists and copies sit for this context's store ((dm)): an in-memory store has none; no
    /// configuration can't tell.
    private func recoveryStore() -> RecoveryRecordingsList.RecoveryStore {
        recoveryStoreURLOverride.map { .at($0) } ?? .of(context.container.configurations.first)
    }

    /// A delete's fetch, behind the `deleteFetchFault` seam.
    private func deletionFetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        if let fault = deleteFetchFault?(T.self) { throw fault }
        return try context.fetch(descriptor)
    }

    /// AFTER a committed delete only: each owner's recording through the delete funnel. A file whose
    /// removal fails is logged by the funnel and left — a rare leak, accepted; the rows are already gone.
    private func removeRecordings(ownedBy owners: [UUID], plan: inout RecoveryRecordingsList.ClonePlan) {
        let dir = recordingsDirectory()
        owners.forEach { VoiceNoteStore.deleteAudio(forId: $0, in: dir, plan: &plan, listIO: recoveryListIO) }
    }

    private func recordingsDirectory() -> URL { audioDirectoryOverride ?? VoiceNoteStore.directory() }

    // MARK: - Routines (schema v8, Phase 2b — TEMPLATES, never workout history)

    /// All routines, ordered by `sortOrder` (then `createdAt` as a stable tie-break).
    func allRoutines() throws -> [Routine] {
        try context.fetch(FetchDescriptor<Routine>())
            .sorted { a, b in
                if a.sortOrder != b.sortOrder { return a.sortOrder < b.sortOrder }
                return a.createdAt < b.createdAt
            }
    }

    /// Create a routine appended after the current last (next `sortOrder`). Empty routines
    /// (no entries) are valid — there is no ≥1 validation.
    @discardableResult
    func createRoutine(name: String) throws -> Routine {
        let maxSort = try context.fetch(FetchDescriptor<Routine>()).map(\.sortOrder).max() ?? -1
        let routine = Routine(name: name, sortOrder: maxSort + 1)
        context.insert(routine)
        try context.save()
        return routine
    }

    func renameRoutine(_ routine: Routine, to name: String) throws {
        routine.name = name
        try context.save()
    }

    /// Reassign `sortOrder` to match the given order (0-based by position).
    func reorderRoutines(_ ordered: [Routine]) throws {
        for (i, r) in ordered.enumerated() { r.sortOrder = i }
        try context.save()
    }

    /// Explicit cleanup — loop-delete this routine's `RoutineExercise` rows FIRST, then the
    /// `Routine` row (mirrors `deleteSession`/`deleteVariation`; NO SwiftData cascade). Touches
    /// NOTHING in workout history — routines are templates.
    func deleteRoutine(_ routine: Routine) throws {
        let rid = routine.id
        try context.fetch(FetchDescriptor<RoutineExercise>(
            predicate: #Predicate { $0.routineID == rid }
        )).forEach { context.delete($0) }
        context.delete(routine)
        try context.save()
    }

    // MARK: - Custom exercises (v10)

    /// How many `WorkoutSet`s reference this exercise id (bundled OR custom). Drives BOTH the
    /// dimension-freeze rule and the delete-vs-archive rule; exposed so Build 3b's UI can show it.
    func referenceCount(forExerciseID id: String) throws -> Int {
        let eid = id
        return try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.exerciseID == eid })).count
    }

    /// Create a custom exercise (id auto-generated as `custom_<uuid>`). `dimensions` order is preserved.
    @discardableResult
    func createCustomExercise(
        name: String, dimensions: [Dimension], loadType: String, loadKind: String,
        defaultIncrementKg: Double = 2.5, defaultRestSeconds: Int = 120
    ) throws -> CustomExercise {
        let ex = CustomExercise(
            name: name, dimensionsJSON: CustomExercise.encodeDimensions(dimensions),
            loadType: loadType, loadKind: loadKind,
            defaultIncrementKg: defaultIncrementKg, defaultRestSeconds: defaultRestSeconds)
        context.insert(ex)
        try context.save()
        return ex
    }

    /// Rename — ALWAYS allowed (the name is never frozen).
    func renameCustomExercise(_ ex: CustomExercise, to name: String) throws {
        ex.name = name
        try context.save()
    }

    /// Change dimensions — FROZEN once ANY `WorkoutSet` references the id (a dimension change would
    /// re-shape `variationKey` and orphan every logged set). Throws `.dimensionsFrozen` otherwise.
    func setCustomExerciseDimensions(_ ex: CustomExercise, to dimensions: [Dimension]) throws {
        let refs = try referenceCount(forExerciseID: ex.id)
        guard refs == 0 else { throw CustomExerciseError.dimensionsFrozen(referenceCount: refs) }
        ex.dimensionsJSON = CustomExercise.encodeDimensions(dimensions)
        try context.save()
    }

    /// Change loadKind — FROZEN once ANY `WorkoutSet` references the id (a loadKind change would
    /// silently REINTERPRET the load mode of every set already logged against it — e.g. flipping
    /// "externalAdded" → "stack"). Same reference-count machinery as the dimension freeze (Build 3a).
    /// Rejects a value outside the `LoadKind` vocabulary. Throws `.loadKindFrozen` / `.invalidLoadKind`.
    func setCustomExerciseLoadKind(_ ex: CustomExercise, to loadKind: String) throws {
        guard LoadKind.isValid(loadKind) else { throw CustomExerciseError.invalidLoadKind(loadKind) }
        let refs = try referenceCount(forExerciseID: ex.id)
        guard refs == 0 else { throw CustomExerciseError.loadKindFrozen(referenceCount: refs) }
        ex.loadKind = loadKind
        try context.save()
    }

    /// Update the default increment / rest — ALWAYS allowed (neither affects `variationKey` or the
    /// load mode, so they are never frozen).
    func setCustomExerciseDefaults(_ ex: CustomExercise, incrementKg: Double, restSeconds: Int) throws {
        ex.defaultIncrementKg = incrementKg
        ex.defaultRestSeconds = restSeconds
        try context.save()
    }

    /// Archive — removes it from the pickable list (still resolvable by id so history renders).
    func archiveCustomExercise(_ ex: CustomExercise) throws {
        ex.archivedAt = Date()
        try context.save()
    }

    /// Un-archive — return it to the pickable list.
    func unarchiveCustomExercise(_ ex: CustomExercise) throws {
        ex.archivedAt = nil
        try context.save()
    }

    /// Delete — allowed ONLY at zero references (a flat single-row delete, no cascade — sets reference
    /// by id string). With references it is REFUSED (`.hasReferences`); archive instead to preserve
    /// history. Mirrors the explicit-cleanup convention (`deleteSession`/`deleteVariation`).
    func deleteCustomExercise(_ ex: CustomExercise) throws {
        let refs = try referenceCount(forExerciseID: ex.id)
        guard refs == 0 else { throw CustomExerciseError.hasReferences(count: refs) }
        context.delete(ex)
        try context.save()
    }

    /// All custom exercises (optionally excluding archived), name-sorted (case-insensitive).
    func customExercises(includeArchived: Bool = true) throws -> [CustomExercise] {
        let rows = try context.fetch(FetchDescriptor<CustomExercise>())
        return (includeArchived ? rows : rows.filter { !$0.isArchived })
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    // MARK: - Routine entries

    /// Entries for a routine, ordered by `orderIndex`.
    func entries(for routine: Routine) throws -> [RoutineExercise] {
        let rid = routine.id
        return try context.fetch(FetchDescriptor<RoutineExercise>(
            predicate: #Predicate { $0.routineID == rid }
        )).sorted { $0.orderIndex < $1.orderIndex }
    }

    /// Append an entry at the next `orderIndex`. Duplicate entries (same exercise+variation)
    /// are allowed. `variationKey` is the resolved canonical key (dip → bare `dip`).
    @discardableResult
    func addEntry(to routine: Routine, exerciseID: String, variationKey: String) throws -> RoutineExercise {
        let existing = try entries(for: routine)
        let nextIndex = (existing.map(\.orderIndex).max() ?? -1) + 1
        let entry = RoutineExercise(routineID: routine.id, orderIndex: nextIndex,
                                    exerciseID: exerciseID, variationKey: variationKey)
        context.insert(entry)
        try context.save()
        return entry
    }

    func removeEntry(_ entry: RoutineExercise) throws {
        context.delete(entry)
        try context.save()
    }

    /// Reassign `orderIndex` to match the given order (0-based by position).
    func reorderEntries(_ ordered: [RoutineExercise]) throws {
        for (i, e) in ordered.enumerated() { e.orderIndex = i }
        try context.save()
    }

    // MARK: - Agent memory (v12, agent-layer #17)

    /// Persist a durable user-stated fact (#17). WRITTEN ONLY on an explicit user statement or a
    /// user-CONFIRMED agent proposal — the `provenance` records which; the agent never writes memory
    /// silently. This is the write path Build 9's UI (the proposal card + Settings list) will call; it is
    /// deliberately UNCALLED from any view in this build. Reading for prompt injection goes through
    /// `StoreAgentMemory` (Agent/AgentMemoryProvider.swift), not this type.
    @discardableResult
    func addMemory(text: String, provenance: AgentMemoryProvenance) throws -> AgentMemory {
        let memory = AgentMemory(text: text, provenance: provenance)
        context.insert(memory)
        do {
            try context.save()
        } catch {
            // Don't leave a phantom pending insert behind a failed save — a `@Query`/reload would
            // otherwise surface a memory that never persisted (the optimistic-render trap the LOCKED
            // CRUD convention warns about). Roll back just this insert and rethrow.
            context.delete(memory)
            throw error
        }
        return memory
    }

    /// All stored memories, oldest-first. The read helper the Settings list (Build 9a) loads from.
    func allMemories() throws -> [AgentMemory] {
        try context.fetch(FetchDescriptor<AgentMemory>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]))
    }

    /// Edit a stored fact (Build 9a). USER DATA: on a failed save the previous text is restored and the
    /// error rethrown, so the caller (the Settings list) can leave the UI unchanged and toast — the row
    /// never carries an unsaved edit.
    func updateMemory(_ memory: AgentMemory, text: String) throws {
        let previous = memory.text
        memory.text = text
        do {
            try context.save()
        } catch {
            memory.text = previous
            throw error
        }
    }

    /// Delete a stored fact (Build 9a). A wrong stored fact reaches every prompt, so individual deletion
    /// is part of #17, not an extra. On a failed save the delete is undone (re-inserted) and rethrown.
    func deleteMemory(_ memory: AgentMemory) throws {
        context.delete(memory)
        do {
            try context.save()
        } catch {
            context.insert(memory)
            throw error
        }
    }

    // MARK: - Private helpers

    /// All finished sessions keyed by id → (dayKey, bodyweightKg).
    private func finishedSessionsMap() throws -> [UUID: (dayKey: String, bodyweightKg: Double?)] {
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        )
        return Dictionary(uniqueKeysWithValues: sessions.map {
            ($0.id, (dayKey: $0.dayKey, bodyweightKg: $0.bodyweightKg))
        })
    }

    /// Working sets matching `variationKey` that belong to finished sessions.
    private func finishedWorkingSets(variationKey: String) throws -> [WorkoutSet] {
        let vk = variationKey
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
            )
        )
        let finishedIDs = Set(try finishedSessionsMap().keys)
        return sets.filter { finishedIDs.contains($0.sessionID) }
    }

    /// Bodyweight of any session by id (finished or active) — used by newPRs for a
    /// set still in an active session.
    private func sessionBodyweight(_ sessionID: UUID) -> Double? {
        let sid = sessionID
        return (try? context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == sid })
        ))?.first?.bodyweightKg
    }
}

// MARK: - Metric value types

/// Per-exercise average rest (seconds). `sampleCount` = number of valid clamped gaps
/// that fed the average (≥1 to appear at all).
/// One point on a per-session Analytics line: `value` is minutes (duration) or
/// kg/min (density — the view converts the weight part to the display unit).
struct SessionMetricPoint: Identifiable {
    let id: UUID       // sessionID
    let date: Date     // session.startedAt
    let value: Double  // minutes (duration) or kg/min (density)
}

/// A finished session with a non-empty note, paired with its total volume (kg).
/// `usedRepsOnlyFallback` mirrors `sessionVolume` — true when some bodyweight-lift
/// set couldn't be weighted (excluded, not zeroed); the UI shows "—" only when the
/// whole session's volume is 0 under fallback.
struct NotedSession: Identifiable {
    let id: UUID       // sessionID
    let date: Date     // session.startedAt — the list's order
    let dayKey: String // session.dayKey, the stored day — the row's date line
    let note: String
    let volumeKg: Double
    let usedRepsOnlyFallback: Bool
    let excludedNonKgSetCount: Int   // Build 3d: stack/band sets omitted from volumeKg (for the note)
}

struct ExerciseRestAverage: Identifiable {
    var id: String { exerciseID }
    let exerciseID: String
    let averageSeconds: Double
    let sampleCount: Int
}

enum ProgressMetric {
    case e1RM       // loaded lifts only
    case topSet     // heaviest working-set load that day
    case volume     // Σ movedLoad × reps that day
    case addedLoad  // heaviest added load (bodyweight lifts)
    case topReps    // most reps in a working set that day
}

enum PRKind: String, CaseIterable {
    case e1RM
    case heaviest
    case volume
    case reps
}

struct PRRecord {
    let value: Double
    let set: WorkoutSet
    let dayKey: String
}

struct PRSummary {
    let bestE1RM: PRRecord?
    let heaviest: PRRecord?
    let bestVolume: PRRecord?
    let mostReps: PRRecord?
}

/// Errors from custom-exercise edit/delete guards (v10). `referenceCount` = how many WorkoutSets
/// reference the exercise; both carry it so Build 3b's UI can explain the refusal.
enum CustomExerciseError: Error, Equatable {
    /// Dimensions can't change once sets reference the id (would orphan logged sets). Rename instead.
    case dimensionsFrozen(referenceCount: Int)
    /// loadKind can't change once sets reference the id (would silently reinterpret their load mode).
    case loadKindFrozen(referenceCount: Int)
    /// Delete refused because sets reference the id. Archive instead to preserve history.
    case hasReferences(count: Int)
    /// The loadKind value is not one of the recognized `LoadKind` cases.
    case invalidLoadKind(String)
}
