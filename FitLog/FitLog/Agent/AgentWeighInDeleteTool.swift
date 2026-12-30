import Foundation
import SwiftData

/// The weigh-in delete card's payload (feature "coach-figures-from-the-app", decisions 32–34; `delete_weigh_in`): the
/// weigh-in's id, as `get_body_weight` gave it, and the line shown after Confirm, built at propose from the same three
/// parts as the card. Its command is `deleteBodyweightEntries`. Confirm re-reads the weigh-in by this id.
struct DeleteWeighInArgs: Equatable {
    let entryID: String
    let confirmedLine: String
}

/// `delete_weigh_in(entryId)` — Coach's weigh-in delete (decisions 32, 33, 36; docs/features/agent-layer.md "The tools",
/// coach.md "Confirmation cards"). Its descriptor and dispatch line stay in the single tool list in
/// `WriteToolExecutor.swift`. A write tool never writes: it records ONE pending card per call on the turn's sink and
/// answers the model; nothing is deleted at propose. The card's words are `AgentWeighInDeleteWords`; Confirm is
/// `ConfirmedAgentWrite.confirmDeleteWeighIn`, the sole mint site.
enum AgentWeighInDeleteTool {

    /// The tool's name, as the model calls it.
    static let name = "delete_weigh_in"

    /// In order, NO card recorded for any answer but the last: a missing or empty `entryId` → `error`; an `entryId` that
    /// names no stored weigh-in (an unknown UUID, or not a UUID) → `unavailable` with exactly the gone line; otherwise ONE
    /// pending card — command `deleteBodyweightEntries`, payload `deleteWeighIn` — and `awaiting_confirmation` with its
    /// text. The display unit, zone, locale and clock name the weigh-in on the card; each defaults to the device's
    /// (the dispatch passes the executor's display unit), so a test can inject them.
    static func execute(_ args: [String: Any], context: ModelContext, sink: WriteProposalSink, displayUnit: String,
                        timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent,
                        now: Date = Date()) -> String {
        guard let entryID = args["entryId"] as? String, !entryID.isEmpty else {
            return WriteToolExecutor.json(["status": "error", "message": "delete_weigh_in needs entryId"])
        }
        guard let entry = resolve(entryID, in: context) else {
            return WriteToolExecutor.json(["status": "unavailable", "message": AgentWeighInDeleteWords.goneLine])
        }
        let head = AgentWeighInDeleteWords.head(weightKg: entry.weightKg, loggedAt: entry.loggedAt,
                                                displayUnit: displayUnit, timeZone: timeZone, locale: locale, now: now)
        let summary = AgentWeighInDeleteWords.cardText(head: head)
        let payload = DeleteWeighInArgs(entryID: entry.id.uuidString,
                                        confirmedLine: AgentWeighInDeleteWords.confirmedLine(head: head))
        sink.record(WriteProposal(command: .deleteBodyweightEntries, payload: .deleteWeighIn(payload), summary: summary))
        return WriteToolExecutor.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// The stored weigh-in with `entryID`, or nil — not a UUID, no weigh-in with that id, or a fetch that fails (at
    /// Confirm nil refuses the card, so nothing is deleted). Read at propose and again at Confirm.
    static func resolve(_ entryID: String, in context: ModelContext) -> BodyweightEntry? {
        guard let uuid = UUID(uuidString: entryID) else { return nil }
        return (try? context.fetch(FetchDescriptor<BodyweightEntry>(predicate: #Predicate { $0.id == uuid })))?.first
    }
}
