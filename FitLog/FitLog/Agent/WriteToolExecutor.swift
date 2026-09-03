import Foundation
import SwiftData

/// A prepared, not-yet-executed agent write awaiting the user's tap (Phase 5.3 write-tools Slice 1).
/// Rides on `CoachModel.Exchange.pendingWrite` exactly as `proposedMemory` rides on it — set on settle,
/// cleared on Confirm (only after the write succeeds) or Cancel; TRANSIENT (never resurrected on reload).
struct WriteProposal: Equatable {
    /// The durable args the confirm-tap re-resolves, one case per write tool. Extending the idiom (Slice 1's
    /// single `LogSetArgs` field) rather than adding a parallel optional — `command` and `payload` stay in
    /// lockstep, and `CoachModel.confirmWrite` switches this exhaustively.
    enum Payload: Equatable {
        case logSet(LogSetArgs)          // Slice 1 — append a new set to the active session
        case setRIR(SetRIRArgs)          // Slice 3b-1a — change an EXISTING set's RIR (id-only target)
    }
    let command: WriteCommand
    let payload: Payload
    let summary: String            // Swift-built, display-unit — the card's human-readable line
}

/// The confirm SEAM: the write tool stashes its proposal here DURING the turn; `CoachModel` reads it on settle
/// and attaches it to the new exchange (mirroring how `proposedMemory` is parsed from the answer on settle).
/// One sink per turn; last write wins (Slice 1 proposes at most one).
@MainActor final class WriteProposalSink {
    private(set) var proposal: WriteProposal?
    func record(_ proposal: WriteProposal) { self.proposal = proposal }
}

/// The agent's WRITE tools (Phase 5.3 write-tools Slice 1) — SEPARATE from the read `AgentToolRegistry`, which
/// is untouched. A write tool does NOT write: it builds `WriteArgs` from the model's JSON, records a
/// `WriteProposal` on the sink, and returns an "awaiting confirmation" result. The write happens only on the
/// user's Confirm tap (bail-and-restart), which re-resolves and runs the executor directly — no new LLM round.
///
/// **Single-sourced tool list** — one descriptor per tool keyed to a `WriteCommand`; no parallel
/// schema-array-plus-switch (the read-registry shape this deliberately does NOT copy).
@MainActor struct WriteToolExecutor: ToolExecutor {
    private let context: ModelContext
    private let sink: WriteProposalSink
    private let displayUnitProvider: DisplayUnitProviding

    init(context: ModelContext, sink: WriteProposalSink,
         displayUnitProvider: DisplayUnitProviding = UserDefaultsDisplayUnitProvider()) {
        self.context = context
        self.sink = sink
        self.displayUnitProvider = displayUnitProvider
    }

    /// One descriptor per write tool — identity + schema, keyed to its `WriteCommand`.
    private struct Descriptor {
        let command: WriteCommand
        let name: String
        let schema: LLMToolSchema
    }

    // `nonisolated` so the `nonisolated` accessors below (`schemas`/`handles`) can read it — mirrors
    // `AgentToolRegistry.schemas` (also a `nonisolated static let`). Pure value types (WriteCommand + String +
    // LLMToolSchema), no main-actor-isolated members, so nonisolated is sound.
    private nonisolated static let tools: [Descriptor] = [
        Descriptor(
            command: .logSet,
            name: "log_set",
            schema: LLMToolSchema(
                name: "log_set",
                description: "Prepare to log ONE set to the user's ACTIVE workout session. This does NOT write — it shows the user a confirmation card they must tap to apply. Pass the session's id, the exercise id and its canonical variationKey (resolve names with resolve_exercise first), reps, and the load in the user's own unit is NOT accepted here — pass loadKg (kilograms, the app's internal unit; positive added load, 0 for bodyweight). Do not compute orderIndex or load mode; the app does that on confirm.",
                parametersJSON: #"{"type":"object","properties":{"sessionId":{"type":"string","description":"The active WorkoutSession id (UUID)."},"exerciseId":{"type":"string"},"variationKey":{"type":"string"},"reps":{"type":"integer"},"rir":{"type":"integer","description":"Optional reps-in-reserve."},"setKind":{"type":"string","enum":["working","warmup"],"description":"Defaults to working."},"loadKg":{"type":"number","description":"Load in KILOGRAMS (internal unit). Omit or 0 for bodyweight."}},"required":["sessionId","exerciseId","variationKey","reps"],"additionalProperties":false}"#)),
        Descriptor(
            command: .updateSetRIR,
            name: "change_set_rir",
            schema: LLMToolSchema(
                name: "change_set_rir",
                description: "Prepare to change the reps-in-reserve (RIR) of ONE existing logged set. This does NOT write — it shows the user a confirmation card naming the target set (its exercise, load and reps) which they must tap to apply. Pass the set's id (from a set the tools already showed you) and the new rir. Send rir as null to CLEAR the RIR. The app re-reads the set when the user confirms, so if it was deleted meanwhile nothing is written.",
                parametersJSON: #"{"type":"object","properties":{"setId":{"type":"string","description":"The existing WorkoutSet id (UUID)."},"rir":{"type":["integer","null"],"description":"New reps-in-reserve; null clears it."}},"required":["setId","rir"],"additionalProperties":false}"#))
    ]

    nonisolated var schemas: [LLMToolSchema] { Self.tools.map(\.schema) }

    /// True when this executor owns `name` (the composite uses it to route).
    nonisolated func handles(_ name: String) -> Bool { Self.tools.contains { $0.name == name } }

    func execute(name: String, argumentsJSON: String) async throws -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] ?? [:]
        switch name {
        case "log_set":        return logSet(args)
        case "change_set_rir": return changeSetRIR(args)
        default:               return Self.json(["status": "error", "message": "unknown write tool '\(name)'"])
        }
    }

    /// log_set (Slice 1) — validate ids, build the append args, record a proposal (no write).
    private func logSet(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty,
              let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty,
              let variationKey = args["variationKey"] as? String, !variationKey.isEmpty,
              let reps = args["reps"] as? Int
        else { return Self.json(["status": "error", "message": "log_set needs sessionId, exerciseId, variationKey, reps"]) }

        let logArgs = LogSetArgs(
            sessionID: sessionID, exerciseID: exerciseID, variationKey: variationKey,
            reps: reps, rir: args["rir"] as? Int, setKind: (args["setKind"] as? String) ?? "working",
            loadKg: args["loadKg"] as? Double)

        // Validate the ids up front so the model hears "unavailable" now, not only on the tap.
        if case .failure(let error) = ConfirmedAgentWrite.resolve(logArgs, in: context) {
            return Self.json(["status": "unavailable", "message": String(describing: error)])
        }

        let summary = ConfirmedAgentWrite.summary(for: logArgs, displayUnit: displayUnitProvider.displayUnit)
        sink.record(WriteProposal(command: .logSet, payload: .logSet(logArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// change_set_rir (Slice 3b-1a) — id-only target + new RIR (`rir` null/absent = clear). Re-resolves the
    /// set NOW so the card's summary reads the LIVE exercise/load/reps (never a snapshot); a set that is
    /// already gone at propose time returns `unavailable` rather than recording a doomed card.
    private func changeSetRIR(_ args: [String: Any]) -> String {
        guard let setID = args["setId"] as? String, !setID.isEmpty else {
            return Self.json(["status": "error", "message": "change_set_rir needs setId"])
        }
        let newRIR = args["rir"] as? Int   // null/absent → nil = clear the RIR
        let target = SetTargetArgs(setID: setID)
        guard let set = ConfirmedAgentWrite.resolveSet(target, in: context) else {
            return Self.json(["status": "unavailable", "message": "no set with id '\(setID)'"])
        }
        let summary = ConfirmedAgentWrite.summaryForSetRIR(
            set: set, newRIR: newRIR, displayUnit: displayUnitProvider.displayUnit)
        sink.record(WriteProposal(command: .updateSetRIR, payload: .setRIR(SetRIRArgs(target: target, rir: newRIR)),
                                  summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// A tiny status-JSON helper (the write tools return the same three-state shape as the read `ToolResult`,
    /// plus `awaiting_confirmation`; kept local so the read registry stays untouched).
    private static func json(_ payload: [String: String]) -> String {
        (try? String(data: JSONSerialization.data(withJSONObject: payload), encoding: .utf8)) ?? "{}"
    }
}

/// The loop's single `toolExecutor`: the untouched READ registry plus the WRITE executor. `schemas` merges
/// both; `execute` routes by name (write tools first). Read-registry construction stays `AgentToolRegistry(context:)`
/// — the confirm seam (`sink`) is injected only into the write executor.
@MainActor struct CompositeToolExecutor: ToolExecutor {
    let read: AgentToolRegistry
    let write: WriteToolExecutor
    /// Merged at construction (both sides' `schemas` are nonisolated); a `nonisolated let` so it satisfies the
    /// protocol's nonisolated `schemas` requirement exactly as `AgentToolRegistry` does.
    nonisolated let schemas: [LLMToolSchema]

    init(read: AgentToolRegistry, write: WriteToolExecutor) {
        self.read = read
        self.write = write
        self.schemas = read.schemas + write.schemas
    }

    func execute(name: String, argumentsJSON: String) async throws -> String {
        if write.handles(name) { return try await write.execute(name: name, argumentsJSON: argumentsJSON) }
        return try await read.execute(name: name, argumentsJSON: argumentsJSON)
    }
}
