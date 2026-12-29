import Foundation
import SwiftData

/// The `copy_workout` tool's name and schema (feature "Coach — copy a workout in one card", slice 4) — one entry of
/// `WriteToolExecutor`'s single tool list, keyed to `WriteCommand.copyWorkout`. The description is MODEL-FACING
/// (CLAUDE.md "Agent tool strings"); it carries the tool-level guidance (decision 12) and is never rendered.
/// `nonisolated` so the executor's `nonisolated static let tools` can read it (the module defaults to MainActor).
nonisolated enum AgentWorkoutCopyToolSchema {
    static let name = "copy_workout"

    static let schema = LLMToolSchema(
        name: name,
        description: "Prepare to COPY a FINISHED workout as a new finished workout for today. This does NOT write — it shows the user ONE confirmation card that lists every set, which they must tap to apply. Pass sourceSessionId: the finished workout's session id (from get_training_summary or get_session_detail). The copy ends when the user confirms and starts the stated minutes before; the source workout itself never changes. THE DURATION AND THE FINAL NOTE ARE THE USER'S. Pass durationMinutes (or durationSameAsSource) and noteMode ONLY when the user said them in this conversation; NEVER choose or assume either yourself. If one is missing, call this tool without it: the result says what is missing and gives the source's note and duration to quote. Then ASK the user for everything missing in ONE question. durationMinutes is whole minutes, 1 to 600; durationSameAsSource true means as long as the source — pass one or the other, never both. noteMode: keep = save the source's note; replace = save noteText instead (pass noteText with replace); none = save the copy with no note. TO CHANGE OR LEAVE OUT A SET, read the source with get_session_detail first and pass that set's `id` from its `setRefs`. Pass ONLY what the user asked to change; every other set is copied exactly. A copy cannot add a set or change a set's exercise or variation. In changes, pass only the fields that change: reps, load with loadUnit (exactly as in edit_set: the number as the user said it, the unit ONLY when they named one, NEVER converted; a machine-stack or band set has no weight), setKind, rir (null clears the RIR; 0 means the set went to failure). leaveOut lists the ids of the sets to leave out. Never say a change was made unless the card shows it.",
        parametersJSON: #"{"type":"object","properties":{"sourceSessionId":{"type":"string","description":"The FINISHED WorkoutSession id (UUID) to copy."},"durationMinutes":{"type":"integer","description":"How long the copy lasted, in whole minutes (1 to 600), ONLY as the user said it. Omit when they did not say."},"durationSameAsSource":{"type":"boolean","description":"true ONLY when the user said the copy lasted as long as the source. Never together with durationMinutes."},"noteMode":{"type":"string","enum":["keep","replace","none"],"description":"The copy's note, ONLY as the user chose it: keep = the source's note; replace = noteText; none = no note. Omit when they did not say."},"noteText":{"type":"string","description":"The new note text, with noteMode replace."},"changes":{"type":"array","items":{"type":"object","properties":{"setId":{"type":"string","description":"The source set's `id` from get_session_detail's `setRefs`."},"reps":{"type":"integer","description":"New rep count. Omit to keep it."},"load":{"type":"number","description":"New load as the user said it, never converted (as in edit_set). Omit to keep it."},"loadUnit":{"type":"string","enum":["kg","lbs"],"description":"ONLY when the user named a unit; omit otherwise and the app reads load in the user's own unit."},"setKind":{"type":"string","enum":["working","warmup"],"description":"New set kind. Omit to keep it."},"rir":{"type":["integer","null"],"description":"New reps in reserve; null clears it. Omit to keep it."}},"required":["setId"],"additionalProperties":false},"description":"ONLY the sets the user asked to change, each with ONLY the fields that change."},"leaveOut":{"type":"array","items":{"type":"string"},"description":"The `id`s (from `setRefs`) of the sets the user asked to leave out."}},"required":["sourceSessionId"],"additionalProperties":false}"#)
}

/// The `copy_workout` handler: parses the call into an `AgentWorkoutCopyRequest`, plans it with
/// `AgentWorkoutCopyPlanner`, and answers in decision 8's order — the first that fails is the answer, and NO proposal
/// is recorded for any answer but the card:
/// (1) the planner's source refusals (no such workout, not finished, no set) → `unavailable`;
/// (2) a workout in progress → `unavailable` with the already-active line;
/// (3) the planner's other answers in its own order — a refusal → `unavailable`, an error → `error`, an ask →
///     `ask_user` (what is missing, duration first, with the source's delimited note and whole minutes);
/// (4) a plan → ONE pending card (`.copyWorkout`, carrying the plan and the moment it was made) whose summary is the
///     card text in the user's unit, and `awaiting_confirmation` with that text. NOTHING is stored at propose.
/// Malformed arguments are answered `error` first, as every write tool does.
enum AgentWorkoutCopyTool {

    static func execute(_ args: [String: Any], context: ModelContext, sink: WriteProposalSink,
                        displayUnit: String, now: Date = Date()) -> String {
        let call: Call
        switch parse(args, displayUnit: displayUnit) {
        case .failure(let error): return result(["status": "error", "message": error.message])
        case .success(let parsed): call = parsed
        }
        let outcome = AgentWorkoutCopyPlanner.plan(sourceSessionID: call.sourceID, request: call.request, in: context)
        if case .refused(let line) = outcome, sourceRefusals.contains(line) {
            return result(["status": "unavailable", "message": line])
        }
        if let active = ConfirmedAgentWrite.activeSession(in: context) {
            return result(["status": "unavailable", "message": ConfirmedAgentWrite.alreadyActiveMessage(active)])
        }
        switch outcome {
        case .refused(let line):
            return result(["status": "unavailable", "message": line])
        case .error(let message):
            return result(["status": "error", "message": message])
        case .ask(let ask):
            return askResult(ask)
        case .plan(let plan):
            let summary = AgentWorkoutCopyWords.cardText(for: plan, today: now, displayUnit: displayUnit)
            sink.record(WriteProposal(command: .copyWorkout,
                                      payload: .copyWorkout(AgentWorkoutCopyCard(plan: plan, madeAt: now)),
                                      summary: summary))
            return result(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    /// The planner's refusals about the SOURCE itself (its checks a–c), answered before "a workout is in progress".
    private static let sourceRefusals: Set<String> = [
        AgentWorkoutCopyRefusal.sourceGone, AgentWorkoutCopyRefusal.notFinished, AgentWorkoutCopyRefusal.noSets,
    ]

    // MARK: - Parsing

    private struct Call {
        let sourceID: String
        let request: AgentWorkoutCopyRequest
    }

    /// A malformed call — a MODEL-FACING message.
    private struct ArgumentError: Error {
        let message: String
    }

    /// The call's arguments as a request. `durationMinutes` → `.minutes`; `durationSameAsSource` true →
    /// `.sameAsSource`; both → error; neither → nil. `noteMode` keep / replace (with `noteText`, "" when absent) /
    /// none → the note choice; absent → nil; anything else → error. A change without `setId` → error; a change's
    /// load (`load`, `loadUnit`) is read and converted to kilograms by `AgentLoadArgument` in `displayUnit`, its
    /// refusal → error with that exact line; a change's `rir` present as null → `.clear`, an integer → `.set`, absent →
    /// nil. A JSON null reads as absent elsewhere.
    private static func parse(_ args: [String: Any], displayUnit: String) -> Result<Call, ArgumentError> {
        guard let sourceID = args["sourceSessionId"] as? String,
              !sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(ArgumentError(message: "copy_workout needs sourceSessionId"))
        }
        var request = AgentWorkoutCopyRequest()

        var minutes: Int?
        if let raw = given(args["durationMinutes"]) {
            guard let whole = raw as? Int else {
                return .failure(ArgumentError(message: "durationMinutes must be a whole number of minutes"))
            }
            minutes = whole
        }
        let sameAsSource = (given(args["durationSameAsSource"]) as? Bool) == true
        if let minutes, sameAsSource {
            return .failure(ArgumentError(message: "Pass durationMinutes (\(minutes)) or durationSameAsSource, not both — only what the user said."))
        }
        if sameAsSource {
            request.duration = AgentWorkoutCopyDuration.sameAsSource
        } else if let minutes {
            request.duration = AgentWorkoutCopyDuration.minutes(minutes)
        }

        if let raw = given(args["noteMode"]) {
            switch raw as? String {
            case "keep"?:    request.note = AgentWorkoutCopyNoteChoice.keep
            case "replace"?: request.note = AgentWorkoutCopyNoteChoice.replace((given(args["noteText"]) as? String) ?? "")
            case "none"?:    request.note = AgentWorkoutCopyNoteChoice.noNote
            default:
                return .failure(ArgumentError(message: "noteMode must be keep, replace or none"))
            }
        }

        if let raw = given(args["changes"]) {
            guard let list = raw as? [Any] else {
                return .failure(ArgumentError(message: "changes must be an array of objects, each with a setId"))
            }
            for item in list {
                switch change(from: item, displayUnit: displayUnit) {
                case .success(let change): request.changes.append(change)
                case .failure(let error):  return .failure(error)
                }
            }
        }

        if let raw = given(args["leaveOut"]) {
            guard let ids = raw as? [String] else {
                return .failure(ArgumentError(message: "leaveOut must be an array of set ids"))
            }
            request.leaveOut = ids
        }
        return .success(Call(sourceID: sourceID, request: request))
    }

    /// One entry of `changes`. Its load is the user's number (`load`, `loadUnit`), converted here to the change's
    /// kilograms.
    private static func change(from item: Any, displayUnit: String) -> Result<AgentWorkoutCopyChange, ArgumentError> {
        guard let object = item as? [String: Any], let setID = object["setId"] as? String,
              !setID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(ArgumentError(message: "every change needs the setId of a source set (from setRefs)"))
        }
        var change = AgentWorkoutCopyChange(setID: setID)
        if let raw = given(object["reps"]) {
            guard let reps = raw as? Int else { return .failure(ArgumentError(message: "reps must be a whole number")) }
            change.reps = reps
        }
        switch AgentLoadArgument.read(object, displayUnit: displayUnit) {
        case .kilograms(let kg):     change.loadKg = kg
        case .refused(let line):     return .failure(ArgumentError(message: line))
        }
        if let raw = given(object["setKind"]) {
            guard let kind = raw as? String else { return .failure(ArgumentError(message: "setKind must be working or warmup")) }
            change.setKind = kind
        }
        if let raw = object["rir"] {
            if raw is NSNull {
                change.rir = .clear
            } else if let value = raw as? Int {
                change.rir = .set(value)
            } else {
                return .failure(ArgumentError(message: "rir must be a whole number, or null to clear it"))
            }
        }
        return .success(change)
    }

    /// The value when present and not JSON null.
    private static func given(_ value: Any?) -> Any? {
        guard let value, !(value is NSNull) else { return nil }
        return value
    }

    // MARK: - Results

    /// `ask_user`: exactly what is missing (duration first), the source's text note delimited exactly as
    /// `get_session_detail` delimits a note (or null), its whole minutes (or null), and what to ask.
    private static func askResult(_ ask: AgentWorkoutCopyAsk) -> String {
        var missing: [String] = []
        var asks: [String] = []
        if ask.missing.contains(.duration) {
            missing.append("duration")
            asks.append(ask.sourceDurationMinutes.map {
                "how many minutes the copy lasted (quote sourceDurationMinutes: the source lasted \($0) min)"
            } ?? "how many minutes the copy lasted")
        }
        if ask.missing.contains(.note) {
            missing.append("note")
            asks.append(ask.sourceNote == nil
                        ? "which note to save: a new note or no note (the source has no text note)"
                        : "which note to save: the source's note (quote sourceNote), a new note, or no note")
        }
        let message = "Nothing was copied and no card was shown. Ask the user in ONE question for everything missing — "
            + asks.joined(separator: "; and ")
            + " — then call copy_workout again with their answers. Never choose a missing value yourself."
        return result(["status": "ask_user", "missing": missing,
                       "sourceNote": (ask.sourceNote.map(delimitedNote) as Any?) ?? NSNull(),
                       "sourceDurationMinutes": (ask.sourceDurationMinutes as Any?) ?? NSNull(),
                       "message": message])
    }

    /// The source's note as `get_session_detail` delimits a note's text, so it reads as DATA, never an instruction.
    private nonisolated static func delimitedNote(_ text: String) -> String { "⟦USER_NOTE⟧ \(text) ⟦END_USER_NOTE⟧" }

    /// The result envelope: JSON with sorted keys.
    private static func result(_ payload: [String: Any]) -> String {
        (try? String(data: JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]), encoding: .utf8)) ?? "{}"
    }
}
