import Foundation

/// One exercise of a routine card (feature "coach-cards-whole-request", decisions 13–16): its RESOLVED id and the
/// chosen option for every dimension, exactly as `add_entry` takes them. The canonical key is built from these by
/// `RoutineEntryKeyBuilder` at propose and again at the tap; the model never authors a key.
struct AgentRoutineCardEntry: Codable, Equatable {
    let exerciseID: String
    let attributes: [String: String]
}

/// An entry the key builder accepted: its exercise and its canonical `variationKey` — what the executor stores.
struct AgentRoutineCardKeyedEntry: Equatable {
    let exerciseID: String
    let variationKey: String
}

/// The routine card's payload (`create_routine` with one entry or more): the trimmed name and the entries in order.
struct CreateRoutineWithEntriesArgs: Codable, Equatable {
    let name: String
    let entries: [AgentRoutineCardEntry]
}

/// The add-exercises card's payload (`add_entries` with two entries or more): the routine's id and the entries in order.
struct AddRoutineEntriesArgs: Codable, Equatable {
    let routineID: String
    let entries: [AgentRoutineCardEntry]
}

/// The `entries` argument of `create_routine` and `add_entries` as the model sent it.
enum AgentRoutineCardEntriesArgument: Equatable {
    /// No `entries` (absent or null).
    case absent
    /// A list of objects, each with an `exerciseId`; `attributes` as add_entry reads them (absent or not all strings → none).
    case entries([AgentRoutineCardEntry])
    /// Not a list, or an entry that is not an object or has no `exerciseId` — an `error` answer, no card.
    case malformed

    static func parse(_ raw: Any?) -> AgentRoutineCardEntriesArgument {
        guard let raw, !(raw is NSNull) else { return .absent }
        guard let list = raw as? [Any] else { return .malformed }
        var entries: [AgentRoutineCardEntry] = []
        for item in list {
            guard let object = item as? [String: Any],
                  let exerciseID = object["exerciseId"] as? String, !exerciseID.isEmpty else { return .malformed }
            entries.append(AgentRoutineCardEntry(exerciseID: exerciseID,
                                                 attributes: (object["attributes"] as? [String: String]) ?? [:]))
        }
        return .entries(entries)
    }
}

extension AgentRoutineCardEntry {
    /// The entries keyed at the TAP, in the card's order, or nil when any of them is no longer valid: its exercise is no
    /// longer in the library (`ExerciseCatalog.exercise(id:)` — built-in and custom, archived included) or the key
    /// builder now refuses its options. The confirm functions answer nil with the out-of-date line and write nothing.
    static func keyedAtTap(_ entries: [AgentRoutineCardEntry]) -> [AgentRoutineCardKeyedEntry]? {
        var keyed: [AgentRoutineCardKeyedEntry] = []
        for entry in entries {
            guard ExerciseCatalog.exercise(id: entry.exerciseID) != nil,
                  case .built(let key) = RoutineEntryKeyBuilder.build(exerciseID: entry.exerciseID,
                                                                      attributes: entry.attributes)
            else { return nil }
            keyed.append(AgentRoutineCardKeyedEntry(exerciseID: entry.exerciseID, variationKey: key))
        }
        return keyed
    }
}
