import Foundation
import SwiftData

/// Feedback export — agent-layer component #18 (Phase 5.2 Build 10).
///
/// **WHY THIS EXISTS.** `AgentTurn` is DELIBERATELY EXCLUDED from backup (it is a diagnostic/turn log,
/// not user data — see the data-model lifecycle table and `BackupCouplingGuardTests`). So a 4.0 backup
/// carries ZERO turns, and this export is the ONLY path off the device for the turn log. It is also what
/// **11b (golden-set population) consumes**: the operator's rated device turns reach the design session
/// through this file, where a good or bad turn becomes a golden case. 11b cannot populate the set until
/// this exists.
///
/// **FORMAT: ONE readable markdown document — not JSON, not two exporters.** The document is pasted into
/// a chat and read by a person / the design session, and 11b's promotion is MANUAL (a human lifts a turn
/// into a `GoldenCase`), so a person-readable shape serves both goals. The one place a machine form is
/// wanted — the tool calls — is embedded verbatim in a fenced ```json block, so nothing is lost and no
/// second exporter is built. (JSON-only would read poorly in a chat; a second JSON exporter would be a
/// shape to keep in sync for a consumer that is a human anyway.)
///
/// **TWO PROVENANCE GAPS are carried IN the document (not hidden), by `provenanceNote`:**
///   1. The assembled prompt + injected memory are NOT stored on a turn (established by the
///      date-question investigation), so a turn below cannot show WHICH memory shaped it. Build 11
///      fingerprints memory per GOLDEN run going forward; ordinary turns carry none. A reader must not
///      assume an answer's provenance is complete.
///   2. A turn that answered with ZERO tool calls is the signature of the ungrounded-answer failure
///      (three instances this phase). The per-turn "Tool calls" line and the export-wide total make the
///      failure mode COUNTABLE rather than anecdotal.
///
/// **RETENTION IS UNIMPLEMENTED — this export assumes nothing was pruned.** LOCKED #4 (negatives kept in
/// full indefinitely, positives as a rating plus short trace, unrated pruned at 90 days / 500 turns) is
/// not yet built, so every turn is present in full. The export reads whatever rows exist; it never
/// implements, or depends on, pruning.

// MARK: - Filter

/// Which turns a feedback export includes, by rating.
///
/// **The DEFAULT is `.all` — deliberately NOT `.rated`.** #18 was written when nothing wrote a rating and
/// "rated" was the only interesting subset. But the turns that FAILED are the ones LEAST likely to have
/// been rated in the moment — and those are exactly the diagnostic gold (the zero-tool-call ungrounded
/// answers). A rated-only default would hide precisely the turns worth exporting. So a first export gives
/// the whole corpus; the operator narrows from there.
// `nonisolated` (Build 7e-fix 2): these three are PURE VALUE types — a rating enum, a date-window enum,
// and the filter struct that composes them — touching no actor state. Under the project's default-MainActor
// isolation they would otherwise be main-actor-isolated, and `FeedbackExportFilter()`'s init used as a
// DEFAULT ARGUMENT (evaluated in a nonisolated context) warned ("call to main actor-isolated initializer
// in a synchronous nonisolated context"; error in Swift 6 mode). Making the data nonisolated fixes the root
// and keeps the readable default-argument API + the `.all` default. NOT suppressed. Sibling top-level types
// do not inherit the annotation, so all three carry it.
nonisolated enum FeedbackRatingFilter: String, CaseIterable, Identifiable {
    case all
    case rated
    case positive
    case negative
    case unrated

    var id: String { rawValue }

    /// Does a stored `rating` (+1 / -1 / nil) pass this filter?
    func matches(_ rating: Int?) -> Bool {
        switch self {
        case .all:      return true
        case .rated:    return rating != nil
        case .positive: return rating == 1
        case .negative: return rating == -1
        case .unrated:  return rating == nil
        }
    }

    /// Human label for the picker and the document header.
    var label: String {
        switch self {
        case .all:      return "All turns"
        case .rated:    return "Rated only"
        case .positive: return "Thumbs up"
        case .negative: return "Thumbs down"
        case .unrated:  return "Unrated only"
        }
    }
}

/// A coarse date window for a feedback export. Kept coarse deliberately (no calendar picker): the export
/// is a DEBUG diagnostic and "recent vs all" is the real question. Satisfies #18's "filterable by date".
nonisolated enum FeedbackDateFilter: String, CaseIterable, Identifiable {
    case allTime
    case last30Days
    case last7Days

    var id: String { rawValue }

    var label: String {
        switch self {
        case .allTime:    return "All time"
        case .last30Days: return "Last 30 days"
        case .last7Days:  return "Last 7 days"
        }
    }

    /// The earliest `createdAt` a turn may have to pass, relative to `now`; nil = no lower bound.
    func earliest(relativeTo now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .allTime:    return nil
        case .last30Days: return calendar.date(byAdding: .day, value: -30, to: now)
        case .last7Days:  return calendar.date(byAdding: .day, value: -7, to: now)
        }
    }
}

/// The full filter a feedback export applies: rating, date window, and (optionally) one `promptVersion`.
/// All default to "everything", so `FeedbackExportFilter()` exports the whole corpus (see `.all` above).
nonisolated struct FeedbackExportFilter {
    var rating: FeedbackRatingFilter = .all
    var date: FeedbackDateFilter = .allTime
    /// nil = every prompt version; a value = only turns stamped with that `promptVersion`.
    var promptVersion: String? = nil
}

// MARK: - Pure document logic

/// Pure, view-free, network-free feedback-export logic — the testable core. Nothing here reads a store
/// or writes a file; it turns a list of turns + a filter into markdown, and answers the tool-call count.
enum FeedbackExport {

    /// Names of the tool calls encoded in a turn's `toolCallsJSON` (the loop writes an array of
    /// `{name, arguments}`). A malformed or empty string yields `[]` — which is also the real
    /// zero-tool-call case, so a parse failure never reads as "some unknown number of calls".
    static func toolCallNames(_ json: String) -> [String] {
        struct Lite: Decodable { let name: String? }
        guard let data = json.data(using: .utf8),
              let calls = try? JSONDecoder().decode([Lite].self, from: data)
        else { return [] }
        return calls.map { $0.name ?? "?" }
    }

    /// The number of tool calls a turn made. Zero is the ungrounded-answer signature (#2 above).
    static func toolCallCount(_ json: String) -> Int { toolCallNames(json).count }

    /// The provenance caveat that travels IN every export (both gaps above), so a reader never assumes
    /// an answer's provenance is complete or mistakes a zero-tool-call turn for a grounded one.
    static let provenanceNote = """
    > **Provenance — read before interpreting these turns.**
    >
    > 1. \(AppName.full) does not store the assembled prompt or the injected memory on a turn, so
    >    a turn below cannot show WHICH memory shaped its answer. (Golden runs fingerprint memory per run
    >    from Build 11; ordinary turns carry none.) Do not assume an answer's provenance is complete.
    > 2. A turn with **0 tool calls** answered WITHOUT querying the data — the signature of an ungrounded
    >    answer. The per-turn "Tool calls" line and the "zero-tool-call" total above make this countable.
    """

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// A ready-to-read markdown document for `turns` (already filtered, any order) under `filter`.
    /// `totalCount` is the number of turns in the log BEFORE filtering, so the header can say "N of M".
    /// Turns are rendered newest-first. An empty `turns` still produces a valid, legible file.
    static func markdown(
        turns: [AgentTurn],
        filter: FeedbackExportFilter,
        totalCount: Int,
        generatedAt: Date
    ) -> String {
        let ordered = turns.sorted { $0.createdAt > $1.createdAt }
        let zeroToolCalls = ordered.filter { toolCallCount($0.toolCallsJSON) == 0 }.count

        var out = "# \(AppName.full) — Coach feedback export\n\n"
        out += "Generated: \(iso.string(from: generatedAt))\n\n"
        out += "Filter: \(filter.rating.label) · \(filter.date.label) · "
        out += "prompt version \(filter.promptVersion ?? "all")\n\n"
        out += "Turns: \(ordered.count) of \(totalCount) in the log · "
        out += "zero-tool-call turns: \(zeroToolCalls) of \(ordered.count)\n\n"
        out += provenanceNote + "\n\n"
        out += "---\n\n"

        guard !ordered.isEmpty else {
            out += "No turns matched this filter.\n"
            return out
        }

        for (index, turn) in ordered.enumerated() {
            out += turnMarkdown(turn, number: index + 1)
        }
        return out
    }

    /// One turn as a markdown section. Every stamped field appears: rating, status, model / effort /
    /// prompt version, tokens (incl. reasoning), duration, tool-call count + names, the question and
    /// answer verbatim, the error (when failed), and the raw tool-call JSON in a fenced block.
    private static func turnMarkdown(_ turn: AgentTurn, number: Int) -> String {
        let names = toolCallNames(turn.toolCallsJSON)
        let count = names.count
        let namesSuffix = names.isEmpty ? "" : " (\(names.joined(separator: ", ")))"

        var s = "## Turn \(number) · \(iso.string(from: turn.createdAt))\n\n"
        s += "- Rating: \(ratingLabel(turn.rating))\n"
        s += "- Status: \(turn.status)\n"
        s += "- Model: \(turn.modelId) · effort \(turn.reasoningEffort) · prompt \(turn.promptVersion)\n"
        s += "- Tokens: in \(turn.inputTokens) · out \(turn.outputTokens) · reasoning \(turn.reasoningTokens)\n"
        s += "- Duration: \(turn.durationMs) ms\n"
        s += "- Tool calls: \(count)\(namesSuffix)\n"
        if let error = turn.errorMessage, !error.isEmpty {
            s += "- Error: \(error)\n"
        }
        s += "\n**Question**\n\n" + fenced(turn.userText) + "\n"
        s += "**Answer**\n\n" + fenced(turn.responseText) + "\n"
        s += "**Tool calls (verbatim)**\n\n```json\n\(turn.toolCallsJSON)\n```\n\n"
        s += "---\n\n"
        return s
    }

    /// Words, not a signed integer or a glyph — portable in any chat/terminal and free of the
    /// user-facing load-notation minus rule (this is a developer diagnostic, but tidy anyway).
    private static func ratingLabel(_ rating: Int?) -> String {
        switch rating {
        case 1:  return "thumbs up"
        case -1: return "thumbs down"
        default: return "unrated"
        }
    }

    /// Fence free-text (question/answer) so it is shown VERBATIM — raw markdown headings/tables in an
    /// answer read literally (which is what diagnosis wants) and cannot mangle the surrounding document.
    private static func fenced(_ text: String) -> String {
        "```text\n\(text)\n```\n"
    }
}

// MARK: - Store-reading exporter

/// Reads `AgentTurn` rows and produces the export document / file. `@MainActor` because it reads a
/// SwiftData `ModelContext`, like every other reader in the app (`AgentSpendMeter`, the memory list).
@MainActor
struct FeedbackExporter {
    let context: ModelContext
    var now: () -> Date = Date.init

    /// All turns, newest first. A read failure degrades to empty (log-only, TRANSIENT per the CRUD
    /// convention — a failed diagnostic READ costs a file, not user data), never a toast or a crash.
    private func allTurns() -> [AgentTurn] {
        let descriptor = FetchDescriptor<AgentTurn>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        do { return try context.fetch(descriptor) }
        catch {
            print("[FitLog] ⚠️ Feedback export fetch failed: \(error)")
            return []
        }
    }

    /// The turns matching `filter` (rating, date window, prompt version). Swift-side so the rating enum
    /// and the optional bounds stay readable, rather than a `#Predicate` juggling nil Ints.
    func matchingTurns(_ filter: FeedbackExportFilter) -> [AgentTurn] {
        let earliest = filter.date.earliest(relativeTo: now())
        return allTurns().filter { turn in
            filter.rating.matches(turn.rating)
                && (earliest.map { turn.createdAt >= $0 } ?? true)
                && (filter.promptVersion.map { turn.promptVersion == $0 } ?? true)
        }
    }

    /// The markdown document for `filter`.
    func document(_ filter: FeedbackExportFilter = FeedbackExportFilter()) -> String {
        FeedbackExport.markdown(
            turns: matchingTurns(filter),
            filter: filter,
            totalCount: allTurns().count,
            generatedAt: now())
    }

    /// Write the document to a temp `.md` file (for the share sheet) and return its URL.
    func writeTemporaryFile(_ filter: FeedbackExportFilter = FeedbackExportFilter()) throws -> URL {
        let stamp = DateFormatter.localDayKey(from: now())
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fitlog-coach-feedback-\(stamp).md")
        try document(filter).data(using: .utf8)?.write(to: url)
        return url
    }

    // MARK: Card stats (for the DEBUG Settings surface)

    /// Summary figures for the Settings card: totals, distinct prompt versions present (for the version
    /// filter), and the zero-tool-call count — the same failure signal the document totals.
    struct Stats: Equatable {
        let total: Int
        let unrated: Int
        let zeroToolCallTurns: Int
        let promptVersions: [String]
    }

    func stats() -> Stats {
        let turns = allTurns()
        let versions = Array(Set(turns.map { $0.promptVersion })).sorted()
        return Stats(
            total: turns.count,
            unrated: turns.filter { $0.rating == nil }.count,
            zeroToolCallTurns: turns.filter { FeedbackExport.toolCallCount($0.toolCallsJSON) == 0 }.count,
            promptVersions: versions)
    }
}
