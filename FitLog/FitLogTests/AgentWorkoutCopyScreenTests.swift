import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 5 — THE COPY CARD ON COACH'S SCREEN, below the UI: the line
/// after Confirm (`AgentWorkoutCopyScreen.confirmedLine(for:)`) and the UI-test state's card
/// (`CoachUITestState.copyCardProposal(in:displayUnit:now:)`, DEBUG simulator builds only). A finished source like the
/// seeded history's S1 is inserted with the model initializers in a fresh in-memory store, at fixed dates. Every
/// expected text comes from `AgentWorkoutCopyWords` for the card's own moment, never a literal that depends on the day
/// the test runs.
///
/// NO live network (LOCKED #5): no provider is involved.
@MainActor
final class AgentWorkoutCopyScreenTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)), as the other Coach tests have.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let note = "Great energy today — slept well, warmup felt smooth."
    /// The moment the card is made: 2026-12-27 18:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_798_394_400)

    // MARK: - Fixture

    private struct Source {
        let session: WorkoutSession
        /// In `orderIndex` order (1...4).
        let sets: [WorkoutSet]
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A finished workout like S1, stored on 2026-12-25 and lasting 62 min, with its note: flat bench 135 lbs × 8
    /// RIR 2, 145 × 6 RIR 1; incline bench 95 × 10 RIR 3, 105 × 8 RIR 2 — `orderIndex` 1 to 4. Saved.
    private func seedSource(_ ctx: ModelContext) throws -> Source {
        let end = now.addingTimeInterval(-2 * 86_400)
        let start = end.addingTimeInterval(-62 * 60)
        let session = WorkoutSession(startedAt: start, finishedAt: end, dayKey: "2026-12-25", status: "finished",
                                     lastInteractionAt: end, note: note)
        ctx.insert(session)
        let lb = { (x: Double) in x / 2.20462 }
        let rows: [(String, Double, Int, Int)] = [
            (flat, lb(135), 8, 2), (flat, lb(145), 6, 1), (incline, lb(95), 10, 3), (incline, lb(105), 8, 2),
        ]
        let sets = rows.enumerated().map { index, row in
            WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: row.0, externalLoadKg: row.1,
                       reps: row.2, rir: row.3, orderIndex: index + 1, setKind: "working",
                       loggedAt: start.addingTimeInterval(Double(300 * (index + 1))), loadMode: "external")
        }
        sets.forEach { ctx.insert($0) }
        try ctx.save()
        return Source(session: session, sets: sets)
    }

    /// The card `copy_workout` records for `source` in `displayUnit`: 65 minutes, the note kept, set 2 to RIR 0, set 4
    /// left out.
    private func toolCard(_ ctx: ModelContext, _ source: Source, displayUnit: String) throws -> WriteProposal {
        let sink = WriteProposalSink()
        let args: [String: Any] = [
            "sourceSessionId": source.session.id.uuidString, "durationMinutes": 65, "noteMode": "keep",
            "changes": [["setId": source.sets[1].id.uuidString, "rir": 0]],
            "leaveOut": [source.sets[3].id.uuidString],
        ]
        let out = AgentWorkoutCopyTool.execute(args, context: ctx, sink: sink, displayUnit: displayUnit, now: now)
        return try XCTUnwrap(sink.proposals.first, "the tool recorded a card: \(out)")
    }

    private func copyCard(of proposal: WriteProposal) throws -> AgentWorkoutCopyCard {
        guard case .copyWorkout(let card) = proposal.payload else {
            XCTFail("expected a copyWorkout card, got \(proposal)")
            throw CardMissing()
        }
        return card
    }

    private struct CardMissing: Error {}

    // MARK: - The UI-test state's card (DEBUG simulator builds only, like the state itself)

    #if DEBUG && targetEnvironment(simulator)
    /// The state's card is ONE `.copyWorkout` proposal built by the real plan and words: its summary is exactly
    /// `cardText` for its plan and moment, with one "→" line (the set at orderIndex 2, RIR → 0), one "— left out" line
    /// (the last set), the note line and "65 min". PLANT: a literal summary, or a card without the change → RED.
    func testUITestCopyCard_isBuiltByTheRealPlanAndWords() throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)

        let proposal = try XCTUnwrap(CoachUITestState.copyCardProposal(in: ctx, displayUnit: "lbs", now: now),
                                     "the state builds a card for the newest finished workout")
        XCTAssertEqual(proposal.command, .copyWorkout)
        XCTAssertEqual(proposal.state, .pending)
        let card = try copyCard(of: proposal)
        XCTAssertEqual(card.madeAt, now)
        XCTAssertEqual(card.plan.sourceSessionID, source.session.id)
        XCTAssertEqual(proposal.summary, AgentWorkoutCopyWords.cardText(for: card.plan, today: card.madeAt, displayUnit: "lbs"),
                       "the summary is the words' card text, never a literal")

        let changedRows = card.plan.rows.filter { $0.state == .changed }
        XCTAssertEqual(changedRows.map(\.sourceSetID), [source.sets[1].id], "the set at orderIndex 2 is the one change")
        XCTAssertEqual(changedRows.first?.values.rir, 0)
        let leftOutRows = card.plan.rows.filter { $0.state == .leftOut }
        XCTAssertEqual(leftOutRows.map(\.sourceSetID), [source.sets[3].id], "the last set is left out")
        XCTAssertEqual(card.plan.durationMinutes, 65)
        XCTAssertEqual(card.plan.note, note)

        let lines = proposal.summary.components(separatedBy: "\n")
        let arrowLines = lines.filter { $0.contains(" → ") }
        XCTAssertEqual(arrowLines.count, 1, "exactly one changed line: \(proposal.summary)")
        XCTAssertTrue(arrowLines.first?.hasPrefix("2. ") == true, "the second flat set: \(arrowLines)")
        XCTAssertTrue(arrowLines.first?.contains("RIR 1 → ") == true, "its old RIR: \(arrowLines)")
        XCTAssertTrue(arrowLines.first?.hasSuffix("RIR 0") == true, "its new RIR: \(arrowLines)")
        let leftOutLines = lines.filter { $0.hasSuffix(" — left out") }
        XCTAssertEqual(leftOutLines.count, 1, "exactly one left-out line: \(proposal.summary)")
        XCTAssertTrue(leftOutLines.first?.hasPrefix("2. ") == true, "the second incline set: \(leftOutLines)")
        XCTAssertTrue(lines.contains("Note: “\(note)”"), "the note line: \(proposal.summary)")
        XCTAssertTrue(lines.first?.hasPrefix("Copy of ") == true, "the head line: \(proposal.summary)")
        XCTAssertTrue(lines.first?.hasSuffix(" — 3 sets · 65 min") == true, "three sets saved, 65 min: \(proposal.summary)")
    }

    /// No finished workout → no card: an empty store, and a store with only a workout in progress.
    func testUITestCopyCard_noFinishedWorkout_noCard() throws {
        let ctx = try makeContext()
        XCTAssertNil(CoachUITestState.copyCardProposal(in: ctx, displayUnit: "lbs", now: now), "an empty store")

        let start = now.addingTimeInterval(-1_800)
        let active = WorkoutSession(startedAt: start, finishedAt: nil, dayKey: "2026-12-27", status: "active",
                                    lastInteractionAt: start)
        ctx.insert(active)
        for index in 1...4 {
            ctx.insert(WorkoutSet(sessionID: active.id, exerciseID: "bench_press", variationKey: flat, externalLoadKg: 60,
                                  reps: 5, rir: 2, orderIndex: index, setKind: "working",
                                  loggedAt: start.addingTimeInterval(Double(60 * index)), loadMode: "external"))
        }
        try ctx.save()
        XCTAssertNil(CoachUITestState.copyCardProposal(in: ctx, displayUnit: "lbs", now: now),
                     "only a workout in progress")
    }
    #endif

    // MARK: - The line after Confirm

    /// A copy card's line is the words' `confirmedText` of its plan and moment, in the unit its summary was built in:
    /// "Copied — " and the head line without "Copy of ", an empty line, then the card's own lines from its first block
    /// to its end — never the saved-as line. PLANT: "Copied — Copy of …", or the saved-as line kept → RED.
    func testConfirmedLine_copyCard_isTheWordsConfirmedText() throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let proposal = try toolCard(ctx, source, displayUnit: "lbs")
        let card = try copyCard(of: proposal)

        let line = try XCTUnwrap(AgentWorkoutCopyScreen.confirmedLine(for: proposal), "a copy card has its own line")
        XCTAssertEqual(line, AgentWorkoutCopyWords.confirmedText(for: card.plan, today: card.madeAt, displayUnit: "lbs"))
        XCTAssertTrue(line.hasPrefix("Copied — "), line)
        XCTAssertFalse(line.contains("Copy of"), line)
        XCTAssertFalse(line.contains("Saved as a finished workout"), line)
        let lines = line.components(separatedBy: "\n")
        XCTAssertGreaterThan(lines.count, 2, line)
        XCTAssertEqual(lines.count > 1 ? lines[1] : nil, "", "the second line is empty")

        // The card's own lines as they were shown: its head line after "Copied — " without "Copy of ", then its text
        // from the first block on (after the head line, the saved-as line and the empty line).
        let cardLines = proposal.summary.components(separatedBy: "\n")
        XCTAssertGreaterThan(cardLines.count, 3, proposal.summary)
        let head = try XCTUnwrap(cardLines.first)
        XCTAssertTrue(head.hasPrefix("Copy of "), head)
        let headSummary = String(head.dropFirst("Copy of ".count))
        let expectedLines: [String] = ["Copied — " + headSummary, ""] + Array(cardLines.dropFirst(3))
        XCTAssertEqual(line, expectedLines.joined(separator: "\n"))

        // A card built in kg keeps kg after Confirm.
        let kgProposal = try toolCard(ctx, source, displayUnit: "kg")
        let kgCard = try copyCard(of: kgProposal)
        XCTAssertEqual(AgentWorkoutCopyScreen.confirmedLine(for: kgProposal),
                       AgentWorkoutCopyWords.confirmedText(for: kgCard.plan, today: kgCard.madeAt, displayUnit: "kg"))
    }

    /// Any other card gets no copy line, so the view keeps its usual line.
    func testConfirmedLine_otherCard_keepsTheExistingLine() {
        let logArgs = LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press", variationKey: flat, reps: 5,
                                 rir: nil, setKind: "working", loadKg: 60)
        let proposal = WriteProposal(command: .logSet, payload: .logSet(logArgs),
                                     summary: ConfirmedAgentWrite.summary(for: logArgs, displayUnit: "lbs"),
                                     state: .confirmed(verb: "Logged"))
        XCTAssertNil(AgentWorkoutCopyScreen.confirmedLine(for: proposal))
    }
}
