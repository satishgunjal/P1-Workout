import XCTest
import SwiftData
@testable import FitLog

/// P34 — the three descriptions and two notes of Coach's periods (decision 18), at string level:
/// `get_training_summary`'s description word for word; the `range`/`from`/`to` schema of the three period tools (and
/// the summary's `weekly` and second period); the capped notes' new last sentences. PLANT: change a word of the
/// description, leave an old range value in an enum, or keep "Narrow the range" in a note → RED.
@MainActor
final class AgentPeriodDescriptionTests: XCTestCase {

    private let periodTools = ["get_training_summary", "get_noted_sessions", "get_variation_trend"]
    private let rangeValues = ["this_week", "last_week", "this_month", "last_month", "this_year", "last_year",
                               "last_7_days", "last_30_days", "last_90_days", "last_365_days", "all"]

    private func schema(_ name: String) throws -> LLMToolSchema {
        try XCTUnwrap(AgentToolRegistry.schemas.first { $0.name == name }, "\(name) schema present")
    }

    private func parameters(_ name: String) throws -> [String: Any] {
        let json = try schema(name).parametersJSON
        let root = try JSONSerialization.jsonObject(with: Data(json.utf8))
        return try XCTUnwrap(root as? [String: Any], "\(name) parameters parse")
    }

    /// `get_training_summary`'s description is exactly decision 18's text.
    func testSummaryDescription_isDecision18Text() throws {
        let expected = "The big-picture summary for a period: finished-session count, working-set count, total working-set volume, time trained, the averages per workout, per-exercise sessions, working sets and volume, AND the date of EVERY finished session in the period with its sessionId (`sessions`, newest first) — including sessions with no note, which get_noted_sessions cannot show. A workout belongs to a period by its DAY, with all its sets. Pass `range` for a named period: this_week, last_week, this_month, last_month, this_year and last_year are CALENDAR periods (last_month is the whole calendar month before this one; a week starts on the user's first weekday); last_7_days, last_30_days, last_90_days and last_365_days count back from today, today included; all is everything. OR pass `from` and `to` (yyyy-MM-dd, both, both included) for any other span. The result's `period` gives the first and the last day used: say those dates, never assume them. Pass `weekly` true for a week-by-week split (`weeks`). TO COMPARE TWO PERIODS pass the second one as `compareRange` (or `compareFrom` and `compareTo`): the result then holds `comparison` (the second period's figures) and `change` (for each figure the difference and the whole-number percent, the first period against the second). Every difference, percent and average is computed by the app: repeat them as given and NEVER work one out yourself; a change that is absent could not be worked out (the earlier figure is 0, or a volume is partial), so say that. Use `sessions` to answer 'when did I train' / 'which days', and pass a session's sessionId to get_session_detail to drill into that specific day. The `sessions` list is capped at the 120 most recent; `sessionCount` is ALWAYS the true total, and when the list is capped `sessionsTruncated`/`sessionsNote` say so and to ask for an earlier period for older dates. Start here before drilling in. Volume is computed by the app (dumbbells count both; stack/band carry no load: `excludedSetCount` and `excludedVolumeNote` say how many sets were left out; `volumeIsPartial` means a bodyweight set had no recorded body weight). The estimated one-rep max is never part of a summary. ALL weight figures are in the user's display unit — each result has a `unit` field (\"kg\" or \"lbs\") and every weight field is suffixed with that unit (e.g. totalVolumeKg or totalVolumeLbs). Never convert; use the numbers as given."
        XCTAssertEqual(try schema("get_training_summary").description, expected)
    }

    /// The three period tools' schemas: `range` described exactly "A named period: see get_training_summary.", its enum
    /// exactly the eleven values in order, not required, `from` and `to` present; the summary also has `compareRange`
    /// (the same enum), `compareFrom`, `compareTo` and a boolean `weekly`; no schema or description of the three holds
    /// last_3_months or last_6_months.
    func testSchemas_rangeFromToAndCompare() throws {
        for tool in periodTools {
            let root = try parameters(tool)
            let properties = try XCTUnwrap(root["properties"] as? [String: Any], tool)
            let range = try XCTUnwrap(properties["range"] as? [String: Any], tool)
            XCTAssertEqual(range["description"] as? String, "A named period: see get_training_summary.", tool)
            XCTAssertEqual(range["enum"] as? [String], rangeValues, tool)
            XCTAssertFalse((root["required"] as? [String] ?? []).contains("range"), "\(tool): range is not required")
            XCTAssertNotNil(properties["from"], tool)
            XCTAssertNotNil(properties["to"], tool)
            XCTAssertEqual(root["additionalProperties"] as? Bool, false, tool)
            let toolSchema = try schema(tool)
            let text = toolSchema.description + toolSchema.parametersJSON
            XCTAssertFalse(text.contains("last_3_months"), tool)
            XCTAssertFalse(text.contains("last_6_months"), tool)
        }
        XCTAssertEqual(try parameters("get_variation_trend")["required"] as? [String],
                       ["exerciseId", "variationKey", "metric"])

        let summary = try XCTUnwrap(try parameters("get_training_summary")["properties"] as? [String: Any])
        XCTAssertEqual((summary["compareRange"] as? [String: Any])?["enum"] as? [String], rangeValues)
        XCTAssertNotNil(summary["compareFrom"])
        XCTAssertNotNil(summary["compareTo"])
        XCTAssertEqual((summary["weekly"] as? [String: Any])?["type"] as? String, "boolean")
    }

    /// A capped summary's `sessionsNote` ends "Ask for an earlier period to see older dates." and a capped
    /// noted-sessions `note` ends "Ask for an earlier period to see older ones."; neither says "Narrow the range".
    func testCappedNotes_endWithTheNewSentence() async throws {
        let ctx = try PeriodFixture.makeContext()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = PeriodFixture.moment(2026, 12, 29, 10)
        for back in 0..<121 {
            let started = calendar.date(byAdding: .day, value: -back, to: start) ?? start
            let parts = calendar.dateComponents([.year, .month, .day], from: started)
            let dayKey = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            let session = WorkoutSession(startedAt: started, finishedAt: started.addingTimeInterval(3600),
                                         dayKey: dayKey, status: "finished", lastInteractionAt: started,
                                         note: back < 21 ? "Note \(back)." : nil, bodyweightKg: 80)
            ctx.insert(session)
            ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press",
                                  variationKey: PeriodFixture.benchKey, externalLoadKg: 60, reps: 5, orderIndex: 0,
                                  setKind: "working", loggedAt: started, loadMode: LoadMode.external.rawValue))
        }
        try ctx.save()

        let fixedNow = PeriodFixture.moment(2026, 12, 29, 12)
        let registry = AgentToolRegistry(context: ctx, now: { fixedNow }, calendar: calendar,
                                         displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let summaryJSON = try await registry.execute(name: "get_training_summary", argumentsJSON: #"{"range":"all"}"#)
        let summary = (try JSONSerialization.jsonObject(with: Data(summaryJSON.utf8))) as? [String: Any] ?? [:]
        let sessionsNote = try XCTUnwrap(summary["sessionsNote"] as? String, "121 sessions: the list is capped")
        XCTAssertTrue(sessionsNote.hasSuffix("Ask for an earlier period to see older dates."), sessionsNote)
        XCTAssertFalse(sessionsNote.contains("Narrow the range"), sessionsNote)

        let notedJSON = try await registry.execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#)
        let noted = (try JSONSerialization.jsonObject(with: Data(notedJSON.utf8))) as? [String: Any] ?? [:]
        let note = try XCTUnwrap(noted["note"] as? String, "21 noted sessions: the list is capped at 20")
        XCTAssertTrue(note.hasSuffix("Ask for an earlier period to see older ones."), note)
        XCTAssertFalse(note.contains("Narrow the range"), note)
    }
}
