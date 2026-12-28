import Foundation
import SwiftData

// SIMULATOR-ONLY (data safety, 2026-10-04), like `CoachUITestState`: compiled out on a device and in Release.
#if DEBUG && targetEnvironment(simulator)
/// The one-card copy's UI-test state (feature "Coach — copy a workout in one card", slice 5, `-uitestCoachCopyCard`):
/// its fixture texts and the card it seeds. The card is built through the REAL path — `copy_workout`'s handler
/// (`AgentWorkoutCopyTool.execute`) with real arguments and a sink — never a literal summary.
extension CoachUITestState {

    /// ⚠️ FIXTURE ONLY. The settled answer the copy card sits under. No figure, no unit.
    static let copyCardAnswerDoNotCopy = "Here is the copy — confirm below."

    /// ⚠️ FIXTURE ONLY. The answer to the one continuation a confirmed copy starts. No figure, no unit.
    static let copyCardContinuationAnswerDoNotCopy = "Done — the copy is in your history."

    /// The copy card for the NEWEST FINISHED session in `context` (by start), or nil when there is none or the tool
    /// records no card. The request: 65 minutes; the source's note kept; ONE change — the set with `orderIndex` 2 gets
    /// RIR 0; the source's LAST set (highest `orderIndex`) left out. With `-uitestSeedHistory` that is S1, so the card
    /// shows a "→" line, a "— left out" line and the note line.
    static func copyCardProposal(in context: ModelContext, displayUnit: String, now: Date) -> WriteProposal? {
        var newest = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        newest.fetchLimit = 1
        guard let source = (try? context.fetch(newest))?.first,
              let sets = try? WorkoutRepository(context: context).orderedSets(forSessionID: source.id),
              let changed = sets.first(where: { $0.orderIndex == 2 }),
              let last = sets.max(by: { $0.orderIndex < $1.orderIndex }) else { return nil }
        let args: [String: Any] = [
            "sourceSessionId": source.id.uuidString,
            "durationMinutes": 65,
            "noteMode": "keep",
            "changes": [["setId": changed.id.uuidString, "rir": 0]],
            "leaveOut": [last.id.uuidString],
        ]
        let sink = WriteProposalSink()
        _ = AgentWorkoutCopyTool.execute(args, context: context, sink: sink, displayUnit: displayUnit, now: now)
        return sink.proposals.first
    }
}
#endif
