import Foundation
import SwiftData

// MARK: - get_body_weight(range | from+to) (feature "coach-figures-from-the-app", decision 29)
//
// docs/features/agent-layer.md "Read tools". The user's weigh-ins (`BodyweightEntry`) — only those above 0 count, as in
// the Analytics weigh-in log. A weigh-in's day is the day of its `loggedAt` in the registry's calendar's zone (the
// phone's day); its weight is the number the Analytics weigh-in log shows for it (`shownWeighInWeight`, the number part
// of `UnitConversion.formatWeight`) — not `w()`, whose half-away-from-zero rounding of a kg value on a .25 step (80.25)
// gives 80.3 where the log, printing with "%.1f", shows 80.2. The difference is taken from the two weights AS SHOWN and
// rounded to one decimal; nothing else is computed. Read under the workout consent, like every tool of this registry.
extension AgentToolRegistry {

    /// `get_body_weight`: `empty` "No weigh-ins logged yet." when no weigh-in above 0 exists (with or without a
    /// period). With none of `range`, `from`, `to`: `latest` alone — no default period is taken. With any: the period
    /// is read as the other period tools read it (`readPeriod`, refused with the same lines); a period holding no
    /// weigh-in is `empty` "No weigh-ins in this period." still carrying `latest`; otherwise `latest`, `period`,
    /// `entryCount`, `entries` (newest first, at most `AgentWeighInList.cap`, `entriesNote` when cut) and, for two
    /// weigh-ins or more, `change`. Every result carries `unit`.
    func bodyWeightOutcome(_ args: [String: Any]) throws -> AgentReadOutcome {
        var period: AgentResolvedPeriod?
        if AgentPeriodReader.isPresent(.primary, in: args) {
            switch readPeriod(args, keys: .primary) {
            case .refused(let line): return .unavailable(line)
            case .period(let read): period = read
            }
        }

        let all = try weighInsNewestFirst()
        guard let newest = all.first else { return .empty("No weigh-ins logged yet.") }

        let formatter = weighInTimeFormatter()
        var payload: [String: Any] = ["unit": unit.token,
                                      "latest": weighIn(newest, formatter: formatter).jsonObject(unit: unit)]
        guard let period else { return .data(payload) }

        let inPeriod = all.filter { periodHolds(period, WorkoutDay.day(of: $0.loggedAt, in: calendar.timeZone)) }
        guard !inPeriod.isEmpty else { return .emptyWithFields("No weigh-ins in this period.", payload) }

        let list = AgentWeighInList(
            period: period.days,
            count: inPeriod.count,
            entries: inPeriod.prefix(AgentWeighInList.cap).map { weighIn($0, formatter: formatter) },
            change: weightChange(newestFirst: inPeriod))
        payload.merge(list.jsonObject(unit: unit)) { _, new in new }
        return .data(payload)
    }

    /// Every weigh-in above 0, NEWEST FIRST and total: `loggedAt` descending, then the id.
    private func weighInsNewestFirst() throws -> [BodyweightEntry] {
        try context.fetch(FetchDescriptor<BodyweightEntry>())
            .filter { $0.weightKg > 0 }
            .sorted { $0.loggedAt == $1.loggedAt
                        ? $0.id.uuidString < $1.id.uuidString
                        : $0.loggedAt > $1.loggedAt }
    }

    /// Whether `day` lies from the period's first day to its last, both included; every day for `all`.
    private func periodHolds(_ period: AgentResolvedPeriod, _ day: WorkoutDay) -> Bool {
        guard let bounds = period.bounds else { return true }
        return bounds.first <= day && day <= bounds.last
    }

    /// The `change` of a period's weigh-ins (given newest first): nil for fewer than two. `first` is the oldest, `last`
    /// the newest; the difference is last minus first, from the two weights as shown, rounded to one decimal; `lowest`
    /// and `highest` compare the weights as shown, the earlier weigh-in winning a tie.
    private func weightChange(newestFirst entries: [BodyweightEntry]) -> AgentWeightChange? {
        guard entries.count >= 2, let newest = entries.first, let oldest = entries.last else { return nil }
        let oldestFirst = entries.reversed().map { point($0) }
        var lowest = oldestFirst[0], highest = oldestFirst[0]
        for candidate in oldestFirst.dropFirst() {
            // Strictly lower / higher only: on equal weights the earlier weigh-in, met first, stays.
            if candidate.weight < lowest.weight { lowest = candidate }
            if candidate.weight > highest.weight { highest = candidate }
        }
        let first = point(oldest), last = point(newest)
        return AgentWeightChange(first: first, last: last, difference: round1(last.weight - first.weight),
                                 lowest: lowest, highest: highest)
    }

    /// One weigh-in as the result lists it.
    private func weighIn(_ entry: BodyweightEntry, formatter: DateFormatter) -> AgentWeighIn {
        AgentWeighIn(id: entry.id, weight: shownWeighInWeight(entry.weightKg),
                     date: WorkoutDay.day(of: entry.loggedAt, in: calendar.timeZone).dayKey,
                     time: formatter.string(from: entry.loggedAt))
    }

    /// One weigh-in as `change` names it: its weight as shown and its day.
    private func point(_ entry: BodyweightEntry) -> AgentWeighInPoint {
        AgentWeighInPoint(weight: shownWeighInWeight(entry.weightKg),
                          date: WorkoutDay.day(of: entry.loggedAt, in: calendar.timeZone).dayKey)
    }

    /// THE ONE WEIGHT OF A WEIGH-IN: exactly the number the Analytics weigh-in log shows for `kg` in the display unit —
    /// `UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit:))`, the number part of `formatWeight`, read back as
    /// a Double. Every weigh-in weight of this tool (`latest`, `entries`, each weight of `change`) goes through here, so
    /// Coach never names a weigh-in differently from the log. The session summary's body weight (`sessionSummary`,
    /// `bodyweightKg`/`bodyweightLbs`) goes through here too — a workout stores the latest weigh-in's kilograms — so one
    /// stored value always gives one number in both tools. Internal, not private, for that reason. `formatValue` always
    /// writes a plain decimal number; `w()` stands in only to avoid a force-unwrap.
    func shownWeighInWeight(_ kg: Double) -> Double {
        let shown = UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: unit.token))
        return Double(shown) ?? w(kg)
    }

    /// The short time of day, in the registry's calendar's zone and locale (the device's unless a test injects one).
    private func weighInTimeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        return formatter
    }
}
