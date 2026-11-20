import XCTest
@testable import FitLog

/// The Settings main screen's row values, Health footnote line and version line, the Coach screen's memory count, and
/// the Backup and Restore screen's "Undo Last Restore" value, `SettingsRowValues`
/// (docs/features/settings-export.md, "The Settings screen"). Pure functions: no UserDefaults and no store are touched
/// ((ga)). Every value is compared exactly.
@MainActor
final class SettingsRowValuesTests: XCTestCase {

    func testCount_zeroIsNone_oneAndThreeAreTheirNumbers() {
        XCTAssertEqual(SettingsRowValues.count(0), "None")
        XCTAssertEqual(SettingsRowValues.count(1), "1")
        XCTAssertEqual(SettingsRowValues.count(3), "3")
    }

    func testMemoryFacts_zeroIsNone_oneIsOneFact_andThreeIsThreeFacts() {
        XCTAssertEqual(SettingsRowValues.memoryFacts(0), "None")
        XCTAssertEqual(SettingsRowValues.memoryFacts(1), "1 fact")
        XCTAssertEqual(SettingsRowValues.memoryFacts(3), "3 facts")
    }

    func testBodyWeight_noWeighInIsNone_and80KgReads176Point5Lbs() {
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: nil, unit: "lbs"), "None")
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: nil, unit: "kg"), "None")
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: 80, unit: "lbs"), "176.5 lbs")
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: 80, unit: "kg"), "80 kg")
    }

    func testCoachSpend_pausedAtAZeroLimit_limitReachedAtOrOverIt_elseSpentOfLimit() {
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 0, cap: 0)), "Paused")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 5, cap: 0)), "Paused")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 10, cap: 10)), "Limit reached")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 12.5, cap: 10)), "Limit reached")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 0.19, cap: 10)), "$0.19 of $10")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 9.99, cap: 10)), "$9.99 of $10")
    }

    func testHealth_eachStatesValue_andOnlyConnectedNotConnectedAndOffAreTappable() {
        XCTAssertEqual(SettingsRowValues.health(.connected),
                       SettingsRowValues.HealthRow(value: "Connected", isTappable: true))
        XCTAssertEqual(SettingsRowValues.health(.notConnected),
                       SettingsRowValues.HealthRow(value: "Not Connected", isTappable: true))
        XCTAssertEqual(SettingsRowValues.health(.accessOff),
                       SettingsRowValues.HealthRow(value: "Off", isTappable: true))
        XCTAssertEqual(SettingsRowValues.health(.unavailable),
                       SettingsRowValues.HealthRow(value: "Unavailable", isTappable: false))
        XCTAssertEqual(SettingsRowValues.health(.loading),
                       SettingsRowValues.HealthRow(value: "Reading\u{2026}", isTappable: false))
    }

    func testHealthFootnote_eachStatesLine_andNoneWhileReading() {
        XCTAssertEqual(SettingsRowValues.healthFootnote(.notConnected), "Read sleep, HRV, and heart rate for readiness.")
        XCTAssertEqual(SettingsRowValues.healthFootnote(.connected), "Used for readiness.")
        XCTAssertEqual(SettingsRowValues.healthFootnote(.accessOff), HealthCopy.accessOffGuidance)
        XCTAssertEqual(SettingsRowValues.healthFootnote(.unavailable), "Apple Health isn't available on this device.")
        XCTAssertNil(SettingsRowValues.healthFootnote(.loading))
    }

    func testUndoLastRestore_noSafetyCopyIsNoneYetAndNotTappable_aCopyReadsItsDateAndTimeAndIsTappable() {
        XCTAssertEqual(SettingsRowValues.undoLastRestore(latest: nil),
                       SettingsRowValues.UndoRow(value: "None yet", isTappable: false))

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let row = SettingsRowValues.undoLastRestore(latest: date)
        XCTAssertTrue(row.isTappable, "a safety copy makes the row tappable")
        XCTAssertEqual(row.value, formatter.string(from: date), "its date and time, medium date and short time")
        XCTAssertNotEqual(row.value, "None yet")
    }

    func testVersionLine_isBuiltFromTheBundlesTwoFields() {
        let info: [String: Any] = ["CFBundleShortVersionString": "1.4", "CFBundleVersion": "27"]
        XCTAssertEqual(SettingsRowValues.versionLine(info: info), "FitLog 1.4 (27)")
    }

    // MARK: - Helpers

    /// A spend summary with `estimate` spent against `cap`, both in USD; the other figures don't affect the row.
    private func summary(estimate: Double, cap: Double) -> AgentSpendSummary {
        AgentSpendSummary(periodStart: Date(timeIntervalSince1970: 0), resetsAt: Date(timeIntervalSince1970: 86_400),
                          turnCount: 0, inputTokens: 0, outputTokens: 0, reasoningTokens: 0,
                          estimatedUSD: estimate, capUSD: cap)
    }
}
