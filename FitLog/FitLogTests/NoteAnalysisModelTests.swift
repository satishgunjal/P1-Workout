import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.1 Build G — the note-analysis card's state machine. NO live network (LOCKED #5): every run
/// goes through a scripted stub provider over an in-memory store. Drives all seven card states and
/// proves consent-declined makes zero provider calls.
@MainActor
final class NoteAnalysisModelTests: XCTestCase {

    // MARK: - Stubs

    /// A scripted provider that also counts sends. `gate` (optional) lets a test hold the stream open
    /// so the `running` state is observable, then release it.
    private actor StubProvider: LLMProvider {
        enum Script {
            case text([String])                 // deltas, then usage+completed → completed
            case degradedPartial(String)        // partial + over-budget usage → degraded
            case failPermanent(String)          // throw → failed
            case cancelStream(String)           // partial then a .cancelled fault → cancelled
            case gated(String, AsyncStream<Void>) // stream a delta, await the gate, then complete
        }
        private let script: Script
        private(set) var sendCount = 0
        init(_ script: Script) { self.script = script }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            sendCount += 1
            switch script {
            case .failPermanent(let m):
                throw LLMError.permanent(m)
            case .text(let deltas):
                return AsyncThrowingStream { c in
                    for d in deltas { c.yield(.textDelta(d)) }
                    c.yield(.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0))
                    c.yield(.completed); c.finish()
                }
            case .degradedPartial(let s):
                return AsyncThrowingStream { c in
                    c.yield(.textDelta(s))
                    c.yield(.usage(inputTokens: 120_000, outputTokens: 0, reasoningTokens: 0))
                    c.yield(.completed); c.finish()
                }
            case .cancelStream(let s):
                return AsyncThrowingStream { c in
                    c.yield(.textDelta(s))
                    c.finish(throwing: LLMError.cancelled)
                }
            case .gated(let s, let gate):
                return AsyncThrowingStream { c in
                    let task = Task {
                        c.yield(.textDelta(s))
                        for await _ in gate { break }   // wait until released
                        c.yield(.usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0))
                        c.yield(.completed); c.finish()
                    }
                    c.onTermination = { _ in task.cancel() }
                }
            }
        }
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore()
        c.setDecision(granted: true, scope: .workout)
        return c
    }

    /// Seed one finished session with a bench set so the picker has an option (Build J: the card needs a
    /// logged exercise). Returns the exerciseID.
    @discardableResult
    private func seedBench(_ ctx: ModelContext) -> String {
        let started = Date().addingTimeInterval(-3 * 86_400)
        let s = WorkoutSession(startedAt: started, finishedAt: started.addingTimeInterval(3_000),
                               dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                               lastInteractionAt: started, bodyweightKg: 80)
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 8, orderIndex: 0))
        try? ctx.save()
        return "bench_press"
    }

    /// Build J: the card needs a picked exercise (no default). By default this seeds bench and selects
    /// it so the state-machine tests can run; pass `select: false` to exercise the disabled-run path.
    private func model(_ ctx: ModelContext, consent: AgentConsentStore, provider: LLMProvider,
                       select: Bool = true) -> NoteAnalysisModel {
        let exID = seedBench(ctx)
        let m = NoteAnalysisModel(context: ctx, consent: consent, makeProvider: { provider })
        if select { m.selectedExerciseID = exID }
        return m
    }

    /// Poll the main run loop until `condition` holds or a timeout elapses (no fixed sleeps).
    private func waitUntil(_ condition: @escaping () -> Bool, timeout: TimeInterval = 5) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { XCTFail("condition not met within \(timeout)s"); return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    // MARK: - 1. Idle: no turn yet → run button (idle)

    func testIdle_noTurnYet() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.text(["hi"])))
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.text, "")
    }

    // MARK: - 2. Consent prompt on first tap when not granted (and zero provider calls until allowed)

    func testFirstTap_notGranted_showsConsentPrompt_noProviderCall() async throws {
        let ctx = try makeContext()
        let provider = StubProvider(.text(["hi"]))
        let m = model(ctx, consent: InMemoryAgentConsentStore(), provider: provider)   // NOT granted
        m.runTapped()
        XCTAssertEqual(m.phase, .consentPrompt)
        let count = await provider.sendCount
        XCTAssertEqual(count, 0, "asking for consent must not call the provider")
    }

    // MARK: - 3. Consent declined → declined state, ZERO provider calls, no AgentTurn

    func testConsentDeclined_zeroProviderCalls_noTurn() async throws {
        let ctx = try makeContext()
        let provider = StubProvider(.text(["hi"]))
        let m = model(ctx, consent: InMemoryAgentConsentStore(), provider: provider)
        m.runTapped()
        m.declineConsent()
        XCTAssertEqual(m.phase, .consentDeclined)
        let count = await provider.sendCount
        XCTAssertEqual(count, 0, "declining makes no provider call")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0, "no turn written")
    }

    // MARK: - 4. Completed (with streaming — text arrives before completion)

    func testCompleted_streamsThenCompletes() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.text(["Squat ", "up ", "8%."])))
        m.runTapped()
        try await waitUntil { m.phase == .completed }
        XCTAssertEqual(m.text, "Squat up 8%.")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "a turn was written to the log")
    }

    // MARK: - 5. Running: state is observable while the stream is open, cancel returns to a resting state

    func testRunning_thenCompletesWhenReleased() async throws {
        let ctx = try makeContext()
        let (gate, gateCont) = AsyncStream<Void>.makeStream()
        let m = model(ctx, consent: granted(), provider: StubProvider(.gated("thinking… ", gate)))
        m.runTapped()
        try await waitUntil { m.phase == .running }
        XCTAssertEqual(m.phase, .running)
        try await waitUntil { m.text == "thinking… " }   // streamed delta is visible mid-run
        gateCont.yield(()); gateCont.finish()             // release the stream
        try await waitUntil { m.phase == .completed }
    }

    // MARK: - 6. Degraded: partial text + a plain reason

    func testDegraded_partialTextAndReason() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.degradedPartial("partial answer")))
        m.runTapped()
        try await waitUntil { m.phase == .degraded }
        XCTAssertEqual(m.text, "partial answer", "partial text preserved")
        XCTAssertNotNil(m.reason, "a one-line reason is shown")
    }

    // MARK: - 7. Failed: plain error message

    func testFailed_plainError() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.failPermanent("bad request")))
        m.runTapped()
        try await waitUntil { m.phase == .failed }
        XCTAssertEqual(m.reason, "bad request")
        XCTAssertEqual(m.text, "")
    }

    // MARK: - 8. Cancelled: partial text preserved

    func testCancelled_partialTextPreserved() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.cancelStream("partial ")))
        m.runTapped()
        try await waitUntil { m.phase == .cancelled }
        XCTAssertEqual(m.text, "partial ", "partial text preserved on cancellation")
    }

    // MARK: - 9. Reads the last AgentTurn on creation (turn log is the store)

    func testReadsLastTurn_completed() async throws {
        let ctx = try makeContext()
        ctx.insert(AgentTurn(userText: "q", responseText: "old answer", status: .completed,
                             modelId: "m", reasoningEffort: "low", promptVersion: "v1"))
        try ctx.save()
        let m = model(ctx, consent: granted(), provider: StubProvider(.text(["x"])))
        XCTAssertEqual(m.phase, .completed, "a prior completed turn shows, not the run button")
        XCTAssertEqual(m.text, "old answer")
    }

    // MARK: - 10. New turns stamp promptVersion v2 (Build J), and the question is scoped to the exercise

    func testCompleted_stampsPromptVersionV2_andQuestionNamesExercise() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.text(["done"])))
        m.runTapped()
        try await waitUntil { m.phase == .completed }
        let turn = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentTurn>()).first)
        XCTAssertEqual(turn.promptVersion, "v2")
        XCTAssertTrue(turn.userText.contains("Bench Press"), "the chosen exercise reaches the question")
    }

    // MARK: - 11. Build J: run disabled until an exercise is picked (no default)

    func testRunDisabled_untilExercisePicked() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.text(["x"])), select: false)
        XCTAssertFalse(m.canRun, "no default selection → run disabled")
        m.runTapped()
        XCTAssertEqual(m.phase, .idle, "tapping run with no selection does nothing")

        m.selectedExerciseID = "bench_press"
        XCTAssertTrue(m.canRun, "picking an exercise enables run")
    }

    // MARK: - 12. Build J: the picker lists the exercises the user has logged

    func testExercisesLoaded_fromFinishedSessions() async throws {
        let ctx = try makeContext()
        let m = model(ctx, consent: granted(), provider: StubProvider(.text(["x"])), select: false)
        XCTAssertTrue(m.exercises.contains { $0.id == "bench_press" && $0.name == "Bench Press" })
        XCTAssertNil(m.selectedExerciseID, "no default selection")
    }

    // MARK: - 13. Build J: the v2 question carries the brevity rules and keeps notes-as-data

    func testV2Question_hasBrevityRules_andNotesAreData() {
        let q = NoteAnalysisModel.question(forExercise: "Squat")
        XCTAssertTrue(q.contains("Squat"))
        XCTAssertTrue(q.lowercased().contains("at most three"), "brevity: at most three findings")
        XCTAssertTrue(q.contains("⟦USER_NOTE⟧"), "notes remain data, not instruction")
        XCTAssertTrue(q.lowercased().contains("no preamble"))
    }
}
