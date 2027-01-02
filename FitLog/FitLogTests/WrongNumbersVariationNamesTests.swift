import XCTest
@testable import FitLog

/// Feature "wrong-numbers", slice 6 (P15): `CustomExerciseInput.resolveDimensions` refuses two variations with the same
/// name, naming both rows; docs/features/exercise-catalog.md "The Exercises screens". All data is invented.
@MainActor
final class WrongNumbersVariationNamesTests: XCTestCase {

    /// P15 — THE SAME NAME IS REFUSED, naming both rows, counted in the rows as passed (a blank row counts too). Names
    /// differing in case, in spaces or punctuation, and two names with no letter or digit that are stored alike.
    /// PLANT: accept "Grip" and "grip" with the check on → RED. Compare the stored keys alone → RED ("GripWidth").
    /// Compare `NameRule`'s keys alone → RED ("—"). Count only the named rows → RED (three rows).
    func testSameName_isRefused_namingBothRows() {
        let pairs = [("Grip", "grip"), ("Grip Width", "grip_width"), ("Grip Width", "GripWidth"), ("—", "—")]
        for (first, second) in pairs {
            XCTAssertEqual(CustomExerciseInput.resolveDimensions([(first, "Wide, Narrow"), (second, "High, Low")]),
                           .failure(.sameName(first: 0, second: 1)), "'\(first)' and '\(second)'")
        }
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("Grip", "Wide"), ("", ""), ("GRIP", "High")]),
                       .failure(.sameName(first: 0, second: 2)), "the blank row between them counts")
    }

    /// P15 — DIFFERENT NAMES ARE ACCEPTED, as typed: a name that contains the other, and two names with no letter or
    /// digit that are stored differently. PLANT: match on "contains" → RED. Count two empty `NameRule` keys as the same
    /// → RED ("—" and "!").
    func testDifferentNames_areAccepted() {
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("Grip", "Wide, Narrow"), ("Grip Width", "Close, Far")]),
                       .success([
                           Dimension(key: "grip", label: "Grip", options: ["Wide", "Narrow"], defaultValue: "Wide"),
                           Dimension(key: "grip_width", label: "Grip Width", options: ["Close", "Far"],
                                     defaultValue: "Close"),
                       ]))
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("—", "Wide"), ("!", "High")]),
                       .success([
                           Dimension(key: "—", label: "—", options: ["Wide"], defaultValue: "Wide"),
                           Dimension(key: "!", label: "!", options: ["High"], defaultValue: "High"),
                       ]))
    }

    /// P15 — A NAME WITHOUT OPTIONS IS REFUSED FIRST, with that row's index, whichever way round the rows stand, and
    /// also when two other rows before it share a name. PLANT: report a shared name as soon as it is seen → RED.
    func testNameWithoutOptions_isRefusedFirst() {
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("Grip", ""), ("grip", "High")]),
                       .failure(.labelWithoutOptions(row: 0)))
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("Grip", "Wide"), ("grip", "")]),
                       .failure(.labelWithoutOptions(row: 1)))
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("Grip", "Wide"), ("grip", "High"), ("Stance", "")]),
                       .failure(.labelWithoutOptions(row: 2)))
    }

    /// P15 — WITH THE CHECK LEFT OUT "Grip" and "grip" resolve to two variations of one key, in order (an exercise that
    /// has sets, whose variations can't be changed). PLANT: ignore the parameter → RED.
    func testCheckLeftOut_sameNames_resolveToTwoVariations() {
        XCTAssertEqual(CustomExerciseInput.resolveDimensions([("Grip", "Wide"), ("grip", "High")],
                                                             refusingSameNames: false),
                       .success([
                           Dimension(key: "grip", label: "Grip", options: ["Wide"], defaultValue: "Wide"),
                           Dimension(key: "grip", label: "grip", options: ["High"], defaultValue: "High"),
                       ]))
    }
}
