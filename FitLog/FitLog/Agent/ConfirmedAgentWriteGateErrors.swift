import Foundation

// The executor gate's two error types, moved word for word out of `ConfirmedAgentWrite.swift`.

/// The `.agent`-path gate error thrown by `WriteCommandExecutor.run` (Phase 5.3 write-tools Slice 1).
enum WriteGateError: Error, CustomStringConvertible {
    /// `.agent` + confirmable with NO `ConfirmedAgentWrite` — a programmer error / spoof path. Loud on purpose:
    /// a silent no-op would hide a broken gate.
    case confirmationRequired(WriteCommand)
    /// `.agent` + blocked — refuse and redirect to the UI. Reachable as of write-tools Slice 2 (the five Q6 ops).
    case blocked(uiRedirect: String)

    var description: String {
        switch self {
        case .confirmationRequired(let c): return "agent write '\(c.rawValue)' requires confirmation (no token)"
        case .blocked(let redirect): return "agent may not perform this write — \(redirect)"
        }
    }
}

/// The body-unreachable sentinel for a `.blocked` command (write-tools Slice 2). A blocked op has NO executor
/// write body — it exists only to be refused on the `.agent` path, where `run(_:origin:_:)` throws
/// `WriteGateError.blocked` BEFORE any closure runs. `.userUI`/`.system` are not legitimate callers (the real
/// user path is the dedicated screen/service named in the command's `uiRedirect`), so if one ever reaches the
/// closure it HARD-FAILS by throwing this — never a silent write, never a silent no-op. Distinct from
/// `WriteGateError` on purpose: this is NOT the gate; it is the deliberately-unbuilt body.
enum BlockedWriteError: Error, CustomStringConvertible {
    case hasNoExecutorBody(WriteCommand)

    var description: String {
        switch self {
        case .hasNoExecutorBody(let c): return "blocked write '\(c.rawValue)' has no executor body — it is refused, never performed"
        }
    }
}
