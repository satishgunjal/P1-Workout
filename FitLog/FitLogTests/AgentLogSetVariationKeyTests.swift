import XCTest
import SwiftData
@testable import FitLog

/// log_set variationKey validation (Issue 1, step 1). log_set used to store the model's key VERBATIM, so a
/// wrongly-formatted or invalid key split that exercise's history into phantom buckets (history, progress, PRs
/// and "last time" all match on the EXACT key) — and an invalid value could make the card show one grip while a
/// different key was stored. Now `VariationKeyValidator` REFUSES a key that changes MEANING (a dimension the
/// exercise lacks, a value not among its options, a MISSING dimension — never default-filled) and TIDIES one
/// that differs only in FORMATTING (order, letter case) to the generator-canonical form.
///
/// Three layers:
/// • PURE validator — every rule, bundled + custom + zero-dimension (PLANT-AND-CATCH targets).
/// • The log_set HANDLER (propose time, before any card) and `confirmLogSet` (the confirm-time re-check).
/// • The COPY PATH — the ledger runs source keys through the same validator, so the handler's tidy and
///   copy-target validation's exact compare agree, and a meaning-invalid source set halts (D9) instead of
///   being logged verbatim or default-filled.
///
/// NO live network (LOCKED #5).
@MainActor
final class AgentLogSetVariationKeyTests: XCTestCase {

    /// The canonical wide-overhand pull-up key: both dimensions, sorted by dimension key.
    private let wideOverhand = "pull_up|grip_direction=overhand|grip_width=wide"

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func pullUp() throws -> ExerciseDefinition { try XCTUnwrap(ExerciseCatalog.exercise(id: "pull_up")) }

    private func refusal(_ outcome: VariationKeyValidator.Outcome, file: StaticString = #filePath,
                         line: UInt = #line) -> VariationKeyValidator.Refusal? {
        guard case .refused(let r) = outcome else {
            XCTFail("expected a refusal, got \(outcome)", file: file, line: line); return nil
        }
        return r
    }

    /// Every pull-up dimension label and option appears in the refusal — rule 3 (name them so the model can retry).
    private func assertNamesAllPullUpOptions(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
        for word in ["Grip Width", "Wide", "Standard", "Narrow", "Grip Direction", "Overhand", "Neutral", "Underhand"] {
            XCTAssertTrue(message.contains(word), "refusal names '\(word)' — got \(message)", file: file, line: line)
        }
    }

    // MARK: - PURE validator — REFUSE on meaning (PLANT-AND-CATCH TARGETS)

    /// An invalid VALUE is refused, and the refusal names every dimension + option. (It must never reach the card,
    /// where the lenient parser would have shown the DEFAULT grip while "shoulder" was stored.)
    /// PLANT: accept any value for a known dimension → RED.
    func testRefuse_invalidValue_namesDimensionsAndOptions() throws {
        let r = try XCTUnwrap(refusal(VariationKeyValidator.validate(
            "pull_up|grip_direction=overhand|grip_width=shoulder", for: try pullUp())))
        XCTAssertTrue(r.message.contains("Grip Width can't be “shoulder” for Pull-up."), "got \(r.message)")
        assertNamesAllPullUpOptions(r.message)
        XCTAssertEqual(r.dimensions, try pullUp().dimensions, "the structured dimensions are the exercise's real ones")
    }

    /// A dimension the exercise does NOT have is refused (not silently dropped). PLANT: skip the unknown-dimension
    /// check → RED.
    func testRefuse_unknownDimension_namesOptions() throws {
        let bench = try XCTUnwrap(ExerciseCatalog.exercise(id: "bench_press"))
        let r = try XCTUnwrap(refusal(VariationKeyValidator.validate(
            "bench_press|angle=flat|equipment=barbell|grip=wide", for: bench)))
        XCTAssertTrue(r.message.contains("Bench Press has no “grip” variation"), "got \(r.message)")
        for word in ["Angle", "Flat", "Incline", "Decline", "Equipment", "Barbell", "Dumbbell"] {
            XCTAssertTrue(r.message.contains(word), "names '\(word)' — got \(r.message)")
        }
        // The investigation's non-catalog fixture shape is refused too.
        XCTAssertNotNil(refusal(VariationKeyValidator.validate("pull_up|grip=wide", for: try pullUp())))
    }

    /// A MISSING dimension is REFUSED — NEVER default-filled. For a pull-up the default is "Standard · Neutral",
    /// which is not what most people mean; filling it silently is exactly the defect. PLANT: default-fill the
    /// missing dimension (what RoutineEntryKeyBuilder did before 2026-09-30) → RED.
    func testRefuse_missingDimension_neverDefaultFilled() throws {
        let partial = VariationKeyValidator.validate("pull_up|grip_width=wide", for: try pullUp())
        let r = try XCTUnwrap(refusal(partial))
        XCTAssertTrue(r.message.contains("No Grip Direction was chosen"), "got \(r.message)")
        assertNamesAllPullUpOptions(r.message)
        XCTAssertNotEqual(partial, .canonical("pull_up|grip_direction=neutral|grip_width=wide"),
                          "the missing grip direction was NOT filled with the default")

        // The bare id (the investigation's C2 shape i) — both dimensions missing.
        let bare = try XCTUnwrap(refusal(VariationKeyValidator.validate("pull_up", for: try pullUp())))
        XCTAssertTrue(bare.message.contains("No Grip Width or Grip Direction was chosen"), "got \(bare.message)")
    }

    /// Malformed / duplicated / wrong-exercise keys change meaning (or have none) → refused. PLANT: accept a
    /// duplicated dimension (last-wins) or a foreign exercise prefix → RED.
    func testRefuse_malformedDuplicateOrWrongExercise() throws {
        let p = try pullUp()
        XCTAssertNotNil(refusal(VariationKeyValidator.validate("pull_up|grip_width", for: p)), "segment without =")
        XCTAssertNotNil(refusal(VariationKeyValidator.validate("pull_up|", for: p)), "empty segment")
        XCTAssertNotNil(refusal(VariationKeyValidator.validate("pull_up|grip_width=", for: p)), "empty value")
        let dup = try XCTUnwrap(refusal(VariationKeyValidator.validate(
            "pull_up|grip_width=wide|grip_width=narrow|grip_direction=overhand", for: p)))
        XCTAssertTrue(dup.message.contains("Grip Width was given more than once"), "got \(dup.message)")
        let foreign = try XCTUnwrap(refusal(VariationKeyValidator.validate(
            "bench_press|angle=flat|equipment=barbell", for: p)))
        XCTAssertTrue(foreign.message.contains("isn't one of Pull-up's"), "got \(foreign.message)")
    }

    /// THE WRONG-EXERCISE CHECK, isolated (closes the 2026-09-30 plant-and-catch gap). The key's dimensions are the
    /// TARGET exercise's own (a valid pull-up grip), but its prefix names a DIFFERENT exercise — so ONLY the prefix
    /// check can refuse it. Before this fixture, removing that check still left every key refused by some other rule
    /// (an unknown dimension), so the check was guarded only by its message wording. PLANT: drop the prefix check →
    /// RED (the foreign key is accepted as a pull-up key).
    func testRefuse_foreignPrefixWithTargetsOwnDimensions_caughtByWrongExerciseCheck() throws {
        let p = try pullUp()
        let foreign = VariationKeyValidator.validate("bench_press|grip_direction=overhand|grip_width=wide", for: p)
        XCTAssertNotEqual(foreign, .canonical(wideOverhand), "a bench_press-prefixed key is NOT accepted as a pull-up")
        let r = try XCTUnwrap(refusal(foreign))
        XCTAssertTrue(r.message.hasPrefix("That variation isn't one of Pull-up's."),
                      "refused BY the wrong-exercise check (its message leads) — got \(r.message)")
        // Sanity: the SAME body under the right prefix is valid — so nothing but the prefix check refuses it.
        XCTAssertEqual(VariationKeyValidator.validate("pull_up|grip_direction=overhand|grip_width=wide", for: p),
                       .canonical(wideOverhand))
    }

    /// Every refusal KIND produces its article-free wording (2026-09-30: "isn't a Angle option" was ungrammatical, and
    /// a/an can't be chosen reliably for a custom label). Each message = the problem sentence + the full requirement.
    /// PLANT: restore the "isn't a <label> option" wording → RED (the invalid-value lines + the no-"a Angle" guard).
    func testRefusalMessages_eachKind_articleFreeWording() throws {
        let p = try pullUp()
        let bench = try XCTUnwrap(ExerciseCatalog.exercise(id: "bench_press"))
        let dip = try XCTUnwrap(ExerciseCatalog.exercise(id: "dip"))
        let pullReq = "Pull-up needs one choice for each of its variations: Grip Width (Wide, Standard, or Narrow) and Grip Direction (Overhand, Neutral, or Underhand)."
        let cases: [(VariationKeyValidator.Outcome, String)] = [
            (VariationKeyValidator.validate("pull_up|grip_direction=overhand|grip_width=shoulder", for: p),
             "Grip Width can't be “shoulder” for Pull-up. \(pullReq)"),
            (VariationKeyValidator.validate("pull_up|grip=wide|grip_direction=overhand|grip_width=wide", for: p),
             "Pull-up has no “grip” variation. \(pullReq)"),
            (VariationKeyValidator.validate("pull_up|grip_width=wide", for: p),
             "No Grip Direction was chosen. \(pullReq)"),
            (VariationKeyValidator.validate("pull_up|grip_width=wide|grip_width=narrow", for: p),
             "Grip Width was given more than once. \(pullReq)"),
            (VariationKeyValidator.validate("pull_up|grip_width", for: p),
             "That variation isn't written in a form the app can read. \(pullReq)"),
            (VariationKeyValidator.validate("squat|grip_width=wide", for: p),
             "That variation isn't one of Pull-up's. \(pullReq)"),
            (VariationKeyValidator.validate("dip|angle=flat", for: dip),
             "Dip has no variations. Dip takes no variation choices."),
            (VariationKeyValidator.validate(attributes: ["angle": "Sideways", "equipment": "Barbell"], for: bench),
             "Angle can't be “Sideways” for Bench Press. Bench Press needs one choice for each of its variations: Angle (Flat, Incline, or Decline) and Equipment (Barbell or Dumbbell)."),
            (VariationKeyValidator.validate("x", exerciseID: "not_an_exercise"), "I don't recognize that exercise."),
        ]
        for (outcome, expected) in cases {
            XCTAssertEqual(refusal(outcome)?.message, expected)
        }
        // The grammar bug itself, for the labels it hit (Angle, Equipment) — on both input shapes.
        for outcome in [VariationKeyValidator.validate("bench_press|angle=sideways|equipment=barbell", for: bench),
                        VariationKeyValidator.validate(attributes: ["angle": "Flat", "equipment": "Kettlebell"], for: bench)] {
            let m = refusal(outcome)?.message ?? ""
            XCTAssertFalse(m.contains(" a Angle") || m.contains(" a Equipment") || m.contains("isn't a "), "got \(m)")
        }
    }

    // MARK: - PURE validator — TIDY on formatting (PLANT-AND-CATCH TARGETS)

    /// Dimensions OUT OF ORDER (the catalog order the model naturally writes) → the canonical sorted key, byte-identical
    /// to the generator's. PLANT: return the supplied key on success (store verbatim) → RED.
    func testTidy_outOfOrder_becomesCanonical() throws {
        XCTAssertEqual(VariationKeyValidator.validate("pull_up|grip_width=wide|grip_direction=overhand", for: try pullUp()),
                       .canonical(wideOverhand))
        XCTAssertEqual(wideOverhand,
                       VariationKeyGenerator.key(exerciseID: "pull_up",
                                                 attributes: ["grip_width": "Wide", "grip_direction": "Overhand"]),
                       "sanity: the expected key IS the generator's (what the logger builds)")
    }

    /// CAPITAL letters (in the id, dimension, or value) and the display form of a spaced option → canonical.
    /// PLANT: compare values case-sensitively → RED.
    func testTidy_capitalLetters_andDisplayFormOption_becomeCanonical() throws {
        XCTAssertEqual(VariationKeyValidator.validate("Pull_Up|Grip_Direction=Overhand|GRIP_WIDTH=Wide", for: try pullUp()),
                       .canonical(wideOverhand))
        let squat = try XCTUnwrap(ExerciseCatalog.exercise(id: "squat"))
        XCTAssertEqual(VariationKeyValidator.validate("squat|bar_position=Low bar", for: squat),
                       .canonical("squat|bar_position=low_bar"),
                       "the option's display form is the same option — the generator's own value form")
    }

    /// A correctly-formed canonical key comes back UNCHANGED (no regression for a well-behaved model).
    func testCanonicalKey_unchanged() throws {
        let bench = try XCTUnwrap(ExerciseCatalog.exercise(id: "bench_press"))
        XCTAssertEqual(VariationKeyValidator.validate("bench_press|angle=flat|equipment=barbell", for: bench),
                       .canonical("bench_press|angle=flat|equipment=barbell"))
        XCTAssertEqual(VariationKeyValidator.validate(wideOverhand, for: try pullUp()), .canonical(wideOverhand))
    }

    /// Dip (no dimensions) accepts ONLY its bare id — any attribute is REFUSED, not ignored (add_entry too, since
    /// 2026-09-30 — both paths share these rules).
    /// PLANT: ignore a dip's stray attributes → RED.
    func testDip_bareIdAccepted_anyAttributeRefused() throws {
        let dip = try XCTUnwrap(ExerciseCatalog.exercise(id: "dip"))
        XCTAssertEqual(VariationKeyValidator.validate("dip", for: dip), .canonical("dip"))
        XCTAssertEqual(VariationKeyValidator.validate("DIP", for: dip), .canonical("dip"), "case is formatting")
        let r = try XCTUnwrap(refusal(VariationKeyValidator.validate("dip|angle=flat", for: dip)))
        XCTAssertTrue(r.message.contains("Dip has no variations"), "got \(r.message)")
        XCTAssertTrue(r.dimensions.isEmpty)
    }

    /// A CUSTOM exercise validates against ITS OWN user-defined dimensions — the same `ExerciseCatalog.exercise(id:)`
    /// source RoutineEntryKeyBuilder uses. PLANT: look the exercise up in the BUNDLED catalog only → RED.
    func testCustomExercise_validatesAgainstItsOwnDimensions() throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        let custom = try repo.createCustomExercise(
            name: "Hack Squat",
            dimensions: [Dimension(key: "stance", label: "Stance", options: ["Narrow", "Wide"], defaultValue: "Narrow")],
            loadType: "barbell", loadKind: "external")
        ExerciseCatalog.registerCustomProvider { [ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }

        XCTAssertEqual(VariationKeyValidator.validate("\(custom.id)|stance=Wide", exerciseID: custom.id),
                       .canonical("\(custom.id)|stance=wide"), "its own dimension + option → canonical")
        guard case .refused(let foreign) = VariationKeyValidator.validate("\(custom.id)|grip_width=wide", exerciseID: custom.id) else {
            return XCTFail("a bundled exercise's dimension is not this custom exercise's")
        }
        XCTAssertTrue(foreign.message.contains("Stance (Narrow or Wide)"), "names ITS options — got \(foreign.message)")
        guard case .refused(let missing) = VariationKeyValidator.validate(custom.id, exerciseID: custom.id) else {
            return XCTFail("its missing dimension is refused, not default-filled")
        }
        XCTAssertTrue(missing.message.contains("No Stance was chosen"), "got \(missing.message)")
    }

    // MARK: - The log_set HANDLER — propose time, before any card

    /// A refused key returns to the MODEL as a `rejected` tool result naming the options (+ structured dimensions),
    /// and records NO card. PLANT: record the proposal before/regardless of validation → RED (a card exists).
    func testHandler_refusal_returnsRejectedToModel_andRecordsNoCard() async throws {
        let ctx = try makeContext()
        let session = WorkoutSession(dayKey: "2026-09-30"); ctx.insert(session); try ctx.save()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let json = "{\"sessionId\":\"\(session.id.uuidString)\",\"exerciseId\":\"pull_up\",\"variationKey\":\"pull_up|grip_width=wide\",\"reps\":8}"

        let raw = try await exec.execute(name: "log_set", argumentsJSON: json)
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])

        XCTAssertEqual(result["status"] as? String, "rejected", "the model hears a refusal — got \(raw)")
        assertNamesAllPullUpOptions(result["message"] as? String ?? "")
        let dims = try XCTUnwrap(result["dimensions"] as? [[String: Any]], "structured dimensions for the retry")
        XCTAssertEqual(dims.compactMap { $0["key"] as? String }, ["grip_width", "grip_direction"])
        XCTAssertEqual(dims.first?["options"] as? [String], ["Wide", "Standard", "Narrow"])
        XCTAssertTrue(sink.proposals.isEmpty, "a refused key never reaches a card")
    }

    /// A formatting variant is TIDIED at propose time: the recorded proposal (and its card summary) carry the
    /// canonical key, and that is what gets STORED on confirm. PLANT: record the supplied key → RED.
    func testHandler_tidiedKey_isRecordedAndStored() async throws {
        let ctx = try makeContext()
        let session = WorkoutSession(dayKey: "2026-09-30"); ctx.insert(session); try ctx.save()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let json = "{\"sessionId\":\"\(session.id.uuidString)\",\"exerciseId\":\"pull_up\",\"variationKey\":\"pull_up|GRIP_WIDTH=Wide|grip_direction=Overhand\",\"reps\":8}"

        let raw = try await exec.execute(name: "log_set", argumentsJSON: json)
        XCTAssertTrue(raw.contains("awaiting_confirmation"), "a tidied key proceeds to a card — got \(raw)")
        let proposal = try XCTUnwrap(sink.proposals.first)
        guard case .logSet(let args) = proposal.payload else { return XCTFail("expected a log_set payload") }
        XCTAssertEqual(args.variationKey, wideOverhand, "the CANONICAL key is what gets recorded")
        XCTAssertTrue(proposal.summary.contains("Pull-up · Wide · Overhand"), "got \(proposal.summary)")

        try ConfirmedAgentWrite.confirmLogSet(args, context: ctx, executor: WriteCommandExecutor(context: ctx))
        let stored = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSet>()).first)
        XCTAssertEqual(stored.variationKey, wideOverhand, "…and stored — one bucket with the logger's own sets")
        XCTAssertEqual(stored.attributes, ["grip_width": "Wide", "grip_direction": "Overhand"])
    }

    // MARK: - The confirm-time re-check (the add_entry pattern)

    /// A key that reaches confirm WITHOUT passing the propose check is refused there: no write, a typed error, and
    /// through CoachModel a clear `.rejected` card (not the generic "Couldn't save" retry loop).
    /// PLANT: remove the validation from confirmLogSet → RED (a set is written under the partial key).
    func testConfirm_reChecksKey_refusesWithNoWrite() throws {
        let ctx = try makeContext()
        let session = WorkoutSession(dayKey: "2026-09-30"); ctx.insert(session); try ctx.save()
        let partial = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "pull_up",
                                 variationKey: "pull_up|grip_width=wide", reps: 8, rir: nil, setKind: "working", loadKg: 0)

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmLogSet(partial, context: ctx,
                                                                   executor: WriteCommandExecutor(context: ctx))) { error in
            guard case WriteResolveError.invalidVariation(let message) = error else {
                return XCTFail("expected invalidVariation, got \(error)")
            }
            XCTAssertTrue(message.contains("No Grip Direction was chosen"), "got \(message)")
        }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "nothing stored under a refused key")

        // Through the Coach confirm tap: the card resolves to .rejected with the reason, still no write.
        let proposal = WriteProposal(command: .logSet, payload: .logSet(partial), summary: "Log Pull-up")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { ScriptedAgentProvider(.text("")) },
                           phase: .completed, answer: "Ready.", question: "log a pull-up", pendingWrites: [proposal])
        let ex = try XCTUnwrap(m.thread.last)
        m.confirmWrite(ex.id, proposal.id)
        guard case .rejected(let shown) = try XCTUnwrap(m.thread.last?.proposals.first).state else {
            return XCTFail("expected a .rejected card, got \(String(describing: m.thread.last?.proposals.first?.state))")
        }
        XCTAssertTrue(shown.contains("Grip Direction"), "the card says why — got \(shown)")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0)
    }

    // MARK: - The COPY PATH — the two checks agree

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    private func logSetEvent(session: UUID, exerciseID: String, variationKey: String, reps: Int,
                             setKind: String, loadKg: Double?, rir: Int?) throws -> LLMEvent {
        var obj: [String: Any] = ["sessionId": session.uuidString, "exerciseId": exerciseID,
                                  "variationKey": variationKey, "reps": reps, "setKind": setKind]
        if let l = loadKg { obj["loadKg"] = l }
        if let r = rir { obj["rir"] = r }
        let json = try XCTUnwrap(String(data: try JSONSerialization.data(withJSONObject: obj), encoding: .utf8))
        return .toolCall(id: "c-\(UUID().uuidString.prefix(4))", name: "log_set", argumentsJSON: json)
    }

    /// A FINISHED 2-set source: set 0 a canonical bench set, set 1 a pull-up stored under `pullUpKey` (an OLD key
    /// written before log_set validated).
    private func seedSource(_ ctx: ModelContext, pullUpKey: String) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working", loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "pull_up", variationKey: pullUpKey,
                              externalLoadKg: 0, reps: 8, rir: 1, orderIndex: 1, setKind: "working", loadMode: "bodyweight"))
        try ctx.save()
        return s.id
    }

    private func startCopy(_ ctx: ModelContext, _ provider: QueueProvider, source: UUID) -> CoachModel {
        let start = WriteProposal(command: .startSession,
                                  payload: .startSession(StartSessionArgs(sourceSessionID: source.uuidString)),
                                  summary: "Start workout")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
        m.confirmWrite(m.thread.last!.id, start.id)   // builds the ledger
        return m
    }

    /// COPY PATH, formatting variant: an old source key in CATALOG order is tidied in the ledger, so when the model
    /// echoes the RAW source form the handler's tidy and copy-target validation's exact compare AGREE — no false
    /// "variation corrected", no round-trip back to the raw key — and the stored key is canonical.
    /// PLANT: build the ledger from the RAW source key → RED (the settle correction rewrites the card to the raw key
    /// and sets a correctionNote).
    func testCopy_formattingVariantSourceKey_tidiedInLedger_checksAgree() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let rawSourceKey = "pull_up|grip_width=wide|grip_direction=overhand"   // catalog order, not canonical
        let m = startCopy(ctx, provider, source: try seedSource(ctx, pullUpKey: rawSourceKey))
        await wait { m.phase == .completed }

        XCTAssertEqual(m.copyLedger.map(\.variationKey), ["bench_press|angle=flat|equipment=barbell", wideOverhand],
                       "the ledger holds the TIDIED key")
        XCTAssertTrue(m.copyLedger.allSatisfy(\.resolvable), "a formatting variant is still copyable")

        // User turn logs set 0 faithfully; confirming it fires the continuation for set 1.
        let active = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first).id
        let t0 = m.copyLedger[0]
        provider.scripts = [[try logSetEvent(session: active, exerciseID: t0.exerciseID, variationKey: t0.variationKey,
                                             reps: t0.reps, setKind: t0.setKind, loadKg: t0.loadKg, rir: t0.rir), .completed],
                            [.textDelta("ready"), .completed]]
        m.input = "log set one"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex0 = try XCTUnwrap(m.thread.last)
        let card0 = try XCTUnwrap(ex0.proposals.first { $0.command == .logSet })
        let before = m.thread.count
        // The continuation's model echoes the RAW (old, non-canonical) source form for set 1.
        provider.scripts = [[try logSetEvent(session: active, exerciseID: "pull_up", variationKey: rawSourceKey,
                                             reps: 8, setKind: "working", loadKg: 0, rir: 1), .completed],
                            [.completed]]
        m.confirmWrite(ex0.id, card0.id)
        await wait { m.thread.count > before }

        let logP = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        guard case .logSet(let payload) = logP.payload else { return XCTFail("expected a log_set payload") }
        XCTAssertEqual(payload.variationKey, wideOverhand, "the card carries the canonical key")
        XCTAssertNil(logP.correctionNote, "the two checks AGREE — no false 'variation corrected'")

        m.confirmWrite(try XCTUnwrap(m.thread.last).id, logP.id)
        let stored = try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == active }))
        XCTAssertEqual(stored.map(\.variationKey).sorted(),
                       ["bench_press|angle=flat|equipment=barbell", wideOverhand].sorted(),
                       "the copy stores canonical keys")
    }

    /// COPY PATH, meaning-invalid source: an old source key MISSING a dimension can't be expressed by log_set, so its
    /// target is UNRESOLVABLE — the copy halts and surfaces that one set (D9). It is NEVER logged verbatim and NEVER
    /// default-filled. PLANT: mark a refused key resolvable (keep it raw, or default-fill it) → RED.
    func testCopy_meaningInvalidSourceKey_isUnresolvable_notDefaultFilled() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let m = startCopy(ctx, provider, source: try seedSource(ctx, pullUpKey: "pull_up|grip_width=wide"))
        await wait { m.phase == .completed }   // let the start-confirm continuation settle inside the test

        XCTAssertEqual(m.copyLedger.count, 2)
        XCTAssertTrue(m.copyLedger[0].resolvable, "the valid bench set is unaffected")
        let bad = m.copyLedger[1]
        XCTAssertFalse(bad.resolvable, "a source key log_set would refuse can't be copied")
        XCTAssertEqual(bad.unresolvableReason?.contains("variation"), true,
                       "the reason says why — got \(String(describing: bad.unresolvableReason))")
        XCTAssertNotEqual(bad.variationKey, "pull_up|grip_direction=neutral|grip_width=wide",
                          "the missing dimension was NOT default-filled")
    }
}
