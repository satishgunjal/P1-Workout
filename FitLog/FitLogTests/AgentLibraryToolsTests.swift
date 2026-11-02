import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 7b — the two READ-ONLY library tools: `list_routines` and `list_exercise_library`.
///
/// Functional coverage (byte-exact output is pinned separately by `AgentToolGoldenTests`):
/// - a routine returns its entries in `orderIndex` order with CANONICAL labels;
/// - an empty routine (zero entries — valid per routines.md) returns cleanly;
/// - zero routines returns `empty`, not an error;
/// - the library lets the agent tell apart the four states the absence problem conflated —
///   never-created vs created-never-logged vs archived vs built-in-never-used.
///
/// No live API (LOCKED #5): every tool runs over an in-memory store.
@MainActor
final class AgentLibraryToolsTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUp() {
        super.setUp()
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try! ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }

    override func tearDown() {
        ctx = nil
        repo = nil
        super.tearDown()
    }

    private func registry() -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { Date() }, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    /// A finished session carrying one set for `exerciseID`, so `referenceCount` sees it.
    private func logSet(_ exerciseID: String) {
        let sid = UUID()
        let started = Date().addingTimeInterval(-3600)
        ctx.insert(WorkoutSession(id: sid, startedAt: started, finishedAt: started.addingTimeInterval(1800),
                                  dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                  lastInteractionAt: started, bodyweightKg: 80))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: exerciseID, variationKey: "\(exerciseID)|k",
                              externalLoadKg: 50, reps: 5, orderIndex: 0, setKind: "working", loggedAt: started))
    }

    // MARK: - list_routines

    func testRoutine_entriesInOrderIndexOrder_withCanonicalLabels() async throws {
        let routine = try repo.createRoutine(name: "Push Day")
        // Added deliberately out of the display order we expect back (dip second by index).
        try repo.addEntry(to: routine, exerciseID: "bench_press",
                          variationKey: "bench_press|angle=flat|equipment=barbell")
        try repo.addEntry(to: routine, exerciseID: "dip", variationKey: "dip")

        let out = decode(try await registry().execute(name: "list_routines", argumentsJSON: "{}"))
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["routineCount"] as? Int, 1)

        let routines = out["routines"] as? [[String: Any]]
        let first = routines?.first
        XCTAssertEqual(first?["name"] as? String, "Push Day")
        XCTAssertEqual(first?["entryCount"] as? Int, 2)

        let entries = first?["entries"] as? [[String: Any]]
        // orderIndex order, and the labels are the canonical VariationFormatting.entryLabel strings.
        XCTAssertEqual(entries?.map { $0["label"] as? String },
                       ["Bench Press · Flat · Barbell", "Dip"])
        XCTAssertEqual(entries?.map { $0["exerciseId"] as? String }, ["bench_press", "dip"])
        // No performance figure of any kind leaks in (LOCKED #6).
        XCTAssertNil(first?["volume"], "a routine is a template — it must carry no performance figure")
        XCTAssertNil(first?["volumeKg"])
    }

    func testRoutine_empty_returnsCleanEmptyEntryList() async throws {
        try repo.createRoutine(name: "Blank")   // zero entries is valid (routines.md LOCKED #5)

        let out = decode(try await registry().execute(name: "list_routines", argumentsJSON: "{}"))
        XCTAssertEqual(out["status"] as? String, "data")
        let first = (out["routines"] as? [[String: Any]])?.first
        XCTAssertEqual(first?["entryCount"] as? Int, 0)
        XCTAssertEqual((first?["entries"] as? [[String: Any]])?.count, 0)
    }

    /// v14: a routine's weekdays come back as FULL day names in week order — "Monday, Thursday" — never mask bits;
    /// a routine with none has no `weekdays` key at all (so a routine's output is unchanged until days are named).
    func testRoutine_weekdays_asFullDayNames_absentWhenNone() async throws {
        let push = try repo.createRoutine(name: "Push Day")
        try WriteCommandExecutor(context: ctx).setRoutineWeekdays(push, to: [5, 2], origin: .userUI)
        try repo.createRoutine(name: "Blank")

        let out = decode(try await registry().execute(name: "list_routines", argumentsJSON: "{}"))
        let routines = out["routines"] as? [[String: Any]] ?? []
        XCTAssertEqual(routines.map { $0["name"] as? String }, ["Push Day", "Blank"])
        XCTAssertEqual(routines.first?["weekdays"] as? String, "Monday, Thursday", "full day names, never mask bits")
        XCTAssertNil(routines.first?["weekdayMask"], "the stored mask is never returned")
        XCTAssertNil(routines.last?["weekdays"], "a routine with no weekdays carries no weekdays key")
    }

    func testRoutine_none_returnsEmptyNotError() async throws {
        let out = decode(try await registry().execute(name: "list_routines", argumentsJSON: "{}"))
        XCTAssertEqual(out["status"] as? String, "empty", "zero routines is the normal new-user state")
        XCTAssertNil(out["routines"])
    }

    // MARK: - list_exercise_library — the four states

    func testLibrary_customNoSets_isDistinguishableFromNonexistent() async throws {
        let ex = try repo.createCustomExercise(name: "Barbell Row", dimensions: [],
                                               loadType: "barbell", loadKind: "external")

        let out = decode(try await registry().execute(name: "list_exercise_library", argumentsJSON: "{}"))
        let rows = out["exercises"] as? [[String: Any]] ?? []
        let ids = rows.compactMap { $0["exerciseId"] as? String }

        // EXISTS, never logged: present with setsLogged 0.
        XCTAssertTrue(ids.contains(ex.id), "a created-but-never-logged custom exercise must be visible")
        let row = rows.first { $0["exerciseId"] as? String == ex.id }
        XCTAssertEqual(row?["setsLogged"] as? Int, 0)
        XCTAssertEqual(row?["isCustom"] as? Bool, true)
        XCTAssertEqual(row?["isArchived"] as? Bool, false)
        XCTAssertEqual(row?["loadKind"] as? String, "external")

        // DOES NOT EXIST: absent entirely — the fact the description promises.
        XCTAssertFalse(ids.contains("custom_does_not_exist"))
    }

    func testLibrary_archivedIsDistinguishableFromActive() async throws {
        let active = try repo.createCustomExercise(name: "Leg Press", dimensions: [],
                                                   loadType: "barbell", loadKind: "stack")
        let toArchive = try repo.createCustomExercise(name: "Old Machine", dimensions: [],
                                                      loadType: "barbell", loadKind: "stack")
        try repo.archiveCustomExercise(toArchive)

        let out = decode(try await registry().execute(name: "list_exercise_library", argumentsJSON: "{}"))
        let rows = out["exercises"] as? [[String: Any]] ?? []

        XCTAssertEqual(rows.first { $0["exerciseId"] as? String == active.id }?["isArchived"] as? Bool, false)
        XCTAssertEqual(rows.first { $0["exerciseId"] as? String == toArchive.id }?["isArchived"] as? Bool, true,
                       "an archived custom exercise is hidden from the picker but must still be visible here")
    }

    func testLibrary_builtInNeverUsed_isPresentWithZeroSets() async throws {
        // Empty store: every built-in exercise is present, all with setsLogged 0.
        let out = decode(try await registry().execute(name: "list_exercise_library", argumentsJSON: "{}"))
        let rows = out["exercises"] as? [[String: Any]] ?? []
        let bench = rows.first { $0["exerciseId"] as? String == "bench_press" }
        XCTAssertNotNil(bench, "a built-in exercise never used must still be listed")
        XCTAssertEqual(bench?["isCustom"] as? Bool, false)
        XCTAssertEqual(bench?["setsLogged"] as? Int, 0)
        // The library is never empty — the built-in six always exist.
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertGreaterThanOrEqual(rows.count, 6)
    }

    func testLibrary_setsLoggedCountsReferences() async throws {
        logSet("bench_press")
        logSet("bench_press")
        try ctx.save()

        let out = decode(try await registry().execute(name: "list_exercise_library", argumentsJSON: "{}"))
        let rows = out["exercises"] as? [[String: Any]] ?? []
        XCTAssertEqual(rows.first { $0["exerciseId"] as? String == "bench_press" }?["setsLogged"] as? Int, 2)
        XCTAssertEqual(rows.first { $0["exerciseId"] as? String == "squat" }?["setsLogged"] as? Int, 0)
    }

    func testLibrary_builtInComeBeforeCustom() async throws {
        try repo.createCustomExercise(name: "Aardvark Lift", dimensions: [],
                                      loadType: "barbell", loadKind: "external")
        try ctx.save()

        let out = decode(try await registry().execute(name: "list_exercise_library", argumentsJSON: "{}"))
        let rows = out["exercises"] as? [[String: Any]] ?? []
        let firstCustomIndex = rows.firstIndex { $0["isCustom"] as? Bool == true }
        let lastBundledIndex = rows.lastIndex { $0["isCustom"] as? Bool == false }
        // A custom named "Aardvark" would sort first alphabetically, but built-in exercises still lead —
        // ordering is (built-in by sortOrder) THEN (custom by name, id), not one flat alphabetical list.
        XCTAssertNotNil(firstCustomIndex)
        XCTAssertNotNil(lastBundledIndex)
        XCTAssertTrue(lastBundledIndex! < firstCustomIndex!, "built-in exercises lead custom ones")
    }
}
