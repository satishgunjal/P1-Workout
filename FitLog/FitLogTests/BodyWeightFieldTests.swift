import XCTest
@testable import FitLog

/// The Settings Body Weight field's logic, `BodyWeightField` (docs/features/settings-export.md, "The Settings
/// screen"): Log is enabled for a usable number ("." or ",", above 0) and logs it; a unit change with a usable typed
/// number converts it to kilograms once, keeps it, and re-shows it in the new unit; an unusable entry is left as
/// typed. Every field here is built on the test's own UserDefaults suite (`makeTestDefaults()`, (ga)), never
/// `.standard`. Kilograms are compared exactly.
final class BodyWeightFieldTests: XCTestCase {

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    // MARK: - Helpers

    /// A fresh suite holding `unit` as the display unit; nil leaves the key absent.
    private func suite(unit: String?) -> UserDefaults {
        let defaults = makeTestDefaults()
        if let unit { defaults.set(unit, forKey: UserDefaultsKeys.displayUnit) }
        return defaults
    }

    /// A field on its own suite, opened in `unit`, with `text` typed.
    private func field(unit: String, typed text: String) -> BodyWeightField {
        var field = BodyWeightField(defaults: suite(unit: unit))
        field.userTyped(text)
        return field
    }

    // MARK: - Opening

    func testOpens_empty_inTheSavedUnit_andLogIsOff() {
        var kg = BodyWeightField(defaults: suite(unit: "kg"))
        XCTAssertEqual(kg.unit, "kg")
        XCTAssertEqual(kg.text, "")
        XCTAssertFalse(kg.canLog)
        XCTAssertNil(kg.takeKilogramsToLog())

        XCTAssertEqual(BodyWeightField(defaults: suite(unit: nil)).unit, "lbs", "no unit saved reads as lbs")
    }

    // MARK: - A comma

    func testComma_enablesLog_andLogs80Point5Kg() {
        for typed in ["80,5", "80.5", " 80,5 "] {
            var f = field(unit: "kg", typed: typed)
            XCTAssertTrue(f.canLog, "'\(typed)' enables Log")
            XCTAssertEqual(f.takeKilogramsToLog(), 80.5, "'\(typed)' logs 80.5 kg")
        }
    }

    // MARK: - Unusable entries

    func testUnusableEntries_cannotLog_andAUnitChangeLeavesThemAsTyped() {
        for typed in ["", "0", "-5", "80.5.5", "abc"] {
            var f = field(unit: "kg", typed: typed)
            XCTAssertFalse(f.canLog, "'\(typed)' cannot be logged")

            f.unitChanged(to: "lbs")
            XCTAssertEqual(f.text, typed, "'\(typed)' is left as typed")
            XCTAssertEqual(f.unit, "lbs")
            XCTAssertFalse(f.canLog, "'\(typed)' still cannot be logged")
            XCTAssertNil(f.takeKilogramsToLog(), "'\(typed)' logs nothing")
            XCTAssertEqual(f.text, typed, "a refused Log leaves the field as it is")
        }
    }

    // MARK: - Unit changes with a usable number

    /// 180 typed in lbs is 81.6467… kg: kg shows "81.75", lbs shows "180" again, and Log stores 180 lbs in kilograms
    /// from either unit — never 180 kg.
    func testTyped180Lbs_unitChanges_show81Point75Then180_andLogStoresExactly180Lbs() {
        let oneEighty = UnitConversion.fromDisplay(180, unit: "lbs")

        // (a) the field writes its own text back; the unit goes round.
        var a = field(unit: "lbs", typed: "180")
        XCTAssertTrue(a.canLog)
        a.unitChanged(to: "kg")
        XCTAssertEqual(a.text, "81.75")
        XCTAssertEqual(a.unit, "kg")
        XCTAssertTrue(a.canLog)
        a.userTyped(a.text)
        a.unitChanged(to: "lbs")
        XCTAssertEqual(a.text, "180", "re-shown from the kept kilograms, not from the 81.75 on screen")
        a.unitChanged(to: "kg")
        XCTAssertEqual(a.text, "81.75")
        XCTAssertEqual(a.takeKilogramsToLog(), oneEighty)

        // (b) back in lbs before Log.
        var b = field(unit: "lbs", typed: "180")
        b.unitChanged(to: "kg")
        b.unitChanged(to: "lbs")
        XCTAssertEqual(b.text, "180")
        XCTAssertEqual(b.takeKilogramsToLog(), oneEighty)

        // (c) no unit change.
        var c = field(unit: "lbs", typed: "180")
        XCTAssertEqual(c.takeKilogramsToLog(), oneEighty)

        // (d) kg first.
        var d = field(unit: "kg", typed: "80")
        d.unitChanged(to: "lbs")
        XCTAssertEqual(d.text, "176.5")
        d.unitChanged(to: "kg")
        XCTAssertEqual(d.text, "80")
        XCTAssertEqual(d.takeKilogramsToLog(), 80.0)

        // (e) "changing" to the unit it is already in changes nothing.
        var e = field(unit: "lbs", typed: "180.3")
        e.unitChanged(to: "lbs")
        XCTAssertEqual(e.text, "180.3")
    }

    func testTypingAgainAfterAUnitChange_replacesTheKeptNumber() {
        var f = field(unit: "lbs", typed: "180")
        f.unitChanged(to: "kg")
        f.userTyped("82")
        XCTAssertEqual(f.takeKilogramsToLog(), 82.0)
    }

    // MARK: - After Log

    func testAfterLog_theFieldIsEmpty_andLogIsOff() {
        var f = field(unit: "lbs", typed: "180")
        f.unitChanged(to: "kg")
        XCTAssertNotNil(f.takeKilogramsToLog())
        XCTAssertEqual(f.text, "")
        XCTAssertFalse(f.canLog)
        XCTAssertNil(f.takeKilogramsToLog(), "a second Log has nothing to take")
        XCTAssertEqual(f.unit, "kg")
    }
}
