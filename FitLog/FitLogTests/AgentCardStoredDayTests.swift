import XCTest
import SwiftData
@testable import FitLog

/// The copy's status note names the source workout's STORED DAY (feature "workout-stored-day", P14): after a confirmed
/// `start_session` with a source, `CoachModel.copySourceDateLabel` is the app's stored-day line of that workout
/// (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`), never the date line of its `startedAt`.
///
/// NO live network (LOCKED #5) — a scripted provider throughout.
@MainActor
final class AgentCardStoredDayTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }
    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    /// A FINISHED source stored "2026-09-19" whose `startedAt` is on another day (September 2025): the copy's status
    /// note names the stored day. PLANT: build `copySourceDateLabel` from `startedAt` → RED.
    func testCopyStatusNote_namesTheSourcesStoredDay() async throws {
        let ctx = try makeContext()
        let started = Date(timeIntervalSince1970: 1_757_600_000)
        let source = WorkoutSession(startedAt: started, finishedAt: started.addingTimeInterval(3600),
                                    dayKey: "2026-09-19", status: "finished")
        ctx.insert(source)
        let flat = "bench_press|angle=flat|equipment=barbell"
        ctx.insert(WorkoutSet(sessionID: source.id, exerciseID: "bench_press", variationKey: flat,
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working",
                              loadMode: "external"))
        try ctx.save()

        let start = WriteProposal(command: .startSession,
                                  payload: .startSession(StartSessionArgs(sourceSessionID: source.id.uuidString)),
                                  summary: "Start workout")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { ScriptedAgentProvider(.text("ok")) },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start],
                           audioDirectoryOverride: sandbox.audio)
        m.confirmWrite(try XCTUnwrap(m.thread.last).id, start.id)
        await wait { m.phase == .completed }

        XCTAssertFalse(m.copyLedger.isEmpty, "sanity: the start-with-source confirm built the copy")
        XCTAssertEqual(m.copySourceDateLabel, SessionFormatting.dateLabel(for: WorkoutDay(source)),
                       "the status note names the source's stored-day line")
        XCTAssertNotEqual(m.copySourceDateLabel, SessionFormatting.dateLabel(source.startedAt),
                          "never the date line of the source's startedAt")
    }
}
