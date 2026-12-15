import XCTest
import SwiftData
@testable import FitLog

/// P18 — Coach's screen follows the conversation cutoff (feature "coach-health-readiness", decision 36; coach.md
/// "Clear Conversation").
///
/// Through a `CoachModel` on an in-memory store with an injected in-memory cutoff store and three stored ANSWERED turns
/// created in the past; the middle exchange carries a pending Health data card and a re-read line, set through the
/// model's own setters. The model is built with `phase: .completed` (a settled turn's resting phase), so the empty-state
/// check means something. The screen's appear hook (`screenAppeared`) is what `CoachView` calls each time the cover
/// appears. No provider call is made.
@MainActor
final class CoachHealthCutoffReloadTests: XCTestCase {

    /// Never expected to be called: no turn runs here.
    @MainActor private final class SilentProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("no provider call is expected")
            return AsyncThrowingStream { $0.finish() }
        }
    }

    /// The cutoff in memory only, settable by the test.
    private final class MemoryCutoff: ConversationCutoffStore {
        var stored: Date?
        func cutoff() -> Date? { stored }
        func setCutoff(_ date: Date) { stored = date }
    }

    private let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let recheckLine = "Checking Apple Health again…"

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @discardableResult
    private func storeTurn(_ context: ModelContext, at date: Date, _ text: String) throws -> UUID {
        let turn = AgentTurn(createdAt: date, userText: "Question \(text)", responseText: "Answer \(text)",
                             status: .completed, modelId: "gpt-5.6-terra", reasoningEffort: "low",
                             promptVersion: "test")
        context.insert(turn)
        try context.save()
        return turn.id
    }

    /// Three answered turns in the past; a settled model whose middle exchange has a pending Health card and a re-read
    /// line.
    private func makeScene(cutoff: MemoryCutoff) throws -> (ModelContext, CoachModel, [UUID]) {
        let context = try makeContext()
        var ids: [UUID] = []
        for (offset, text) in [(-300.0, "one"), (-200.0, "two"), (-100.0, "three")] {
            ids.append(try storeTurn(context, at: base.addingTimeInterval(offset), text))
        }
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        let provider = SilentProvider()
        let model = CoachModel(context: context, consent: consent, makeProvider: { provider },
                               cutoffStore: cutoff, spendGate: UnlimitedAgentSpendGate(), phase: .completed)
        model.setHealthCard(.pending, forExchange: ids[1])
        model.updateExchange(ids[1]) { $0.healthRecheck = CoachModel.HealthRecheck(line: self.recheckLine) }
        return (context, model, ids)
    }

    // MARK: - P18

    /// P18: the cutoff did not change → the hook does nothing: the same exchanges in the same order, the card and the
    /// line exactly as they were.
    func testCutoffUnchanged_appearLeavesTheThreadAndItsCardsAsTheyAre() throws {
        let cutoff = MemoryCutoff()
        let (_, model, ids) = try makeScene(cutoff: cutoff)
        XCTAssertEqual(model.thread.map(\.id), ids, "the three turns load, oldest first")
        let before = model.thread

        model.screenAppeared()

        XCTAssertEqual(model.thread, before, "no reload: the thread is exactly as it was")
        XCTAssertEqual(model.thread.map(\.id), ids)
        XCTAssertEqual(model.healthCard(of: ids[1]), .pending, "the Health card is still pending")
        XCTAssertEqual(model.thread[1].healthRecheck?.line, recheckLine, "the re-read line is still there")
        XCTAssertEqual(model.phase, .completed, "the phase is untouched")
    }

    /// P18: a cutoff set before the model was built, and still the same at appear → nothing changes either.
    func testCutoffSetBeforeLoad_andUnchanged_appearLeavesTheThreadAsItIs() throws {
        let cutoff = MemoryCutoff()
        cutoff.stored = base.addingTimeInterval(-1_000)   // before every turn: hides none
        let (_, model, ids) = try makeScene(cutoff: cutoff)
        let before = model.thread

        model.screenAppeared()

        XCTAssertEqual(model.thread, before, "no reload when the stored cutoff equals the loaded one")
        XCTAssertEqual(model.healthCard(of: ids[1]), .pending)
        XCTAssertEqual(model.thread[1].healthRecheck?.line, recheckLine)
    }

    /// P18: the cutoff set to now (after every turn) → the hook empties the thread, and the empty state shows.
    func testCutoffSetToNow_appearEmptiesTheThread_andTheEmptyStateShows() throws {
        let cutoff = MemoryCutoff()
        let (_, model, _) = try makeScene(cutoff: cutoff)
        XCTAssertFalse(model.showsEmptyState, "a settled conversation: no empty state yet")

        cutoff.setCutoff(base)
        model.screenAppeared()

        XCTAssertTrue(model.thread.isEmpty, "no turn at or before the cutoff stays on screen")
        XCTAssertEqual(model.phase, .idle, "the screen is back at rest")
        XCTAssertTrue(model.showsEmptyState, "the empty state shows")
    }

    /// P18: the cutoff set to now, then a fourth answered turn stored after it → the hook shows that turn alone, with
    /// no card or line carried over.
    func testCutoffSetToNow_thenATurnAfterIt_appearShowsThatTurnAlone() throws {
        let cutoff = MemoryCutoff()
        let (context, model, _) = try makeScene(cutoff: cutoff)

        cutoff.setCutoff(base)
        let fourth = try storeTurn(context, at: base.addingTimeInterval(60), "four")
        model.screenAppeared()

        XCTAssertEqual(model.thread.map(\.id), [fourth], "only the turn after the cutoff")
        XCTAssertEqual(model.thread.first?.answer, "Answer four")
        XCTAssertNil(model.thread.first?.healthCard)
        XCTAssertNil(model.thread.first?.healthRecheck)
        XCTAssertFalse(model.showsEmptyState)
    }
}
