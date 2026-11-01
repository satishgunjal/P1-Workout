// Same condition as `UITestSeed` itself (simulator-only guard, 2026-10-04): the type does not exist in a
// physical-device build, so these tests compile only where it does.
#if DEBUG && targetEnvironment(simulator)
import XCTest
import SwiftData
@testable import FitLog

/// UI-test isolation (2026-10-04) — every UI-test launch starts from an EMPTY store; seeds add to it.
///
/// The bug: the coach-15 copy test leaves an ACTIVE workout behind, and `-uitestSeedRoutines` only replaces routines,
/// so `RoutinesScreenshotTests.testStartFromRoutineMenu` inherited the workout and failed whenever it ran after
/// coach-15 on the same simulator. These tests drive the REAL launch handling (`UITestSeed.seedIfRequested`) against an
/// in-memory store holding an active workout and one row of every model.
///
/// CODE-LEVEL (plant-and-catch targets): the reset-then-seed test, the keep-store test, the every-model test, and the
/// no-flag test. The behavioural proof is the UI pair: coach-15 then the routines test must FAIL with the reset
/// removed and PASS with it in place.
@MainActor
final class UITestLaunchIsolationTests: XCTestCase {

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// One row of EVERY model, including an ACTIVE workout (the leaked state) and a leftover routine.
    private func seedOneOfEverything(_ container: ModelContainer) throws {
        let ctx = ModelContext(container)
        let session = WorkoutSession(dayKey: "2026-10-04", status: "active")
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working", loadMode: "external"))
        ctx.insert(ExerciseNote(sessionID: session.id, exerciseID: "bench_press",
                                variationKey: "bench_press|angle=flat|equipment=barbell", text: "left over"))
        ctx.insert(BodyweightEntry(weightKg: 80, loggedAt: Date()))
        let routine = Routine(name: "Leftover Day", sortOrder: 0)
        ctx.insert(routine)
        ctx.insert(RoutineExercise(routineID: routine.id, orderIndex: 0, exerciseID: "dip", variationKey: "dip"))
        ctx.insert(CustomExercise(name: "Leftover Machine", dimensionsJSON: "[]", loadType: "barbell", loadKind: "external"))
        ctx.insert(AgentTurn(userText: "q", responseText: "a", status: AgentTurnStatus.completed.rawValue,
                             modelId: "m", reasoningEffort: "low", promptVersion: "v"))
        ctx.insert(AgentMemory(text: "left over fact", provenance: .userStated))
        ctx.insert(ReadinessDay(dayKey: "2026-10-04", day: Date(timeIntervalSince1970: 1_791_100_000),
                                recordedAt: Date(timeIntervalSince1970: 1_791_130_000), ruleVersion: 1,
                                outcomeCode: "waiting", verdictCode: nil, learningNights: nil, detailJSON: "{}"))
        try ctx.save()
    }

    private func count<T: PersistentModel>(_ type: T.Type, _ container: ModelContainer) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }

    // MARK: - PLANT-AND-CATCH targets

    /// THE BUG, fixed: a UI-test launch with `-uitestSeedRoutines` leaves NO active workout (and nothing else left
    /// over) — only the seeded routines. PLANT: remove the central reset at the top of `seedIfRequested` → RED (the
    /// active workout and every leftover row survive).
    func testUITestLaunch_withRoutinesSeed_startsEmpty_thenHasOnlyTheSeed() throws {
        let container = try makeContainer()
        try seedOneOfEverything(container)
        XCTAssertEqual(try ModelContext(container).fetchCount(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "active" })), 1, "precondition: an active workout")

        UITestSeed.seedIfRequested(into: container, arguments: ["-uitestSeedRoutines"])

        XCTAssertEqual(try count(WorkoutSession.self, container), 0, "no workout survives — active or not")
        XCTAssertEqual(try count(WorkoutSet.self, container), 0)
        XCTAssertEqual(try count(ExerciseNote.self, container), 0)
        XCTAssertEqual(try count(BodyweightEntry.self, container), 0)
        XCTAssertEqual(try count(CustomExercise.self, container), 0)
        XCTAssertEqual(try count(AgentTurn.self, container), 0)
        XCTAssertEqual(try count(AgentMemory.self, container), 0)
        XCTAssertEqual(try count(ReadinessDay.self, container), 0)
        let routines = try ModelContext(container).fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortOrder)]))
        XCTAssertEqual(routines.map(\.name), ["Pull Day", "Push Day"], "only the seeded routines")
        XCTAssertEqual(try count(RoutineExercise.self, container), 6, "only the seeded entries (4 + 2)")
    }

    /// The opt-out: with `-uitestKeepStore` the existing data survives (the seed still applies on top). PLANT: ignore
    /// the flag (always reset) → RED.
    func testKeepStore_skipsTheReset_existingDataSurvives() throws {
        let container = try makeContainer()
        try seedOneOfEverything(container)

        UITestSeed.seedIfRequested(into: container, arguments: ["-uitestSeedRoutines", "-uitestKeepStore"])

        XCTAssertEqual(try ModelContext(container).fetchCount(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "active" })), 1, "the active workout survives")
        XCTAssertEqual(try count(WorkoutSet.self, container), 1)
        XCTAssertEqual(try count(ExerciseNote.self, container), 1)
        XCTAssertEqual(try count(BodyweightEntry.self, container), 1)
        XCTAssertEqual(try count(CustomExercise.self, container), 1)
        XCTAssertEqual(try count(AgentTurn.self, container), 1)
        XCTAssertEqual(try count(AgentMemory.self, container), 1)
        XCTAssertEqual(try count(ReadinessDay.self, container), 1)
    }

    /// COMPLETE by construction: the purge empties EVERY model in `fitLogModels` (a model added later is covered the
    /// day it joins the schema). PLANT: purge a hand-kept list that omits one model → RED on that model.
    func testPurge_emptiesEveryModelInTheSchema() throws {
        let container = try makeContainer()
        try seedOneOfEverything(container)
        // Precondition: every model has a row, so an empty table after the purge proves the purge reached it.
        let before = ModelContext(container)
        func seeded<T: PersistentModel>(_ t: T.Type) -> Int { (try? before.fetchCount(FetchDescriptor<T>())) ?? -1 }
        for model in fitLogModels {
            XCTAssertGreaterThan(seeded(model), 0, "\(model) has no row before the purge")
        }

        UITestSeed.purgeAllModels(in: container)

        let ctx = ModelContext(container)
        func remaining<T: PersistentModel>(_ t: T.Type) -> Int { (try? ctx.fetchCount(FetchDescriptor<T>())) ?? -1 }
        for model in fitLogModels {
            XCTAssertEqual(remaining(model), 0, "\(model) still has rows after the purge")
        }
    }

    /// A launch with NO `-uitest…` argument (a plain DEBUG run) is NEVER reset — that data is the developer's. PLANT:
    /// reset on every launch → RED.
    func testPlainLaunch_isNeverReset() throws {
        let container = try makeContainer()
        try seedOneOfEverything(container)

        UITestSeed.seedIfRequested(into: container, arguments: ["/path/to/FitLog", "-NSDocumentRevisionsDebugMode", "YES"])

        XCTAssertEqual(try count(WorkoutSession.self, container), 1, "nothing purged")
        XCTAssertEqual(try count(Routine.self, container), 1)
        XCTAssertEqual(try count(AgentMemory.self, container), 1)
        XCTAssertEqual(try count(ReadinessDay.self, container), 1)
    }

    /// Which launches count as UI-test launches.
    func testIsUITestLaunch() {
        XCTAssertTrue(UITestSeed.isUITestLaunch(["-uitestDark"]))
        XCTAssertTrue(UITestSeed.isUITestLaunch(["-uitestKeepStore"]))
        XCTAssertFalse(UITestSeed.isUITestLaunch([]))
        XCTAssertFalse(UITestSeed.isUITestLaunch(["/path/to/FitLog"]))
    }
}
#endif
