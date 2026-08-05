import XCTest
import Speech
@testable import FitLog

/// Recognition-request config for voice-note transcription. The real on-device recognition is
/// device-only (the simulator can't run genuine speech recognition against a long file), so only
/// the request CONFIG is unit-asserted here — the truncation fix is `shouldReportPartialResults`.
final class VoiceNoteRecorderTests: XCTestCase {

    func testRecognitionRequest_disablesPartialResults_onDeviceOnly() {
        let url = URL(fileURLWithPath: "/tmp/\(UUID().uuidString).m4a")
        let request = VoiceNoteRecorder.makeRecognitionRequest(url: url)
        // THE FIX: partials off → one cumulative final over the whole file (not just the last segment).
        XCTAssertFalse(request.shouldReportPartialResults,
                       "partials must be OFF, else the on-device final reflects only the last segment")
        // Unchanged invariant: on-device only (audio never leaves the device).
        XCTAssertTrue(request.requiresOnDeviceRecognition)
    }
}
