import XCTest
@testable import FitLog

/// `BarWeightInput.reexpress` re-expresses a weight's text in another display unit, with the app's display rounding.
/// These tests pin the helper only: the Settings Bar Weight field no longer calls it (`BarWeightField`, pinned by
/// `BarWeightFieldTests`; docs/features/settings-export.md, "The Settings screen").
final class BarWeightInputTests: XCTestCase {

    func testLbsToKg() {
        XCTAssertEqual(BarWeightInput.reexpress("45", from: "lbs", to: "kg"), "20.5")
    }

    func testKgToLbs() {
        XCTAssertEqual(BarWeightInput.reexpress("20", from: "kg", to: "lbs"), "44")
        XCTAssertEqual(BarWeightInput.reexpress("20.5", from: "kg", to: "lbs"), "45")
    }

    /// There and back settles: 45 lbs → 20.5 kg → 45 lbs → 20.5 kg.
    func testThereAndBack_stable() {
        let kg = BarWeightInput.reexpress("45", from: "lbs", to: "kg")
        let lbs = BarWeightInput.reexpress(kg, from: "kg", to: "lbs")
        XCTAssertEqual(lbs, "45")
        XCTAssertEqual(BarWeightInput.reexpress(lbs, from: "lbs", to: "kg"), kg)
    }

    /// Text that isn't a number above 0 is left as typed — Done saves nothing from it either.
    func testNotAPositiveNumber_unchanged() {
        for text in ["", "abc", "0", "-5"] {
            XCTAssertEqual(BarWeightInput.reexpress(text, from: "lbs", to: "kg"), text, "'\(text)' lbs → kg")
            XCTAssertEqual(BarWeightInput.reexpress(text, from: "kg", to: "lbs"), text, "'\(text)' kg → lbs")
        }
    }

    /// The same unit in and out leaves the text exactly as typed — no rounding.
    func testSameUnit_unchanged() {
        XCTAssertEqual(BarWeightInput.reexpress("20.41", from: "kg", to: "kg"), "20.41")
        XCTAssertEqual(BarWeightInput.reexpress("45.3", from: "lbs", to: "lbs"), "45.3")
    }
}
