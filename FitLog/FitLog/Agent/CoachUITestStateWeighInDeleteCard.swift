import Foundation
import SwiftData

// SIMULATOR-ONLY (data safety, 2026-10-04), like `CoachUITestState`: compiled out on a device and in Release.
#if DEBUG && targetEnvironment(simulator)
/// The weigh-in delete card's UI-test state (feature "coach-figures-from-the-app", slice 8,
/// `-uitestCoachDeleteWeighInCard`): the state itself stores ONE weigh-in — 82.4 kg at 07:30 of today, the phone's day —
/// in the launch's emptied store (`UITestSeed` is not changed), and the card is recorded by the REAL `delete_weigh_in`
/// handler for it — never a literal summary. That weigh-in is stored once: when it is already there, it is reused. The
/// test never taps Confirm. The settled answer is the delete cards' fixture (`deleteCardAnswerDoNotCopy`).
extension CoachUITestState {

    /// The weigh-in the state stores, in kg.
    static let deleteWeighInCardWeightKg = 82.4

    /// 07:30 of the day of `now`, in `calendar`'s zone (the phone's).
    static func deleteWeighInCardLoggedAt(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> Date {
        calendar.date(bySettingHour: 7, minute: 30, second: 0, of: now) ?? calendar.startOfDay(for: now)
    }

    /// The card `delete_weigh_in` records for the state's weigh-in, in `displayUnit`; nil when the weigh-in could not be
    /// stored or the handler records no pending card.
    @MainActor
    static func deleteWeighInCardProposal(in context: ModelContext, displayUnit: String) -> WriteProposal? {
        let loggedAt = deleteWeighInCardLoggedAt()
        let weightKg = deleteWeighInCardWeightKg
        let stored = (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []
        let entryID: UUID
        if let existing = stored.first(where: { $0.weightKg == weightKg && $0.loggedAt == loggedAt }) {
            entryID = existing.id
        } else {
            let entry = BodyweightEntry(weightKg: weightKg, loggedAt: loggedAt)
            context.insert(entry)
            do {
                try context.save()
            } catch {
                print("[FitLog] ⚠️ UI-test weigh-in for the delete card not stored: \(error)")
                return nil
            }
            entryID = entry.id
        }
        let sink = WriteProposalSink()
        _ = AgentWeighInDeleteTool.execute(["entryId": entryID.uuidString], context: context, sink: sink,
                                           displayUnit: displayUnit)
        return sink.proposals.first { $0.state == .pending }
    }
}
#endif
