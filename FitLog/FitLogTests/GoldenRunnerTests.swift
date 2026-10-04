#if DEBUG
import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 11 — the golden RUNNER (#19). **No network (LOCKED #5):** every test drives a SCRIPTED
/// provider; the runner has no provider default, so a test could not reach the network even by omission.
/// These pin the three load-bearing behaviours: a run records answers + the memory fingerprint, golden
/// turns are DELETED (never reach Coach's thread), and a run is interruptible / gate-blocked as partial.
@MainActor
final class GoldenRunnerTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }
    private func tempStore() -> GoldenRunStore {
        GoldenRunStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("golden-\(UUID().uuidString)", isDirectory: true))
    }
    private func wait(_ seconds: Double = 10, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }
    private let twoCases = [
        GoldenCase(id: "c1", question: "q1", knownGood: "k1", source: "s"),
        GoldenCase(id: "c2", question: "q2", knownGood: "k2", source: "s"),
    ]
    /// A provider whose `send` must NEVER be reached — for the gate/interrupt paths.
    private struct NeverSendProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("provider.send must not be called on a blocked/interrupted run")
            throw LLMError.failure(AgentFailure(.unknown, detail: "unreachable"))
        }
    }

    // MARK: - 1. A run records answers + the memory fingerprint, and leaves NO turns

    func testRun_recordsAnswersAndMemory_andDeletesGoldenTurns() async throws {
        let ctx = try makeContext()
        ctx.insert(AgentMemory(text: "I train three days a week.", provenance: .userStated))
        try ctx.save()

        let runner = GoldenRunner(context: ctx,
                                  makeProvider: { ScriptedAgentProvider(.text("A canned answer.")) },
                                  cases: twoCases, store: tempStore(),
                                  consent: granted(), spendGate: UnlimitedAgentSpendGate())
        runner.start()
        await wait { runner.phase == .finished }

        let rec = try XCTUnwrap(runner.record)
        XCTAssertEqual(rec.results.map(\.caseId), ["c1", "c2"], "both cases ran, in order")
        XCTAssertEqual(rec.results.first?.promptVersion, CoachSystemPrompt.version, "stamps the shipped prompt")
        XCTAssertEqual(rec.memoryFacts, ["I train three days a week."], "memory fingerprint captured (item 4)")
        XCTAssertFalse(rec.partial)

        // The load-bearing guarantee: golden turns are deleted, so none reach the store or the thread.
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<AgentTurn>()).isEmpty, "no AgentTurn rows remain")
        let coach = CoachModel(context: ctx, consent: granted(),
                               makeProvider: { NeverSendProvider() })
        XCTAssertTrue(coach.thread.isEmpty, "golden runs never appear in Coach's thread")
    }

    // MARK: - 2. Interruptible: stop before the first case → partial, no provider send

    func testRun_stoppedBeforeFirstCase_isPartial_andNeverSends() async throws {
        let ctx = try makeContext()
        let runner = GoldenRunner(context: ctx, makeProvider: { NeverSendProvider() },
                                  cases: twoCases, store: tempStore(),
                                  consent: granted(), spendGate: UnlimitedAgentSpendGate())
        runner.start()
        runner.stop()                              // cancel before the task body reaches the first perform
        await wait { runner.phase == .finished }

        let rec = try XCTUnwrap(runner.record)
        XCTAssertTrue(rec.partial, "a stopped run is partial")
        XCTAssertTrue(rec.results.isEmpty, "nothing ran")
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<AgentTurn>()).isEmpty)
    }

    // MARK: - 3. Consent not granted → the gate stops the run partial, before any send

    func testRun_consentNotGranted_stopsPartial_beforeAnySend() async throws {
        let ctx = try makeContext()
        let runner = GoldenRunner(context: ctx, makeProvider: { NeverSendProvider() },
                                  cases: twoCases, store: tempStore(),
                                  consent: InMemoryAgentConsentStore(),     // fresh = NOT granted
                                  spendGate: UnlimitedAgentSpendGate())
        runner.start()
        await wait { runner.phase == .finished }

        let rec = try XCTUnwrap(runner.record)
        XCTAssertTrue(rec.partial)
        XCTAssertEqual(rec.stopReason, "consent not granted")
        XCTAssertTrue(rec.results.isEmpty)
    }
}
#endif
