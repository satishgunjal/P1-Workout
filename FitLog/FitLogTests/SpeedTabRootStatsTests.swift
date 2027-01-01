import Observation
import SwiftData
import XCTest
@testable import FitLog

/// P17 — STATS FOLLOWS A CHANGED WORKOUT, AND NOTHING ELSE RUNS IT: the observable value the Stats root reads
/// (`TabRootStatsChanges`). Real saves in an in-memory store of the app's schema; SwiftData posts them to the device's own
/// NotificationCenter, so the type is made with that one. Every figure is invented.
@MainActor
final class SpeedTabRootStatsTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A finished workout, saved.
    private func savedWorkout(in context: ModelContext) throws -> WorkoutSession {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let session = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600),
                                     dayKey: DateFormatter.localDayKey(from: start), status: "finished")
        context.insert(session)
        try save(context)
        return session
    }

    /// Saves, and returns only once every block the save put on the main queue has run.
    private func save(_ context: ModelContext) throws {
        try context.save()
        let delivered = expectation(description: "the main queue ran what the save put on it")
        OperationQueue.main.addOperation { delivered.fulfill() }
        wait(for: [delivered], timeout: 5)
    }

    /// P17 — while Stats is hidden a saved set is only noted; the appearing tells the observers, once. PLANT: a hidden Stats
    /// run for every save, a change that is forgotten, or one told again at every appearing → RED.
    func testHidden_savedSet_isToldOnceAtTheNextAppearing() throws {
        let context = try makeContext()
        let session = try savedWorkout(in: context)
        let changes = TabRootStatsChanges()
        changes.appeared()
        changes.disappeared()
        let before = changes.revision

        nonisolated(unsafe) var told = false
        withObservationTracking { _ = changes.revision } onChange: { told = true }

        context.insert(WorkoutSet(sessionID: session.id, exerciseID: "squat", variationKey: "squat|bar_position=low_bar",
                                  externalLoadKg: 60, reps: 5, orderIndex: 1))
        try save(context)
        XCTAssertEqual(changes.revision, before, "nothing while Stats is hidden")
        XCTAssertFalse(told, "nobody is told while Stats is hidden")

        changes.appeared()
        XCTAssertEqual(changes.revision, before + 1, "told at the appearing")
        XCTAssertTrue(told, "the observer was told")

        changes.appeared()
        XCTAssertEqual(changes.revision, before + 1, "a second appearing changes nothing")
        changes.disappeared()
        changes.appeared()
        XCTAssertEqual(changes.revision, before + 1, "nor does one after Stats was left, with no change meanwhile")
    }

    /// P17 — a workout deleted while Stats is on screen (Coach over it) is told at once. PLANT: a change only noted, or a
    /// delete that is not read from the notification → RED.
    func testOnScreen_deletedWorkout_isToldAtOnce() throws {
        let context = try makeContext()
        let session = try savedWorkout(in: context)
        let changes = TabRootStatsChanges()
        changes.appeared()
        let before = changes.revision

        nonisolated(unsafe) var told = false
        withObservationTracking { _ = changes.revision } onChange: { told = true }

        context.delete(session)
        try save(context)
        XCTAssertEqual(changes.revision, before + 1, "one save, told once")
        XCTAssertTrue(told, "the observer was told")
    }

    /// P17 — an appearing with no change, and a saved Coach turn, on screen and hidden, are told to nobody. PLANT: a value
    /// raised at every appearing, or for every save whatever it holds → RED.
    func testAppearingWithNoChange_andASavedCoachTurn_tellNobody() throws {
        let context = try makeContext()
        let changes = TabRootStatsChanges()
        let before = changes.revision

        nonisolated(unsafe) var told = false
        withObservationTracking { _ = changes.revision } onChange: { told = true }

        changes.appeared()
        XCTAssertEqual(changes.revision, before, "the first appearing")

        context.insert(coachTurn("How was my week?"))
        try save(context)
        XCTAssertEqual(changes.revision, before, "a Coach turn saved while Stats is on screen")

        changes.disappeared()
        context.insert(coachTurn("And the week before?"))
        try save(context)
        changes.appeared()
        XCTAssertEqual(changes.revision, before, "a Coach turn saved while Stats was hidden")
        XCTAssertFalse(told, "no observer was told")
    }

    private func coachTurn(_ question: String) -> AgentTurn {
        AgentTurn(userText: question, responseText: "An invented answer.", status: AgentTurnStatus.completed,
                  modelId: "test-model", reasoningEffort: "low", promptVersion: "test")
    }
}
