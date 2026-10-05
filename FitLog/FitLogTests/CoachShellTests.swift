import XCTest
import SwiftData
@testable import FitLog

/// The Coach SHELL — the surface's structure, not its turn execution. Two rules carry real weight and
/// are asserted here rather than left to appear correct on screen: the fifth slot presents a cover
/// WITHOUT changing the selected tab (L1), and the ACT starter is inert in Swift rather than merely
/// dimmed (L15).
///
/// **These tests never run a turn** — the harness injects a provider that fails the test if it is ever
/// reached. They still construct a provider and a consent store because Build 2b gave `CoachModel` a
/// real initializer; turn execution itself is covered by `CoachTurnTests`.
@MainActor
final class CoachShellTests: XCTestCase {

    // MARK: - Harness (Build 2b: CoachModel now takes a store, consent, and a provider factory)

    /// A model with no turn running. These tests are about the SHELL — starters, the button's three
    /// states, the empty state — so the provider is never reached; it exists only to satisfy the init.
    private func makeModel(phase: CoachModel.Phase = .idle, answer: String = "") throws -> CoachModel {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        return CoachModel(context: ctx,
                          consent: InMemoryAgentConsentStore(),
                          makeProvider: { NeverCalledProvider() },
                          phase: phase,
                          answer: answer)
    }

    /// Fails loudly if a shell test ever reaches the network seam — none of them should.
    private struct NeverCalledProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("a shell test must not reach the provider")
            throw LLMError.failure(AgentFailure(.unknown, detail: "unreachable"))
        }
    }

    // MARK: - L1: the Coach slot is an action, not a destination

    func testSelectingCoach_presentsCover_andLeavesSelectedTabUnchanged() {
        let shell = AppShellModel(selectedTab: .history)

        shell.select(.coach)

        XCTAssertTrue(shell.isCoachPresented, "the Coach slot presents the cover")
        XCTAssertEqual(shell.selectedTab, .history,
                       "the selected tab must NEVER become .coach — closing returns the user here")
    }

    func testSelectingCoach_fromEveryTab_neverChangesSelection() {
        for tab in [AppTab.today, .history, .progress, .stats] {
            let shell = AppShellModel(selectedTab: tab)
            shell.select(.coach)
            XCTAssertEqual(shell.selectedTab, tab, "selection unchanged when opening Coach from \(tab)")
            XCTAssertTrue(shell.isCoachPresented)
        }
    }

    func testSelectingARealTab_changesSelection_andDoesNotPresentCoach() {
        let shell = AppShellModel(selectedTab: .today)

        shell.select(.stats)

        XCTAssertEqual(shell.selectedTab, .stats)
        XCTAssertFalse(shell.isCoachPresented, "a normal tab switch never presents the cover")
    }

    func testStatsIsADisplayRenameOnly() {
        XCTAssertEqual(AppTab.stats.label, "Stats", "the DISPLAYED label is Stats (L2)")
        XCTAssertEqual(AppTab.stats.systemImage, "chart.bar.xaxis",
                       "the Analytics icon is unchanged — this is a label rename, not a new screen")
    }

    // MARK: - Starters (L15 amended 2026-09-21 — the inert ACT placeholder was removed once write tools shipped)

    func testStarterGroups_areAllLive_andThereIsNoInertACTGroup() {
        XCTAssertEqual(Set(CoachStarter.Group.allCases), [.ask, .analyse, .plan],
                       "the inert ACT placeholder group was removed (L15 amended); writes flow through the conversation")
        for group in CoachStarter.Group.allCases {
            let starters = CoachStarters.starters(in: group)
            XCTAssertFalse(starters.isEmpty, "\(group.rawValue) ships starters")
        }
    }

    func testTappingAStarter_fillsTheFieldWithItsPrompt() throws {
        let model = try makeModel()
        let ask = CoachStarters.starters(in: .ask)[0]

        model.tapStarter(ask)

        XCTAssertEqual(model.input, ask.prompt, "a starter puts its text in the field")
    }

    // MARK: - L16: send and stop are ONE control, three states

    func testSendButton_isDisabledWhenTheFieldIsEmptyOrWhitespace() throws {
        let model = try makeModel()
        XCTAssertEqual(model.sendButtonState, .disabled)

        model.input = "   \n "
        XCTAssertEqual(model.sendButtonState, .disabled, "whitespace is not a question")
    }

    func testSendButton_becomesSendOnceTextIsEntered() throws {
        let model = try makeModel()
        model.input = "how did last week go?"
        XCTAssertEqual(model.sendButtonState, .send)
    }

    func testSendButton_becomesStopWhileRunning_regardlessOfFieldContents() throws {
        let running = try makeModel(phase: .running, answer: "partial")
        XCTAssertEqual(running.sendButtonState, .stop, "one control: running turns it into stop")

        running.input = "typed while running"
        XCTAssertEqual(running.sendButtonState, .stop, "still stop — there is no separate Cancel")
    }

    // MARK: - Empty state

    func testEmptyStateShows_onlyWhenIdleAndNothingTyped() throws {
        let model = try makeModel()
        XCTAssertTrue(model.showsEmptyState)

        model.input = "a question"
        XCTAssertFalse(model.showsEmptyState, "typing replaces the starters")

        let answered = try makeModel(phase: .completed, answer: "an answer")
        XCTAssertFalse(answered.showsEmptyState)
    }

    // MARK: - UI-test injection is INERT without its launch argument

    // `CoachUITestState` exists only in DEBUG simulator builds (2026-10-04), so this test compiles only there.
    #if DEBUG && targetEnvironment(simulator)
    func testUITestState_isNilWithoutALaunchArgument() throws {
        // The test runner is not launched with any -uitestCoach… argument, so production wiring applies.
        XCTAssertNil(CoachUITestState.fromLaunchArguments(),
                     "the scripted states are unreachable in production")
        // Build 2b moved the launch-argument branch into `CoachComposition`, so production wiring is
        // what a plain model gets: idle, nothing asked.
        XCTAssertEqual(try makeModel().phase, .idle)
    }
    #endif
}
