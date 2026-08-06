import XCTest
@testable import FitLog

/// Issue 2: the pure (mode, positive magnitude) ↔ signed-load mapping behind the bodyweight-lift
/// load direct-editor. Sign is mode-driven (never typed), matching `externalLoadKg`: 0 = BW,
/// > 0 = added, < 0 = assisted.
final class BodyweightLoadInputTests: XCTestCase {

    // MARK: mode → signed value

    func testSignedValue_bodyweightIsZero() {
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .bodyweight, magnitude: 0), 0)
        // BW ignores any magnitude.
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .bodyweight, magnitude: 25), 0)
    }

    func testSignedValue_addedIsPositive() {
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .added, magnitude: 25), 25)
    }

    func testSignedValue_assistedIsNegative() {
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .assisted, magnitude: 20), -20)
    }

    // MARK: magnitude is positive-only (a typed sign is ignored, never stored)

    func testSignedValue_ignoresTypedNegativeSign() {
        // A stray negative magnitude must not flip the mode's sign.
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .added, magnitude: -25), 25)
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .assisted, magnitude: -20), -20)
    }

    // MARK: reverse (pre-select on open)

    func testDecompose_preselectsFromCurrentValue() {
        let assisted = BodyweightLoadInput.decompose(signedValue: -20)
        XCTAssertEqual(assisted.mode, .assisted)
        XCTAssertEqual(assisted.magnitude, 20)

        let added = BodyweightLoadInput.decompose(signedValue: 25)
        XCTAssertEqual(added.mode, .added)
        XCTAssertEqual(added.magnitude, 25)

        let bw = BodyweightLoadInput.decompose(signedValue: 0)
        XCTAssertEqual(bw.mode, .bodyweight)
        XCTAssertEqual(bw.magnitude, 0)
    }

    // MARK: round-trip + stepper parity

    func testRoundTrip_decomposeThenSignedValue() {
        for value in [-20.0, -0.5, 0, 5, 25, 45] {
            let d = BodyweightLoadInput.decompose(signedValue: value)
            XCTAssertEqual(BodyweightLoadInput.signedValue(mode: d.mode, magnitude: d.magnitude), value,
                           "round-trip must preserve \(value)")
        }
    }

    func testStepperParity_sameTargetSameValue() {
        // A stepper that nudged down to −20 and a direct-edit of Assisted/20 must store the identical
        // signed value; likewise Added/25 vs a stepper that nudged up to +25.
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .assisted, magnitude: 20), -20)
        XCTAssertEqual(BodyweightLoadInput.signedValue(mode: .added, magnitude: 25), 25)
    }
}
