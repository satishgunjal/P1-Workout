import Foundation
import SwiftData

/// The sets card's tool, `log_sets` (feature "coach-cards-whole-request", decisions 18–19). Its descriptor and dispatch
/// line stay in the single tool list in `WriteToolExecutor.swift`. A write tool never writes: it records a proposal on
/// the turn's sink and answers the model. Its words are `AgentSetsCardWords`.
extension WriteToolExecutor {

    /// The model-facing answer to `log_sets` for a FINISHED workout's id.
    static let logSetsFinishedWorkoutMessage =
        "log_sets adds sets only to the workout in progress, and that workout has finished. A set for a FINISHED workout goes through log_set, one at a time."

    /// log_sets (decision 18) — several sets of the workout in progress. In order, the first failure is the answer and
    /// NO card is recorded for any answer but the last two: a missing `sessionId`, `sets` missing, empty or not a list
    /// of objects, or a set without `exerciseId`, `variationKey` or `reps` → `error`; a FINISHED workout's id → `error`
    /// naming log_set; then each set in order, exactly as `log_set` checks one for the workout in progress — a failed
    /// `ConfirmedAgentWrite.resolve` → `unavailable` with log_set's message and `setIndex` (from 1); a key
    /// `VariationKeyValidator` refuses → `rejected` with its message, `exerciseId`, `dimensions` and `setIndex`; a key
    /// that differs only in formatting is tidied to the canonical key. Exactly ONE set → exactly log_set's pending card;
    /// two or more → ONE pending card, command `logSets`, the sets in the given order, the sets card's text;
    /// `awaiting_confirmation` with that text. Nothing is stored at propose.
    func logSets(_ args: [String: Any], displayUnit: String) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty,
              let sets = LogSetsArgument.parse(args["sets"], sessionID: sessionID)
        else {
            return Self.json(["status": "error",
                              "message": "log_sets needs sessionId and sets — each set with exerciseId, variationKey and reps"])
        }
        if AgentPastWorkoutAdds.finishedDate(sessionID: sessionID, in: context) != nil {
            return Self.json(["status": "error", "message": Self.logSetsFinishedWorkoutMessage])
        }
        var canonical: [LogSetArgs] = []
        for (index, set) in sets.enumerated() {
            if case .failure(let error) = ConfirmedAgentWrite.resolve(set, in: context) {
                return Self.jsonObject(["status": "unavailable", "message": String(describing: error), "setIndex": index + 1])
            }
            switch VariationKeyValidator.validate(set.variationKey, exerciseID: set.exerciseID) {
            case .canonical(let key):
                canonical.append(LogSetArgs(
                    sessionID: sessionID, exerciseID: set.exerciseID, variationKey: key,
                    reps: set.reps, rir: set.rir, setKind: set.setKind, loadKg: set.loadKg))
            case .refused(let refusal):
                return Self.jsonObject([
                    "status": "rejected", "message": refusal.message, "exerciseId": set.exerciseID,
                    "dimensions": refusal.dimensions.map { ["key": $0.key, "label": $0.label, "options": $0.options] },
                    "setIndex": index + 1,
                ])
            }
        }
        if canonical.count == 1, let only = canonical.first {
            // One set: exactly log_set's card for the workout in progress (command, payload and words).
            let summary = ConfirmedAgentWrite.summary(for: only, displayUnit: displayUnit)
            sink.record(WriteProposal(command: .logSet, payload: .logSet(only), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
        let summary = AgentSetsCardWords.cardText(sets: canonical, displayUnit: displayUnit)
        sink.record(WriteProposal(command: .logSets, payload: .logSets(LogSetsArgs(sessionID: sessionID, sets: canonical)),
                                  summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }
}
