import Foundation
import SwiftData

// MARK: - get_personal_records(exerciseId, range | from+to) (Build 7c; the days and the period, 2026-12-29)
//
// docs/features/agent-layer.md "Read tools"; docs/metrics.md "Agent access". Every figure is read from
// `WorkoutRepository`'s one record walk: the records of a variation (`personalRecords`, its last event of each kind,
// with the day it was first set) and the new records of a period (`recordEvents`, the very events Progress's "New PRs"
// counts — `newPRCount`). Weights convert through `w()`, exactly as every read-tool weight does; counts and stack
// positions never convert.
extension AgentToolRegistry {

    /// Personal records PER VARIATION — the four kinds metrics.md defines (best e1RM, heaviest, best volume, most
    /// reps), each computed LIVE by `WorkoutRepository.personalRecords` (never stored, strictly-greater), each with
    /// the day it was first set. No arithmetic here: the repository owns every figure. Optional `exerciseId` narrows
    /// to one exercise's variations; omitted returns every logged variation.
    ///
    /// **Applicability is metrics.md's per-load-mode table, and it falls out of the repository's nils:** `bestE1RM`
    /// is nil for bodyweight-added (pull-up/dip) and for stack/band; `bestVolume` is nil for stack/band; heaviest is a
    /// WEIGHT for kg modes, an ORDINAL for stack, and ABSENT for band. e1RM is PER-VARIATION and never aggregated —
    /// there is deliberately no "best overall". No note text, so #12's note-volume cap is not triggered.
    ///
    /// **The period is OPTIONAL.** With none of `range`, `from`, `to` the result holds the records alone — no default
    /// period is taken. With any, it is read as the other period tools read it (`readPeriod`, refused with the same
    /// lines), after the `exerciseId` check, and the result gains `period`, `newRecordCount` (the true number of the
    /// period's record events, narrowed to the exercise's variations when `exerciseId` is passed) and `newRecords`
    /// (newest first, at most `AgentNewRecords.cap`, with `newRecordsNote` when cut).
    func personalRecordsOutcome(_ args: [String: Any]) throws -> AgentReadOutcome {
        let exerciseFilter = (args["exerciseId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let ef = exerciseFilter, ExerciseCatalog.exercise(id: ef) == nil {
            return .unavailable("Unknown exercise id '\(ef)'. Resolve the exercise's name with resolve_exercise.")
        }
        var period: AgentResolvedPeriod?
        if AgentPeriodReader.isPresent(.primary, in: args) {
            switch readPeriod(args, keys: .primary) {
            case .refused(let line): return .unavailable(line)
            case .period(let read): period = read
            }
        }

        // Every logged variation (finished working sets), one (exerciseID, variationKey) per key.
        let finishedIDs = Set(try repo.finishedSessions(range: nil).map(\.id))
        let working = try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.setKind == "working" }))
            .filter { finishedIDs.contains($0.sessionID) }
        var exerciseForKey: [String: String] = [:]
        for set in working where exerciseForKey[set.variationKey] == nil {
            exerciseForKey[set.variationKey] = set.exerciseID
        }
        var keys = Array(exerciseForKey.keys)
        if let ef = exerciseFilter { keys = keys.filter { exerciseForKey[$0] == ef } }
        guard !keys.isEmpty else {
            return .empty(exerciseFilter == nil
                ? "No logged working sets yet, so there are no personal records."
                : "No logged working sets for that exercise.")
        }

        let entries = try keys.map { try variationRecords(key: $0, exerciseID: exerciseForKey[$0] ?? "") }
            .sorted { lhs, rhs in
                // TOTAL and tie-free: catalog order, then exerciseId, then variationKey. The variationKey is
                // UNIQUE (one entry per key), so the final key can never tie — there is no per-process coin
                // flip to observe here, unlike list_exercises' shared customSortOrder (Build 7a/7b). See
                // docs/decisions.md 2026-08-22 (Build 7c).
                let a = ExerciseCatalog.exercise(id: lhs.exerciseId)?.sortOrder ?? Int.max
                let b = ExerciseCatalog.exercise(id: rhs.exerciseId)?.sortOrder ?? Int.max
                if a != b { return a < b }
                if lhs.exerciseId != rhs.exerciseId { return lhs.exerciseId < rhs.exerciseId }
                return lhs.variationKey < rhs.variationKey
            }
        var payload: [String: Any] = ["personalRecords": entries.map { $0.jsonObject(unit: unit) },
                                      "variationCount": entries.count]
        if let period {
            let shown = Set(keys)
            let events = try repo.recordEvents(in: period.workoutPeriod(timeZone: calendar.timeZone))
                .filter { shown.contains($0.set.variationKey) }
            let newest = events.sorted { Self.newestFirst($0, $1) }.prefix(AgentNewRecords.cap)
            let list = AgentNewRecords(period: period.days, count: events.count,
                                       records: newest.map { newRecord($0) })
            payload.merge(list.jsonObject(unit: unit)) { _, new in new }
        }
        return .data(payload)
    }

    /// The records of one variation, each value converted for display and each with the day it was first set.
    private func variationRecords(key: String, exerciseID: String) throws -> AgentVariationPRs {
        let def = ExerciseCatalog.exercise(id: exerciseID)
        let summary = try repo.personalRecords(variationKey: key)
        // heaviest is a stack ORDINAL for stack, a WEIGHT otherwise; band's heaviest is already nil.
        // Decide from the PR set's OWN resolved mode (reads its stored loadMode; provider-independent),
        // not the catalog loadKind — so a custom stack exercise is classified right even if the catalog
        // custom-provider is not registered. w() would wrongly convert a stack ordinal as kilograms.
        let isStack = summary.heaviest?.set.resolvedLoadMode == .stack
        return AgentVariationPRs(
            exerciseId: exerciseID,
            name: def?.name ?? exerciseID,
            variationKey: key,
            loadKind: def?.loadKind ?? "external",
            bestE1RM: summary.bestE1RM.map { w($0.value) },
            heaviestLoad: isStack ? nil : summary.heaviest.map { w($0.value) },
            heaviestStackPosition: isStack ? summary.heaviest.map { Int($0.value) } : nil,
            bestVolume: summary.bestVolume.map { w($0.value) },
            mostReps: summary.mostReps.map { Int($0.value) },
            bestE1RMDate: summary.bestE1RM?.dayKey,
            heaviestDate: summary.heaviest?.dayKey,
            bestVolumeDate: summary.bestVolume?.dayKey,
            mostRepsDate: summary.mostReps?.dayKey)
    }

    /// One record event as the result lists it. heaviest is a stack position when the set's OWN resolved mode is
    /// stack (as the records decide it), a weight otherwise.
    private func newRecord(_ event: PREvent) -> AgentNewRecord {
        let set = event.set
        let kind: String
        let value: AgentNewRecord.Value
        switch event.kind {
        case .e1RM:
            kind = "bestE1RM"; value = .weight(w(event.value))
        case .heaviest where set.resolvedLoadMode == .stack:
            kind = "heaviestStackPosition"; value = .count(Int(event.value))
        case .heaviest:
            kind = "heaviestLoad"; value = .weight(w(event.value))
        case .volume:
            kind = "bestVolume"; value = .weight(w(event.value))
        case .reps:
            kind = "mostReps"; value = .count(Int(event.value))
        }
        return AgentNewRecord(
            exerciseId: set.exerciseID,
            name: ExerciseCatalog.exercise(id: set.exerciseID)?.name ?? set.exerciseID,
            variationKey: set.variationKey,
            label: VariationFormatting.entryLabel(exerciseID: set.exerciseID, variationKey: set.variationKey),
            kind: kind,
            date: event.day.dayKey,
            value: value)
    }

    /// NEWEST FIRST, and total: the event's day descending, then its set in the repository's one total order
    /// descending; several kinds of one set in the kinds' order — best e1RM, heaviest, best volume, most reps.
    private static func newestFirst(_ a: PREvent, _ b: PREvent) -> Bool {
        if a.day != b.day { return a.day > b.day }
        if a.set.id != b.set.id { return WorkoutRepository.recordOrder(b.set, a.set) }
        return kindRank(a.kind) < kindRank(b.kind)
    }

    /// A kind's place in the fixed order (`PRKind.allCases`: e1RM, heaviest, volume, reps).
    private static func kindRank(_ kind: PRKind) -> Int { PRKind.allCases.firstIndex(of: kind) ?? 0 }
}
