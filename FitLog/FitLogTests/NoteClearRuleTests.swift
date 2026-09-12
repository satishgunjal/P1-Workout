import XCTest
import SwiftData
@testable import FitLog

/// The LOCKED audio-aware note-clear rule now lives in the executor, not the view (Build 3a-1):
/// `WriteCommandExecutor.applyNoteText` is the ONE decision layer both writers pass through — the logger
/// view today and the agent's Family-3 note-write tool later. This proves the invariant AT THE EXECUTOR:
/// a note is deleted ONLY when the new text is empty AND it carries no audio; a voice-only note (audio
/// present, text cleared) is KEPT. Contract: docs/features/voice-notes.md, decision #5 (v6, LOCKED).
///
/// No API, no network — the normal suite. The voice-only branch is plant-and-catch-proven (see the
/// build handback): it is the branch that protects real user recordings from being deleted.
@MainActor
final class NoteClearRuleTests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func liveNote(id: UUID, in context: ModelContext) throws -> ExerciseNote? {
        try context.fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.id == id })).first
    }

    // MARK: - Non-empty text → row kept, text updated

    func testApplyNoteText_nonEmpty_updatesText_keepsRow() throws {
        let context = try freshStore()
        let exec = WriteCommandExecutor(context: context)
        let note = ExerciseNote(sessionID: UUID(), exerciseID: "bench_press",
                                variationKey: "bench_press", text: "old")
        context.insert(note)
        try context.save()
        let id = note.id

        let deleted = try exec.applyNoteText(note, to: "felt strong today", origin: .userUI)

        XCTAssertFalse(deleted, "a text edit never deletes the row")
        let survivor = try liveNote(id: id, in: context)
        XCTAssertNotNil(survivor)
        XCTAssertEqual(survivor?.text, "felt strong today")
    }

    // MARK: - Empty text + NO audio → row deleted

    func testApplyNoteText_emptyNoAudio_deletesRow() throws {
        let context = try freshStore()
        let exec = WriteCommandExecutor(context: context)
        let note = ExerciseNote(sessionID: UUID(), exerciseID: "bench_press",
                                variationKey: "bench_press", text: "scratch")
        context.insert(note)
        try context.save()
        let id = note.id

        let deleted = try exec.applyNoteText(note, to: "", origin: .userUI)

        XCTAssertTrue(deleted, "an empty text-only note is deleted")
        let survivor = try liveNote(id: id, in: context)
        XCTAssertNil(survivor, "the text-only note row must be gone")
    }

    // MARK: - Empty text + audio present → voice-only note KEPT (the protected branch)

    func testApplyNoteText_emptyWithAudio_keepsVoiceOnlyNote_textEmptied() throws {
        let context = try freshStore()
        let exec = WriteCommandExecutor(context: context)
        let audio = "\(UUID().uuidString).m4a"
        let note = ExerciseNote(sessionID: UUID(), exerciseID: "bench_press",
                                variationKey: "bench_press", text: "will be cleared",
                                audioPath: audio, durationSec: 12)
        context.insert(note)
        try context.save()
        let id = note.id

        let deleted = try exec.applyNoteText(note, to: "", origin: .userUI)

        // This assertion is the plant-and-catch RED line: under the planted regression (empty+audio →
        // deleteNote), `deleted` is true and this fails FIRST — the voice-only note would be wrongly deleted.
        XCTAssertFalse(deleted, "a voice-only note must NEVER be deleted by an empty-text clear")
        let survivor = try liveNote(id: id, in: context)
        XCTAssertNotNil(survivor, "the voice-only note row must survive an empty-text clear")
        XCTAssertEqual(survivor?.text, "", "its text is cleared to empty")
        XCTAssertEqual(survivor?.audioPath, audio, "its audio is untouched")
    }
}
