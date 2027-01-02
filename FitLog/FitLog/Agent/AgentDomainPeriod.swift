import Foundation

/// The domain values of Coach's PERIODS (docs/features/agent-layer.md "Read tools") — the days a period result used,
/// the period figures, the week-by-week split and the comparison of two periods. They obey every rule of
/// `AgentDomain.swift`: plain values, and NO arithmetic — every figure (each sum, average, difference and percent) is
/// computed and rounded by the registry (`AgentToolRegistry+Summary.swift`) and converted there, once, into the display
/// unit; these types only carry it and name its key for the unit.

// MARK: - The days a result used

/// The period a `data` result of `get_training_summary`, `get_noted_sessions` or `get_variation_trend` used, encoded as
/// `"period"`: its `name` (the range value as passed, or "custom" for from/to) and its first and last day as
/// "yyyy-MM-dd". `from` and `to` are nil — and their keys absent — for `all`, which has no first or last day.
struct AgentPeriodDays: Equatable {
    let name: String
    let from: String?
    let to: String?

    var jsonObject: [String: Any] {
        var object: [String: Any] = ["name": name]
        if let from { object["from"] = from }
        if let to { object["to"] = to }
        return object
    }
}

// MARK: - The period figures

/// The averages per workout, each already the shown figure divided by the session count and rounded to one decimal.
/// `volume` is nil — its key absent — when the period's volume is partial.
struct AgentPerWorkoutAverages {
    let workingSets: Double
    let minutes: Double
    let volume: Double?

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = ["workingSets": workingSets, "minutes": minutes]
        if let volume { object[unit.key("volume")] = volume }
        return object
    }
}

/// One week of the week-by-week split (`weeks`): its first and last day — cut to the period — and that week's figures.
/// A week with no workout carries zeros.
struct AgentWeekFigures {
    let from: String
    let to: String
    let sessionCount: Int
    let workingSetCount: Int
    let trainedMinutes: Int
    let volume: Double

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        ["from": from, "to": to, "sessionCount": sessionCount, "workingSetCount": workingSetCount,
         "trainedMinutes": trainedMinutes, unit.key("volume"): volume]
    }
}

/// The SECOND period's figures (`comparison`), when two periods are compared. With no workout in it every figure is
/// 0, its averages included.
struct AgentComparisonFigures {
    let period: AgentPeriodDays
    let sessionCount: Int
    let workingSetCount: Int
    let trainedMinutes: Int
    let totalVolume: Double
    let volumeIsPartial: Bool
    let excludedSetCount: Int
    let averages: AgentPerWorkoutAverages

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        ["period": period.jsonObject, "sessionCount": sessionCount, "workingSetCount": workingSetCount,
         "trainedMinutes": trainedMinutes, unit.key("totalVolume"): totalVolume, "volumeIsPartial": volumeIsPartial,
         "excludedSetCount": excludedSetCount, "averagesPerWorkout": averages.jsonObject(unit: unit)]
    }
}

// MARK: - The change between two periods

/// A difference as the result shows it: a whole number for a count or minutes, an amount for the total volume (the
/// exact difference of the two shown figures) or an average (already rounded to one decimal).
enum AgentDifference {
    case count(Int)
    case amount(Double)

    var jsonValue: Any {
        switch self {
        case .count(let value): return value
        case .amount(let value): return value
        }
    }
}

/// One figure's change, the first period against the second: `difference` and the whole-number `percent` of the
/// second period's figure — nil, and its key absent, when that figure is 0.
struct AgentFigureChange {
    let difference: AgentDifference
    let percent: Int?

    var jsonObject: [String: Any] {
        var object: [String: Any] = ["difference": difference.jsonValue]
        if let percent { object["percent"] = percent }
        return object
    }
}

/// The `change` object. The two volume entries are nil — their keys absent — when either period's volume is partial.
struct AgentPeriodChange {
    let sessionCount: AgentFigureChange
    let workingSetCount: AgentFigureChange
    let trainedMinutes: AgentFigureChange
    let totalVolume: AgentFigureChange?
    let averageWorkingSets: AgentFigureChange
    let averageMinutes: AgentFigureChange
    let averageVolume: AgentFigureChange?

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var averages: [String: Any] = ["workingSets": averageWorkingSets.jsonObject,
                                       "minutes": averageMinutes.jsonObject]
        if let averageVolume { averages[unit.key("volume")] = averageVolume.jsonObject }
        var object: [String: Any] = ["sessionCount": sessionCount.jsonObject,
                                     "workingSetCount": workingSetCount.jsonObject,
                                     "trainedMinutes": trainedMinutes.jsonObject,
                                     "averagesPerWorkout": averages]
        if let totalVolume { object[unit.key("totalVolume")] = totalVolume.jsonObject }
        return object
    }
}
