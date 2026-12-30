import Foundation

/// WHAT COACH CANNOT DO — the twelve "I can't" lines, each one plain sentence that names the place where the user
/// does it instead (a section or screen of today's Settings, or a screen of the app — never a row).
///
/// They reach Coach in ONE place: `list` closes the app's-things block (`AgentThings.block`), so it rides Coach's
/// FIRST system message on every request, before the memory block. The five blocked write commands take their
/// redirect lines from these same constants (`WriteCommand.uiRedirect`) — no line is typed twice.
/// Each line is a single string literal: what the user reads is exactly what is written here.
/// Owner doc: docs/features/agent-layer.md ("System prompt and memory injection").
nonisolated enum CoachLimits {

    static let appLock = "I can't turn App Lock on or off. You can do that in Settings, under Health and Privacy."
    static let restore = "I can't restore a backup or undo a restore. You can do that in Settings, under Backup and Restore."
    static let export = "I can't export or back up your data. You can do that in Settings, under Backup and Restore."
    static let coachData = "I can't delete all Coach data or clear the conversation. You can do that in Settings, under Coach."
    static let spendingLimit = "I can't change my own spending limit. You can change it in Settings, under Coach."
    static let general = "I can't change your units, appearance or bar weight. You can do that in Settings, under General."
    static let memory = "I can't change or delete what I remember. You can do that in Settings, under Coach. I can offer to remember something you tell me."
    static let routineDays = "I can't set a routine's days. You do that on the routine's own screen."
    static let weighIn = "I can't backdate or edit a weigh-in. I can log a new one now, or delete one."
    static let setExercise = "I can't change a set's exercise or variation. Delete the set and log it again."
    static let voiceNote = "I can't record or attach a voice note. You do that in the logger."
    static let appleHealth = "I can't connect Apple Health. You can do that in Settings, under Health and Privacy."

    /// The twelve lines, in their fixed order.
    static let lines: [String] = [
        appLock, restore, export, coachData, spendingLimit, general,
        memory, routineDays, weighIn, setExercise, voiceNote, appleHealth,
    ]

    /// The list's opening line — how Coach is to use the lines.
    static let heading = "WHAT YOU CANNOT DO — when asked for one of these, say its line as one sentence, name the place, and stop: no long apology, and no workaround that does not exist."

    /// The heading, then each line after "\n- "; no trailing newline.
    static var list: String {
        heading + lines.map { "\n- " + $0 }.joined()
    }
}
