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
        for expected in ["physio-shoulder", "rep-range-hypertrophy", "rep-range-grounded-followup",
                         "hospital-physio", "weather", "missed-days"] {
            XCTAssertTrue(ids.contains(expected), "the seed must include \(expected)")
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
