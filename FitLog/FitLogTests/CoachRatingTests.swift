import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 3 — the rating control.
///
/// The rating is NOT cosmetic: it selects a turn's retention class under agent-layer LOCKED #4 (rated
/// negatives kept indefinitely, positives as a rating plus a short trace, unrated pruned at 90 days or
/// 500 turns). So these tests check the stored ROW, not just the rendered thread — a rating that only
/// exists in memory selects nothing.
///
/// Three properties carry the build:
///   1. **+1 / −1 reach the `AgentTurn` row** and survive a fresh model over the same store.
///   2. **Toggle-to-clear** — tapping the active rating clears it to nil (the logger's RIR idiom), and
///      nil is a THIRD state, never a zero.
///   3. **A failed write shows the toast and leaves the thread unrated** — the screen never shows a
///      judgement that is not on disk.
@MainActor
final class CoachRatingTests: XCTestCase {

    // MARK: - Harness

    /// Never reached by these tests — rating writes nothing through a provider. Present only because
    /// `CoachModel` requires one.
    private struct UnusedProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("rating must not reach the provider")
            throw LLMError.failure(AgentFailure(.unknown, detail: "unreachable"))
        }
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func model(_ ctx: ModelContext,
                       phase: CoachModel.Phase = .idle,
                       answer: String = "",
                       question: String? = nil) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { UnusedProvider() },
                   phase: phase, answer: answer, question: question)
    }

    /// Insert an answered turn — the only kind that reaches the thread.
    @discardableResult
    private func insertTurn(_ ctx: ModelContext, minutes: Int, question: String,
                            answer: String = "An answer.", rating: Int? = nil) throws -> AgentTurn {
        let turn = AgentTurn(createdAt: Date().addingTimeInterval(Double(minutes) * 60),
                             userText: question, responseText: answer,
                             status: AgentTurnStatus.completed.rawValue,
                             modelId: "test-model", reasoningEffort: "low", promptVersion: "v2",
                             rating: rating)
        ctx.insert(turn)
        try ctx.save()
        return turn
    }

    /// Re-read the row from the store, so an assertion is about what was SAVED rather than about the
    /// in-memory object the test already holds.
    private func storedTurn(_ ctx: ModelContext, _ id: UUID) throws -> AgentTurn? {
        try ctx.fetch(FetchDescriptor<AgentTurn>(predicate: #Predicate<AgentTurn> { $0.id == id })).first
    }

    // MARK: - 1. The two ratings reach the row

    func testRateUp_writesPlusOne_toTheThreadAndTheRow() throws {
        let ctx = try makeContext()
        let turn = try insertTurn(ctx, minutes: 0, question: "How did my last session go?")
        let m = model(ctx)
        XCTAssertEqual(m.thread.count, 1)
        XCTAssertNil(m.thread[0].rating, "a turn starts UNRATED")

        m.rate(turn.id, 1)

        XCTAssertEqual(m.thread[0].rating, 1, "the rendered exchange shows the rating")
        XCTAssertEqual(try storedTurn(ctx, turn.id)?.rating, 1, "and it is on the AgentTurn row")
    }

    func testRateDown_writesMinusOne_toTheThreadAndTheRow() throws {
        let ctx = try makeContext()
        let turn = try insertTurn(ctx, minutes: 0, question: "What did I train last week?")
        let m = model(ctx)

        m.rate(turn.id, -1)

        XCTAssertEqual(m.thread[0].rating, -1)
        XCTAssertEqual(try storedTurn(ctx, turn.id)?.rating, -1)
    }

    // MARK: - 2. Toggle-to-clear (the logger's RIR idiom)

    func testTappingTheActiveRating_clearsToNil() throws {
        let ctx = try makeContext()
        let turn = try insertTurn(ctx, minutes: 0, question: "Which exercises have stalled?")
        let m = model(ctx)

        m.rate(turn.id, 1)
        XCTAssertEqual(m.thread[0].rating, 1)

        m.rate(turn.id, 1)      // the same control again

        XCTAssertNil(m.thread[0].rating, "tapping the active rating clears it")
        let stored = try XCTUnwrap(storedTurn(ctx, turn.id), "the row still exists")
        // nil is a distinct retention class under LOCKED #4 — clearing must not write a zero.
        XCTAssertNil(stored.rating, "the stored rating is nil — unrated, NOT 0")
    }

    func testTappingTheOppositeRating_replacesRatherThanClears() throws {
        let ctx = try makeContext()
        let turn = try insertTurn(ctx, minutes: 0, question: "Is my squat getting stronger?")
        let m = model(ctx)

        m.rate(turn.id, 1)
        m.rate(turn.id, -1)     // the OTHER control — a correction, not a clear

        XCTAssertEqual(m.thread[0].rating, -1, "the opposite control replaces the rating")
        XCTAssertEqual(try storedTurn(ctx, turn.id)?.rating, -1)
    }

    // MARK: - 3. Persistence — it re-renders from the same rows the thread already loads

    func testRatingPersists_aFreshModelOverTheSameStoreRendersIt() throws {
        let ctx = try makeContext()
        let turn = try insertTurn(ctx, minutes: 0, question: "How did my last session go?")
        model(ctx).rate(turn.id, -1)

        // A NEW model = what reopening Coach does: `loadThread()` again, no cached state.
        let reopened = model(ctx)

        XCTAssertEqual(reopened.thread.count, 1)
        XCTAssertEqual(reopened.thread[0].rating, -1, "the rating re-renders after reopening")
    }

    func testEveryExchangeLoadsItsOwnRating_positiveNegativeAndUnrated() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, minutes: 0, question: "First", rating: 1)
        try insertTurn(ctx, minutes: 10, question: "Second", rating: -1)
        try insertTurn(ctx, minutes: 20, question: "Third", rating: nil)

        let m = model(ctx)

        XCTAssertEqual(m.thread.map(\.userText), ["First", "Second", "Third"], "oldest first")
        XCTAssertEqual(m.thread.map(\.rating), [1, -1, nil],
                       "each exchange carries its OWN rating — the three states coexist in one thread")
    }

    // MARK: - 4. A failed write: the toast fires, the thread stays unrated

    func testFailedWrite_surfacesTheToast_andDoesNotShowAnUnsavedRating() throws {
        let ctx = try makeContext()
        // An INJECTED exchange (the `-uitestCoach…` shape): a thread entry with no AgentTurn behind it,
        // so there is nothing to write to. This is the reachable failed-write path.
        let m = model(ctx, phase: .completed, answer: "A fixture answer.", question: "A fixture question?")
        XCTAssertEqual(m.thread.count, 1, "the injected exchange is in the thread")
        XCTAssertNil(m.thread[0].rating)

        ErrorReporter.shared.clear()
        let tokenBefore = ErrorReporter.shared.token

        m.rate(m.thread[0].id, 1)

        XCTAssertGreaterThan(ErrorReporter.shared.token, tokenBefore,
                             "a failed write surfaces the passive toast (USER DATA, LOCKED CRUD rule)")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save your rating — please try again")
        XCTAssertNil(m.thread[0].rating,
                     "and the UI does NOT show a rating that was never saved")
    }

    func testRatingAnIdThatIsNotInTheThread_isASilentNoOp() throws {
        let ctx = try makeContext()
        try insertTurn(ctx, minutes: 0, question: "A real exchange")
        let m = model(ctx)

        ErrorReporter.shared.clear()
        let tokenBefore = ErrorReporter.shared.token

        m.rate(UUID(), 1)       // never rendered, so never rateable

        XCTAssertEqual(ErrorReporter.shared.token, tokenBefore,
                       "an id the user cannot see is not a failed user action — no toast")
        XCTAssertNil(m.thread[0].rating, "and nothing else was touched")
    }

    // MARK: - 5. Rating is not a turn

    func testRating_writesNoNewTurn() throws {
        let ctx = try makeContext()
        let turn = try insertTurn(ctx, minutes: 0, question: "How did my last session go?")
        let m = model(ctx)

        m.rate(turn.id, 1)

        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1, "rating an answer updates a row; it never logs a turn of its own")
    }
}
