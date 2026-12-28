import Foundation
import SwiftData

// SIMULATOR-ONLY (data safety, 2026-10-04), like `CoachUITestState`: compiled out on a device and in Release.
#if DEBUG && targetEnvironment(simulator)
/// The routine card's UI-test state (feature "coach-cards-whole-request", slice 3, `-uitestCoachRoutineCard`): its
/// fixture answer and the card it seeds. The card is recorded by the REAL `create_routine` handler
/// (`WriteToolExecutor.createRoutine` with real arguments and a sink) — never a literal summary. Nothing is seeded in
/// the store: every `-uitest…` launch starts from an empty one (`UITestSeed`'s central reset), so no routine there can
/// hold the name "Push Day" and make the handler refuse.
extension CoachUITestState {

    /// ⚠️ FIXTURE ONLY. The settled answer the routine card sits under. No figure, no unit.
    static let routineCardAnswerDoNotCopy = "Here is the routine — confirm below."

    /// The pending routine card for "Push Day" with Bench Press (Flat, Barbell), Overhead Press (Standing, Barbell) and
    /// Dip, as `create_routine` records it in `context`; nil when the handler records no pending card.
    @MainActor
    static func routineCardProposal(in context: ModelContext) -> WriteProposal? {
        let entries: [[String: Any]] = [
            ["exerciseId": "bench_press", "attributes": ["angle": "Flat", "equipment": "Barbell"]],
            ["exerciseId": "overhead_press", "attributes": ["position": "Standing", "equipment": "Barbell"]],
            ["exerciseId": "dip"],
        ]
        let args: [String: Any] = ["name": "Push Day", "entries": entries]
        let sink = WriteProposalSink()
        _ = WriteToolExecutor(context: context, sink: sink).createRoutine(args)
        return sink.proposals.first { $0.state == .pending }
    }
}
#endif
