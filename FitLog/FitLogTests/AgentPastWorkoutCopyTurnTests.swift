import XCTest
@testable import FitLog

/// `AgentPastWorkoutCopyTurn.droppingFinishedWorkoutCards` (feature "coach-edit-finished-workout", slice 4, review
/// finding R4-1:F1): a copy continuation turn keeps no card for a FINISHED workout. Pure — no store.
@MainActor
final class AgentPastWorkoutCopyTurnTests: XCTestCase {

    private let date = "Mon · Nov 23"

    private func card(_ command: WriteCommand, _ payload: WriteProposal.Payload, dated: Bool) -> WriteProposal {
        WriteProposal(command: command, payload: payload, summary: "card", finishedWorkoutDate: dated ? date : nil)
    }

    /// The four set cards, dated or not.
    private func setCards(dated: Bool) -> [WriteProposal] {
        let target = SetTargetArgs(setID: UUID().uuidString)
        return [
            card(.logSet, .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                                             variationKey: "bench_press|angle=flat|equipment=barbell",
                                             reps: 5, rir: nil, setKind: "working", loadKg: 60)), dated: dated),
            card(.updateSetRIR, .setRIR(SetRIRArgs(target: target, rir: 1)), dated: dated),
            card(.updateSet, .editSet(SetEditArgs(target: target, loadKg: nil, reps: 9, setKind: nil, loadMode: nil)),
                 dated: dated),
            card(.deleteSet, .deleteSet(target), dated: dated),
        ]
    }

    /// PLANT: keep a dated card of any of the four commands, or reorder the kept cards → RED.
    func testDropsEveryDatedCard_keepsUndatedCardsInOrder() {
        let dated = setCards(dated: true)
        let undated = setCards(dated: false)
        let finish = card(.finishSession, .finishSession(SessionTargetArgs(sessionID: UUID().uuidString)), dated: false)
        let mixed = [dated[0], undated[0], dated[1], undated[1], finish, dated[2], undated[2], dated[3], undated[3]]

        let kept = AgentPastWorkoutCopyTurn.droppingFinishedWorkoutCards(mixed)

        XCTAssertEqual(kept.map(\.id), [undated[0].id, undated[1].id, finish.id, undated[2].id, undated[3].id])
        XCTAssertTrue(AgentPastWorkoutCopyTurn.droppingFinishedWorkoutCards(dated).isEmpty, "all four dated cards go")
        XCTAssertEqual(AgentPastWorkoutCopyTurn.droppingFinishedWorkoutCards(undated), undated, "undated cards stay")
    }
}
