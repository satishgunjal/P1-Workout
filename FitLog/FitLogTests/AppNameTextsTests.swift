import XCTest
@testable import FitLog

/// P5 and P7 of the app-name feature: the App Lock texts and the Sleep explanation say the app's full name. Each text is
/// compared with a LITERAL, never with `AppName` or another constant, so a text that still says "FitLog" fails here.
final class AppNameTextsTests: XCTestCase {

    /// A stand-in authenticator that records every reason it is handed and always succeeds.
    final class RecordingAuth: BiometricAuthenticating, @unchecked Sendable {
        private(set) var reasons: [String] = []
        func canEvaluate() -> Bool { true }
        func authenticate(reason: String) async -> Bool { reasons.append(reason); return true }
    }

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    // MARK: - P5: the lock's texts

    @MainActor func testLockScreenFirstLine_isTheApprovedText() {
        XCTAssertEqual(AppLockCopy.lockedTitle, "Priority One Workout is locked")
    }

    @MainActor func testUnlock_handsTheAuthenticatorTheApprovedReason() async {
        let fake = RecordingAuth()
        // This test's own suite ((ga)) — never `.standard`, which on a phone holds the user's App Lock flag.
        let defaults = makeTestDefaults()
        defaults.set(true, forKey: UserDefaultsKeys.lockEnabled)
        let lock = AppLock(auth: fake, defaults: defaults)
        await lock.unlock()
        XCTAssertEqual(fake.reasons, ["Unlock Priority One Workout"])
        XCTAssertFalse(lock.isLocked, "a successful unlock enters the app")
    }

    @MainActor func testPasscodeRequiredMessage_isTheApprovedText() {
        XCTAssertEqual(AppLockCopy.passcodeRequiredMessage,
                       "Set a device passcode in iOS Settings to use App Lock. Priority One Workout uses Face ID with your passcode as the fallback, so a passcode is required.")
    }

    // MARK: - P7: the Sleep explanation

    @MainActor func testSleepExplanation_titleAndParagraphs_areTheApprovedTexts() {
        XCTAssertEqual(SleepCountingExplanation.title, "How Priority One Workout counts sleep")
        XCTAssertEqual(SleepCountingExplanation.paragraphs, [
            "Priority One Workout adds up all the time Apple Health records as asleep — Core, Deep and REM — from 6 PM yesterday to 6 PM today. Awake time isn't counted.",
            "“Usual” is the middle value of your recent nights, counted the same way.",
            "Apple's Health app processes sleep in its own way, so its total can differ from Priority One Workout's by a minute or two."
        ])
    }
}
