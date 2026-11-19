import XCTest
@testable import FitLog

/// The Settings Bar Weight field's logic, `BarWeightField` (docs/features/settings-export.md, "The Settings screen"):
/// it shows the saved bar in the current unit, saves only a typed usable number — once, exactly — re-shows the bar
/// from kilograms on a unit change, never from the text on screen, and reloads after a restore. Every field here is
/// built on the test's own UserDefaults suite (`makeTestDefaults()`, (ga)), never `.standard`. Stored kilograms are
/// compared exactly.
final class BarWeightFieldTests: XCTestCase {

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    // MARK: - Helpers

    /// A fresh suite holding `kg` as the saved bar and `unit` as the display unit; nil leaves a key absent.
    private func suite(kg: Double?, unit: String?) -> UserDefaults {
        let defaults = makeTestDefaults()
        if let kg { defaults.set(kg, forKey: UserDefaultsKeys.barWeightKg) }
        if let unit { defaults.set(unit, forKey: UserDefaultsKeys.displayUnit) }
        return defaults
    }

    /// The saved bar in `defaults`, exactly as stored, or nil when absent.
    private func stored(_ defaults: UserDefaults) -> Double? {
        defaults.object(forKey: UserDefaultsKeys.barWeightKg) as? Double
    }

    // MARK: - Opening

    func testOpens_showingTheSavedBar_orTheDefault() {
        XCTAssertEqual(BarWeightField(defaults: suite(kg: nil, unit: "lbs")).text, "45", "the default bar, in lbs")
        XCTAssertEqual(BarWeightField(defaults: suite(kg: nil, unit: "kg")).text, "20.5", "the default bar, in kg")
        XCTAssertEqual(BarWeightField(defaults: suite(kg: 20.41, unit: "lbs")).text, "45", "20.41 kg saved, in lbs")

        let noUnit = BarWeightField(defaults: suite(kg: nil, unit: nil))
        XCTAssertEqual(noUnit.unit, "lbs", "no unit saved reads as lbs")
        XCTAssertEqual(noUnit.text, "45")
    }

    // MARK: - Unit changes with nothing typed

    /// 35 lbs saved is 15.8757… kg: in kg it reads "16", and back in lbs "35" — re-shown from the saved kilograms,
    /// never from the "16" on screen — and neither save writes anything.
    func testSaved35Lbs_unitChangesWithNothingTyped_show16Then35_andSaveWritesNothing() {
        let saved = UnitConversion.fromDisplay(35, unit: "lbs")
        let defaults = suite(kg: saved, unit: "lbs")
        var field = BarWeightField(defaults: defaults)
        XCTAssertEqual(field.text, "35")

        field.unitChanged(to: "kg")
        XCTAssertEqual(field.text, "16")
        field.save()
        XCTAssertEqual(stored(defaults), saved, "save with nothing typed writes nothing")

        field.unitChanged(to: "lbs")
        XCTAssertEqual(field.text, "35", "re-shown from the saved kilograms")
        field.save()
        XCTAssertEqual(stored(defaults), saved, "save with nothing typed writes nothing")
    }

    /// 20.41 kg reads "20.5" in kg; opening and closing without typing leaves 20.41 saved, even after unit changes.
    func testSaved2041Kg_reads20Point5_andSaveWithoutTypingWritesNothing() {
        let defaults = suite(kg: 20.41, unit: "kg")
        var field = BarWeightField(defaults: defaults)
        XCTAssertEqual(field.text, "20.5")
        field.save()
        XCTAssertEqual(stored(defaults), 20.41)

        field.unitChanged(to: "lbs")
        XCTAssertEqual(field.text, "45")
        field.unitChanged(to: "kg")
        XCTAssertEqual(field.text, "20.5")
        field.save()
        XCTAssertEqual(stored(defaults), 20.41)

        let empty = suite(kg: nil, unit: "kg")
        var fresh = BarWeightField(defaults: empty)
        fresh.save()
        XCTAssertNil(empty.object(forKey: UserDefaultsKeys.barWeightKg), "no bar is written when none was typed")
    }

    // MARK: - Typed numbers

    func testTypedNumber_isKeptInKilogramsAcrossUnitChanges_andSavedExactly() {
        // (a) 16 typed in kg → "35.5" in lbs → "16" in kg → 16 kg saved.
        let a = suite(kg: 20.41, unit: "kg")
        var fieldA = BarWeightField(defaults: a)
        fieldA.userTyped("16")
        fieldA.unitChanged(to: "lbs")
        XCTAssertEqual(fieldA.text, "35.5")
        fieldA.unitChanged(to: "kg")
        XCTAssertEqual(fieldA.text, "16")
        fieldA.save()
        XCTAssertEqual(stored(a), 16.0)

        // (b) 16 typed in kg, saved while lbs is shown → still exactly 16 kg.
        let b = suite(kg: 20.41, unit: "kg")
        var fieldB = BarWeightField(defaults: b)
        fieldB.userTyped("16")
        fieldB.unitChanged(to: "lbs")
        XCTAssertEqual(fieldB.text, "35.5")
        fieldB.save()
        XCTAssertEqual(stored(b), 16.0)

        // (c) 35 typed in lbs → "16" in kg → "35" in lbs → 35 lbs in kg, exactly.
        let c = suite(kg: 20.41, unit: "lbs")
        var fieldC = BarWeightField(defaults: c)
        fieldC.userTyped("35")
        fieldC.unitChanged(to: "kg")
        XCTAssertEqual(fieldC.text, "16")
        fieldC.unitChanged(to: "lbs")
        XCTAssertEqual(fieldC.text, "35")
        fieldC.save()
        XCTAssertEqual(stored(c), UnitConversion.fromDisplay(35, unit: "lbs"))
    }

    func testTypingAgainAfterAUnitChange_replacesTheKeptNumber() {
        let defaults = suite(kg: 20.41, unit: "kg")
        var field = BarWeightField(defaults: defaults)
        field.userTyped("16")
        field.unitChanged(to: "lbs")
        field.userTyped("40")
        field.save()
        XCTAssertEqual(stored(defaults), UnitConversion.fromDisplay(40, unit: "lbs"))
    }

    func testSave_writesOnce() {
        let defaults = suite(kg: 20.41, unit: "kg")
        var field = BarWeightField(defaults: defaults)
        field.userTyped("16")
        field.save()
        XCTAssertEqual(stored(defaults), 16.0)

        defaults.set(99.0, forKey: UserDefaultsKeys.barWeightKg)
        field.save()
        XCTAssertEqual(stored(defaults), 99.0, "a second save writes nothing")
    }

    func testCommaAndPoint_bothSave20Point5Kg() {
        for entry in ["20,5", "20.5", " 20,5 "] {
            let defaults = suite(kg: 30.0, unit: "kg")
            var field = BarWeightField(defaults: defaults)
            field.userTyped(entry)
            field.save()
            XCTAssertEqual(stored(defaults), 20.5, "'\(entry)'")
        }
    }

    func testUnusableEntries_saveNothing_andAUnitChangeLeavesThemAsTyped() {
        for entry in ["", "0", "-5", "20.5.5", "abc"] {
            let defaults = suite(kg: 30.0, unit: "kg")
            var field = BarWeightField(defaults: defaults)
            field.userTyped(entry)
            field.unitChanged(to: "lbs")
            XCTAssertEqual(field.text, entry, "'\(entry)' is left as typed")
            XCTAssertEqual(field.unit, "lbs", "'\(entry)'")
            field.save()
            XCTAssertEqual(stored(defaults), 30.0, "'\(entry)' saves nothing")
            XCTAssertEqual(BarWeightField(defaults: defaults).text, "30", "'\(entry)': reopened, the saved bar shows")
        }
    }

    // MARK: - A restore or an import replaced the data

    func testDataReplaced_dropsTheTypedNumber_showsTheStoredBar_andSaveWritesNothing() {
        // (a) A typed number, then a restore to 15 kg in kg.
        let a = suite(kg: 20.41, unit: "lbs")
        var fieldA = BarWeightField(defaults: a)
        fieldA.userTyped("50")
        a.set(15.0, forKey: UserDefaultsKeys.barWeightKg)
        a.set("kg", forKey: UserDefaultsKeys.displayUnit)
        fieldA.reload()
        XCTAssertEqual(fieldA.text, "15")
        XCTAssertEqual(fieldA.unit, "kg")
        fieldA.save()
        XCTAssertEqual(stored(a), 15.0)

        // (b) A typed number kept through a unit change, then the same restore.
        let b = suite(kg: 20.41, unit: "lbs")
        var fieldB = BarWeightField(defaults: b)
        fieldB.userTyped("50")
        fieldB.unitChanged(to: "kg")
        b.set(15.0, forKey: UserDefaultsKeys.barWeightKg)
        b.set("kg", forKey: UserDefaultsKeys.displayUnit)
        fieldB.reload()
        XCTAssertEqual(fieldB.text, "15")
        fieldB.save()
        XCTAssertEqual(stored(b), 15.0)

        // (c) A restore whose bar equals the old one, in kg.
        let c = suite(kg: 20.41, unit: "lbs")
        var fieldC = BarWeightField(defaults: c)
        fieldC.userTyped("50")
        c.set(20.41, forKey: UserDefaultsKeys.barWeightKg)
        c.set("kg", forKey: UserDefaultsKeys.displayUnit)
        fieldC.reload()
        XCTAssertEqual(fieldC.text, "20.5")
        fieldC.save()
        XCTAssertEqual(stored(c), 20.41)
    }

    // MARK: - The hint

    func testHint_is45InLbs_and20InKg() {
        XCTAssertEqual(BarWeightField.hint(unit: "lbs"), "45")
        XCTAssertEqual(BarWeightField.hint(unit: "kg"), "20")

        var field = BarWeightField(defaults: suite(kg: nil, unit: "lbs"))
        XCTAssertEqual(field.hint, "45")
        field.userTyped("")
        field.unitChanged(to: "kg")
        XCTAssertEqual(field.hint, "20")
    }
}
