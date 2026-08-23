import XCTest
import SwiftUI
@testable import FitLog

/// Phase 5.1 Build J — the markdown block classifier behind `MarkdownText`. This proves the parser
/// turns markdown into rendered blocks (headings/bullets/paragraphs) rather than leaving literal `#`/`-`
/// syntax in the text. What only a screenshot can show — that the rendered headings look bold/large and
/// bullets are indented on screen — is NOT asserted here; see the committed screenshots.
final class MarkdownRenderingTests: XCTestCase {

    func testHeading_stripsHashes_andRecordsLevel() {
        XCTAssertEqual(MarkdownRendering.blocks("# Title"), [.heading(level: 1, text: "Title")])
        XCTAssertEqual(MarkdownRendering.blocks("### Squat · last 3 months"),
                       [.heading(level: 3, text: "Squat · last 3 months")])
    }

    func testBullets_variousMarkers_stripToText() {
        XCTAssertEqual(MarkdownRendering.blocks("- one"), [.bullet(text: "one")])
        XCTAssertEqual(MarkdownRendering.blocks("* two"), [.bullet(text: "two")])
        XCTAssertEqual(MarkdownRendering.blocks("• three"), [.bullet(text: "three")])
    }

    func testParagraph_andBlankLines() {
        XCTAssertEqual(MarkdownRendering.blocks("just text"), [.paragraph(text: "just text")])
        XCTAssertEqual(MarkdownRendering.blocks(""), [.blank])
    }

    /// A realistic v2 answer parses into a heading + three bullets — NO literal "#"/"-" left as text.
    func testRealisticAnswer_parsesToHeadingAndBullets_noLiteralSyntax() {
        let md = """
        ### Squat · last 3 months

        - **Jul 22** — best session: **105 kg × 5**.
        - **Jun 17** — volume **1,200 kg**, among the lowest.
        """
        let blocks = MarkdownRendering.blocks(md)
        XCTAssertEqual(blocks.count, 4)
        guard case .heading(3, let h) = blocks[0] else { return XCTFail("first block should be a heading") }
        XCTAssertFalse(h.contains("#"), "heading text has no literal hashes")
        XCTAssertEqual(blocks[1], .blank)
        guard case .bullet(let b1) = blocks[2] else { return XCTFail("expected a bullet") }
        XCTAssertFalse(b1.hasPrefix("-"), "bullet marker stripped from text")
        guard case .bullet = blocks[3] else { return XCTFail("expected a bullet") }
    }

    // MARK: - Tables (Build 8b)

    /// A well-formed pipe table parses into a `.table` with header + rows; the delimiter row is CONSUMED
    /// (never a block of its own) and outer pipes are stripped. Alignment colons are accepted and ignored.
    func testTable_wellFormed_parsesHeaderAndRows_delimiterConsumed() {
        let md = """
        | Exercise | Sessions |
        |---|---:|
        | Bench Press | 12 |
        | Squat | 9 |
        """
        let blocks = MarkdownRendering.blocks(md)
        XCTAssertEqual(blocks, [
            .table(header: ["Exercise", "Sessions"],
                   rows: [["Bench Press", "12"], ["Squat", "9"]]),
        ], "one table block; the dashes/colons delimiter row is consumed, not rendered")
    }

    /// A single line with pipes but NO delimiter row beneath it is a paragraph, not a table — the
    /// delimiter row is the whole distinction.
    func testPipesWithoutDelimiter_isParagraphNotTable() {
        XCTAssertEqual(MarkdownRendering.blocks("totals | bench | squat"),
                       [.paragraph(text: "totals | bench | squat")])
        // A pipe line followed by ordinary prose (not dashes) is still two paragraphs, not a table.
        XCTAssertEqual(MarkdownRendering.blocks("| a | b |\nnot a delimiter"),
                       [.paragraph(text: "| a | b |"), .paragraph(text: "not a delimiter")])
    }

    /// DECIDED behaviour for ragged rows: normalise to the WIDEST row, padding shorter ones (and the
    /// header) with empty cells. NOTHING is dropped — a too-short row gains blanks, a too-long row widens
    /// the table (adding an empty header cell above the extra column).
    func testTable_raggedRows_paddedToWidest_nothingDropped() {
        let md = """
        | A | B |
        |---|---|
        | short |
        | x | y | z |
        """
        let blocks = MarkdownRendering.blocks(md)
        XCTAssertEqual(blocks, [
            .table(header: ["A", "B", ""],                 // widened to 3 by the over-long row
                   rows: [["short", "", ""],               // padded up
                          ["x", "y", "z"]]),               // kept whole — no cell dropped
        ])
    }

    /// A table between a heading and bullets leaves BOTH intact — the table ends at the blank line, so the
    /// following bullets classify normally.
    func testTable_betweenHeadingAndBullets_bothIntact() {
        let md = """
        ### Breakdown

        | Exercise | Sessions |
        |---|---|
        | Bench | 12 |

        - **Bench** led the month.
        """
        let blocks = MarkdownRendering.blocks(md)
        XCTAssertEqual(blocks[0], .heading(level: 3, text: "Breakdown"))
        XCTAssertEqual(blocks[1], .blank)
        XCTAssertEqual(blocks[2], .table(header: ["Exercise", "Sessions"], rows: [["Bench", "12"]]))
        XCTAssertEqual(blocks[3], .blank)
        XCTAssertEqual(blocks[4], .bullet(text: "**Bench** led the month."))
    }

    /// An empty table body — header + delimiter, no rows — must not crash and yields a table with no rows.
    func testTable_emptyBody_headerOnly_noCrash() {
        let md = """
        | Exercise | Sessions |
        |---|---|
        """
        XCTAssertEqual(MarkdownRendering.blocks(md),
                       [.table(header: ["Exercise", "Sessions"], rows: [])])
    }

    /// Inline bold is applied (not left as literal `**`), and a malformed inline string falls back to
    /// plain text rather than crashing.
    func testInline_boldApplied_andMalformedFallsBack() {
        let bold = MarkdownRendering.inline("**105 kg**")
        XCTAssertFalse(String(bold.characters).contains("*"), "** markers consumed by the renderer")
        XCTAssertEqual(String(bold.characters), "105 kg")

        let malformed = MarkdownRendering.inline("unclosed **bold and a lone #")
        XCTAssertFalse(String(malformed.characters).isEmpty, "malformed inline never yields empty/crash")
    }
}
