import XCTest
@testable import FitLog

/// Phase 4 Build 3c — pure input-handling logic for the custom-exercise CRUD UI (view-free).
final class CustomExerciseInputTests: XCTestCase {

    // MARK: Name

    func testTrimmedName() {
        XCTAssertEqual(CustomExerciseInput.trimmedName("  Cable Row  "), "Cable Row")
        XCTAssertEqual(CustomExerciseInput.trimmedName("Row"), "Row")
        XCTAssertNil(CustomExerciseInput.trimmedName(""))
        XCTAssertNil(CustomExerciseInput.trimmedName("   "))
        XCTAssertNil(CustomExerciseInput.trimmedName("\n\t "))
        // 2026-10-02: no letter or digit = no name (NameRule.isBlank) — a punctuation-only name is refused too.
        XCTAssertNil(CustomExerciseInput.trimmedName("---"))
        XCTAssertEqual(CustomExerciseInput.trimmedName(" 5x5 "), "5x5")
    }

    // MARK: Options parser

    func testParseOptions_commaAndNewline_trimsAndDropsEmpties() {
        XCTAssertEqual(CustomExerciseInput.parseOptions("Low, Mid, High"), ["Low", "Mid", "High"])
        XCTAssertEqual(CustomExerciseInput.parseOptions("Low\nMid\nHigh"), ["Low", "Mid", "High"])
        XCTAssertEqual(CustomExerciseInput.parseOptions("  Low , ,Mid,\n, High ,"), ["Low", "Mid", "High"])
        XCTAssertEqual(CustomExerciseInput.parseOptions("Wide\n, Narrow"), ["Wide", "Narrow"])
        XCTAssertEqual(CustomExerciseInput.parseOptions("   "), [])
        XCTAssertEqual(CustomExerciseInput.parseOptions(""), [])
    }

    // MARK: Dimensions — first-becomes-default, label-without-options rejected

    func testResolveDimensions_firstOptionBecomesDefault_orderPreserved() {
        let result = CustomExerciseInput.resolveDimensions([("Stance", "Narrow, Wide"), ("", "")])
        guard case .success(let dims) = result else { return XCTFail("expected success") }
        XCTAssertEqual(dims.count, 1)
        XCTAssertEqual(dims[0].key, "stance")
        XCTAssertEqual(dims[0].label, "Stance")
        XCTAssertEqual(dims[0].options, ["Narrow", "Wide"])
        XCTAssertEqual(dims[0].defaultValue, "Narrow", "the FIRST option is the default")
    }

    func testResolveDimensions_zeroDimensionsIsValid() {
        let result = CustomExerciseInput.resolveDimensions([("", ""), ("  ", "\n")])
        guard case .success(let dims) = result else { return XCTFail("expected success") }
        XCTAssertTrue(dims.isEmpty, "both rows blank → zero dimensions (valid, mirrors dip)")
    }

    func testResolveDimensions_labelWithoutOptions_rejected() {
        let result = CustomExerciseInput.resolveDimensions([("Grip", "   "), ("Stance", "A, B")])
        guard case .failure(let err) = result else { return XCTFail("expected failure") }
        XCTAssertEqual(err, .labelWithoutOptions(row: 0))
    }

    func testResolveDimensions_optionsWithoutLabel_skipped() {
        // Options but no label → skipped (a dimension needs a label); not an error.
        let result = CustomExerciseInput.resolveDimensions([("", "A, B, C")])
        guard case .success(let dims) = result else { return XCTFail("expected success") }
        XCTAssertTrue(dims.isEmpty)
    }

    func testResolveDimensions_twoDimensions_ordered() {
        let result = CustomExerciseInput.resolveDimensions([("Grip", "Over, Under"), ("Stance", "Narrow, Wide")])
        guard case .success(let dims) = result else { return XCTFail("expected success") }
        XCTAssertEqual(dims.map(\.key), ["grip", "stance"])
    }

    // MARK: Plain-language ⇆ loadKind, BOTH directions

    func testLoadKindOption_toLoadKind() {
        XCTAssertEqual(LoadKindOption.external.loadKind, "external")
        XCTAssertEqual(LoadKindOption.externalAdded.loadKind, "externalAdded")
        XCTAssertEqual(LoadKindOption.stack.loadKind, "stack")
        XCTAssertEqual(LoadKindOption.band.loadKind, "band")
    }

    func testLoadKindOption_fromLoadKind() {
        XCTAssertEqual(LoadKindOption.from(loadKind: "external"), .external)
        XCTAssertEqual(LoadKindOption.from(loadKind: "externalAdded"), .externalAdded)
        XCTAssertEqual(LoadKindOption.from(loadKind: "stack"), .stack)
        XCTAssertEqual(LoadKindOption.from(loadKind: "band"), .band)
        XCTAssertNil(LoadKindOption.from(loadKind: "machine"))
    }

    func testLoadKindOption_labelsAreHumanReadable_notRawEnum() {
        // The user must never see the raw enum string.
        for opt in LoadKindOption.allCases {
            XCTAssertNotEqual(opt.label, opt.rawValue, "\(opt) label must be plain language, not the enum string")
            XCTAssertFalse(opt.explanation.isEmpty)
        }
        XCTAssertEqual(LoadKindOption.external.label, "Barbell / plate weight")
        XCTAssertEqual(LoadKindOption.externalAdded.label, "Bodyweight, can add or assist")
        XCTAssertEqual(LoadKindOption.stack.label, "Machine stack")
        XCTAssertEqual(LoadKindOption.band.label, "Band")
    }

    func testLoadKindOption_derivedLoadType() {
        // external → barbell (so e1RM computes); the rest → bodyweight (stack/band excluded anyway).
        XCTAssertEqual(LoadKindOption.external.loadType, "barbell")
        XCTAssertEqual(LoadKindOption.externalAdded.loadType, "bodyweight")
        XCTAssertEqual(LoadKindOption.stack.loadType, "bodyweight")
        XCTAssertEqual(LoadKindOption.band.loadType, "bodyweight")
    }

    // MARK: Frozen-state derivation from referenceCount

    func testFrozenStateDerivation() {
        XCTAssertFalse(CustomExerciseInput.isFrozen(referenceCount: 0))
        XCTAssertTrue(CustomExerciseInput.isFrozen(referenceCount: 1))
        XCTAssertTrue(CustomExerciseInput.isFrozen(referenceCount: 12))

        XCTAssertNil(CustomExerciseInput.usageText(referenceCount: 0))
        XCTAssertEqual(CustomExerciseInput.usageText(referenceCount: 1), "Used in 1 set")
        XCTAssertEqual(CustomExerciseInput.usageText(referenceCount: 12), "Used in 12 sets")

        XCTAssertTrue(CustomExerciseInput.frozenReason(referenceCount: 12).contains("Used in 12 sets"))
        XCTAssertTrue(CustomExerciseInput.frozenReason(referenceCount: 12).contains("can't be changed"))
    }
}
