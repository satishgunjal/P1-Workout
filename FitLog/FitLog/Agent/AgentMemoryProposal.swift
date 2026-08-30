import Foundation

/// The memory-proposal MARKER the model may emit in an answer, and the pure logic that detects it and
/// strips it from what the user sees (agent-layer #17 / L13, Phase 5.2 Build 9b).
///
/// **The mechanism (design gate, option B of three).** The model emits a structured marker inside its
/// answer; Swift detects it and renders a confirmation card. The other two options were rejected: prose
/// ("want me to remember that?") needs a special case with no write tool until 5.3 and parsing "yes" is
/// ambiguous; Swift deciding "does this sound durable?" is exactly the classifier judgement R6 says not
/// to build, and would fire false offers constantly.
///
/// **Why this Swift-side detection is ACCEPTABLE here where S3's grounded/general badge was REJECTED.**
/// Both are "the model emits a marker, Swift acts on its presence." The difference is the FAILURE MODE.
/// At S3 a missing marker made ungrounded text render as grounded — a SILENT WRONG CLAIM, the worst
/// outcome, so the shape was rejected. Here a missing marker means no card appears — a MISSED OFFER, and
/// the user can still add the fact by hand in Settings (Build 9a). The worst case is silence, not a lie.
/// That is the whole distinction, and it is recorded in `docs/decisions.md` 2026-08-24 (Build 9b) so a
/// future reader does not see a rejected pattern reused and assume the rejection was forgotten.
///
/// **The marker NEVER renders as text.** `strip` removes it from every displayed answer — while
/// streaming (so its characters never leak, even a half-arrived one) and on settle. Detection of the
/// FACT (`firstFact`) is only consumed on settle, from the complete answer, so a truncated marker never
/// produces a card. Malformed or truncated markers degrade to nothing: no card, no crash, no marker text.
enum AgentMemoryProposal {

    /// The opener keyword. `⟦` is U+27E6 (MATHEMATICAL LEFT WHITE SQUARE BRACKET) — the same rare bracket
    /// family used to fence note/memory DATA in the prompt, and it does not occur in normal answer prose,
    /// which is what makes a "hide any trailing unclosed `⟦`" rule safe below.
    static let opener = "⟦REMEMBER:"
    private static let closer = "⟧"
    private static let openBracket = "⟦"

    /// The single proposed fact in `text`, or nil. **ONE per answer, and it must be the END-position
    /// marker.** The prompt tells the model to emit the offer on its own line AT THE END of its answer
    /// (`CoachSystemPrompt`), so a valid proposal is the LAST complete `⟦REMEMBER: … ⟧` with nothing but
    /// whitespace after its closer. Enforcing the end position is what ignores a `⟦REMEMBER:` that a user
    /// NOTE, quoted back mid-answer, would contain — a mid-text marker is not the model's offer (the Build
    /// 9c known limitation, R6). A marker with no closer (truncated), an empty fact, or a last marker not
    /// at the end all yield nil, so a malformed or mid-text-only marker never becomes a card.
    static func firstFact(in text: String) -> String? {
        // The LAST opener — the model's offer is the FINAL marker, never a quoted mid-text one.
        guard let open = text.range(of: opener, options: .backwards) else { return nil }
        guard let close = text.range(of: closer, range: open.upperBound..<text.endIndex) else { return nil }
        // END position: only whitespace may follow the closer, else this last marker is not the offer.
        guard text[close.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let fact = text[open.upperBound..<close.lowerBound]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return fact.isEmpty ? nil : fact
    }

    /// `text` with EVERY marker removed for display.
    ///
    /// **Byte-identical to the input when there is no marker** — the regression guarantee (an answer that
    /// proposes nothing must render exactly as it does today). Removes every complete `⟦REMEMBER: … ⟧`
    /// run, AND a trailing UNCLOSED `⟦…` (a marker still streaming), so no marker character is ever shown.
    static func strip(from text: String) -> String {
        // Fast path: no bracket at all → return the ORIGINAL string, untouched.
        guard text.contains(openBracket) else { return text }

        var s = text
        var removed = false

        // Every COMPLETE marker.
        while let open = s.range(of: opener),
              let close = s.range(of: closer, range: open.upperBound..<s.endIndex) {
            s.removeSubrange(open.lowerBound..<close.upperBound)
            removed = true
        }
        // A TRAILING unclosed opener bracket (a marker mid-stream, or a partial opener token the keyword
        // match cannot catch yet — `⟦`, `⟦R`, `⟦REMEM`, …). Safe because `⟦` never appears otherwise.
        if let lastOpen = s.range(of: openBracket, options: .backwards),
           s.range(of: closer, range: lastOpen.upperBound..<s.endIndex) == nil {
            s.removeSubrange(lastOpen.lowerBound..<s.endIndex)
            removed = true
        }

        guard removed else { return s }
        // Trim ONLY the whitespace/newlines a removal left behind (e.g. the blank last line the marker
        // sat on). Never reached on the no-marker fast path, so it cannot alter an ordinary answer.
        while let last = s.last, last == " " || last == "\n" || last == "\t" { s.removeLast() }
        return s
    }
}
