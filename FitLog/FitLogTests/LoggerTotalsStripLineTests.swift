import XCTest
@testable import FitLog

/// The logger's totals strip line (docs/features/logger.md LG10, amended 2026-11-26): `ActiveWorkoutTotalsLine`.
/// The set count names the warm-ups as the shared count words do ("N working sets" with no warm-up, "N sets · M warmup"
/// with both, "N warmup sets" with warm-ups only); the volume element — with its separator — is left out when there is
/// no volume to show (no working sets, or 0 kg with some working set unweighable); otherwise the volume reads as the
/// strip always showed it. Every separator is the middle dot U+00B7 with one space each side.
final class LoggerTotalsStripLineTests: XCTestCase {

    private let volume = "1500 lbs"

    // MARK: - P1 — with a volume to show

    /// PLANT: drop the word "working" when there is no warm-up → RED ("3 sets").
    func testLine_workingOnly_plural_saysWorkingSets_thenVolume() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.text(exercise: "Bench Press", working: 3, warmup: 0, volumeText: volume),
                       "Bench Press \u{00B7} 3 working sets \u{00B7} 1500 lbs")
    }

    func testLine_workingOnly_single_saysWorkingSet_thenVolume() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.text(exercise: "Bench Press", working: 1, warmup: 0, volumeText: volume),
                       "Bench Press \u{00B7} 1 working set \u{00B7} 1500 lbs")
    }

    /// PLANT: drop the warm-ups from a mixed count, or keep "working" in it ("3 working sets · 2 warmup") → RED.
    func testLine_mixed_plural_namesWarmups_dropsWorking_thenVolume() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.text(exercise: "Bench Press", working: 3, warmup: 2, volumeText: volume),
                       "Bench Press \u{00B7} 3 sets \u{00B7} 2 warmup \u{00B7} 1500 lbs")
    }

    func testLine_mixed_single_namesWarmups_dropsWorking_thenVolume() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.text(exercise: "Bench Press", working: 1, warmup: 1, volumeText: volume),
                       "Bench Press \u{00B7} 1 set \u{00B7} 1 warmup \u{00B7} 1500 lbs")
    }

    /// PLANT: another separator (a bullet, a hyphen, an em-dash) → RED.
    func testLine_separatorIsMiddleDotWithOneSpaceEachSide() {
        let line = ActiveWorkoutTotalsLine.text(exercise: "Bench Press", working: 3, warmup: 2, volumeText: volume)
        XCTAssertEqual(line.components(separatedBy: " \u{00B7} "), ["Bench Press", "3 sets", "2 warmup", "1500 lbs"])
        for other in ["•", " - ", "—"] {
            XCTAssertFalse(line.contains(other), "no '\(other)' in '\(line)'")
        }
    }

    // MARK: - P2 — warm-ups only

    private func warmupOnly(_ n: Int) -> String {
        ActiveWorkoutTotalsLine.line(exercise: "Bench Press", working: 0, warmup: n, volumeKg: 0, hadUnweighted: false,
                                     displayUnit: "lbs")
    }

    private func assertNoVolume(_ line: String, file: StaticString = #filePath, line lineNo: UInt = #line) {
        for banned in ["0 working sets", "—", "lbs"] {
            XCTAssertFalse(line.contains(banned), "no '\(banned)' in '\(line)'", file: file, line: lineNo)
        }
    }

    /// PLANT: keep "0 working sets", or end in " · —" / " · 0 lbs" → RED.
    func testLine_warmupOnly_single_endsAfterTheCount() {
        let line = warmupOnly(1)
        XCTAssertEqual(line, "Bench Press \u{00B7} 1 warmup set")
        assertNoVolume(line)
    }

    func testLine_warmupOnly_plural_endsAfterTheCount() {
        let line = warmupOnly(2)
        XCTAssertEqual(line, "Bench Press \u{00B7} 2 warmup sets")
        assertNoVolume(line)
    }

    func testVolumeText_noWorkingSets_isNil() {
        XCTAssertNil(ActiveWorkoutTotalsLine.volumeText(volumeKg: 0, hadUnweighted: false, workingCount: 0,
                                                        displayUnit: "lbs"))
        XCTAssertNil(ActiveWorkoutTotalsLine.volumeText(volumeKg: 0, hadUnweighted: true, workingCount: 0,
                                                        displayUnit: "lbs"))
    }

    // MARK: - P3 — working sets with no volume to show

    private func unweighed(_ working: Int, _ warmup: Int) -> String {
        ActiveWorkoutTotalsLine.line(exercise: "Lat Pulldown", working: working, warmup: warmup, volumeKg: 0,
                                     hadUnweighted: true, displayUnit: "lbs")
    }

    private func assertEndsAfterTheCount(_ line: String, file: StaticString = #filePath, line lineNo: UInt = #line) {
        XCTAssertFalse(line.contains("—"), "no '—' in '\(line)'", file: file, line: lineNo)
        XCTAssertFalse(line.hasSuffix("\u{00B7}"), "no trailing '·' in '\(line)'", file: file, line: lineNo)
        XCTAssertFalse(line.hasSuffix("\u{00B7} "), "no trailing '· ' in '\(line)'", file: file, line: lineNo)
    }

    /// PLANT: show "—" as the volume, or leave the separator → RED.
    func testLine_unweighedWorking_plural_endsAfterTheCount() {
        let line = unweighed(3, 0)
        XCTAssertEqual(line, "Lat Pulldown \u{00B7} 3 working sets")
        assertEndsAfterTheCount(line)
    }

    func testLine_unweighedWorking_single_endsAfterTheCount() {
        let line = unweighed(1, 0)
        XCTAssertEqual(line, "Lat Pulldown \u{00B7} 1 working set")
        assertEndsAfterTheCount(line)
    }

    func testLine_unweighedMixed_endsAfterTheWarmupCount() {
        let line = unweighed(3, 2)
        XCTAssertEqual(line, "Lat Pulldown \u{00B7} 3 sets \u{00B7} 2 warmup")
        assertEndsAfterTheCount(line)
    }

    func testVolumeText_zeroKgAndUnweighed_isNil() {
        XCTAssertNil(ActiveWorkoutTotalsLine.volumeText(volumeKg: 0, hadUnweighted: true, workingCount: 3,
                                                        displayUnit: "lbs"))
    }

    // MARK: - P4 — the volume is otherwise unchanged

    func testVolumeText_realVolume_kg() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.volumeText(volumeKg: 1500, hadUnweighted: false, workingCount: 3,
                                                          displayUnit: "kg"), "1500 kg")
    }

    func testVolumeText_realVolume_lbs_halfPound() {
        let text = ActiveWorkoutTotalsLine.volumeText(volumeKg: 100, hadUnweighted: false, workingCount: 1,
                                                      displayUnit: "lbs")
        XCTAssertEqual(text, "220.5 lbs")
        XCTAssertEqual(text, "\(UnitConversion.formatValue(UnitConversion.toDisplay(100, unit: "lbs"))) lbs")
    }

    /// PLANT: drop a real volume when some sets were stack or band → RED.
    func testVolumeText_realVolume_shownWhenSomeSetsWereStackOrBand() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.volumeText(volumeKg: 1500, hadUnweighted: true, workingCount: 3,
                                                          displayUnit: "kg"), "1500 kg")
        XCTAssertEqual(ActiveWorkoutTotalsLine.line(exercise: "Lat Pulldown", working: 3, warmup: 1, volumeKg: 1500,
                                                    hadUnweighted: true, displayUnit: "kg"),
                       "Lat Pulldown \u{00B7} 3 sets \u{00B7} 1 warmup \u{00B7} 1500 kg")
    }

    /// PLANT: treat a weighed zero as "no volume" → RED.
    func testVolumeText_weighedZero_showsZeroWithUnit() {
        XCTAssertEqual(ActiveWorkoutTotalsLine.volumeText(volumeKg: 0, hadUnweighted: false, workingCount: 2,
                                                          displayUnit: "lbs"), "0 lbs")
        XCTAssertEqual(ActiveWorkoutTotalsLine.volumeText(volumeKg: 0, hadUnweighted: false, workingCount: 2,
                                                          displayUnit: "kg"), "0 kg")
        XCTAssertEqual(ActiveWorkoutTotalsLine.line(exercise: "Bench Press", working: 2, warmup: 0, volumeKg: 0,
                                                    hadUnweighted: false, displayUnit: "lbs"),
                       "Bench Press \u{00B7} 2 working sets \u{00B7} 0 lbs")
    }
}
