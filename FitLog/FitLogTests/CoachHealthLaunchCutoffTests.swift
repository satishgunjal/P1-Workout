import XCTest
@testable import FitLog

#if DEBUG && targetEnvironment(simulator)
/// The cutoff store of a UI-test launch's scripted path (`UITestLaunchConversationCutoff`, feature
/// "coach-health-readiness"; agent-layer "Consent and spend", coach.md "UI-test plumbing").
///
/// The Health-answer marker lives in memory, for the launch — as long as the launch's in-memory Health grant — and is
/// never written to UserDefaults, so no later launch and no unit-test host sees "Health not granted + a live marker"
/// and cuts the conversation. The cutoff itself still persists in UserDefaults exactly as the production store keeps
/// it. Each test uses its own UserDefaults suite (`makeTestDefaults()`), never `.standard`.
@MainActor
final class CoachHealthLaunchCutoffTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    /// The marker is kept by the store and read back from it, and the suite holds nothing under the marker's key.
    func testTheHealthAnswerMarker_staysInMemory_neverInUserDefaults() {
        let defaults = makeTestDefaults()
        let store = UITestLaunchConversationCutoff(defaults: defaults)
        XCTAssertNil(store.healthAnswerMarker(), "never marked reads as nil")
        let marked = Date(timeIntervalSinceReferenceDate: 800_000_000)

        store.setHealthAnswerMarker(marked)

        XCTAssertNil(defaults.object(forKey: UserDefaultsConversationCutoff.healthAnswerMarkerKey),
                     "the suite holds no value under the marker's key")
        XCTAssertNil(UserDefaultsConversationCutoff(defaults: defaults).healthAnswerMarker(),
                     "the production store on the same suite sees no marker")
        XCTAssertEqual(store.healthAnswerMarker(), marked, "the same store returns the marker")
        XCTAssertNil(store.cutoff(), "the marker is not the cutoff")
        XCTAssertNil(defaults.object(forKey: UserDefaultsKeys.agentConversationCutoff), "no cutoff was written")
    }

    /// The cutoff goes to UserDefaults unchanged: the production store on the same suite reads what this store set,
    /// this store reads what the production store set, and clearing removes the key.
    func testTheCutoff_persistsInUserDefaults_exactlyAsTheProductionStoreKeepsIt() {
        let defaults = makeTestDefaults()
        let store = UITestLaunchConversationCutoff(defaults: defaults)
        let production = UserDefaultsConversationCutoff(defaults: defaults)
        XCTAssertNil(store.cutoff(), "never cleared reads as nil")
        let cleared = Date(timeIntervalSinceReferenceDate: 800_000_100)

        store.setCutoff(cleared)

        XCTAssertEqual(production.cutoff(), cleared, "the suite's production store reads the cutoff")
        XCTAssertEqual(store.cutoff(), cleared)

        let later = Date(timeIntervalSinceReferenceDate: 800_000_200)
        production.setCutoff(later)
        XCTAssertEqual(store.cutoff(), later, "a cutoff the production store wrote is read through")

        store.clearCutoff()
        XCTAssertNil(defaults.object(forKey: UserDefaultsKeys.agentConversationCutoff), "clearing removes the key")
        XCTAssertNil(production.cutoff())
        XCTAssertNil(store.cutoff())
    }
}
#endif
