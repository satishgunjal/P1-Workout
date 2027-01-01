// SIMULATOR-ONLY, like `UITestSeed.swift` (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator, so a
// physical-device build compiles it out. Kept in its own file so this seed never edits the shared one (at its ceiling).
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData

extension UITestSeed {
    /// `-uitestSeedCoachLongThread`: a Coach conversation far longer than the screen (docs/features/coach.md "UI-test
    /// plumbing") — dispatched from `FitLogApp` after `seedIfRequested`, whose central reset has already emptied the
    /// store.
    static let coachLongThreadArgument = "-uitestSeedCoachLongThread"
    /// How many exchanges it stores.
    static let coachLongThreadCount = 45

    static func seedCoachLongThreadIfRequested(into container: ModelContainer,
                                               arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(coachLongThreadArgument) else { return }
        seedCoachLongThread(into: container)
    }

    /// 45 settled, completed exchanges as `AgentTurn` rows — the shape production stores — two minutes apart, oldest
    /// first, the newest two minutes before `now`: "Seed question 1", answered "Seed answer 1" and two bullets, to
    /// "Seed question 45". ⚠️ FIXTURE TEXT, never agent output: no figure, no unit.
    static func seedCoachLongThread(into container: ModelContainer, now: Date = Date()) {
        let context = ModelContext(container)
        for number in 1...coachLongThreadCount {
            let minutesAgo = Double((coachLongThreadCount + 1 - number) * 2)
            context.insert(AgentTurn(
                createdAt: now.addingTimeInterval(-minutesAgo * 60),
                userText: "Seed question \(number)",
                responseText: """
                **Seed answer \(number)**

                - A first short point
                - A second short point
                """,
                status: .completed, modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v2"))
        }
        try? context.save()
    }
}
#endif
