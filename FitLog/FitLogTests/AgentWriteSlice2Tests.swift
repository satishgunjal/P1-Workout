import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent write-tools Slice 2 — the five Q6 `.blocked` ops. NO API, NO network, in the
/// normal suite. Rules 14+15: each guard is proven to FIRE on a plant, not merely observed green. The block is
/// shown to be caused by ORIGIN + CLASS (agent refused at the gate; a non-agent origin passes the gate), never
/// by the op being broken for everyone — and a blocked op NEVER writes.
@MainActor
final class AgentWriteSlice2Tests: XCTestCase {

    /// The five Q6 blocked ops and their EXACT redirect lines (P10 — decision 15: each is one of Coach's "I can't"
    /// lines, naming a section of today's Settings). These are USER-FACING — a wrong place misdirects the user, so
    /// they are TYPED HERE and asserted VERBATIM, never read from `CoachLimits`. PLANT: a line changed by a word,
    /// or a command pointed at another line → RED.
    private static let expected: [(command: WriteCommand, redirect: String)] = [
        (.disableAppLock,
         "I can't turn App Lock on or off. You can do that in Settings, under Health and Privacy."),
        (.restoreReplaceBackup,
         "I can't restore a backup or undo a restore. You can do that in Settings, under Backup and Restore."),
        (.eraseCoachData,
         "I can't delete all Coach data or clear the conversation. You can do that in Settings, under Coach."),
        (.restorePreRestoreSnapshot,
         "I can't restore a backup or undo a restore. You can do that in Settings, under Backup and Restore."),
        (.raiseSpendCap,
         "I can't change my own spending limit. You can change it in Settings, under Coach."),
    ]

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    // MARK: - Classification is single-sourced on WriteCommand

    /// EXACTLY the five Q6 ops are `.blocked` with the verbatim redirect; EVERY other command stays
    /// `.confirmable` with NO redirect. This catches both a mis-classified confirmable op (blocking something
    /// the agent should be able to propose) and a redirect typo, from the one source of truth (`WriteCommand`).
    func testClassification_onlyTheFiveAreBlocked_withVerbatimRedirects() {
        let blocked = Dictionary(uniqueKeysWithValues: Self.expected.map { ($0.command, $0.redirect) })
        for command in WriteCommand.allCases {
            if let redirect = blocked[command] {
                XCTAssertEqual(command.confirmClass, .blocked, "\(command.rawValue) must be .blocked")
                XCTAssertEqual(command.uiRedirect, redirect, "\(command.rawValue) redirect must be verbatim")
            } else {
                XCTAssertEqual(command.confirmClass, .confirmable, "\(command.rawValue) must stay .confirmable")
                XCTAssertNil(command.uiRedirect, "\(command.rawValue) confirmable op must carry no redirect")
            }
        }
        XCTAssertEqual(WriteCommand.allCases.filter { $0.confirmClass == .blocked }.count, 5,
                       "there must be exactly five blocked ops")
    }

    // MARK: - Each blocked op: .agent blocks + never writes; .userUI passes the gate (origin-gated, not inert)

    /// For each blocked op:
    /// - `.agent` → `runBlocked` throws `WriteGateError.blocked` carrying the EXACT redirect, BEFORE any body,
    ///   and the store is untouched (a blocked op that silently no-ops OR writes is a FAIL).
    /// - PLANT: the SAME call with `.userUI` does NOT throw `.blocked` — it PASSES the gate and reaches the
    ///   deliberately-unbuilt body, which hard-fails with `BlockedWriteError` (never a silent write/no-op). A
    ///   different error on `.userUI` proves the `.agent` refusal comes from ORIGIN + CLASS, not a broken op.
    ///   (These ops have no real user-write path THROUGH the executor — the user's real path is the section of
    ///   Settings the redirect line names; the executor exists only to refuse the agent.)
    func testEachBlockedOp_agentBlocksVerbatim_writesNothing_userUIPassesGate() throws {
        for (command, redirect) in Self.expected {
            let context = try freshStore()
            let executor = WriteCommandExecutor(context: context)

            // .agent → refused at the gate with the exact redirect.
            XCTAssertThrowsError(try executor.runBlocked(command, origin: .agent),
                                 "\(command.rawValue): .agent must be blocked") { error in
                guard case WriteGateError.blocked(let got) = error else {
                    return XCTFail("\(command.rawValue): expected WriteGateError.blocked, got \(error)")
                }
                XCTAssertEqual(got, redirect, "\(command.rawValue): thrown redirect must be verbatim")
            }

            // NEVER WRITES — the store has no rows. These ops have no executor write path at all.
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 0,
                           "\(command.rawValue): a blocked op must write nothing")
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSession>()), 0,
                           "\(command.rawValue): a blocked op must write nothing")

            // PLANT — origin-gated, not inert: .userUI passes the gate and hits the unbuilt body (different error).
            XCTAssertThrowsError(try executor.runBlocked(command, origin: .userUI),
                                 "\(command.rawValue): .userUI must reach the unbuilt body") { error in
                if case WriteGateError.blocked = error {
                    return XCTFail("\(command.rawValue): .userUI must NOT be gate-blocked — the block is agent-only")
                }
                guard case BlockedWriteError.hasNoExecutorBody(let c) = error else {
                    return XCTFail("\(command.rawValue): expected BlockedWriteError.hasNoExecutorBody, got \(error)")
                }
                XCTAssertEqual(c, command, "\(command.rawValue): body sentinel must name the same command")
            }
            // Still nothing written after the .userUI attempt either.
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 0,
                           "\(command.rawValue): .userUI must also write nothing (unbuilt body)")
        }
    }

    // MARK: - The five have no write tool (A36)

    /// P10 — the five blocked ops stay WITHOUT a write tool: none of them is among the commands Coach's write
    /// tools propose, and every command a write tool proposes is `.confirmable`.
    /// PLANT: a descriptor added for a blocked op → RED.
    func testBlockedOps_haveNoWriteTool() throws {
        let executor = WriteToolExecutor(context: try freshStore(), sink: WriteProposalSink(),
                                         displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let commands = executor.commands
        XCTAssertFalse(commands.isEmpty, "the write tools propose commands")
        for (command, _) in Self.expected {
            XCTAssertFalse(commands.contains(command), "\(command.rawValue) must have no write tool")
        }
        for command in commands {
            XCTAssertEqual(command.confirmClass, .confirmable, "\(command.rawValue): a write tool's command is confirmable")
        }
    }
}
