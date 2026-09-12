import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 3 Build 3a-2 — the confirmable `write_exercise_note` agent tool. It targets a
/// note by the (session, exercise, variation) triple and upserts its TEXT through the executor, routing a clear
/// through the 3a-1 audio-aware `applyNoteText`. NO API, NO network, in the normal suite.
///
/// The voice-only clear THROUGH THE AGENT PATH is plant-and-catch-proven (see the build handback): 3a-1 proved
/// `applyNoteText` holds the rule; this proves the AGENT confirm helper reaches it rather than deleting outright.
@MainActor
final class AgentWriteExerciseNoteTests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private let exID = "bench_press"
    private let vk = "bench_press|angle=flat|equipment=barbell"

    @discardableResult
    private func activeSession(in ctx: ModelContext) throws -> WorkoutSession {
        let s = WorkoutSession(dayKey: "2026-09-12")   // status defaults "active"
        ctx.insert(s); try ctx.save()
        return s
    }

    private func note(session: WorkoutSession, text: String, audio: String? = nil, in ctx: ModelContext) throws -> ExerciseNote {
        let n = ExerciseNote(sessionID: session.id, exerciseID: exID, variationKey: vk, text: text,
                             audioPath: audio, durationSec: audio == nil ? nil : 12)
        ctx.insert(n); try ctx.save()
        return n
    }

    private func args(_ session: WorkoutSession, _ text: String) -> NoteWriteArgs {
        NoteWriteArgs(sessionID: session.id.uuidString, exerciseID: exID, variationKey: vk, text: text)
    }

    private func liveNote(_ session: WorkoutSession, in ctx: ModelContext) -> ExerciseNote? {
        ConfirmedAgentWrite.resolveNote(sessionID: session.id, exerciseID: exID, variationKey: vk, in: ctx)
    }

    // MARK: - Insert (no existing note, non-empty text)

    func testInsert_newNote_createsRowWithText() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let exec = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(args(s, "felt strong"), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .wrote)
        let n = try XCTUnwrap(liveNote(s, in: ctx))
        XCTAssertEqual(n.text, "felt strong")
        XCTAssertNil(n.audioPath)
    }

    // MARK: - Update (existing note, non-empty text)

    func testUpdate_existingNote_replacesText() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        _ = try note(session: s, text: "old", in: ctx)
        let exec = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(args(s, "new text"), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .wrote)
        XCTAssertEqual(try XCTUnwrap(liveNote(s, in: ctx)).text, "new text")
    }

    // MARK: - Clear with NO audio → row deleted

    func testClear_noAudio_deletesRow() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        _ = try note(session: s, text: "scratch", in: ctx)
        let exec = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(args(s, ""), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .wrote)
        XCTAssertNil(liveNote(s, in: ctx), "a text-only note is removed on clear")
    }

    // MARK: - Clear WITH audio → voice-only note KEPT (the protected branch, via the AGENT path)

    func testAgentClear_voiceOnlyNote_isKept_notDeleted() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let audio = "\(UUID().uuidString).m4a"
        _ = try note(session: s, text: "will be cleared", audio: audio, in: ctx)
        let exec = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(args(s, ""), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .wrote)
        // Plant-and-catch RED line: under a regression that routes the agent clear to deleteNote, the row is
        // gone and this XCTUnwrap fails — the voice recording would have been orphaned.
        let survivor = try XCTUnwrap(liveNote(s, in: ctx), "the voice-only note must survive an agent clear")
        XCTAssertEqual(survivor.text, "", "its text is cleared")
        XCTAssertEqual(survivor.audioPath, audio, "its recording is kept")
    }

    // MARK: - No note to clear (empty text, no existing note) → rejected, no write

    func testClear_noExistingNote_rejected() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let exec = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(args(s, ""), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .rejected(ConfirmedAgentWrite.noNoteToClearMessage))
        XCTAssertNil(liveNote(s, in: ctx))
    }

    // MARK: - Session gone → rejected, no write

    func testSessionGone_rejected() throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)
        let bogus = NoteWriteArgs(sessionID: UUID().uuidString, exerciseID: exID, variationKey: vk, text: "hi")

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(bogus, context: ctx, executor: exec)

        XCTAssertEqual(outcome, .rejected(ConfirmedAgentWrite.noteSessionUnavailableMessage))
    }

    // MARK: - Finished session is not a writable target → rejected (symmetry rule #6)

    func testFinishedSession_notWritable_rejected() throws {
        let ctx = try freshStore()
        let s = WorkoutSession(dayKey: "2026-09-10")
        s.status = "finished"; s.finishedAt = Date()
        ctx.insert(s); try ctx.save()
        let exec = WriteCommandExecutor(context: ctx)

        let outcome = try ConfirmedAgentWrite.confirmWriteExerciseNote(args(s, "hi"), context: ctx, executor: exec)

        XCTAssertEqual(outcome, .rejected(ConfirmedAgentWrite.noteSessionUnavailableMessage),
                       "a finished workout's notes are read-only — the agent must not edit them")
    }

    // MARK: - Token gate: .agent + confirmable without a token THROWS

    func testTokenGate_agentNoteWrites_throwWithoutToken() throws {
        let ctx = try freshStore()
        let s = try activeSession(in: ctx)
        let existing = try note(session: s, text: "x", in: ctx)
        let exec = WriteCommandExecutor(context: ctx)
        let fresh = ExerciseNote(sessionID: s.id, exerciseID: exID, variationKey: vk, text: "y")

        XCTAssertThrowsError(try exec.insertNote(fresh, origin: .agent),
                             "insertNote on .agent without a token must throw the gate error")
        XCTAssertThrowsError(try exec.updateNoteText(existing, to: "z", origin: .agent),
                             "updateNoteText on .agent without a token must throw the gate error")
        XCTAssertThrowsError(try exec.deleteNote(existing, origin: .agent),
                             "deleteNote on .agent without a token must throw the gate error")
        XCTAssertThrowsError(try exec.applyNoteText(existing, to: "", origin: .agent),
                             "applyNoteText on .agent without a token must throw the gate error")
    }
}
