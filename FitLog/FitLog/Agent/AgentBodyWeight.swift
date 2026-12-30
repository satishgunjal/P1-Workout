import Foundation

/// The domain values of `get_body_weight` (docs/features/agent-layer.md "Read tools"): the user's weigh-ins as Coach
/// reads them. They obey every rule of `AgentDomain.swift`: plain values, and NO arithmetic — every weight is converted
/// into the display unit by the registry (`AgentToolRegistry+BodyWeight.swift`, as the number the Analytics weigh-in log
/// shows — `shownWeighInWeight`), and the difference is taken and rounded there; these types only carry the figures and name their keys for the unit.

/// One weigh-in as the result lists it (`latest`, and each of `entries`): its `id` (for the weigh-in delete only,
/// never shown), its weight under the unit-named key (`weightKg` / `weightLbs`), its `date` (yyyy-MM-dd, the phone's
/// day) and its short `time` of day.
struct AgentWeighIn {
    let id: UUID
    let weight: Double
    let date: String
    let time: String

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        ["id": id.uuidString, unit.key("weight"): weight, "date": date, "time": time]
    }
}

/// A weigh-in named inside `change` — its unit-named weight and its `date`, nothing else.
struct AgentWeighInPoint {
    let weight: Double
    let date: String

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        [unit.key("weight"): weight, "date": date]
    }
}

/// The `change` of a period holding two weigh-ins or more: the oldest (`first`) and the newest (`last`) weigh-in, the
/// difference last minus first (`differenceKg` / `differenceLbs`, already taken from the two weights as shown and
/// rounded to one decimal), and the `lowest` and the `highest` (on equal weights, the earlier weigh-in).
struct AgentWeightChange {
    let first: AgentWeighInPoint
    let last: AgentWeighInPoint
    let difference: Double
    let lowest: AgentWeighInPoint
    let highest: AgentWeighInPoint

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        ["first": first.jsonObject(unit: unit), "last": last.jsonObject(unit: unit),
         unit.key("difference"): difference,
         "lowest": lowest.jsonObject(unit: unit), "highest": highest.jsonObject(unit: unit)]
    }
}

/// The weigh-ins of the period a `get_body_weight` call passed: the `period` it used, the TRUE number of weigh-ins in it
/// (`entryCount`), the newest of them (`entries`, at most `AgentWeighInList.cap`), `entriesNote` only when the list was
/// cut, and `change` only when the period holds two weigh-ins or more.
struct AgentWeighInList {
    /// At most this many weigh-ins are listed; the count stays the true total.
    static let cap = 60

    let period: AgentPeriodDays
    let count: Int
    let entries: [AgentWeighIn]
    let change: AgentWeightChange?

    /// The note of a cut list — approved text; nil when every weigh-in of the period is listed.
    var note: String? {
        guard count > entries.count else { return nil }
        return "Showing the \(Self.cap) most recent of \(count) weigh-ins. Ask for a shorter period to see the others."
    }

    /// The keys this value adds to the tool's payload.
    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = ["period": period.jsonObject, "entryCount": count,
                                     "entries": entries.map { $0.jsonObject(unit: unit) }]
        if let note { object["entriesNote"] = note }
        if let change { object["change"] = change.jsonObject(unit: unit) }
        return object
    }
}
