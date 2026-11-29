import XCTest
@testable import FitLog

/// The load card's titles and captions, one home for the logger and History's set sheet
/// (`LoadEntryText`, docs/features/logger.md "Load entry"; feature property P5). Every text is
/// asserted whole, so a text differing by one character — a separator, the minus sign, a unit,
/// the bar figure — fails a test.
final class LoadEntryTextTests: XCTestCase {

    /// The app's default bar, 45 lb (`UserDefaultsKeys.defaultBarWeightKg`, 20.41 kg).
    private let bar45lbKg = UserDefaultsKeys.defaultBarWeightKg
    private let bar20kgKg = 20.0

    private func title(_ style: LoadEntryStyle, _ unit: String) -> String {
        LoadEntryText.title(style: style, displayUnit: unit)
    }

    private func caption(_ style: LoadEntryStyle, _ unit: String, barKg: Double) -> String? {
        LoadEntryText.caption(style: style, displayUnit: unit, barWeightKg: barKg)
    }

    // MARK: lbs, 45 lb bar

    func testLbs_barbell_title() {
        XCTAssertEqual(title(.barbell, "lbs"), "Weight (lbs)")
    }

    func testLbs_barbell_caption_namesThe45lbBar() {
        XCTAssertEqual(caption(.barbell, "lbs", barKg: bar45lbKg), "Enter total incl. 45 lbs bar")
    }

    func testLbs_barbell_caption_45lbTypedInLbs_alsoReads45() {
        let kg = UnitConversion.fromDisplay(45, unit: "lbs")
        XCTAssertEqual(caption(.barbell, "lbs", barKg: kg), "Enter total incl. 45 lbs bar")
    }

    func testLbs_dumbbell_title() {
        XCTAssertEqual(title(.dumbbell, "lbs"), "Per hand (lbs)")
    }

    func testLbs_dumbbell_caption() {
        XCTAssertEqual(caption(.dumbbell, "lbs", barKg: bar45lbKg), "Per hand · both arms count toward volume")
    }

    func testLbs_bodyweight_title() {
        XCTAssertEqual(title(.bodyweight, "lbs"), "Load")
    }

    func testLbs_bodyweight_caption_middleDotsAndRealMinus() {
        XCTAssertEqual(caption(.bodyweight, "lbs", barKg: bar45lbKg),
                       "BW = bodyweight \u{00B7} + added \u{00B7} \u{2212} assisted")
    }

    func testLbs_stack_title() {
        XCTAssertEqual(title(.stack, "lbs"), "Stack position")
    }

    func testLbs_stack_caption() {
        XCTAssertEqual(caption(.stack, "lbs", barKg: bar45lbKg),
                       "Machine pin/plate position (not counted in volume)")
    }

    func testLbs_band_title() {
        XCTAssertEqual(title(.band, "lbs"), "Band")
    }

    func testLbs_band_caption() {
        XCTAssertEqual(caption(.band, "lbs", barKg: bar45lbKg), "Name or colour (not counted in volume)")
    }

    // MARK: kg, 20 kg bar

    func testKg_barbell_title() {
        XCTAssertEqual(title(.barbell, "kg"), "Weight (kg)")
    }

    func testKg_barbell_caption_namesThe20kgBar() {
        XCTAssertEqual(caption(.barbell, "kg", barKg: bar20kgKg), "Enter total incl. 20 kg bar")
    }

    func testKg_dumbbell_title() {
        XCTAssertEqual(title(.dumbbell, "kg"), "Per hand (kg)")
    }

    func testKg_dumbbell_caption() {
        XCTAssertEqual(caption(.dumbbell, "kg", barKg: bar20kgKg), "Per hand · both arms count toward volume")
    }

    func testKg_bodyweight_title() {
        XCTAssertEqual(title(.bodyweight, "kg"), "Load")
    }

    func testKg_bodyweight_caption_middleDotsAndRealMinus() {
        XCTAssertEqual(caption(.bodyweight, "kg", barKg: bar20kgKg),
                       "BW = bodyweight \u{00B7} + added \u{00B7} \u{2212} assisted")
    }

    func testKg_stack_title() {
        XCTAssertEqual(title(.stack, "kg"), "Stack position")
    }

    func testKg_stack_caption() {
        XCTAssertEqual(caption(.stack, "kg", barKg: bar20kgKg),
                       "Machine pin/plate position (not counted in volume)")
    }

    func testKg_band_title() {
        XCTAssertEqual(title(.band, "kg"), "Band")
    }

    func testKg_band_caption() {
        XCTAssertEqual(caption(.band, "kg", barKg: bar20kgKg), "Name or colour (not counted in volume)")
    }
}
