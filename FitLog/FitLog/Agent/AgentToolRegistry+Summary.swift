import Foundation
import SwiftData

/// What a read tool returns before the envelope: the payload of a `data` result, or the line of an `empty` or an
/// `unavailable` one. The registry's `ToolResult` renders it.
enum AgentReadOutcome {
    case data([String: Any])
    case empty(String)
    /// An `empty` result that also carries fields beside its line (`get_body_weight`'s period with no weigh-in still
    /// gives the `latest` one). The line and the status win over a field of the same name.
    case emptyWithFields(String, [String: Any])
    case unavailable(String)
}

/// The figures of a set of workouts, in KILOGRAMS and whole numbers, before any conversion: counted by the registry from
/// the workouts and their working sets (`AgentToolRegistry.tally`), never by a domain type.
struct AgentPeriodTally {
    let sessionCount: Int
    let workingSetCount: Int
    let trainedMinutes: Int
    let volumeKg: Double
    let volumeIsPartial: Bool
    let excludedSetCount: Int
}

// MARK: - get_training_summary: the period, its figures, the weeks and the comparison
//
// docs/features/agent-layer.md "Read tools". Every figure is read from ONE set of workouts per period — those
// `WorkoutPeriod` holds for the period's days — and their WORKING sets, fetched once. Weights convert through `w()`,
// exactly as every read-tool weight does; an average is the figure AS SHOWN divided by the session count, rounded to
// one decimal; a difference is taken from the two figures as shown — exact for the total volume, rounded to one decimal
// for an average — and its percent of the second period's shown figure. The estimated one-rep max is in none of them.
extension AgentToolRegistry {

    /// The phone's day of now — the registry's clock, in its calendar's zone.
    var today: WorkoutDay { WorkoutDay.today(now: now(), timeZone: calendar.timeZone) }

    /// The period `keys` name in `args`, or the line that refuses them (`AgentPeriodReader`), with weeks beginning on
    /// the registry's calendar's first weekday. `keys` has no default: a default argument is evaluated outside the main
    /// actor, and `Keys.primary` is main-actor isolated, so each caller (on the main actor) names it.
    func readPeriod(_ args: [String: Any], keys: AgentPeriodReader.Keys) -> AgentPeriodReading {
        AgentPeriodReader.read(args, keys: keys, today: today, firstWeekday: calendar.firstWeekday)
    }

    /// The finished workouts of `period`, by their day (the one period rule). Unsorted.
    func finishedSessions(in period: AgentResolvedPeriod) throws -> [WorkoutSession] {
        try repo.finishedSessions(period: period.workoutPeriod(timeZone: calendar.timeZone))
    }

    /// `get_training_summary`: refusals first (the first period, then the second), then `empty` when the first period
    /// holds no workout, else the summary — with `weeks` (or `weeksNote`) when `weekly` is true, and `comparison` and
    /// `change` when a second period is passed.
    func trainingSummaryOutcome(_ args: [String: Any]) throws -> AgentReadOutcome {
        let period: AgentResolvedPeriod
        switch readPeriod(args, keys: .primary) {
        case .refused(let line): return .unavailable(line)
        case .period(let read): period = read
        }
        var second: AgentResolvedPeriod?
        if AgentPeriodReader.isPresent(.comparison, in: args) {
            switch readPeriod(args, keys: .comparison) {
            case .refused(let line): return .unavailable(line)
            case .period(let read): second = read
            }
        }

        let sessions = try finishedSessions(in: period)
        guard !sessions.isEmpty else { return .empty("No finished sessions in this range.") }
        let secondSessions = try second.map { try finishedSessions(in: $0) } ?? []
        let workingSets = try repo.workingSetsBySession(of: sessions + secondSessions)
        let figures = tally(sessions, workingSets)

        // The span is the earliest and the latest of the workouts' DAYS — over every session, not the day of the
        // min/max `startedAt`, so a stored day that runs against its moment still falls inside it.
        let days = sessions.map { WorkoutDay($0).dayKey }
        // Every finished session's date + id, NEWEST FIRST: `startedAt` descending, then `id` ascending — the order
        // `get_noted_sessions` uses; the id makes a same-instant pair deterministic. Capped most-recent-first
        // (`maxSummarySessions`); `sessionCount` stays the true total.
        let ordered = sessions.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt > $1.startedAt
        }
        let capped = Array(ordered.prefix(maxSummarySessions))
        let sessionsNote = ordered.count > capped.count
            ? "Showing the \(capped.count) most recent of \(ordered.count) sessions (cap \(maxSummarySessions)). Ask for an earlier period to see older dates."
            : nil

        var summary = AgentTrainingSummary(
            sessionCount: figures.sessionCount,
            from: days.min() ?? "",
            to: days.max() ?? "",
            perExerciseSessionCounts: exerciseCounts(sessions, workingSets),
            totalVolume: w(figures.volumeKg),
            volumeIsPartial: figures.volumeIsPartial,
            excludedSetCount: figures.excludedSetCount,
            excludedVolumeNote: SetFormatting.excludedVolumeNote(figures.excludedSetCount),
            sessions: capped.map { AgentSessionDate(date: WorkoutDay($0).dayKey, sessionId: $0.id) },
            sessionsNote: sessionsNote,
            period: period.days,
            workingSetCount: figures.workingSetCount,
            trainedMinutes: figures.trainedMinutes,
            averages: averages(figures))
        if args["weekly"] as? Bool == true {
            if let bounds = period.bounds {
                summary.weeks = weeks(bounds, sessions, workingSets)
            } else {
                summary.weeksNote = AgentPeriodReader.weeksNote
            }
        }
        if let second {
            let other = tally(secondSessions, workingSets)
            summary.comparison = AgentComparisonFigures(
                period: second.days, sessionCount: other.sessionCount, workingSetCount: other.workingSetCount,
                trainedMinutes: other.trainedMinutes, totalVolume: w(other.volumeKg),
                volumeIsPartial: other.volumeIsPartial, excludedSetCount: other.excludedSetCount,
                averages: averages(other))
            summary.change = change(figures, against: other)
        }
        return .data(summary.jsonObject(unit: unit))
    }

    // MARK: - The figures

    /// The figures of `sessions`, from their working sets in `workingSets`: the session count; every working set
    /// (stack/band included, warm-ups never — the map holds working sets only); the minutes, each workout's
    /// `durationMinutes` with no end counting 0; and the volume by the one rule (`workingSetVolume`), each set weighed
    /// with its own workout's body weight.
    func tally(_ sessions: [WorkoutSession], _ workingSets: [UUID: [WorkoutSet]]) -> AgentPeriodTally {
        var setCount = 0
        var minutes = 0
        var weighed: [(set: WorkoutSet, bodyweightKg: Double?)] = []
        for session in sessions {
            let sets = workingSets[session.id] ?? []
            setCount += sets.count
            minutes += repo.durationMinutes(for: session) ?? 0
            weighed += sets.map { (set: $0, bodyweightKg: session.bodyweightKg) }
        }
        let volume = repo.workingSetVolume(weighed)
        return AgentPeriodTally(sessionCount: sessions.count, workingSetCount: setCount, trainedMinutes: minutes,
                                volumeKg: volume.volumeKg, volumeIsPartial: volume.usedRepsOnlyFallback,
                                excludedSetCount: volume.excludedNonKgSetCount)
    }

    /// The averages per workout: each figure as the result shows it — the working-set count, the minutes, the
    /// converted total volume — divided by the session count and rounded to one decimal. The volume average is nil
    /// when the volume is partial. With no workout every average is 0.
    func averages(_ figures: AgentPeriodTally) -> AgentPerWorkoutAverages {
        guard figures.sessionCount > 0 else {
            return AgentPerWorkoutAverages(workingSets: 0, minutes: 0, volume: figures.volumeIsPartial ? nil : 0)
        }
        let count = Double(figures.sessionCount)
        return AgentPerWorkoutAverages(
            workingSets: round1(Double(figures.workingSetCount) / count),
            minutes: round1(Double(figures.trainedMinutes) / count),
            volume: figures.volumeIsPartial ? nil : round1(w(figures.volumeKg) / count))
    }

    /// Per exercise: the workouts holding at least one WORKING set of it (a warm-up alone does not count), its working
    /// sets, their volume (nil when it shows 0 and a set brought no kilograms) and its stack/band sets. Ordered by
    /// session count descending, then name, then id — TOTAL: the source is a Dictionary, whose order Swift does not
    /// keep across processes, so a comparator on the count alone was a coin flip (docs/decisions.md 2026-08-21).
    func exerciseCounts(_ sessions: [WorkoutSession], _ workingSets: [UUID: [WorkoutSet]])
        -> [AgentExerciseSessionCount] {
        var sessionCounts: [String: Int] = [:]
        var sets: [String: [(set: WorkoutSet, bodyweightKg: Double?)]] = [:]
        for session in sessions {
            let own = workingSets[session.id] ?? []
            for id in Set(own.map(\.exerciseID)) { sessionCounts[id, default: 0] += 1 }
            for set in own { sets[set.exerciseID, default: []].append((set: set, bodyweightKg: session.bodyweightKg)) }
        }
        return sessionCounts.map { id, count in
            let own = sets[id] ?? []
            let volume = repo.workingSetVolume(own)
            let shown = w(volume.volumeKg)
            let broughtNoKg = volume.excludedNonKgSetCount > 0 || volume.usedRepsOnlyFallback
            return AgentExerciseSessionCount(
                exerciseId: id, name: ExerciseCatalog.exercise(id: id)?.name ?? id, sessions: count,
                workingSets: own.count, volume: shown == 0 && broughtNoKg ? nil : shown,
                excludedSetCount: volume.excludedNonKgSetCount)
        }.sorted {
            if $0.sessions != $1.sessions { return $0.sessions > $1.sessions }
            return $0.name == $1.name ? $0.exerciseId < $1.exerciseId : $0.name < $1.name
        }
    }

    /// One entry per week that touches the period, oldest first, a week being the seven days from the calendar's first
    /// weekday; the first and last entries cut to the period; a week with no workout listed with zeros. Each
    /// workout falls in the week of its day.
    func weeks(_ bounds: (first: WorkoutDay, last: WorkoutDay), _ sessions: [WorkoutSession],
               _ workingSets: [UUID: [WorkoutSet]]) -> [AgentWeekFigures] {
        let firstWeekday = calendar.firstWeekday
        let zone = calendar.timeZone
        let byWeek = Dictionary(grouping: sessions) {
            WorkoutDay($0, timeZone: zone).weekStart(firstWeekday: firstWeekday)
        }
        return AgentPeriodReader.weeks(first: bounds.first, last: bounds.last, firstWeekday: firstWeekday).map { week in
            let figures = tally(byWeek[week.start] ?? [], workingSets)
            return AgentWeekFigures(from: week.first.dayKey, to: week.last.dayKey,
                                    sessionCount: figures.sessionCount, workingSetCount: figures.workingSetCount,
                                    trainedMinutes: figures.trainedMinutes, volume: w(figures.volumeKg))
        }
    }

    // MARK: - The change

    /// The change from `second` to `first`, each figure as the result shows it. The two volume entries are nil when
    /// either period's volume is partial.
    func change(_ first: AgentPeriodTally, against second: AgentPeriodTally) -> AgentPeriodChange {
        let firstAverages = averages(first)
        let secondAverages = averages(second)
        let volumesComparable = !first.volumeIsPartial && !second.volumeIsPartial
        var averageVolume: AgentFigureChange?
        if volumesComparable, let a = firstAverages.volume, let b = secondAverages.volume {
            averageVolume = averageChange(a, b)
        }
        return AgentPeriodChange(
            sessionCount: countChange(first.sessionCount, second.sessionCount),
            workingSetCount: countChange(first.workingSetCount, second.workingSetCount),
            trainedMinutes: countChange(first.trainedMinutes, second.trainedMinutes),
            totalVolume: volumesComparable ? volumeChange(w(first.volumeKg), w(second.volumeKg)) : nil,
            averageWorkingSets: averageChange(firstAverages.workingSets, secondAverages.workingSets),
            averageMinutes: averageChange(firstAverages.minutes, secondAverages.minutes),
            averageVolume: averageVolume)
    }

    /// A count's change: the whole-number difference and its percent of `second`.
    private func countChange(_ first: Int, _ second: Int) -> AgentFigureChange {
        let difference = first - second
        return AgentFigureChange(difference: .count(difference),
                                 percent: percent(Double(difference), of: Double(second)))
    }

    /// The total volume's change: the exact difference of the two shown figures, rounded no further, and its percent of
    /// `second`.
    private func volumeChange(_ first: Double, _ second: Double) -> AgentFigureChange {
        let difference = first - second
        return AgentFigureChange(difference: .amount(difference), percent: percent(difference, of: second))
    }

    /// An average's change: the difference rounded to one decimal, as the averages are (no float noise; never −0), and
    /// its percent of `second`.
    private func averageChange(_ first: Double, _ second: Double) -> AgentFigureChange {
        let rounded = round1(first - second)
        let difference = rounded == 0 ? 0 : rounded
        return AgentFigureChange(difference: .amount(difference), percent: percent(difference, of: second))
    }

    /// `difference` as a percentage of `base`, a whole number rounded half away from zero; nil when `base` is 0.
    private func percent(_ difference: Double, of base: Double) -> Int? {
        guard base != 0 else { return nil }
        return Int((difference * 100 / base).rounded())
    }
}
