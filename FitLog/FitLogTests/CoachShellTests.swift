import XCTest
@testable import FitLog

/// Phase 5.2 Build 2a — the Coach SHELL. Two rules carry real weight and are asserted here rather than
/// left to appear correct on screen: the fifth slot presents a cover WITHOUT changing the selected tab
/// (L1), and the ACT starter is inert in Swift rather than merely dimmed (L15).
/// Nothing in this build runs a turn, so there is no provider, no consent, and no `AgentTurn` in scope.
@MainActor
final class CoachShellTests: XCTestCase {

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

    // MARK: - L15: ACT is inert, enforced in Swift

    func testActStarters_areDisabled_andEveryOtherGroupIsEnabled() {
        let act = CoachStarters.starters(in: .act)
        XCTAssertFalse(act.isEmpty, "ACT is SHOWN (dimmed + tagged LATER), not hidden")
        XCTAssertTrue(act.allSatisfy { !$0.isEnabled }, "every ACT starter is inert until write tools exist")

        for group in [CoachStarter.Group.ask, .analyse, .plan] {
            let starters = CoachStarters.starters(in: group)
            XCTAssertFalse(starters.isEmpty, "\(group.rawValue) ships starters in 5.2")
            XCTAssertTrue(starters.allSatisfy(\.isEnabled), "\(group.rawValue) starters are live")
        }
    }

    func testTappingADisabledStarter_producesNoFieldText() {
        let model = CoachModel()
        let act = CoachStarters.starters(in: .act)[0]

        model.tapStarter(act)

        XCTAssertEqual(model.input, "", "an inert starter must never populate the field")
        XCTAssertTrue(model.showActNotice, "it explains instead of silently doing nothing")
    }

    func testTappingAnEnabledStarter_fillsTheFieldWithItsPrompt() {
        let model = CoachModel()
        let ask = CoachStarters.starters(in: .ask)[0]

        model.tapStarter(ask)

        XCTAssertEqual(model.input, ask.prompt, "a live starter puts its text in the field")
        XCTAssertFalse(model.showActNotice)
    }

    func testActGroupCarriesTheLaterBadge_andTheOthersDoNot() {
        XCTAssertEqual(CoachStarter.Group.act.badge, "LATER")
        for group in [CoachStarter.Group.ask, .analyse, .plan] {
            XCTAssertNil(group.badge, "\(group.rawValue) is live, so it carries no LATER marker")
        }
    }

    // MARK: - L16: send and stop are ONE control, three states

    func testSendButton_isDisabledWhenTheFieldIsEmptyOrWhitespace() {
        let model = CoachModel()
        XCTAssertEqual(model.sendButtonState, .disabled)

        model.input = "   \n "
        XCTAssertEqual(model.sendButtonState, .disabled, "whitespace is not a question")
    }

    func testSendButton_becomesSendOnceTextIsEntered() {
        let model = CoachModel()
        model.input = "how did last week go?"
        XCTAssertEqual(model.sendButtonState, .send)
    }

    func testSendButton_becomesStopWhileRunning_regardlessOfFieldContents() {
        let running = CoachModel(phase: .running, answer: "partial")
        XCTAssertEqual(running.sendButtonState, .stop, "one control: running turns it into stop")

        running.input = "typed while running"
        XCTAssertEqual(running.sendButtonState, .stop, "still stop — there is no separate Cancel")
    }

    // MARK: - Empty state

    func testEmptyStateShows_onlyWhenIdleAndNothingTyped() {
        let model = CoachModel()
        XCTAssertTrue(model.showsEmptyState)

        model.input = "a question"
        XCTAssertFalse(model.showsEmptyState, "typing replaces the starters")

        let answered = CoachModel(phase: .completed, answer: "an answer")
        XCTAssertFalse(answered.showsEmptyState)
    }

    // MARK: - UI-test injection is INERT without its launch argument

    func testUITestState_isNilWithoutALaunchArgument() {
        // The test runner is not launched with any -uitestCoach… argument, so production wiring applies.
        XCTAssertNil(CoachUITestState.fromLaunchArguments(),
                     "the scripted states are unreachable in production")
        XCTAssertEqual(CoachModel.forLaunchEnvironment().phase, .idle)
    }
}
