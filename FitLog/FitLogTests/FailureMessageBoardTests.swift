import XCTest
import SwiftUI
import UIKit
@testable import FitLog

/// Feature "trust-fixes", slice 2 — WHAT THE FAILURE-MESSAGE WINDOW SHOWS, SAYS AND TAKES A TOUCH ON (P9, P10, P11;
/// docs/features/settings-export.md SE1): `FailureMessageBoard` with a reporter, a real `AppLock` and a recording
/// announcer of the test's own, then the real host in a window made by `ToastWindowManager.makeWindow`.
@MainActor
final class FailureMessageBoardTests: XCTestCase {

    /// Face ID that always says yes.
    private struct YesAuth: BiometricAuthenticating {
        func canEvaluate() -> Bool { true }
        func authenticate(reason: String) async -> Bool { true }
    }

    @MainActor private final class Announcer {
        private(set) var said: [String] = []
        func say(_ text: String) { said.append(text) }
    }

    private let setText = "Couldn't save the set — please try again"
    private let deleteText = "Couldn't delete the set — please try again"
    private let noteText = "Couldn't save the note — please try again"
    private let routineText = "Couldn't save the routine — please try again"

    /// This test's own settings suite ((ga)) — never the app's real App Lock flag.
    private var defaults: UserDefaults!
    private var reporter: ErrorReporter!
    private var announcer: Announcer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        defaults = makeTestDefaults()
        reporter = ErrorReporter()
        announcer = Announcer()
    }

    /// An `AppLock` on the test's suite; `locked` = enabled there, so it is locked from its init.
    private func makeLock(locked: Bool = false) -> AppLock {
        if locked { defaults.set(true, forKey: UserDefaultsKeys.lockEnabled) }
        return AppLock(auth: YesAuth(), defaults: defaults)
    }

    private func makeBoard(_ lock: AppLock) -> FailureMessageBoard {
        let announcer = self.announcer!
        return FailureMessageBoard(reporter: reporter, lock: lock, announce: { announcer.say($0) })
    }

    /// Polls `condition` until it holds; returns whether it did within `seconds`.
    private func poll(_ seconds: Double = 5, until condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    // MARK: - P9 — three at once, in order

    /// P9 — PLANT: four visible, another order, or a waiting message that never shows → RED.
    func testFourTexts_theFirstThreeShow_theFourthTakesTheLowestPlace() {
        let board = makeBoard(makeLock())
        [setText, deleteText, noteText, routineText].forEach { reporter.report($0) }

        XCTAssertEqual(board.visible, [setText, deleteText, noteText], "the first three, in order")
        XCTAssertEqual(reporter.messages.count, 4, "the fourth is held")

        reporter.close(deleteText)
        XCTAssertEqual(board.visible, [setText, noteText, routineText], "the fourth is the lowest now")
    }

    // MARK: - P10 — it waits while hidden

    /// P10 (1) — under the privacy cover. PLANT: a message dropped while hidden → RED.
    func testReportedUnderTheCover_waits_andShowsOnReturn() {
        let lock = makeLock()
        let board = makeBoard(lock)
        lock.handleScenePhase(.inactive)
        XCTAssertTrue(lock.showPrivacyCover, "sanity: the cover is up")

        reporter.report(setText)
        XCTAssertEqual(board.visible, [], "not visible under the cover")
        XCTAssertEqual(reporter.messages, [setText], "still held")

        lock.handleScenePhase(.active)
        XCTAssertEqual(board.visible, [setText], "visible on return")
    }

    /// P10 (2) — under the lock.
    func testReportedUnderTheLock_waits_andShowsAfterUnlock() async {
        let lock = makeLock(locked: true)
        let board = makeBoard(lock)
        XCTAssertTrue(lock.isLocked, "sanity: locked at init")

        reporter.report(setText)
        XCTAssertEqual(board.visible, [], "not visible under the lock")
        XCTAssertEqual(reporter.messages, [setText], "still held")

        await lock.unlock()
        XCTAssertFalse(lock.isLocked, "sanity: unlocked")
        XCTAssertEqual(board.visible, [setText], "visible after the unlock")
    }

    /// P10 (3) — visible before the cover, hidden during it, visible again after.
    func testVisibleBeforeTheCover_isHiddenDuringIt_andVisibleAfter() {
        let lock = makeLock()
        let board = makeBoard(lock)
        reporter.report(setText)
        XCTAssertEqual(board.visible, [setText])

        lock.handleScenePhase(.inactive)
        XCTAssertEqual(board.visible, [])

        lock.handleScenePhase(.active)
        XCTAssertEqual(board.visible, [setText])
    }

    // MARK: - P11 — VoiceOver is told

    /// P11 — PLANT: no announcement, a second one, or another text → RED.
    func testReportedWhileNothingHides_isAnnouncedOnce_withItsExactText() {
        let board = makeBoard(makeLock())
        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [], "nothing to say yet")

        reporter.report(setText)
        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [setText])

        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [setText], "the same message is not said again")

        reporter.report(noteText)
        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [setText, noteText], "only the new one is said")
    }

    /// P11 — PLANT: an announcement while hidden, or none on return → RED.
    func testReportedWhileHidden_isAnnouncedOnce_whenItBecomesVisible() {
        let lock = makeLock()
        let board = makeBoard(lock)
        lock.handleScenePhase(.inactive)

        reporter.report(setText)
        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [], "nothing is said under the cover")

        lock.handleScenePhase(.active)
        board.announceNewlyVisible()
        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [setText], "said once when it shows")
    }

    /// P11 — once for EACH time it becomes visible: covered and back, it is said again.
    func testVisibleThenCovered_isAnnouncedAgainOnReturn() {
        let lock = makeLock()
        let board = makeBoard(lock)
        reporter.report(setText)
        board.announceNewlyVisible()
        lock.handleScenePhase(.inactive)
        board.announceNewlyVisible()
        lock.handleScenePhase(.active)
        board.announceNewlyVisible()
        XCTAssertEqual(announcer.said, [setText, setText])
    }

    // MARK: - The frames

    /// A point counts only inside the frame of a message that is visible NOW.
    func testHoldsMessage_onlyInsideAVisibleMessagesFrame() {
        let lock = makeLock()
        let board = makeBoard(lock)
        reporter.report(setText)
        let inside = CGPoint(x: 100, y: 80)
        XCTAssertFalse(board.holdsMessage(at: inside), "no frame reported yet")

        board.setFrame(CGRect(x: 16, y: 60, width: 300, height: 44), of: setText)
        XCTAssertTrue(board.holdsMessage(at: inside))
        XCTAssertFalse(board.holdsMessage(at: CGPoint(x: 100, y: 200)), "below it")
        XCTAssertFalse(board.holdsMessage(at: CGPoint(x: 8, y: 80)), "beside it")

        lock.handleScenePhase(.inactive)
        XCTAssertFalse(board.holdsMessage(at: inside), "hidden under the cover")
        lock.handleScenePhase(.active)
        XCTAssertTrue(board.holdsMessage(at: inside))

        reporter.close(setText)
        XCTAssertFalse(board.holdsMessage(at: inside), "closed: its old frame never counts")
    }

    // MARK: - The real host, in the real window

    /// A window made by `ToastWindowManager`'s own function for `board`, shown on the test app's scene.
    private func showWindow(_ board: FailureMessageBoard) async throws -> PassthroughWindow {
        var found: UIWindowScene?
        _ = await poll {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            found = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return found?.activationState == .foregroundActive
        }
        let scene = try XCTUnwrap(found, "the test app has a window scene")
        let window = ToastWindowManager.makeWindow(scene: scene, board: board)
        window.isHidden = false
        return window
    }

    /// P11, P7 — the host itself announces; the window takes a touch on the message and nowhere else. PLANT: the host's
    /// `.onChange` or `.onGeometryChange` gone, or a `hitTest` that takes every touch or none → RED.
    func testRealHost_announcesOnce_andTakesATouchOnlyOnTheMessage() async throws {
        let board = makeBoard(makeLock())
        let window = try await showWindow(board)
        defer { window.isHidden = true }
        XCTAssertFalse(window.canBecomeKey, "a tap never takes the keyboard from the app")

        reporter.report(setText)

        let announced = await poll { !self.announcer.said.isEmpty }
        XCTAssertTrue(announced, "the host announces the message by itself")
        let framed = await poll { (board.frames[self.setText]?.height ?? 0) > 0 }
        XCTAssertTrue(framed, "the host reports the message's frame")
        let frame = try XCTUnwrap(board.frames[setText])
        XCTAssertTrue(window.bounds.contains(frame), "the frame \(frame) lies in the window \(window.bounds)")

        let centre = CGPoint(x: frame.midX, y: frame.midY)
        let hit = await poll { window.hitTest(centre, with: nil) != nil }
        XCTAssertTrue(hit, "a touch on the message is taken")
        let bounds = window.bounds
        XCTAssertNil(window.hitTest(CGPoint(x: bounds.midX, y: bounds.midY), with: nil), "the middle falls through")
        XCTAssertNil(window.hitTest(CGPoint(x: bounds.midX, y: bounds.maxY - 40), with: nil), "the bottom falls through")

        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(announcer.said, [setText], "exactly one announcement, its exact text")

        reporter.close(setText)
        XCTAssertNil(window.hitTest(centre, with: nil), "after the close the old point falls through")
    }

    /// P10, P11 — nothing is said under the cover; on return the host says it exactly once.
    func testRealHost_underTheCover_saysNothing_thenOnceOnReturn() async throws {
        let lock = makeLock()
        let board = makeBoard(lock)
        lock.handleScenePhase(.inactive)
        let window = try await showWindow(board)
        defer { window.isHidden = true }

        reporter.report(setText)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(announcer.said, [], "nothing is said under the cover")

        lock.handleScenePhase(.active)
        let announced = await poll { !self.announcer.said.isEmpty }
        XCTAssertTrue(announced, "said on return")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(announcer.said, [setText], "exactly once")
    }
}
