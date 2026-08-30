import XCTest
@testable import FitLog

/// Phase 5.2 Build 9b — the pure marker logic behind the memory-proposal card (`AgentMemoryProposal`).
///
/// The card is only as trustworthy as this parser: a marker must produce exactly its fact, a malformed or
/// truncated one must degrade to nothing, and — the regression guarantee — an answer that proposes nothing
/// must be returned byte-for-byte so ordinary answers render exactly as they do today.
final class AgentMemoryProposalTests: XCTestCase {

    // MARK: - firstFact

    func testFirstFact_extractsTheFact_trimmed() {
        let text = "Noted.\n\n⟦REMEMBER:  Bad left shoulder — avoid overhead press. ⟧"
        XCTAssertEqual(AgentMemoryProposal.firstFact(in: text),
                       "Bad left shoulder — avoid overhead press.")
    }

    func testFirstFact_truncatedMarker_noCloser_returnsNil() {
        // A marker still streaming (opener, no closer) must NOT produce a card.
        XCTAssertNil(AgentMemoryProposal.firstFact(in: "Body ⟦REMEMBER: half a fact"))
    }

    func testFirstFact_emptyFact_returnsNil() {
        XCTAssertNil(AgentMemoryProposal.firstFact(in: "Body ⟦REMEMBER:   ⟧"))
    }

    func testFirstFact_noMarker_returnsNil() {
        XCTAssertNil(AgentMemoryProposal.firstFact(in: "An ordinary answer with no marker at all."))
    }

    // The offer is the END-position marker (the prompt emits it on its own line at the END). A marker a
    // NOTE quoted back mid-answer would contain must NOT win. FAILS-BEFORE (old firstFact took the FIRST
    // marker anywhere → "mid fact"); PASSES-AFTER (end-position → "end fact").
    func testFirstFact_endPositionMarkerWins_notMidText() {
        let text = "Here is the answer ⟦REMEMBER: mid fact⟧ and more prose ⟦REMEMBER: end fact⟧"
        XCTAssertEqual(AgentMemoryProposal.firstFact(in: text), "end fact",
                       "the END marker is the model's offer; a mid-text marker is ignored")
    }

    // A single marker that is NOT at the end (a quoted note marker with prose after it) is not an offer.
    func testFirstFact_midTextOnlyMarker_returnsNil() {
        let text = "You wrote ⟦REMEMBER: quoted from a note⟧ earlier — here is my actual answer."
        XCTAssertNil(AgentMemoryProposal.firstFact(in: text),
                     "a marker with non-whitespace after its closer is mid-text, not the end offer")
    }

    // MARK: - strip

    func testStrip_removesACompleteMarker_leavingCleanText() {
        let clean = AgentMemoryProposal.strip(from: "Here is my answer.\n\n⟦REMEMBER: A fact⟧")
        XCTAssertEqual(clean, "Here is my answer.")
        XCTAssertFalse(clean.contains("REMEMBER"))
        XCTAssertFalse(clean.contains("⟦"))
    }

    func testStrip_removesBothOfTwoMarkers() {
        let clean = AgentMemoryProposal.strip(from: "a ⟦REMEMBER: one⟧ b ⟦REMEMBER: two⟧ c")
        XCTAssertFalse(clean.contains("REMEMBER"))
        XCTAssertFalse(clean.contains("⟦"))
        XCTAssertTrue(clean.contains("a") && clean.contains("b") && clean.contains("c"))
    }

    func testStrip_hidesATrailingUnclosedMarker_soItNeverLeaksMidStream() {
        // While streaming, a half-arrived marker (opener, no closer) must not show its characters.
        XCTAssertEqual(AgentMemoryProposal.strip(from: "The answer so far ⟦REMEMBER: bad sho"),
                       "The answer so far")
        // Even a partial opener token that the keyword match cannot catch yet.
        XCTAssertEqual(AgentMemoryProposal.strip(from: "The answer so far ⟦REMEM"),
                       "The answer so far")
        XCTAssertEqual(AgentMemoryProposal.strip(from: "The answer so far ⟦"),
                       "The answer so far")
    }

    func testStrip_noMarker_isByteIdentical_theRegressionGuarantee() {
        // Trailing newline, bullets, and inline punctuation must all survive UNCHANGED.
        let plain = "A normal answer.\n\n- point one\n- point two\n"
        XCTAssertEqual(AgentMemoryProposal.strip(from: plain), plain)
        // A stray non-marker string is untouched too.
        let noBracket = "Nothing marker-like here at all."
        XCTAssertEqual(AgentMemoryProposal.strip(from: noBracket), noBracket)
    }

    func testStrip_malformedMarker_leavesNoMarkerTextAndNoCrash() {
        let clean = AgentMemoryProposal.strip(from: "Body ⟦REMEMBER: truncated, no closer")
        XCTAssertFalse(clean.contains("REMEMBER"))
        XCTAssertFalse(clean.contains("⟦"))
        XCTAssertEqual(clean, "Body")
    }
}
