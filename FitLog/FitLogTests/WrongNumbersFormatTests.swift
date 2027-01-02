import XCTest
@testable import FitLog

/// How a weight prints, `UnitConversion.formatValue` and `formatWeight` (docs/features/logger.md "Load entry"): its
/// quarter step exactly — "61.25", never "61.2" — with no trailing zero and no decimal point on a whole value (P1), and
/// the text reads back as the value it was made from (P2). `@MainActor` because the formatter, `SetFormatting` and
/// `WorkoutSet` are main-actor-isolated.
@MainActor
final class WrongNumbersFormatTests: XCTestCase {

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    /// P1 — THE FORMAT: two decimals at most, half away from zero, no trailing zero; rounded first, so 61.999 is whole.
    /// PLANT: print one decimal, or leave a trailing zero ("61.50") → RED.
    func testFormatValue_printsTheQuarterStep_noTrailingZero() {
        let pairs: [(value: Double, text: String)] = [
            (61, "61"), (61.5, "61.5"), (61.25, "61.25"), (61.75, "61.75"), (2.25, "2.25"), (1.25, "1.25"),
            (20.41, "20.41"), (61.237, "61.24"), (61.999, "62"),
        ]
        for pair in pairs {
            XCTAssertEqual(UnitConversion.formatValue(pair.value), pair.text, "formatValue(\(pair.value))")
        }
    }

    /// P1 — THE WEIGHT WITH ITS UNIT: a quarter kilogram in kg, and a pound figure as before. PLANT: print one decimal
    /// → RED.
    func testFormatWeight_kgQuarter_andLbs() {
        XCTAssertEqual(UnitConversion.formatWeight(61.25, unit: "kg"), "61.25 kg")
        XCTAssertEqual(UnitConversion.formatWeight(61.235, unit: "lbs"), "135 lbs")
    }

    /// P2 — THE TEXT READS BACK: every quarter of a kilogram from 0 to 300 and every half pound from 0 to 600 comes back
    /// from its text as exactly itself. PLANT: a text that loses the quarter → RED.
    func testText_readsBack_everyQuarterKilogramAndHalfPound() {
        let quarters = (0...1200).map { Double($0) / 4 }
        let halves = (0...1200).map { Double($0) / 2 }
        let failed = (quarters + halves).filter { Double(UnitConversion.formatValue($0)) != $0 }
        XCTAssertEqual(failed, [], "values whose text does not read back as themselves")
    }

    /// P2 — A SET LINE KEEPS THE QUARTER: a set stored as 60.25 kg reads "60.25 × 5" for a kg user. PLANT: print one
    /// decimal → RED.
    func testSetLine_60Point25Kg_reads60Point25() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press",
                             variationKey: "bench_press|angle=flat|equipment=barbell", externalLoadKg: 60.25, reps: 5,
                             orderIndex: 0, setKind: "working", loadMode: LoadMode.external.rawValue)
        XCTAssertEqual(SetFormatting.notation(for: set, displayUnit: "kg"), "60.25 × 5")
    }
}
