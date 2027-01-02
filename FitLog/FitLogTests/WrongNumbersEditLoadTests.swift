import XCTest
@testable import FitLog

/// P6 — AN UNTOUCHED WEIGHT IS STORED BACK AS IT WAS (docs/features/logger.md "Editing and deleting a set"): the load
/// the logger's Update stores, `LoggerEditLoad.storedLoad`. Stored kilograms are compared with exact equality: a load
/// worked out from the shown figure differs only in the decimals. `@MainActor` because the function and `LoadMode` are
/// main-actor-isolated.
@MainActor
final class WrongNumbersEditLoadTests: XCTestCase {

    private typealias Load = (mode: LoadMode, externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?)

    override func setUp() {
        super.setUp()
        armRealStateTripwire()
    }

    /// The function under test. The stack position and the band label are filled by default, so a kg set that keeps
    /// either one fails.
    private func stored(_ kg: Double?, _ mode: LoadMode, kind: String, input: Double, unit: String,
                        stack: Int = 4, label: String? = "Green") -> Load {
        LoggerEditLoad.storedLoad(storedKg: kg, storedMode: mode, loadKind: kind, inputDisplay: input,
                                  displayUnit: unit, inputStackPosition: stack, trimmedBandLabel: label)
    }

    private func assertLoad(_ load: Load, _ mode: LoadMode, kg: Double?, stack: Int? = nil, label: String? = nil,
                            _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(load.mode, mode, "\(what): the mode", file: file, line: line)
        XCTAssertEqual(load.externalLoadKg, kg, "\(what): the kilograms", file: file, line: line)
        XCTAssertEqual(load.stackPosition, stack, "\(what): the stack position", file: file, line: line)
        XCTAssertEqual(load.bandLabel, label, "\(what): the band label", file: file, line: line)
    }

    // MARK: - Untouched

    /// P6 — 61.25 kg opens as 135 lbs and comes back as 61.25. PLANT: work the load out from the display value when
    /// nothing changed (61.235…) → RED.
    func testUntouched_externalInPounds_keeps61Point25() {
        XCTAssertEqual(UnitConversion.toDisplay(61.25, unit: "lbs"), 135, "the value the edit card opens with")
        assertLoad(stored(61.25, .external, kind: "external", input: 135, unit: "lbs"), .external, kg: 61.25,
                   "61.25 kg, untouched")
    }

    /// P6 — 61.2 kg opens as 61.25 kg and comes back as 61.2. PLANT: work the load out from the display value when
    /// nothing changed (61.25) → RED.
    func testUntouched_externalInKilograms_keeps61Point2() {
        XCTAssertEqual(UnitConversion.toDisplay(61.2, unit: "kg"), 61.25, "the value the edit card opens with")
        assertLoad(stored(61.2, .external, kind: "external", input: 61.25, unit: "kg"), .external, kg: 61.2,
                   "61.2 kg, untouched")
    }

    /// P6 — the bodyweight exercises: +11.34 kg added, 0 (BW) and −9.07 kg assisted each come back with their mode.
    /// PLANT: work the load out from the display value when nothing changed → RED.
    func testUntouched_addedInPounds_keeps11Point34() {
        let cases: [(kg: Double, mode: LoadMode)] = [(11.34, .added), (0, .bodyweight), (-9.07, .assisted)]
        for item in cases {
            let opened = UnitConversion.toDisplay(item.kg, unit: "lbs")
            assertLoad(stored(item.kg, item.mode, kind: "externalAdded", input: opened, unit: "lbs"), item.mode,
                       kg: item.kg, "\(item.kg) kg, untouched at \(opened) lbs")
        }
    }

    // MARK: - Changed

    /// P6 — one step or another typed number is stored from the field, with the mode `resolveLoadMode` gives; a
    /// bodyweight exercise's change may move the mode. PLANT: give the stored load back when the weight changed → RED.
    func testChangedByOneStep_andTypedNumber_areStoredFromTheField() {
        let cases: [(kg: Double, mode: LoadMode, kind: String, input: Double, unit: String, expected: LoadMode)] = [
            (61.25, .external, "external", 135.5, "lbs", .external),
            (61.25, .external, "external", 140, "lbs", .external),
            (61.25, .external, "external", 61.5, "kg", .external),
            (11.34, .added, "externalAdded", 25.5, "lbs", .added),
            (11.34, .added, "externalAdded", 0, "lbs", .bodyweight),
            (11.34, .added, "externalAdded", -20, "lbs", .assisted),
        ]
        for item in cases {
            let what = "\(item.kg) kg changed to \(item.input) \(item.unit)"
            let kg = UnitConversion.fromDisplay(item.input, unit: item.unit)
            XCTAssertEqual(resolveLoadMode(loadKind: item.kind, externalLoadKg: kg), item.expected, what)
            assertLoad(stored(item.kg, item.mode, kind: item.kind, input: item.input, unit: item.unit), item.expected,
                       kg: kg, what)
        }
    }

    // MARK: - Stack, band, no stored load

    /// P6 — a stack set, a band set and a set with no stored load are written from the inputs. PLANT: give the stored
    /// fields back for one of them → RED.
    func testStackBandAndNoStoredLoad_areWrittenFromTheInputs() {
        assertLoad(stored(nil, .stack, kind: "stack", input: 0, unit: "lbs", stack: 8, label: nil), .stack, kg: nil,
                   stack: 8, "a stack set")
        assertLoad(stored(nil, .band, kind: "band", input: 0, unit: "lbs", stack: 1, label: "Red"), .band, kg: nil,
                   label: "Red", "a band set")
        assertLoad(stored(nil, .external, kind: "external", input: 0, unit: "lbs"), .external, kg: 0,
                   "an external set with no stored load")
    }
}
