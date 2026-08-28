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
        // Bumped golden-set-2 → golden-set-3 at Build 11d (dip-trend known-good de-instructioned).
        XCTAssertEqual(GoldenSetCatalog.version, "golden-set-3", "the asset version is bumped on every content change")
        let ids = Set(GoldenSetCatalog.cases.map(\.id))
        // The four promoted-from-export cases (two negatives + two thumbs-up parity guards).
        for promoted in ["voice-note-count", "summarise-three-months", "dip-trend", "routine-contents"] {
            XCTAssertTrue(ids.contains(promoted), "the populated set must include \(promoted)")
        }
        XCTAssertEqual(GoldenSetCatalog.cases.count, 10, "6 seeds (merged in place) + 4 promoted")
    }

    /// Build 11d — a golden case's known-good describes the expected ANSWER, never how to reach it. The
    /// `dip-trend` case had a model-directed instruction ("answer it as a dip question; do not ask what
    /// 'deep' means") — removed. It must still pin its figures/tool/no-e1RM, and now describe that a correct
    /// answer is about dip and names the exercise it answered about.
    func testGoldenSet_dipTrend_knownGood_describesAnswer_notInstruction() {
        let known = GoldenSetCatalog.cases.first { $0.id == "dip-trend" }?.knownGood ?? ""
        XCTAssertFalse(known.contains("do not ask"), "no model-directed instruction remains")
        XCTAssertFalse(known.lowercased().contains("answer it as a dip question"), "the dictation hint is gone")
        XCTAssertTrue(known.contains("+55"), "the figure still holds")
        XCTAssertTrue(known.contains("get_variation_trend"), "the tool expectation still holds")
        XCTAssertTrue(known.contains("e1RM"), "the no-e1RM rule still holds")
        XCTAssertTrue(known.contains("NAMES the exercise"), "the name-the-exercise expectation is present")
        XCTAssertTrue(known.uppercased().contains("DIP"), "a correct answer is described as being about dip")
    }

    /// The v1-era answers pin the FIGURE, TOOL SELECTION, and SHAPE — not the prose. Spot-check that the
    /// load-bearing facts each promoted/merged case exists to guard are actually written into knownGood.
    func testGoldenSet_promotedCases_pinFigureAndShape() {
        func known(_ id: String) -> String {
            GoldenSetCatalog.cases.first { $0.id == id }?.knownGood ?? ""
        }
        // physio-shoulder carries the real figure and the before/after evidence.
        XCTAssertTrue(known("physio-shoulder").contains("75"), "the overhead-press figure is pinned")
        XCTAssertTrue(known("physio-shoulder").lowercased().contains("before/after")
                      || known("physio-shoulder").contains("coach-scope-1"),
                      "the before/after prompt-revision evidence is recorded")
        // dip-trend: the trend tool, the +45 figure, and the no-e1RM LOCKED guard.
        XCTAssertTrue(known("dip-trend").contains("get_variation_trend"), "trend tool selection pinned")
        XCTAssertTrue(known("dip-trend").contains("+55"), "the dip added-load figure is pinned")
        XCTAssertTrue(known("dip-trend").contains("e1RM"), "the no-e1RM rule is guarded")
        // routine-contents: list_routines, the 6-routines figure, and the no-performance prohibition.
        XCTAssertTrue(known("routine-contents").contains("list_routines"), "routines tool selection pinned")
        XCTAssertTrue(known("routine-contents").contains("6 routines"), "the routine-count figure is pinned")
        // missed-days: updated to reference the 7d get_training_summary date list.
        XCTAssertTrue(known("missed-days").contains("get_training_summary"),
                      "missed-days now points at 7d's all-session date list")
        // voice-note-count: the hasAudio shape, not the voice-only fallback.
        XCTAssertTrue(known("voice-note-count").contains("hasAudio"), "audio counted via hasAudio")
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
                         toolCallsJSON: "[]", inputTokens: 1, outputTokens: 1, reasoningTokens: 1)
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
