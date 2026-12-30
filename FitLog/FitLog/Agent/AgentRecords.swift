import Foundation

/// The domain values of `get_personal_records` (docs/features/agent-layer.md "Read tools"; docs/metrics.md "Agent
/// access"): the records of each variation with the day each was first set, and the new records of a period. They obey
/// every rule of `AgentDomain.swift`: plain values, and NO arithmetic — every figure comes from `WorkoutRepository`'s
/// one record walk (`recordEvents`) and is converted once, in the registry (`AgentToolRegistry+Records.swift`); these
/// types only carry it and name its key for the unit.

// MARK: - The records of one variation (Build 7c)

/// The four personal records for ONE variation, as `docs/metrics.md` defines them: best e1RM, heaviest, best volume,
/// most reps — each per-variation, computed LIVE by `WorkoutRepository` (`personalRecords`), never stored,
/// strictly-greater — each with the DAY it was first set.
///
/// **THREE THINGS THIS TYPE ENCODES, all LOCKED in metrics.md:**
/// 1. **Per-variation, never aggregated.** There is deliberately NO "best e1RM overall" — e1RM is never
///    summed, averaged, or compared across variations. Each value lives on its variation and nowhere else.
/// 2. **Per-load-mode applicability drives which fields are present** (a nil field is OMITTED, never
///    zeroed): `bestE1RM` only for kg loaded lifts (absent for bodyweight-added pull-up/dip, and for
///    stack/band); `heaviestLoad` (a weight) for kg modes; `heaviestStackPosition` (an ORDINAL, never a
///    weight, never unit-converted) for stack; NEITHER heaviest field for band (labels have no order);
///    `bestVolume` never for stack/band; `mostReps` for every mode.
/// 3. **Each record carries its VALUE and the DAY it was first set** ("yyyy-MM-dd", under its own key beside the
///    value: `bestE1RMDate`, `heaviestLoadDate` or `heaviestStackPositionDate`, `bestVolumeDate`, `mostRepsDate`). The
///    day is the day of the workout whose set first reached the value, the sets compared in the repository's one
///    total order (`loggedAt`, then `orderIndex`, then id), so a later tie never moves it and it never depends on
///    fetch order. A date key is present exactly when its value key is. Weight values are already in the display unit
///    (converted in the registry's builder); ordinals and counts are raw. Amended 2026-12-29 — the type carried values
///    only before (`docs/decisions.md` 2026-08-22, Build 7c).
struct AgentVariationPRs {
    let exerciseId: String
    let name: String
    let variationKey: String
    /// LOAD SEMANTICS (external | externalAdded | stack | band) — decides which records apply. Never `loadType`.
    let loadKind: String
    /// Display-unit weight; nil = not applicable (bodyweight-added, stack, band).
    let bestE1RM: Double?
    /// Display-unit weight — the heaviest load for kg modes; nil for stack (see `heaviestStackPosition`) and band.
    let heaviestLoad: Double?
    /// The heaviest machine-stack ORDINAL (not a weight, not converted); nil unless this is a stack variation.
    let heaviestStackPosition: Int?
    /// Display-unit weight; nil for stack/band (they carry no kilograms).
    let bestVolume: Double?
    /// Most reps in a single working set (a count, never a weight); present for every variation with a set.
    let mostReps: Int?
    /// The day each record was first set, "yyyy-MM-dd"; each nil exactly when its value is. `heaviestDate` goes with
    /// whichever heaviest value is present.
    let bestE1RMDate: String?
    let heaviestDate: String?
    let bestVolumeDate: String?
    let mostRepsDate: String?

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var records: [String: Any] = [:]
        func put(_ key: String, _ value: Any?, _ date: String?) {
            guard let value else { return }
            records[key] = value
            if let date { records[Self.dateKey(key, unit: unit)] = date }
        }
        put(unit.key("bestE1RM"), bestE1RM, bestE1RMDate)
        put(unit.key("heaviestLoad"), heaviestLoad, heaviestDate)
        put("heaviestStackPosition", heaviestStackPosition, heaviestDate)
        put(unit.key("bestVolume"), bestVolume, bestVolumeDate)
        put("mostReps", mostReps, mostRepsDate)
        return ["exerciseId": exerciseId, "name": name, "variationKey": variationKey,
                "loadKind": loadKind, "unit": unit.token, "records": records]
    }

    /// The date key of a value key: the value key without its unit suffix, then "Date" — `bestE1RMKg` →
    /// `bestE1RMDate`, `heaviestStackPosition` → `heaviestStackPositionDate`, `mostReps` → `mostRepsDate`.
    private static func dateKey(_ valueKey: String, unit: AgentUnit) -> String {
        let base = valueKey.hasSuffix(unit.suffix) ? String(valueKey.dropLast(unit.suffix.count)) : valueKey
        return base + "Date"
    }
}

// MARK: - The new records of a period

/// ONE new record set in a period — an event of the repository's record walk: the set that strictly beat the running
/// best of one kind of its variation. `kind` is "bestE1RM", "heaviestLoad", "heaviestStackPosition", "bestVolume" or
/// "mostReps"; `date` the day of the set's workout, "yyyy-MM-dd".
struct AgentNewRecord {
    /// The value a new record reached: a weight already in the display unit (best e1RM, heaviest load, best volume),
    /// or a count never converted (most reps, a stack position).
    enum Value {
        case weight(Double)
        case count(Int)
    }

    let exerciseId: String
    let name: String
    let variationKey: String
    /// The variation's display label (`VariationFormatting.entryLabel`).
    let label: String
    let kind: String
    let date: String
    let value: Value

    /// A weight under the unit-named key (`valueKg`/`valueLbs`), a count under `value`.
    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = ["exerciseId": exerciseId, "name": name, "variationKey": variationKey,
                                     "label": label, "kind": kind, "date": date]
        switch value {
        case .weight(let weight): object[unit.key("value")] = weight
        case .count(let count): object["value"] = count
        }
        return object
    }
}

/// The new records of the period a `get_personal_records` call passed: the `period` it used, the TRUE number of new
/// records (`newRecordCount`), the newest of them (`newRecords`, at most `AgentNewRecords.cap`), and — only when the
/// list was cut — `newRecordsNote`.
struct AgentNewRecords {
    /// At most this many new records are listed; the count stays the true total.
    static let cap = 50

    let period: AgentPeriodDays
    let count: Int
    let records: [AgentNewRecord]

    /// The note of a cut list — approved text; nil when every new record is listed.
    var note: String? {
        guard count > records.count else { return nil }
        return "Showing the \(Self.cap) most recent of \(count) new records. Ask for a shorter period to see the others."
    }

    /// The keys this value adds to the tool's payload.
    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = ["period": period.jsonObject, "newRecordCount": count,
                                     "newRecords": records.map { $0.jsonObject(unit: unit) }]
        if let note { object["newRecordsNote"] = note }
        return object
    }
}
