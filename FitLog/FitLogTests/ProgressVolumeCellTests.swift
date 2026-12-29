import XCTest
@testable import FitLog

/// P9 — THE PROGRESS STRIP'S DASH (decision 9). The summary strip's Volume cell reads its text from ONE pure function,
/// `ProgressUI.volumeCellText`: "—" when the read failed, or when the range's volume is 0 and some working set brought
/// no kilograms (a stack/band set, or an unweighable one); otherwise the weight — so an empty range still reads
/// "0 lbs". Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class ProgressVolumeCellTests: XCTestCase {

    /// Volume 0 with one stack working set → "—". PLANT: show the weight whenever the fallback flag is false (the old
    /// strip rule) → RED ("0 lbs" for a stack-only range).
    func testStackOnlyRange_readsADash() {
        XCTAssertEqual(ProgressUI.volumeCellText((volumeKg: 0, usedRepsOnlyFallback: false, excludedNonKgSetCount: 1),
                                                 displayUnit: "lbs"), "—")
    }

    /// Volume 0 with one unweighable set (the fallback) → "—". PLANT: dash only for stack/band → RED.
    func testUnweighableOnlyRange_readsADash() {
        XCTAssertEqual(ProgressUI.volumeCellText((volumeKg: 0, usedRepsOnlyFallback: true, excludedNonKgSetCount: 0),
                                                 displayUnit: "lbs"), "—")
    }

    /// A positive volume with a stack set beside it reads the figure. PLANT: dash whenever a set was excluded → RED.
    func testPositiveVolume_withAStackSet_readsTheFigure() {
        XCTAssertEqual(ProgressUI.volumeCellText((volumeKg: 500, usedRepsOnlyFallback: false, excludedNonKgSetCount: 1),
                                                 displayUnit: "lbs"),
                       UnitConversion.formatWeight(500, unit: "lbs"))
    }

    /// A failed read (nil) → "—". PLANT: read nil as 0 → RED.
    func testFailedRead_readsADash() {
        XCTAssertEqual(ProgressUI.volumeCellText(nil, displayUnit: "lbs"), "—")
    }

    /// An empty range — volume 0, nothing excluded, no fallback — reads the zero weight, as today. PLANT: dash for any
    /// zero volume → RED.
    func testEmptyRange_readsZeroWeight() {
        XCTAssertEqual(ProgressUI.volumeCellText((volumeKg: 0, usedRepsOnlyFallback: false, excludedNonKgSetCount: 0),
                                                 displayUnit: "lbs"),
                       UnitConversion.formatWeight(0, unit: "lbs"))
    }
}
