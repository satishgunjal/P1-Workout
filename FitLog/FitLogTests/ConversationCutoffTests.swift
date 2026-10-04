import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 9a — the clear-conversation cutoff (L14).
///
/// The load-bearing property: the cutoff hides turns from BOTH readers — Coach's visible thread
/// (`CoachModel`) and the prompt's conversation window (`StoreConversationHistory`) — and they hide the
/// SAME turns. If they diverged, the model would reason over exchanges the user cleared and cannot see
/// (the Build 2c failure). Both build their predicate from `ConversationVisibility`, and the first test
/// asserts the agreement DIRECTLY over the same store, rather than trusting two rules that merely look
/// alike.
///
/// The other load-bearing property (LOCKED #4): clearing HIDES, it does not DELETE — the rated corpus
/// and the golden set's raw material must survive. A test asserts the pre-cutoff rows are still on disk.
@MainActor
final class ConversationCutoffTests: XCTestCase {

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A fixed cutoff for injection — never touches real UserDefaults.
    private struct FixedCutoff: ConversationCutoffStore {
        let date: Date?
        func cutoff() -> Date? { date }
        func setCutoff(_ date: Date) {}   // unused in these tests
    }

    /// `CoachModel` needs a provider; rating/thread reads never reach it.
    private struct UnusedProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("thread reads must not reach the provider")
            throw LLMError.failure(AgentFailure(.unknown, detail: "unreachable"))
        }
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    @discardableResult
    private func insert(_ ctx: ModelContext, at date: Date, q: String, a: String) throws -> AgentTurn {
        let turn = AgentTurn(createdAt: date, userText: q, responseText: a,
                             status: AgentTurnStatus.completed.rawValue,
                             modelId: "test-model", reasoningEffort: "low", promptVersion: "v2")
        ctx.insert(turn); try ctx.save(); return turn
    }

    /// The assistant answers the history provider would send, in order.
    private func historyAnswers(_ history: StoreConversationHistory, limit: Int = 10) -> [String] {
        history.priorExchanges(limit: limit).compactMap { message in
            if case .text(.assistant, let content) = message.kind { return content }
            return nil
        }
    }

    // MARK: - 1. The load-bearing agreement: both readers hide the SAME turns

    func testCutoff_hidesSameTurnsFromThreadAndHistory_assertedTogether() throws {
        let ctx = try makeContext()
        let base = Date()
        try insert(ctx, at: base.addingTimeInterval(-300), q: "old1", a: "A1")    // before cutoff
        try insert(ctx, at: base.addingTimeInterval(-200), q: "old2", a: "A2")    // before cutoff
        // An answerless turn AFTER the cutoff — excluded by the inclusion rule, not the cutoff. Present
        // so the test proves the two filters compose (both readers already drop it, and still agree).
        let empty = AgentTurn(createdAt: base.addingTimeInterval(-150), userText: "silent", responseText: "",
                              status: AgentTurnStatus.failed.rawValue,
                              modelId: "m", reasoningEffort: "low", promptVersion: "v2")
        ctx.insert(empty); try ctx.save()
        let new1 = try insert(ctx, at: base.addingTimeInterval(-100), q: "new1", a: "A3")   // after cutoff
        let new2 = try insert(ctx, at: base.addingTimeInterval(-50),  q: "new2", a: "A4")   // after cutoff

        let cutoff = FixedCutoff(date: base.addingTimeInterval(-175))

        // Reader A — the prompt's conversation window.
        let history = StoreConversationHistory(context: ctx, cutoffStore: cutoff)
        // Reader B — Coach's visible thread.
        let coach = CoachModel(context: ctx, consent: granted(),
                               makeProvider: { UnusedProvider() }, cutoffStore: cutoff)

        // Both show exactly the two post-cutoff answered turns, oldest-first — asserted TOGETHER.
        XCTAssertEqual(historyAnswers(history), ["A3", "A4"],
                       "history window sends only answered turns after the cutoff")
        XCTAssertEqual(coach.thread.map(\.answer), ["A3", "A4"],
                       "thread renders only answered turns after the cutoff")
        XCTAssertEqual(coach.thread.map(\.id), [new1.id, new2.id],
                       "and they are the same rows")

        // The agreement, stated as one claim: the thread's questions equal the history window's questions.
        let threadQuestions = coach.thread.map(\.userText)
        let historyQuestions = history.priorExchanges(limit: 10).compactMap { message -> String? in
            if case .text(.user, let content) = message.kind { return content }
            return nil
        }
        XCTAssertEqual(threadQuestions, historyQuestions,
                       "the two readers must not disagree about which turns exist")
    }

    // MARK: - 2. Clearing HIDES, it does not DELETE (LOCKED #4)

    func testCutoff_hidesButRowsStillExist_onDisk() throws {
        let ctx = try makeContext()
        let base = Date()
        try insert(ctx, at: base.addingTimeInterval(-300), q: "old", a: "A1")
        try insert(ctx, at: base.addingTimeInterval(-50),  q: "new", a: "A2")

        let cutoff = FixedCutoff(date: base.addingTimeInterval(-175))
        let coach = CoachModel(context: ctx, consent: granted(),
                               makeProvider: { UnusedProvider() }, cutoffStore: cutoff)

        XCTAssertEqual(coach.thread.map(\.answer), ["A2"], "the old turn is hidden from the thread")
        // But it is NOT gone — the rated corpus and the golden set's raw material survive.
        let all = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(all.count, 2, "clearing must NOT delete any AgentTurn row (LOCKED #4)")
        XCTAssertTrue(all.contains { $0.userText == "old" }, "the hidden row is still on disk")
    }

    // MARK: - 3. Idempotent / empty-store

    func testClear_twiceIsIdempotent_andEmptyStoreDoesNotCrash() throws {
        // Empty store: both readers return nothing, whatever the cutoff, no crash.
        let ctx = try makeContext()
        let cutoff = FixedCutoff(date: Date())
        let history = StoreConversationHistory(context: ctx, cutoffStore: cutoff)
        let coach = CoachModel(context: ctx, consent: granted(),
                               makeProvider: { UnusedProvider() }, cutoffStore: cutoff)
        XCTAssertTrue(historyAnswers(history).isEmpty)
        XCTAssertTrue(coach.thread.isEmpty)

        // setCutoff twice is idempotent — the second overwrites the first; the store stays readable and
        // a later read still resolves a cutoff (no accumulation, no corruption).
        let suite = UserDefaults(suiteName: "ConversationCutoffTests.\(UUID().uuidString)")!
        let store = UserDefaultsConversationCutoff(defaults: suite)
        XCTAssertNil(store.cutoff(), "never cleared → nil")
        store.setCutoff(Date(timeIntervalSinceReferenceDate: 1000))
        store.setCutoff(Date(timeIntervalSinceReferenceDate: 2000))
        XCTAssertEqual(store.cutoff()?.timeIntervalSinceReferenceDate, 2000,
                       "the second clear simply overwrites the first")
    }

    // MARK: - 4. No cutoff → everything answered is visible (regression: the default is unchanged)

    func testNoCutoff_showsEveryAnsweredTurn() throws {
        let ctx = try makeContext()
        let base = Date()
        try insert(ctx, at: base.addingTimeInterval(-300), q: "old", a: "A1")
        try insert(ctx, at: base.addingTimeInterval(-50),  q: "new", a: "A2")

        let none = FixedCutoff(date: nil)
        let history = StoreConversationHistory(context: ctx, cutoffStore: none)
        let coach = CoachModel(context: ctx, consent: granted(),
                               makeProvider: { UnusedProvider() }, cutoffStore: none)
        XCTAssertEqual(historyAnswers(history), ["A1", "A2"])
        XCTAssertEqual(coach.thread.map(\.answer), ["A1", "A2"])
    }
}
