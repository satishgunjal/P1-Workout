import Foundation

/// The sets card's words (feature "coach-cards-whole-request", decision 19) — DISPLAYED COPY, owned by
/// docs/features/coach.md "Confirmation cards", character for character. Pure: no store, no clock, no write. Every
/// figure is in the `displayUnit` given. {label} is `VariationFormatting.entryLabel` of a set's canonical key
/// ("Bench Press · Flat · Barbell", "Dip").
enum AgentSetsCardWords {

    /// The card's text: one block per variation (canonical key), the blocks in the order the variations FIRST APPEAR
    /// among `sets`, an empty line between two blocks. A block is the variation's {label} on its own line, then
    /// "{i}. {set}" per set of that block in the given order, {i} counting from 1 within the block. No head line.
    static func cardText(sets: [LogSetArgs], displayUnit: String) -> String {
        var order: [String] = []
        var blocks: [String: [LogSetArgs]] = [:]
        for set in sets {
            if blocks[set.variationKey] == nil { order.append(set.variationKey) }
            blocks[set.variationKey, default: []].append(set)
        }
        return order.map { key -> String in
            let members = blocks[key] ?? []
            let label = VariationFormatting.entryLabel(exerciseID: members.first?.exerciseID ?? "", variationKey: key)
            let lines = members.enumerated().map { index, set in "\(index + 1). \(setText(set, displayUnit: displayUnit))" }
            return ([label] + lines).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// {set}: exactly what the single card (`ConfirmedAgentWrite.summary(for:displayUnit:)`) writes after its
    /// "Log {label}: " — load × reps with the unit token ("BW", "+N {unit}", the bare magnitude with the unit), then
    /// " · warmup" for a warm-up and " · RIR {n}" when a RIR is given (RIR 0 shown). Cut from that summary, so the two
    /// can never drift apart.
    static func setText(_ set: LogSetArgs, displayUnit: String) -> String {
        let single = ConfirmedAgentWrite.summary(for: set, displayUnit: displayUnit)
        let head = "Log \(VariationFormatting.entryLabel(exerciseID: set.exerciseID, variationKey: set.variationKey)): "
        return single.hasPrefix(head) ? String(single.dropFirst(head.count)) : single
    }

    /// The line after Confirm of a sets card: "Logged — {count}" ({count} "{n} sets"), an empty line, then the card's
    /// text — its summary, which is never changed (the continuation signal and the cards note read it). nil for every
    /// other card: the view keeps its usual line.
    static func confirmedLine(for proposal: WriteProposal) -> String? {
        guard case .logSets(let args) = proposal.payload else { return nil }
        return "Logged — \(SetFormatting.setCountLabel(args.sets.count))\n\n\(proposal.summary)"
    }
}
