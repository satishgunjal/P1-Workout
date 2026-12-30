import Foundation
import SwiftData

// MARK: - Records: the one total order and the one walk (docs/metrics.md "Personal records", "Agent access")

/// One moment a WORKING set of a finished workout STRICTLY beat the running best of one record kind of its variation —
/// a first-ever value counts; an equal value never does. An event of the one record walk (`recordEvents`).
struct PREvent {
    /// Which record the set beat.
    let kind: PRKind
    /// The value the set reached: kilograms for e1RM, a kg heaviest and volume; the `stackPosition` ordinal for a
    /// stack heaviest; the rep count for most reps.
    let value: Double
    /// The set that reached it.
    let set: WorkoutSet
    /// The day of the set's workout, `WorkoutDay(session)`: its stored day, or for an unreadable one the day of its
    /// `startedAt`.
    let day: WorkoutDay
}

extension WorkoutRepository {

    /// THE ONE TOTAL ORDER sets are compared in for records: `loggedAt`, then `orderIndex`, then the id's `uuidString`
    /// — no two sets tie, so no record and no record's day ever depends on fetch order.
    static func recordOrder(_ a: WorkoutSet, _ b: WorkoutSet) -> Bool {
        if a.loggedAt != b.loggedAt { return a.loggedAt < b.loggedAt }
        if a.orderIndex != b.orderIndex { return a.orderIndex < b.orderIndex }
        return a.id.uuidString < b.id.uuidString
    }

    /// THE RECORD WALK — the one function behind Progress's "New PRs" count (`newPRCount`), the records and their days
    /// (`personalRecords`) and Coach's new records of a period (`get_personal_records`). It walks every FINISHED
    /// workout's WORKING sets per variation in `recordOrder`, each set weighed with its own workout's stored body weight
    /// (e1RM `e1RM(for:)`, heaviest `heaviestMagnitude(for:)`, volume `movedLoadKg(for:bodyweightKg:)` × reps, reps), and
    /// emits an event each time a set STRICTLY beats the running best of a kind. It returns the events whose workout is
    /// in `period` (`WorkoutPeriod(nil)`: every finished workout); the history before the period still sets the
    /// running best. `variationKey` walks that variation alone; `excludingSetID` leaves that set out of the walk (the
    /// records as they stand without it). Unsorted across variations; within one variation in walk order.
    func recordEvents(in period: WorkoutPeriod, variationKey: String? = nil,
                      excludingSetID: UUID? = nil) throws -> [PREvent] {
        let sessions = try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" }))
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let working: [WorkoutSet]
        if let vk = variationKey {
            working = try context.fetch(FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }))
        } else {
            working = try context.fetch(FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.setKind == "working" }))
        }
        let sets = working.filter { $0.id != excludingSetID && byID[$0.sessionID] != nil }

        var events: [PREvent] = []
        for (_, variationSets) in Dictionary(grouping: sets, by: \.variationKey) {
            var best: [PRKind: Double] = [:]
            for set in variationSets.sorted(by: { Self.recordOrder($0, $1) }) {
                guard let session = byID[set.sessionID] else { continue }
                for (kind, value) in recordValues(of: set, bodyweightKg: session.bodyweightKg)
                where value > (best[kind] ?? -Double.infinity) {
                    best[kind] = value
                    guard period.contains(session) else { continue }
                    events.append(PREvent(kind: kind, value: value, set: set,
                                          day: WorkoutDay(session, timeZone: period.timeZone)))
                }
            }
        }
        return events
    }

    /// PR summary for a variation over finished-session working sets — the last event of each kind of the one walk,
    /// so each record is the FIRST set, in `recordOrder`, that reached its value (strictly greater: a later tie never
    /// replaces it), and its `dayKey` is `WorkoutDay(session).dayKey` of that set's workout. Pass `excludingSetID` for
    /// the records as they stand without that set.
    func personalRecords(variationKey: String, excludingSetID: UUID? = nil) throws -> PRSummary {
        var last: [PRKind: PRRecord] = [:]
        for event in try recordEvents(in: WorkoutPeriod(nil), variationKey: variationKey,
                                      excludingSetID: excludingSetID) {
            last[event.kind] = PRRecord(value: event.value, set: event.set, dayKey: event.day.dayKey)
        }
        return PRSummary(bestE1RM: last[.e1RM], heaviest: last[.heaviest],
                         bestVolume: last[.volume], mostReps: last[.reps])
    }

    /// Number of PR events achieved within the window, across all variations: exactly the events of the one record
    /// walk (`recordEvents`) for `WorkoutPeriod(range)` — records relative to ALL prior history, counted only when the
    /// set's workout is in the window (by its day). e1RM is skipped for bodyweight lifts; "heaviest" is mode-aware
    /// (`heaviestMagnitude(for:)`: a stack set by its `stackPosition`, a band set never). A first-ever value counts.
    /// Progress's "New PRs" and Coach's `newRecordCount` read this one walk.
    func newPRCount(range: DateInterval? = nil) throws -> Int {
        try recordEvents(in: WorkoutPeriod(range)).count
    }

    /// `set`'s value for each record kind that applies to it, in the kinds' order (e1RM, heaviest, volume, reps),
    /// weighed with `bodyweightKg` — its own workout's stored body weight.
    private func recordValues(of set: WorkoutSet, bodyweightKg: Double?) -> [(PRKind, Double)] {
        var values: [(PRKind, Double)] = []
        if let e = e1RM(for: set) { values.append((.e1RM, e)) }
        if let magnitude = heaviestMagnitude(for: set) { values.append((.heaviest, magnitude)) }
        if let moved = movedLoadKg(for: set, bodyweightKg: bodyweightKg) {
            values.append((.volume, moved * Double(set.reps)))
        }
        values.append((.reps, Double(set.reps)))
        return values
    }
}
