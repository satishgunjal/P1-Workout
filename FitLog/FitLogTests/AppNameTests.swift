import XCTest
@testable import FitLog

/// P1 of the app-name feature: the app's two names, and the three texts that send the user to iOS Settings, compared
/// word for word with the approved texts (section 3 of the approved feature). Each is compared with a LITERAL, never with
/// `AppName`, so a text that still says "FitLog", or "Priority One Workout" in place of "P1 Workout", fails here.
@MainActor
final class AppNameTests: XCTestCase {

    func testNames_areExact() {
        XCTAssertEqual(AppName.full, "Priority One Workout")
        XCTAssertEqual(AppName.short, "P1 Workout")
    }

    func testAccessOffGuidance_isTheApprovedText() {
        XCTAssertEqual(HealthCopy.accessOffGuidance,
                       "Health access is off. Turn it on in Settings > Privacy & Security > Health > P1 Workout.")
    }

    func testICloudUnavailable_isTheApprovedText() {
        XCTAssertEqual(SettingsDirectionsCopy.iCloudUnavailable,
                       "iCloud isn't available right now. Check that iCloud Drive is on for P1 Workout in the iOS Settings app.")
    }

    func testMicrophoneOff_isTheApprovedText() {
        XCTAssertEqual(SettingsDirectionsCopy.microphoneOff,
                       "Turn on Microphone for P1 Workout in Settings to record a voice note.")
    }
}
