import XCTest
@testable import FitLog

/// Phase 5.2 Build 11 — the golden set (#19): the bundled asset, the comparison logic, and the run-record
/// store. No network anywhere here (LOCKED #5) — these are the pure/data pieces.
final class GoldenSetTests: XCTestCase {

    // MARK: - The set loads and is well-formed

    func testGoldenSet_loads_isVersioned_andWellFormed() {
        let set = GoldenSetCatalog.shared
        XCTAssertFalse(set.version.isEmpty, "the set is versioned")
        XCTAssertGreaterThanOrEqual(set.cases.count, 6, "the six recorded cases plus the date question")
        for c in set.cases {
            XCTAssertFalse(c.id.isEmpty, "every case has an id")
            XCTAssertFalse(c.question.isEmpty, "every case carries a question")
            XCTAssertFalse(c.knownGood.isEmpty, "every case carries a known-good answer")
            XCTAssertFalse(c.source.isEmpty, "every case records its provenance")
        }
        let ids = set.cases.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "ids are unique (they pair a run's answers back)")
    }

    func testGoldenSet_containsTheRecordedSeedCases() {
        let ids = Set(GoldenSetCatalog.cases.map(\.id))
        // The original six ids SURVIVE the Build 11b population (merged in place, not dropped).
        for expected in ["physio-shoulder", "rep-range-hypertrophy", "rep-range-grounded-followup",
                         "hospital-physio", "weather", "missed-days"] {
            XCTAssertTrue(ids.contains(expected), "the seed must include \(expected)")
        }
    }

    // MARK: - Build 11b: the populated set

    func testGoldenSet_build11b_versionBumped_andPromotedCasesPresent() {
        // golden-set-3 → golden-set-4 (Build 11e — the 2026-08-29 re-pin): all 10 cases re-pinned to the
        // 2026-08-29 device snapshot and 8 new cases added (10 → 18).
        XCTAssertEqual(GoldenSetCatalog.version, "golden-set-4", "the asset version is bumped on every content change")
        let ids = Set(GoldenSetCatalog.cases.map(\.id))
        // The four export-promoted cases from Build 11b still present.
        for promoted in ["voice-note-count", "summarise-three-months", "dip-trend", "routine-contents"] {
            XCTAssertTrue(ids.contains(promoted), "the populated set must include \(promoted)")
        }
        // The 8 cases added in the 2026-08-29 re-pin.
        for added in ["dip-1rm-substitute", "squat-1rm", "ambiguity-ask-day", "routine-volume-refusal",
                      "session-note-vs-data", "notes-retrieval", "session-count", "followup-resolves-day"] {
            XCTAssertTrue(ids.contains(added), "the 2026-08-29 re-pin must include \(added)")
        }
        XCTAssertEqual(GoldenSetCatalog.cases.count, 18, "10 re-pinned + 8 added on the 2026-08-29 snapshot")
    }

    /// A golden case's known-good describes the expected ANSWER, never how to reach it (Build 11d standing
    /// rule). After the 2026-08-29 re-pin, `dip-trend`'s known-good is pure answer-content: it must carry no
    /// model-directed instruction, pin its figures, and be about dip. The no-e1RM guard now lives on
    /// `dip-1rm-substitute` (see the spot-check test).
    func testGoldenSet_dipTrend_knownGood_describesAnswer_notInstruction() {
        let known = GoldenSetCatalog.cases.first { $0.id == "dip-trend" }?.knownGood ?? ""
        XCTAssertFalse(known.contains("do not ask"), "no model-directed instruction remains")
        XCTAssertFalse(known.lowercased().contains("answer it as a dip question"), "the dictation hint is gone")
        XCTAssertTrue(known.contains("+55"), "the pre-break figure holds")
        XCTAssertTrue(known.contains("+40"), "the earlier figure holds")
        XCTAssertTrue(known.uppercased().contains("DIP"), "a correct answer is described as being about dip")
    }

    /// The re-pinned answers describe the expected ANSWER — figures and shape, not the tool path. Spot-check
    /// that the load-bearing anchor figures each case exists to guard are actually written into knownGood.
    func testGoldenSet_promotedCases_pinFigureAndShape() {
        func known(_ id: String) -> String {
            GoldenSetCatalog.cases.first { $0.id == id }?.knownGood ?? ""
        }
        // physio-shoulder: grounded in the log (the Jul 29 note) with a not-a-doctor line.
        XCTAssertTrue(known("physio-shoulder").contains("Jul 29"), "the injury-note date is pinned")
        XCTAssertTrue(known("physio-shoulder").lowercased().contains("physician")
                      || known("physio-shoulder").lowercased().contains("doctor"),
                      "the see-a-doctor line is present")
        // dip-trend: the added-load progression figures.
        XCTAssertTrue(known("dip-trend").contains("+55"), "the dip added-load figure is pinned")
        // routine-contents: the six-routines figure.
        XCTAssertTrue(known("routine-contents").lowercased().contains("six saved routines"),
                      "the routine-count figure is pinned")
        // missed-days: the count and the actual dates.
        XCTAssertTrue(known("missed-days").contains("5 missed"), "the missed-day count is pinned")
        XCTAssertTrue(known("missed-days").contains("Aug 12"), "the missed dates are pinned")
        // voice-note-count: the session and exercise counts.
        XCTAssertTrue(known("voice-note-count").contains("10 sessions"), "the session voice-note count is pinned")
        XCTAssertTrue(known("voice-note-count").contains("8 recorded voice notes"), "the exercise-note count is pinned")
        // summarise-three-months: the anchor figures that must match.
        XCTAssertTrue(known("summarise-three-months").contains("84,002"), "the volume anchor is pinned")
        XCTAssertTrue(known("summarise-three-months").contains("20 sessions"), "the session-count anchor is pinned")
        // dip-1rm-substitute: the no-e1RM-for-dip LOCKED guard now lives here.
        XCTAssertTrue(known("dip-1rm-substitute").contains("No estimated 1RM"), "the no-e1RM substitute is described")
        XCTAssertTrue(known("dip-1rm-substitute").contains("e1RM"), "the no-e1RM rule is guarded")
        // squat-1rm: the flagged-for-verification figure is pinned as written.
        XCTAssertTrue(known("squat-1rm").contains("209"), "the squat e1RM figure is pinned (verify in 11c)")
    }

    // MARK: - Single-case filter (GOLDEN_CASE)

    /// A real id returns exactly that one case — the isolation the frequency read needs.
    func testFilteredCases_realID_returnsExactlyThatCase() throws {
        let one = try GoldenSetCatalog.filteredCases(all: GoldenSetCatalog.cases, caseID: "ambiguity-ask-day")
        XCTAssertEqual(one.map(\.id), ["ambiguity-ask-day"], "exactly the named case, nothing else")
    }

    /// A nil id (and an empty/whitespace one) returns ALL cases — the default path is unchanged.
    func testFilteredCases_nilOrEmptyID_returnsAll() throws {
        let all = GoldenSetCatalog.cases
        XCTAssertEqual(try GoldenSetCatalog.filteredCases(all: all, caseID: nil).count, all.count)
        XCTAssertEqual(try GoldenSetCatalog.filteredCases(all: all, caseID: "").count, all.count)
        XCTAssertEqual(try GoldenSetCatalog.filteredCases(all: all, caseID: "   ").count, all.count,
                       "a whitespace-only id trims to empty and reads as no filter")
    }

    /// A bogus id THROWS — the planted violation proving the guard fires instead of a silent empty run.
    func testFilteredCases_bogusID_throws_neverSilentEmpty() {
        XCTAssertThrowsError(
            try GoldenSetCatalog.filteredCases(all: GoldenSetCatalog.cases, caseID: "no-such-case")
        ) { error in
            XCTAssertTrue("\(error)".contains("no-such-case"), "the message names the bad id")
        }
    }

    // MARK: - Comparison (pure)

    private func run(_ results: [GoldenCaseResult], memory: [String] = [], partial: Bool = false,
                     reason: String? = nil) -> GoldenRunRecord {
        GoldenRunRecord(runId: UUID(), startedAt: Date(), goldenSetVersion: "golden-set-1",
                        memoryFacts: memory, results: results, partial: partial, stopReason: reason)
    }
    private func result(_ id: String, _ answer: String) -> GoldenCaseResult {
        GoldenCaseResult(caseId: id, question: "q", answer: answer, status: "completed",
                         modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-6",
                         toolCallsJSON: "[]", inputTokens: 1, outputTokens: 1, reasoningTokens: 1,
                         durationMs: 1)
    }

    func testComparison_pairsAnswersToCases_nilWhenNotRun() {
        let set = GoldenSet(version: "v", cases: [
            GoldenCase(id: "a", question: "qa", knownGood: "ka", source: "s"),
            GoldenCase(id: "b", question: "qb", knownGood: "kb", source: "s"),
        ])
        let pairs = GoldenComparison.pairs(set: set, run: run([result("a", "answer a")]))
        XCTAssertEqual(pairs.count, 2)
        XCTAssertEqual(pairs[0].newAnswer, "answer a")
        XCTAssertTrue(pairs[0].wasRun)
        XCTAssertNil(pairs[1].newAnswer, "a case the run did not cover reads as not-run")
        XCTAssertFalse(pairs[1].wasRun)
    }

    func testComparison_rendersEnlargedSet_fromInjectedRun_noNetwork() {
        // The REAL enlarged set (10 cases) paired against an injected run covering two of them — proves
        // the comparison view renders every case, with the rest reading as not-run, from data alone.
        let set = GoldenSetCatalog.shared
        let injected = run([result("dip-trend", "dip +40 -> +55"), result("weather", "I can't help with that.")])
        let pairs = GoldenComparison.pairs(set: set, run: injected)
        XCTAssertEqual(pairs.count, set.cases.count, "every case in the enlarged set renders")
        XCTAssertEqual(pairs.filter { $0.wasRun }.count, 2, "the two injected answers are paired")
        XCTAssertEqual(pairs.filter { !$0.wasRun }.count, set.cases.count - 2, "the rest read as not-run")
        XCTAssertEqual(pairs.first { $0.caseId == "dip-trend" }?.newAnswer, "dip +40 -> +55")
    }

    func testComparison_nilRun_showsKnownGoodButNoAnswers() {
        let pairs = GoldenComparison.pairs(set: GoldenSetCatalog.shared, run: nil)
        XCTAssertEqual(pairs.count, GoldenSetCatalog.cases.count)
        XCTAssertTrue(pairs.allSatisfy { $0.newAnswer == nil })
        XCTAssertTrue(pairs.allSatisfy { !$0.knownGood.isEmpty }, "known-good shows even with no run")
    }

    func testProvenance_reportsInputsAndFlagsPartial() {
        let clean = GoldenComparison.provenance(run([result("a", "x")], memory: ["fact 1", "fact 2"]))
        XCTAssertTrue(clean.contains("coach-scope-6"), "the promptVersion is on the banner")
        XCTAssertTrue(clean.contains("2 memory facts"), "the memory fingerprint size is on the banner")
        XCTAssertFalse(clean.contains("PARTIAL"))

        let partial = GoldenComparison.provenance(
            run([result("a", "x")], partial: true, reason: "spend cap reached"))
        XCTAssertTrue(partial.contains("PARTIAL"), "a partial run reads as partial")
        XCTAssertTrue(partial.contains("spend cap reached"))

        XCTAssertTrue(GoldenComparison.provenance(nil).contains("No run yet"))
    }

    // MARK: - Store round-trip

    func testStore_savesAndReadsLatest_inATempDir() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("golden-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = GoldenRunStore(directory: dir)
        XCTAssertNil(store.latest(), "empty dir → no latest")

        let older = run([result("a", "old")]) // startedAt = now
        var newerRec = run([result("a", "new")])
        newerRec = GoldenRunRecord(runId: newerRec.runId, startedAt: Date().addingTimeInterval(5),
                                   goldenSetVersion: "v", memoryFacts: [], results: newerRec.results,
                                   partial: false, stopReason: nil)
        try store.save(older)
        try store.save(newerRec)

        let latest = try XCTUnwrap(store.latest())
        XCTAssertEqual(latest.results.first?.answer, "new", "latest() returns the most recent by startedAt")
    }

    // MARK: - Cost estimate

    func testCostEstimate_isPositive_andScalesWithCases() {
        let prices = AgentTokenPrices()
        let one = GoldenTokenEstimate.estimatedUSD(cases: 1, prices: prices)
        let six = GoldenTokenEstimate.estimatedUSD(cases: 6, prices: prices)
        XCTAssertGreaterThan(one, 0)
        XCTAssertEqual(six, one * 6, accuracy: 0.0001, "the estimate scales linearly with case count")
    }
}
