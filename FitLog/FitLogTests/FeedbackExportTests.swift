import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 10 — feedback export (agent-layer #18). Rated (and unrated) turns leave the device
/// as a readable markdown file — the ONLY path off the device for the turn log (`AgentTurn` is excluded
/// from backup), and what 11b consumes.
///
/// What these pin:
///   1. Each filter (all / rated / positive / negative / unrated) yields the right subset — and the
///      DEFAULT is ALL, not rated-only.
///   2. Every stamped field survives into the output.
///   3. The tool-call count is right, INCLUDING zero, per turn and in the export-wide total.
///   4. An empty result produces a valid, legible file — not an error.
///   5. The provenance caveat (prompt + memory not stored) appears in the output.
///   6. Date and prompt-version filters produce the right subset.
@MainActor
final class FeedbackExportTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @discardableResult
    private func insert(
        _ ctx: ModelContext,
        user: String = "How did last week go?",
        response: String = "Volume up ~8% on squat.",
        rating: Int? = nil,
        promptVersion: String = "coach-scope-6",
        toolCallsJSON: String = "[]",
        daysAgo: Int = 1,
        input: Int = 1200, output: Int = 340, reasoning: Int = 210,
        status: AgentTurnStatus = .completed,
        errorMessage: String? = nil
    ) -> AgentTurn {
        let when = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let turn = AgentTurn(
            createdAt: when, userText: user, responseText: response, status: status,
            errorMessage: errorMessage, modelId: "gpt-5.6-terra", reasoningEffort: "low",
            promptVersion: promptVersion, toolCallsJSON: toolCallsJSON,
            inputTokens: input, outputTokens: output, reasoningTokens: reasoning, durationMs: 3200,
            rating: rating)
        ctx.insert(turn)
        try? ctx.save()
        return turn
    }

    // MARK: - Tool-call counting (pure)

    func testToolCallCount_zero_emptyArray() {
        XCTAssertEqual(FeedbackExport.toolCallCount("[]"), 0)
        XCTAssertEqual(FeedbackExport.toolCallNames("[]"), [])
    }

    func testToolCallCount_twoCalls_withNames() {
        let json = """
        [{"name":"get_training_summary","arguments":"{}"},{"name":"get_noted_sessions","arguments":"{\\"range\\":\\"3m\\"}"}]
        """
        XCTAssertEqual(FeedbackExport.toolCallCount(json), 2)
        XCTAssertEqual(FeedbackExport.toolCallNames(json), ["get_training_summary", "get_noted_sessions"])
    }

    func testToolCallCount_malformed_countsZero_neverCrashes() {
        XCTAssertEqual(FeedbackExport.toolCallCount("not json"), 0)
        XCTAssertEqual(FeedbackExport.toolCallCount(""), 0)
    }

    // MARK: - Rating filter subsets (and the default)

    func testDefaultFilter_isAll_notRatedOnly() {
        XCTAssertEqual(FeedbackExportFilter().rating, .all,
                       "the default must include unrated turns — the failures are least likely to be rated")
    }

    func testRatingFilters_produceTheRightSubset() throws {
        let ctx = try makeContext()
        insert(ctx, user: "up",     rating: 1)
        insert(ctx, user: "down",   rating: -1)
        insert(ctx, user: "unrated", rating: nil)
        let exporter = FeedbackExporter(context: ctx)

        func count(_ r: FeedbackRatingFilter) -> Int {
            exporter.matchingTurns(FeedbackExportFilter(rating: r)).count
        }
        XCTAssertEqual(count(.all), 3)
        XCTAssertEqual(count(.rated), 2)
        XCTAssertEqual(count(.positive), 1)
        XCTAssertEqual(count(.negative), 1)
        XCTAssertEqual(count(.unrated), 1)

        // The right ROWS, not just the right counts.
        XCTAssertEqual(exporter.matchingTurns(FeedbackExportFilter(rating: .negative)).first?.userText, "down")
        XCTAssertEqual(exporter.matchingTurns(FeedbackExportFilter(rating: .unrated)).first?.userText, "unrated")
    }

    // MARK: - Every stamped field survives

    func testEveryStampedField_survivesIntoTheDocument() throws {
        let ctx = try makeContext()
        insert(ctx,
               user: "Is my squat progressing?",
               response: "Yes — up about 8% over three months.",
               rating: -1,
               promptVersion: "coach-scope-6",
               toolCallsJSON: #"[{"name":"get_variation_trend","arguments":"{}"}]"#,
               input: 14200, output: 1800, reasoning: 2600,
               errorMessage: nil)
        let doc = FeedbackExporter(context: ctx).document()

        XCTAssertTrue(doc.contains("Is my squat progressing?"), "question")
        XCTAssertTrue(doc.contains("up about 8% over three months"), "answer")
        XCTAssertTrue(doc.contains("thumbs down"), "rating rendered as words")
        XCTAssertTrue(doc.contains("gpt-5.6-terra"), "modelId")
        XCTAssertTrue(doc.contains("effort low"), "reasoningEffort")
        XCTAssertTrue(doc.contains("coach-scope-6"), "promptVersion")
        XCTAssertTrue(doc.contains("in 14200 · out 1800 · reasoning 2600"), "all three token fields")
        XCTAssertTrue(doc.contains("get_variation_trend"), "tool-call name")
        XCTAssertTrue(doc.contains("3200 ms"), "durationMs")
    }

    func testFailedTurn_errorMessageAppears() throws {
        let ctx = try makeContext()
        insert(ctx, user: "boom", response: "", status: .failed, errorMessage: "provider timeout")
        let doc = FeedbackExporter(context: ctx).document()
        XCTAssertTrue(doc.contains("Error: provider timeout"))
    }

    // MARK: - Tool-call totals in the document

    func testDocument_zeroToolCallTotal_isRight() throws {
        let ctx = try makeContext()
        insert(ctx, user: "grounded", toolCallsJSON: #"[{"name":"get_training_summary","arguments":"{}"}]"#)
        insert(ctx, user: "ungrounded-a", toolCallsJSON: "[]")
        insert(ctx, user: "ungrounded-b", toolCallsJSON: "[]")
        let doc = FeedbackExporter(context: ctx).document()
        // Two of three turns made no tool call — the ungrounded-answer signature, made countable.
        XCTAssertTrue(doc.contains("zero-tool-call turns: 2 of 3"), doc)
        XCTAssertTrue(doc.contains("- Tool calls: 0"), "a zero-tool-call turn is shown as 0")
        XCTAssertTrue(doc.contains("- Tool calls: 1 (get_training_summary)"), "a grounded turn lists its call")
    }

    // MARK: - Empty result is a valid, legible file

    func testEmptyResult_isValidLegibleFile_notAnError() throws {
        let ctx = try makeContext()   // no turns at all
        let doc = FeedbackExporter(context: ctx).document()
        XCTAssertTrue(doc.contains("# Priority One Workout — Coach feedback export"), "still has a header")
        XCTAssertTrue(doc.contains("Turns: 0 of 0"), "honest counts")
        XCTAssertTrue(doc.contains("No turns matched this filter."), "a legible empty note")
    }

    func testEmptyBecauseFilterExcludesAll_stillLegible() throws {
        let ctx = try makeContext()
        insert(ctx, rating: nil)   // one unrated turn
        // Ask for positives only → nothing matches, but the log is non-empty.
        let doc = FeedbackExporter(context: ctx).document(FeedbackExportFilter(rating: .positive))
        XCTAssertTrue(doc.contains("Turns: 0 of 1"), "0 matched of 1 in the log")
        XCTAssertTrue(doc.contains("No turns matched this filter."))
    }

    // MARK: - Provenance caveat

    func testProvenanceCaveat_appearsInOutput() throws {
        let ctx = try makeContext()
        insert(ctx)
        let doc = FeedbackExporter(context: ctx).document()
        XCTAssertTrue(doc.contains("does not store the assembled prompt or the injected memory"),
                      "the prompt/memory gap is carried in the document, not hidden")
        XCTAssertTrue(doc.contains("0 tool calls"), "the zero-tool-call caveat is present")
    }

    // MARK: - The app's name (P9)

    /// P9. PLANT: put back "# FitLog — Coach feedback export" or "1. FitLog does not store …" → RED.
    func testDocument_startsWithTheFullNameHeading_holdsTheNote_andNoOldName() throws {
        let ctx = try makeContext()
        insert(ctx,
               user: "How did my bench go this week?",
               response: "Bench went up 2.5 kg on your top set.",
               promptVersion: "coach-scope-14",
               toolCallsJSON: #"[{"name":"get_training_summary","arguments":"{}"}]"#)
        let doc = FeedbackExporter(context: ctx).document()
        XCTAssertTrue(doc.hasPrefix("# Priority One Workout — Coach feedback export\n"),
                      "the document opens on the full-name heading")
        XCTAssertTrue(doc.contains(
            "Priority One Workout does not store the assembled prompt or the injected memory on a turn"),
                      "the provenance note names the app by its full name, the phrase on one line")
        XCTAssertFalse(doc.contains("FitLog"), "no old name anywhere when the exported turns hold none")
    }

    // MARK: - Date + prompt-version filters

    func testDateFilter_last7Days_excludesOlder() throws {
        let ctx = try makeContext()
        insert(ctx, user: "recent", daysAgo: 2)
        insert(ctx, user: "old", daysAgo: 20)
        let exporter = FeedbackExporter(context: ctx)
        let recent = exporter.matchingTurns(FeedbackExportFilter(date: .last7Days))
        XCTAssertEqual(recent.map { $0.userText }, ["recent"])
        XCTAssertEqual(exporter.matchingTurns(FeedbackExportFilter(date: .allTime)).count, 2)
    }

    func testPromptVersionFilter_selectsOneVersion() throws {
        let ctx = try makeContext()
        insert(ctx, user: "v-old", promptVersion: "coach-scope-5")
        insert(ctx, user: "v-new", promptVersion: "coach-scope-6")
        let exporter = FeedbackExporter(context: ctx)
        let only = exporter.matchingTurns(FeedbackExportFilter(promptVersion: "coach-scope-6"))
        XCTAssertEqual(only.map { $0.userText }, ["v-new"])
    }

    // MARK: - Stats for the card

    func testStats_countsAndVersions() throws {
        let ctx = try makeContext()
        insert(ctx, rating: 1,  promptVersion: "coach-scope-6", toolCallsJSON: #"[{"name":"t","arguments":"{}"}]"#)
        insert(ctx, rating: nil, promptVersion: "coach-scope-6", toolCallsJSON: "[]")
        insert(ctx, rating: nil, promptVersion: "coach-scope-5", toolCallsJSON: "[]")
        let stats = FeedbackExporter(context: ctx).stats()
        XCTAssertEqual(stats.total, 3)
        XCTAssertEqual(stats.unrated, 2)
        XCTAssertEqual(stats.zeroToolCallTurns, 2)
        XCTAssertEqual(stats.promptVersions, ["coach-scope-5", "coach-scope-6"])
    }

    // MARK: - File write round-trips

    func testWriteTemporaryFile_isReadableMarkdown() throws {
        let ctx = try makeContext()
        insert(ctx, user: "hello")
        let url = try FeedbackExporter(context: ctx).writeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(url.pathExtension, "md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("# Priority One Workout — Coach feedback export"))
        XCTAssertTrue(text.contains("hello"))
    }
}
