import Foundation

/// Why a turn of `AgentLoop` ended `degraded` — read from `AgentLoop.lastStopCause`, in memory only (`AgentTurn`
/// stores none). A degraded turn has exactly one cause; when more than one holds, the first case below wins.
enum AgentStopCause: Equatable {
    /// The round's stream carried `outputLimitReached`: the reply was cut at the reply limit — also when that round
    /// asked for tools or took the total over the budget.
    case replyLength
    /// At the end of a round that asked for tools, the turn's token total was over the effective budget: those tools
    /// were not run and no further round was sent.
    case budget
    /// The last allowed round asked for a tool: the loop ran out of iterations.
    case steps
}
