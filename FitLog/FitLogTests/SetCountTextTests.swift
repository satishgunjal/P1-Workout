import XCTest
@testable import FitLog

/// The shared count text that names warm-ups, `SetFormatting.setCountText(working:warmup:)` (docs/features/logger.md,
/// "Finishing and discarding" — the finish sheet's exercise chips): no warm-ups reads as `setCountLabel`; warm-ups
/// only reads "1 warmup set" / "{n} warmup sets"; both read "{working text} · {n} warmup", the middle dot U+00B7 with
/// one space each side. `setCountLabel` itself is unchanged. Pure — no store.
final class SetCountTextTests: XCTestCase {

    private func text(_ working: Int, _ warmup: Int) -> String {
        SetFormatting.setCountText(working: working, warmup: warmup)
    }

    /// No warm-ups → the working count as `setCountLabel` reads it.
    func testWorkingOnly_readsAsSetCountLabel() {
        XCTAssertEqual(text(3, 0), "3 sets")
        XCTAssertEqual(text(1, 0), "1 set")
        XCTAssertEqual(text(0, 0), "0 sets")
    }

    /// Warm-ups only → the warm-ups are named, never "0 sets". PLANT: answer `setCountLabel(working)` whenever
    /// working is 0 → RED.
    func testWarmupOnly_namesTheWarmups() {
        XCTAssertEqual(text(0, 1), "1 warmup set")
        XCTAssertEqual(text(0, 2), "2 warmup sets")
        XCTAssertNotEqual(text(0, 1), "0 sets")
        XCTAssertNotEqual(text(0, 2), "0 sets")
    }

    /// Both kinds → both counts kept. PLANT: drop the warm-up half of a mixed count → RED.
    func testMixed_keepsBothCounts() {
        XCTAssertEqual(text(3, 2), "3 sets \u{00B7} 2 warmup")
        XCTAssertEqual(text(1, 1), "1 set \u{00B7} 1 warmup")
        XCTAssertEqual(text(1, 3), "1 set \u{00B7} 3 warmup")
    }

    /// The separator is the LOCKED middle dot with exactly one space each side — no other separator.
    func testSeparator_isMiddleDotWithOneSpaceEachSide() {
        let mixed = text(3, 2)
        XCTAssertEqual(mixed.components(separatedBy: " \u{00B7} "), ["3 sets", "2 warmup"])
        XCTAssertEqual(mixed.unicodeScalars.filter { $0 == "\u{00B7}" }.count, 1, "exactly one middle dot")
        for forbidden in ["-", ",", "\u{2014}", "\u{2022}", "  "] {
            XCTAssertFalse(mixed.contains(forbidden), "'\(mixed)' contains '\(forbidden)'")
        }
    }

    /// The word is "warmup": never "warm-up", never "warmups", never capitalised.
    func testWord_isWarmup_neverHyphenatedOrPlural() {
        for (working, warmup) in [(0, 1), (0, 2), (3, 2), (1, 1)] {
            let t = text(working, warmup)
            XCTAssertTrue(t.contains("warmup"), "'\(t)' names the warm-ups")
            for forbidden in ["warm-up", "warmups", "Warmup"] {
                XCTAssertFalse(t.contains(forbidden), "'\(t)' contains '\(forbidden)'")
            }
        }
    }

    /// Zero warm-ups is exactly `setCountLabel`, for every working count.
    func testZeroWarmups_equalsSetCountLabel() {
        for n in 0...5 {
            XCTAssertEqual(text(n, 0), SetFormatting.setCountLabel(n), "working \(n)")
        }
    }

    /// `setCountLabel`'s outputs are unchanged by the new helper.
    func testSetCountLabel_outputsUnchanged() {
        XCTAssertEqual(SetFormatting.setCountLabel(1), "1 set")
        XCTAssertEqual(SetFormatting.setCountLabel(0), "0 sets")
        XCTAssertEqual(SetFormatting.setCountLabel(3), "3 sets")
        XCTAssertEqual(SetFormatting.setCountLabel(1, working: true), "1 working set")
        XCTAssertEqual(SetFormatting.setCountLabel(4, working: true), "4 working sets")
    }
}
