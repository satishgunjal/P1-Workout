import XCTest
import SwiftData
@testable import FitLog

/// Coach's routine writes honour the unique-name rule (LOCKED 2026-10-01). On device Coach created "Push Day" twice —
/// confirmed writes aren't visible to it on later turns — so the app refuses a taken name: at PROPOSE, back to the model
/// with NO card (it learns the routine exists and can offer to add to it); and again at CONFIRM, for a name taken
/// meanwhile (e.g. on the routines screen) → a rejected card, no write. NO live network (LOCKED #5).
@MainActor
final class AgentRoutineUniqueNameTests: XCTestCase {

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
    private func names(_ ctx: ModelContext) throws -> [String] { try WorkoutRepository(context: ctx).allRoutines().map(\.name) }

    // MARK: - Propose time — refused to the model, NO card (PLANT-AND-CATCH TARGETS)

    /// create_routine refuses an exact, a case-different and a whitespace-different duplicate; the refusal names the
    /// existing routine (and its id); NO card is recorded. PLANT: drop the propose-time check → RED (a pending card).
    func testCreate_refusesTakenName_namesExisting_noCard() async throws {
        let ctx = try makeContext()
        let existing = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        for candidate in ["Push Day", "push day", "  Push   Day "] {
            let sink = WriteProposalSink()
            let r = try result(try await executor(ctx, sink).execute(
                name: "create_routine", argumentsJSON: "{\"name\":\"\(candidate)\"}"))
            XCTAssertEqual(r["status"] as? String, "rejected", "‘\(candidate)’ — got \(r)")
            XCTAssertEqual(r["existingRoutineName"] as? String, "Push Day")
            XCTAssertEqual(r["existingRoutineId"] as? String, existing.id.uuidString, "so Coach can add to it")
            XCTAssertTrue((r["message"] as? String ?? "").contains("“Push Day” already exists"), "got \(r)")
            XCTAssertTrue(sink.proposals.isEmpty, "a refused create records NO card")
        }
        XCTAssertEqual(try names(ctx), ["Push Day"], "still exactly one Push Day")
    }

    /// A genuinely new name still proposes a normal pending card. PLANT: refuse every name → RED.
    func testCreate_newName_proposesCard() async throws {
        let ctx = try makeContext()
        try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let sink = WriteProposalSink()
        let raw = try await executor(ctx, sink).execute(name: "create_routine", argumentsJSON: "{\"name\":\"Pull Day\"}")
        XCTAssertTrue(raw.contains("awaiting_confirmation"), "got \(raw)")
        XCTAssertEqual(sink.proposals.map(\.state), [.pending])
    }

    /// rename_routine refuses ANOTHER routine's name (no card) but allows a case-only change to its OWN name.
    /// PLANT: drop the rename check → RED (a card for the clash); ignore the routine's own id → RED (own-name refused).
    func testRename_refusesAnotherRoutinesName_allowsOwnCaseChange() async throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        let push = try repo.createRoutine(name: "push day")
        let legs = try repo.createRoutine(name: "Legs")

        let clashSink = WriteProposalSink()
        let clash = try result(try await executor(ctx, clashSink).execute(name: "rename_routine",
            argumentsJSON: "{\"routineId\":\"\(legs.id.uuidString)\",\"newName\":\"Push Day\"}"))
        XCTAssertEqual(clash["status"] as? String, "rejected", "got \(clash)")
        XCTAssertEqual(clash["existingRoutineName"] as? String, "push day")
        XCTAssertTrue(clashSink.proposals.isEmpty, "a refused rename records NO card")

        let ownSink = WriteProposalSink()
        let own = try await executor(ctx, ownSink).execute(name: "rename_routine",
            argumentsJSON: "{\"routineId\":\"\(push.id.uuidString)\",\"newName\":\"Push Day\"}")
        XCTAssertTrue(own.contains("awaiting_confirmation"), "a case-only change to its own name is allowed — got \(own)")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameRoutine(
            RenameRoutineArgs(routineID: push.id.uuidString, newName: "Push Day"), context: ctx,
            executor: WriteCommandExecutor(context: ctx)), .done)
        XCTAssertEqual(try names(ctx).sorted(), ["Legs", "Push Day"])
    }

    // MARK: - Confirm time — a name taken meanwhile → rejected card, NO write

    /// The name was free at propose, then the user created it on the routines screen before tapping Confirm: the
    /// confirm-time re-check refuses with a rejected card and writes nothing. PLANT: drop the confirm re-check → RED
    /// (a second "Push Day" is written).
    func testConfirm_createNameTakenMeanwhile_rejectedCard_noWrite() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        _ = try await executor(ctx, sink).execute(name: "create_routine", argumentsJSON: "{\"name\":\"Push Day\"}")
        let proposal = try XCTUnwrap(sink.proposals.first, "free at propose → a pending card")
        try WorkoutRepository(context: ctx).createRoutine(name: "push day")   // the user, on the screen, meanwhile

        let consent = InMemoryAgentConsentStore(); consent.setDecision(granted: true, scope: .workout)
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { ScriptedAgentProvider(.text("")) },
                           phase: .completed, answer: "Ready.", question: "make a push day", pendingWrites: [proposal])
        let ex = try XCTUnwrap(m.thread.last)
        m.confirmWrite(ex.id, proposal.id)
        guard case .rejected(let shown) = try XCTUnwrap(m.thread.last?.proposals.first).state else {
            return XCTFail("expected a rejected card")
        }
        XCTAssertTrue(shown.contains("“push day” already exists"), "the card names the existing routine — got \(shown)")
        XCTAssertEqual(try names(ctx), ["push day"], "NO second routine written")
    }

    /// Same for a rename whose target name was taken between propose and confirm. PLANT: drop the rename confirm
    /// re-check → RED (two routines end up with the name).
    func testConfirm_renameNameTakenMeanwhile_rejected_noWrite() throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        let legs = try repo.createRoutine(name: "Legs")
        try repo.createRoutine(name: "Upper")          // created after propose would have passed
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameRoutine(
            RenameRoutineArgs(routineID: legs.id.uuidString, newName: "UPPER"), context: ctx,
            executor: WriteCommandExecutor(context: ctx)),
                       .rejected(RoutineNameRule.agentRenameTakenMessage(existing: "Upper")))
        XCTAssertEqual(try names(ctx), ["Legs", "Upper"], "nothing renamed")
    }

    // MARK: - The amended matching (LOCKED #13 amended 2026-10-02 — the app-wide NameRule)

    /// Coach's create_routine refuses a PUNCTUATION/spacing variant of an existing name ("Push-Day" vs "Push Day"),
    /// and a name with no letter or digit ("---") is refused as no name (a rejected card, no write). PLANT: point the
    /// routine rule back at the old key → RED (a card for "Push-Day"); drop the blank check → RED ("---" proposed).
    func testCreate_punctuationVariantTaken_blankNameRefused() async throws {
        let ctx = try makeContext()
        let existing = try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")
        let sink = WriteProposalSink()
        let r = try result(try await executor(ctx, sink).execute(name: "create_routine",
                                                                  argumentsJSON: "{\"name\":\"Push-Day\"}"))
        XCTAssertEqual(r["status"] as? String, "rejected", "got \(r)")
        XCTAssertEqual(r["existingRoutineId"] as? String, existing.id.uuidString)
        XCTAssertTrue(sink.proposals.isEmpty, "a refused create records NO card")

        let blankSink = WriteProposalSink()
        let blank = try result(try await executor(ctx, blankSink).execute(name: "create_routine",
                                                                          argumentsJSON: "{\"name\":\"---\"}"))
        XCTAssertEqual(blank["status"] as? String, "rejected", "got \(blank)")
        XCTAssertEqual(blank["message"] as? String, ConfirmedAgentWrite.routineEmptyNameMessage)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateRoutine(CreateRoutineArgs(name: "---"), context: ctx,
                                                                    executor: WriteCommandExecutor(context: ctx)),
                       .rejected(ConfirmedAgentWrite.routineEmptyNameMessage), "the confirm re-check refuses it too")
        XCTAssertEqual(try names(ctx), ["Push Day"], "nothing written")
    }

    // MARK: - Tool descriptions (STRING-LEVEL — not a plant target)

    func testDescriptions_stateUniqueNamesAndAddInstead() throws {
        let ctx = try makeContext()
        let exec = executor(ctx, WriteProposalSink())
        let create = try XCTUnwrap(exec.schemas.first { $0.name == "create_routine" }).description
        let rename = try XCTUnwrap(exec.schemas.first { $0.name == "rename_routine" }).description
        XCTAssertTrue(create.contains("Routine names must be UNIQUE"), create)
        XCTAssertTrue(create.contains("add exercises to that existing routine"), create)
        XCTAssertTrue(rename.contains("Routine names must be UNIQUE"), rename)
        XCTAssertTrue(rename.contains("changing only the letter case of this routine's own name is fine"), rename)
    }
}
