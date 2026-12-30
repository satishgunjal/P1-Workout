import Foundation

/// The instruction that rides every proposal (feature "Coach finds things, calculates, and talks better", decision 16;
/// docs/features/agent-layer.md "Write tools and the command layer"). When a write tool puts a card up, its result
/// carries one more key, `instruction`, so the card speaks and Coach adds nothing more — or one short sentence about
/// what it assumed or matched. TOOL-LEVEL guidance (CLAUDE.md "AGENT GUIDANCE IS LAYERED"): it rides the tool's RESULT
/// and stands in no paragraph of the base prompt. MODEL-FACING, never rendered.
///
/// Added at ONE place, `WriteToolExecutor.execute`, which every write tool's result passes through on its way back to
/// the loop — so every write tool, and any added later, carries it, and no tool handler writes `instruction` itself.
enum AgentCardInstruction {

    /// The instruction's text — decision 16's, character for character.
    static let text = "The card is on screen and says what will happen. Write nothing more, or at most ONE short sentence that says something the card does not show: what you assumed or matched. Never restate the card. Never say anything is logged, saved or done: nothing is saved until the user taps Confirm. No lead-in."

    /// `result` with one more key, `instruction` (the text above), when `result` is a JSON object whose `status` is
    /// exactly "awaiting_confirmation". Any other status, and a string that is not a JSON object, comes back unchanged.
    /// The existing text is kept byte for byte — `summary` and every other key keep their values — and the key is
    /// appended before the object's closing brace, its value JSON-escaped.
    static func attach(to result: String) -> String {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(result.utf8))) as? [String: Any],
              object["status"] as? String == "awaiting_confirmation",
              let close = result.lastIndex(of: "}"),
              let value = try? JSONSerialization.data(withJSONObject: text,
                                                      options: [.fragmentsAllowed, .withoutEscapingSlashes])
        else { return result }
        return String(result[..<close]) + ",\"instruction\":" + String(decoding: value, as: UTF8.self)
            + String(result[close...])
    }
}
