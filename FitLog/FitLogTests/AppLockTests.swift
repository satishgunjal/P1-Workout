import XCTest
import SwiftUI
@testable import FitLog

/// Face ID app-lock (Phase 3, Build 2b). The real biometric prompt is device-only; these cover
/// everything the simulator can — the grace-window decision, cold-launch-locks, the auth-gated
/// enable/disable transitions, the no-passcode-warn path, and the lock/unlock + scenePhase state
/// machine — via an injected mock authenticator.
final class AppLockTests: XCTestCase {

    /// Injectable stand-in for LocalAuthentication.
    final class MockAuth: BiometricAuthenticating, @unchecked Sendable {
        var canEval: Bool
        var authResult: Bool
        private(set) var authCalls = 0
        init(canEval: Bool = true, authResult: Bool = true) {
            self.canEval = canEval; self.authResult = authResult
        }
        func canEvaluate() -> Bool { canEval }
        func authenticate(reason: String) async -> Bool { authCalls += 1; return authResult }
    }

    private let key = UserDefaultsKeys.lockEnabled
    /// This test's own suite ((ga)) — never `.standard`, which on a phone holds the user's App Lock flag. Starts empty,
    /// so the lock starts "disabled".
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
        defaults = makeTestDefaults()
    }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Grace window (pure)

    func testGrace_underWindow_doesNotLock() {
        XCTAssertFalse(AppLock.shouldLockOnForeground(backgroundedAt: t0, now: t0.addingTimeInterval(59), grace: 60))
    }
    func testGrace_atWindow_locks() {
        XCTAssertTrue(AppLock.shouldLockOnForeground(backgroundedAt: t0, now: t0.addingTimeInterval(60), grace: 60))
    }
    func testGrace_overWindow_locks() {
        XCTAssertTrue(AppLock.shouldLockOnForeground(backgroundedAt: t0, now: t0.addingTimeInterval(120), grace: 60))
    }

    // MARK: - Cold launch always reflects the persisted flag

    @MainActor func testColdLaunch_lockedWhenEnabled() {
        defaults.set(true, forKey: key)
        XCTAssertTrue(AppLock(auth: MockAuth(), defaults: defaults).isLocked, "enabled → cold launch locks")
    }
    @MainActor func testColdLaunch_unlockedWhenDisabled() {
        defaults.set(false, forKey: key)
        XCTAssertFalse(AppLock(auth: MockAuth(), defaults: defaults).isLocked, "disabled → cold launch unlocked")
    }

    // MARK: - Toggle enable/disable (auth-gated)

    @MainActor func testEnable_requiresAuthAndPasscode_success() async {
        let lock = AppLock(auth: MockAuth(canEval: true, authResult: true), defaults: defaults)
        let outcome = await lock.setEnabled(true)
        XCTAssertEqual(outcome, .enabled)
        XCTAssertTrue(defaults.bool(forKey: key))
    }

    @MainActor func testEnable_noPasscode_refusesWithoutPrompting() async {
        let auth = MockAuth(canEval: false, authResult: true)
        let lock = AppLock(auth: auth, defaults: defaults)
        let outcome = await lock.setEnabled(true)
        XCTAssertEqual(outcome, .refusedNoPasscode)
        XCTAssertEqual(auth.authCalls, 0, "must not even prompt when no passcode is enrolled")
        XCTAssertFalse(defaults.bool(forKey: key), "stays disabled")
    }

    @MainActor func testEnable_authFails_staysDisabled() async {
        let lock = AppLock(auth: MockAuth(canEval: true, authResult: false), defaults: defaults)
        let outcome = await lock.setEnabled(true)
        XCTAssertEqual(outcome, .authFailed)
        XCTAssertFalse(defaults.bool(forKey: key))
    }

    @MainActor func testDisable_requiresAuth_success() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: true), defaults: defaults)
        let outcome = await lock.setEnabled(false)
        XCTAssertEqual(outcome, .disabled)
        XCTAssertFalse(defaults.bool(forKey: key))
    }

    @MainActor func testDisable_authFails_staysEnabled() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: false), defaults: defaults)
        let outcome = await lock.setEnabled(false)
        XCTAssertEqual(outcome, .authFailed)
        XCTAssertTrue(defaults.bool(forKey: key), "someone can't silently disable it")
    }

    @MainActor func testSetEnabled_noChange_returnsNoChangeWithoutPrompting() async {
        defaults.set(true, forKey: key)
        let auth = MockAuth()
        let lock = AppLock(auth: auth, defaults: defaults)
        let outcome = await lock.setEnabled(true)   // already enabled
        XCTAssertEqual(outcome, .noChange)
        XCTAssertEqual(auth.authCalls, 0)
    }

    // MARK: - Unlock

    @MainActor func testUnlock_success_entersApp() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: true), defaults: defaults)
        XCTAssertTrue(lock.isLocked)
        await lock.unlock()
        XCTAssertFalse(lock.isLocked)
    }

    @MainActor func testUnlock_failure_staysLocked() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: false), defaults: defaults)
        await lock.unlock()
        XCTAssertTrue(lock.isLocked, "failed/cancelled auth must not fall through")
    }

    // MARK: - scenePhase state machine (grace + privacy cover)

    @MainActor func testScenePhase_backgroundThenReturnAfterGrace_relocks() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: true), defaults: defaults)
        await lock.unlock()                                 // start unlocked-but-enabled
        XCTAssertFalse(lock.isLocked)

        lock.handleScenePhase(.background, now: t0)
        XCTAssertTrue(lock.showPrivacyCover, "cover shows the instant the app backgrounds")
        lock.handleScenePhase(.active, now: t0.addingTimeInterval(61))
        XCTAssertTrue(lock.isLocked, "return after grace re-locks")
        XCTAssertFalse(lock.showPrivacyCover, "cover clears on return to active")
    }

    @MainActor func testScenePhase_backgroundThenReturnWithinGrace_doesNotRelock() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: true), defaults: defaults)
        await lock.unlock()

        lock.handleScenePhase(.background, now: t0)
        lock.handleScenePhase(.active, now: t0.addingTimeInterval(30))
        XCTAssertFalse(lock.isLocked, "return within grace does NOT lock")
        XCTAssertFalse(lock.showPrivacyCover)
    }

    @MainActor func testScenePhase_disabled_neverLocksOnReturn() {
        defaults.set(false, forKey: key)
        let lock = AppLock(auth: MockAuth(), defaults: defaults)
        lock.handleScenePhase(.background, now: t0)
        lock.handleScenePhase(.active, now: t0.addingTimeInterval(600))
        XCTAssertFalse(lock.isLocked, "lock disabled → never locks regardless of elapsed time")
    }

    @MainActor func testScenePhase_inactive_showsCover_withoutStartingGraceClock() async {
        defaults.set(true, forKey: key)
        let lock = AppLock(auth: MockAuth(authResult: true), defaults: defaults)
        await lock.unlock()
        // A brief inactive peek (control center / app-switcher glance) that never backgrounds.
        lock.handleScenePhase(.inactive, now: t0)
        XCTAssertTrue(lock.showPrivacyCover, "cover shows on inactive too")
        lock.handleScenePhase(.active, now: t0.addingTimeInterval(600))
        XCTAssertFalse(lock.isLocked, "no background → grace clock never started → no lock")
        XCTAssertFalse(lock.showPrivacyCover)
    }
}
