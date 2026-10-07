import XCTest
import SwiftData
@testable import FitLog

/// Coach's custom-exercise writes honour the unique-name rule (operator decision 2026-10-02, reversing B3's "duplicate
/// names are allowed"): a name held by another custom exercise — active OR archived — or by a built-in is refused at
/// PROPOSE with NO card (back to the model, naming what holds it so Coach can use it instead), and RE-CHECKED at
/// CONFIRM (a rejected card, no write). Unarchive is refused when the exercise's name is now taken. NO live network.
@MainActor
final class AgentCustomExerciseUniqueNameTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func executor(_ ctx: ModelContext, _ sink: WriteProposalSink) -> WriteToolExecutor {
        WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }
    private func result(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
    }
    private func customs(_ ctx: ModelContext) throws -> [CustomExercise] {
        try WorkoutRepository(context: ctx).customExercises(includeArchived: true)
    }
    @discardableResult
    private func create(_ ctx: ModelContext, _ name: String, archived: Bool = false) throws -> CustomExercise {
        let repo = WorkoutRepository(context: ctx)
        let ex = try repo.createCustomExercise(name: name, dimensions: [], loadType: "barbell", loadKind: "external")
        if archived { try repo.archiveCustomExercise(ex) }
        return ex
    }

    // MARK: - Propose time — refused to the model, NO card (PLANT-AND-CATCH TARGETS)

    /// create_custom_exercise refuses an ACTIVE duplicate, an ARCHIVED duplicate, and a BUILT-IN name (incl. variants);
    /// the refusal names what holds it (id, name, built-in / archived); NO card. PLANT: drop the propose-time check →
    /// RED (a pending card).
    func testCreate_refusesActiveArchivedAndBuiltInNames_noCard() async throws {
        let ctx = try makeContext()
        let row = try create(ctx, "Barbell Row")
        let old = try create(ctx, "Old Machine", archived: true)
        let cases: [(String, String, String, Bool, Bool)] = [
            ("barbell-row", row.id, "Barbell Row", false, false),
            ("old machine", old.id, "Old Machine", false, true),
            ("Pullup", "pull_up", "Pull-up", true, false),
            ("bench press", "bench_press", "Bench Press", true, false),
        ]
        for (candidate, id, name, isBuiltIn, isArchived) in cases {
            let sink = WriteProposalSink()
            let r = try result(try await executor(ctx, sink).execute(
                name: "create_custom_exercise", argumentsJSON: "{\"name\":\"\(candidate)\",\"loadKind\":\"external\"}"))
            XCTAssertEqual(r["status"] as? String, "rejected", "‘\(candidate)’ — got \(r)")
            XCTAssertEqual(r["existingExerciseId"] as? String, id, "‘\(candidate)’")
            XCTAssertEqual(r["existingExerciseName"] as? String, name)
            XCTAssertEqual(r["existingIsBuiltIn"] as? Bool, isBuiltIn)
            XCTAssertEqual(r["existingIsArchived"] as? Bool, isArchived)
            XCTAssertTrue(sink.proposals.isEmpty, "‘\(candidate)’: a refused create records NO card")
        }
        XCTAssertEqual(try customs(ctx).count, 2, "nothing created")
    }

    /// A name that merely contains a built-in word, or a genuinely new name, still proposes a normal card. PLANT:
    /// refuse every name (or match on contains) → RED.
    func testCreate_containsBuiltInWord_orNewName_proposesCard() async throws {
        let ctx = try makeContext()
        try create(ctx, "Barbell Row")
        for name in ["Pull-up Assist Band", "Cable Row"] {
            let sink = WriteProposalSink()
            let raw = try await executor(ctx, sink).execute(
                name: "create_custom_exercise", argumentsJSON: "{\"name\":\"\(name)\",\"loadKind\":\"band\"}")
            XCTAssertTrue(raw.contains("awaiting_confirmation"), "‘\(name)’ — got \(raw)")
            XCTAssertEqual(sink.proposals.map(\.state), [.pending])
        }
    }

    /// rename_custom_exercise refuses another exercise's name (active or archived) and a built-in name (no card), but
    /// allows a case/punctuation-only change to its OWN name. PLANT: drop the rename check → RED (a card for the clash);
    /// ignore its own id → RED (own-name change refused).
    func testRename_refusesTakenAndBuiltIn_allowsOwnVariant() async throws {
        let ctx = try makeContext()
        let row = try create(ctx, "Barbell Row")
        let leg = try create(ctx, "Leg Press")
        let old = try create(ctx, "Old Machine", archived: true)
        for (newName, holderID) in [("barbell row", row.id), ("OLD-MACHINE", old.id), ("Squat", "squat")] {
            let sink = WriteProposalSink()
            let r = try result(try await executor(ctx, sink).execute(name: "rename_custom_exercise",
                argumentsJSON: "{\"exerciseId\":\"\(leg.id)\",\"newName\":\"\(newName)\"}"))
            XCTAssertEqual(r["status"] as? String, "rejected", "‘\(newName)’ — got \(r)")
            XCTAssertEqual(r["existingExerciseId"] as? String, holderID)
            XCTAssertTrue(sink.proposals.isEmpty, "a refused rename records NO card")
        }
        let ownSink = WriteProposalSink()
        let own = try await executor(ctx, ownSink).execute(name: "rename_custom_exercise",
            argumentsJSON: "{\"exerciseId\":\"\(leg.id)\",\"newName\":\"Leg-Press\"}")
        XCTAssertTrue(own.contains("awaiting_confirmation"), "its own name in another spelling is allowed — got \(own)")
        XCTAssertEqual(leg.name, "Leg Press", "propose writes nothing")
    }

    /// unarchive_custom_exercise is refused when the archived exercise's name is now held by another exercise: NO
    /// card, naming the holder, and the message says to rename that exercise FIRST (never a dead end). PLANT: drop the
    /// propose-time unarchive check → RED (a pending card).
    func testUnarchive_nameNowTaken_refusedNoCard_saysRenameFirst() async throws {
        let ctx = try makeContext()
        let archived = try create(ctx, "Row", archived: true)
        let active = try create(ctx, "row")   // pre-rule duplicate (repo writes are unguarded)
        let sink = WriteProposalSink()
        let r = try result(try await executor(ctx, sink).execute(name: "unarchive_custom_exercise",
            argumentsJSON: "{\"exerciseId\":\"\(archived.id)\"}"))
        XCTAssertEqual(r["status"] as? String, "rejected", "got \(r)")
        XCTAssertEqual(r["existingExerciseId"] as? String, active.id)
        XCTAssertTrue((r["message"] as? String ?? "").contains("Rename that exercise first, then unarchive this one."),
                      "got \(r)")
        XCTAssertTrue(sink.proposals.isEmpty, "a refused unarchive records NO card")
        XCTAssertTrue(archived.isArchived, "still archived")
    }

    // MARK: - Confirm time — taken meanwhile → rejected card, NO write

    /// The name was free at propose, then taken (e.g. on the custom-exercise screen) before Confirm: the confirm-time
    /// re-check refuses and writes nothing. PLANT: drop the confirm re-check → RED (a second same-named exercise).
    func testConfirm_createNameTakenMeanwhile_rejected_noWrite() throws {
        let ctx = try makeContext()
        let args = CreateCustomExerciseArgs(name: "Cable Row", loadKind: "external", dimensions: [],
                                            increment: nil, restSeconds: nil, displayUnit: "kg")
        let meanwhile = try create(ctx, "cable-row")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(args, context: ctx,
                                                                           executor: WriteCommandExecutor(context: ctx)),
                       .rejected(CustomExerciseNameRule.agentCreateTakenMessage(
                           .custom(id: meanwhile.id, name: "cable-row", isArchived: false))))
        XCTAssertEqual(try customs(ctx).map(\.name), ["cable-row"], "NO second exercise written")
    }

    /// Same for a rename whose target name was taken between propose and confirm. PLANT: drop the rename confirm
    /// re-check → RED (renamed into a duplicate).
    func testConfirm_renameNameTakenMeanwhile_rejected_noWrite() throws {
        let ctx = try makeContext()
        let leg = try create(ctx, "Leg Press")
        let meanwhile = try create(ctx, "Hack Squat")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameCustomExercise(
            RenameCustomExerciseArgs(exerciseID: leg.id, newName: "HACK SQUAT"), context: ctx,
            executor: WriteCommandExecutor(context: ctx)),
                       .rejected(CustomExerciseNameRule.agentRenameTakenMessage(
                           .custom(id: meanwhile.id, name: "Hack Squat", isArchived: false))))
        XCTAssertEqual(leg.name, "Leg Press", "nothing renamed")
    }

    /// Same for an unarchive whose name was taken between propose and confirm. PLANT: drop the unarchive confirm
    /// re-check → RED (unarchived into a duplicate).
    func testConfirm_unarchiveNameTakenMeanwhile_rejected_noWrite() throws {
        let ctx = try makeContext()
        let archived = try create(ctx, "Row", archived: true)
        let meanwhile = try create(ctx, "ROW")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmUnarchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: archived.id), context: ctx, executor: WriteCommandExecutor(context: ctx)),
                       .rejected(CustomExerciseNameRule.unarchiveRefusedMessage(
                           exerciseName: "Row", holder: .custom(id: meanwhile.id, name: "ROW", isArchived: false))))
        XCTAssertTrue(archived.isArchived, "still archived")
    }

    // MARK: - Tool descriptions (STRING-LEVEL — not a plant target)

    func testDescriptions_stateUniqueArchivedBuiltInAndUseExisting() throws {
        let ctx = try makeContext()
        let exec = executor(ctx, WriteProposalSink())
        func desc(_ name: String) throws -> String { try XCTUnwrap(exec.schemas.first { $0.name == name }).description }
        let create = try desc("create_custom_exercise"), rename = try desc("rename_custom_exercise")
        let unarchive = try desc("unarchive_custom_exercise")
        XCTAssertFalse(create.contains("Duplicate names are allowed"), "the reversed B3 sentence is gone")
        XCTAssertTrue(create.contains("Names must be UNIQUE"), create)
        XCTAssertTrue(create.contains("INCLUDING an archived one"), create)
        XCTAssertTrue(create.contains("Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip"), create)
        XCTAssertTrue(create.contains("use the existing exercise instead"), create)
        XCTAssertTrue(rename.contains("Names must be UNIQUE"), rename)
        XCTAssertTrue(unarchive.contains("unarchiving is refused"), unarchive)
        XCTAssertTrue(unarchive.contains("rename the other custom exercise first"), unarchive)
    }
}
