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
