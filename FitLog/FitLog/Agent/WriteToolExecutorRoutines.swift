import Foundation
import SwiftData

/// The routine-entry write tools of `WriteToolExecutor` — `add_entry`, `remove_entry` and `reorder_entries`, moved word
/// for word out of `WriteToolExecutor.swift` (only their access level changed) — and the routine cards (feature
/// "coach-cards-whole-request", decisions 13–15): `create_routine` with its exercises, and `add_entries`. Their
/// descriptors and dispatch lines stay in the single tool list in `WriteToolExecutor.swift`. A write tool never writes:
/// it records a proposal on the turn's sink and answers the model.
extension WriteToolExecutor {

    // MARK: - Routine entries (Family 4, B2)

    /// add_entry (B2) — re-resolve the parent routine (gone → `.rejected`), run the attributes→key pipeline
    /// (`RoutineEntryKeyBuilder` → the shared `VariationKeyValidator`: unknown exercise / unknown or MISSING
    /// dimension / illegal value → `.rejected` — never default-filled; the model never authors the key), else a
    /// pending confirm card naming the entry. Re-checked on confirm.
    func addEntry(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty
        else { return Self.json(["status": "error", "message": "add_entry needs routineId and exerciseId"]) }
        let attributes = (args["attributes"] as? [String: String]) ?? [:]
        let addArgs = AddEntryArgs(routineID: routineID, exerciseID: exerciseID, attributes: attributes)
        guard let routine = ConfirmedAgentWrite.resolveRoutine(RoutineTargetArgs(routineID: routineID), in: context) else {
            let msg = ConfirmedAgentWrite.routineGoneMessage
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        switch RoutineEntryKeyBuilder.build(exerciseID: exerciseID, attributes: attributes) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .built(let variationKey):
            let summary = ConfirmedAgentWrite.summaryForAddEntry(routine: routine, exerciseID: exerciseID, variationKey: variationKey)
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    /// remove_entry (B2) — re-resolve the entry AND enforce the cross-routine scoping guard (the entry must
    /// belong to the named routine). Gone / mismatch → `.rejected` card, no write. Re-checked on confirm.
    func removeEntry(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let entryID = args["entryId"] as? String, !entryID.isEmpty
        else { return Self.json(["status": "error", "message": "remove_entry needs routineId and entryId"]) }
        let rmArgs = RemoveEntryArgs(routineID: routineID, entryID: entryID)
        guard let entry = ConfirmedAgentWrite.resolveRoutineEntry(entryID, in: context),
              let routineUUID = UUID(uuidString: routineID), entry.routineID == routineUUID,
              let routine = ConfirmedAgentWrite.resolveRoutine(RoutineTargetArgs(routineID: routineID), in: context)
        else {
            let msg = ConfirmedAgentWrite.routineEntryGoneMessage
            sink.record(WriteProposal(command: .removeRoutineEntry, payload: .removeEntry(rmArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForRemoveEntry(routine: routine, entry: entry)
        sink.record(WriteProposal(command: .removeRoutineEntry, payload: .removeEntry(rmArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// reorder_entries (B2) — the per-routine permutation guard (`ConfirmedAgentWrite.resolveReorderEntries`)
    /// is enforced up front so the model hears a reject NOW, and re-run on confirm. Gone routine / missing /
    /// extra / duplicate / foreign id → `.rejected` card, no write. Else the card lists the new order by label.
    func reorderEntries(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let ids = args["orderedEntryIds"] as? [String], !ids.isEmpty
        else { return Self.json(["status": "error", "message": "reorder_entries needs routineId and orderedEntryIds"]) }
        let reArgs = ReorderEntriesArgs(routineID: routineID, orderedEntryIDs: ids)
        switch ConfirmedAgentWrite.resolveReorderEntries(reArgs, in: context) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .reorderRoutineEntries, payload: .reorderEntries(reArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .ordered(let entries):
            let summary = ConfirmedAgentWrite.summaryForReorderEntries(entries)
            sink.record(WriteProposal(command: .reorderRoutineEntries, payload: .reorderEntries(reArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    // MARK: - The routine cards (decisions 13–15)

    /// `create_routine` with ONE entry or more (decision 13), called after today's name checks passed (a missing name,
    /// a blank name and a taken name are answered as they always were). In order, the first failure is the answer and
    /// NO card is recorded for it: an entry without `exerciseId` (or `entries` that is not a list of objects) → `error`;
    /// each entry in order through `RoutineEntryKeyBuilder` — the first it refuses → `rejected` with the builder's
    /// message, `entryIndex` (from 1) and `exerciseId`. Otherwise ONE pending card: command `createRoutineWithEntries`,
    /// the routine card's text, and `awaiting_confirmation` with the same text. Nothing is stored at propose.
    /// nil when `entries` is absent or empty: the caller then makes today's card, exactly as before.
    func createRoutineWithEntries(_ args: [String: Any], name: String) -> String? {
        let entries: [AgentRoutineCardEntry]
        switch AgentRoutineCardEntriesArgument.parse(args["entries"]) {
        case .absent:
            return nil
        case .malformed:
            return Self.json(["status": "error",
                              "message": "create_routine: each entry needs an exerciseId (and attributes as add_entry takes them)"])
        case .entries(let list):
            guard !list.isEmpty else { return nil }
            entries = list
        }
        let keyed: [AgentRoutineCardKeyedEntry]
        switch Self.keyAtPropose(entries) {
        case .refused(let result): return result
        case .keyed(let built):    keyed = built
        }
        let summary = AgentRoutineCardWords.routineCardText(name: name, entries: keyed)
        sink.record(WriteProposal(command: .createRoutineWithEntries,
                                  payload: .createRoutineWithEntries(CreateRoutineWithEntriesArgs(name: name, entries: entries)),
                                  summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// add_entries (decision 14) — several exercises for ONE routine. In order, the first failure is the answer and NO
    /// card is recorded for any answer but the last two: a missing `routineId`, `entries` missing or empty, or an entry
    /// without `exerciseId` → `error`; the routine gone → `unavailable` with the routine-gone line (unlike add_entry,
    /// which records its refused card); each entry through the key builder → `rejected` with its message, `entryIndex`
    /// and `exerciseId`. Exactly ONE entry → exactly add_entry's pending card; two or more → ONE pending card, command
    /// `addRoutineEntries`, the add-exercises card's text; `awaiting_confirmation` with that text. Nothing is stored.
    func addEntries(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              case .entries(let entries) = AgentRoutineCardEntriesArgument.parse(args["entries"]), !entries.isEmpty
        else {
            return Self.json(["status": "error",
                              "message": "add_entries needs routineId and entries — each entry with an exerciseId"])
        }
        guard let routine = ConfirmedAgentWrite.resolveRoutine(RoutineTargetArgs(routineID: routineID), in: context) else {
            return Self.json(["status": "unavailable", "message": ConfirmedAgentWrite.routineGoneMessage])
        }
        let keyed: [AgentRoutineCardKeyedEntry]
        switch Self.keyAtPropose(entries) {
        case .refused(let result): return result
        case .keyed(let built):    keyed = built
        }
        if entries.count == 1, let only = entries.first, let key = keyed.first {
            // One entry: exactly add_entry's card (command, payload and words).
            let addArgs = AddEntryArgs(routineID: routineID, exerciseID: only.exerciseID, attributes: only.attributes)
            let summary = ConfirmedAgentWrite.summaryForAddEntry(routine: routine, exerciseID: key.exerciseID,
                                                                 variationKey: key.variationKey)
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
        let summary = AgentRoutineCardWords.addCardText(routine: routine.name, entries: keyed)
        sink.record(WriteProposal(command: .addRoutineEntries,
                                  payload: .addRoutineEntries(AddRoutineEntriesArgs(routineID: routineID, entries: entries)),
                                  summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// The propose-time keys of a routine card's entries.
    private enum ProposeKeys {
        case keyed([AgentRoutineCardKeyedEntry])
        case refused(String)   // the `rejected` answer — NO card is recorded
    }

    /// Each entry in order through `RoutineEntryKeyBuilder`: the keyed entries, or — at the FIRST it refuses — the
    /// `rejected` answer with the builder's message, `entryIndex` (from 1) and `exerciseId`.
    private static func keyAtPropose(_ entries: [AgentRoutineCardEntry]) -> ProposeKeys {
        var keyed: [AgentRoutineCardKeyedEntry] = []
        for (index, entry) in entries.enumerated() {
            switch RoutineEntryKeyBuilder.build(exerciseID: entry.exerciseID, attributes: entry.attributes) {
            case .rejected(let message):
                return .refused(jsonObject(["status": "rejected", "message": message,
                                            "entryIndex": index + 1, "exerciseId": entry.exerciseID]))
            case .built(let key):
                keyed.append(AgentRoutineCardKeyedEntry(exerciseID: entry.exerciseID, variationKey: key))
            }
        }
        return .keyed(keyed)
    }
}
