import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 7a — the ORDERING SWEEP.
///
/// Build 5 found `get_training_summary` silently nondeterministic: `perExerciseSessionCounts` sorted on
/// count alone over a Dictionary-derived array, and Swift randomises hash seeds PER PROCESS, so ties
/// came out in an arbitrary order that changed between runs (measured: 3 passes in 6 identical runs).
/// Nothing said it was the only one. This suite pins every ordering in the tool layer whose sort key can
/// tie, by CONSTRUCTING the tie and asserting the exact order.
///
/// **A single run cannot prove stability** — one process has one hash seed. These assertions are run in
/// several separate processes; see `docs/decisions.md` 2026-08-22.
///
/// **Why it matters beyond flakes:** the golden set (Build 11) compares answers side by side, and a tool
/// that reorders itself between runs produces differences that have nothing to do with what is measured.
@MainActor
final class AgentToolOrderingTests: XCTestCase {

    private var ctx: ModelContext!

    /// Two custom exercises deliberately sharing a NAME. Every custom shares
    /// `ExerciseCatalog.customSortOrder`, so they always tie on the first sort key; sharing a name makes
    /// them tie on the second too, leaving only the id to separate them. Nothing at the row level
    /// forbids the duplicate name — a restored backup can contain one — so this is a reachable state,
    /// not a contrivance.
    private let customA = "custom_aaaa1111"
    private let customB = "custom_bbbb2222"

    override func setUp() {
        super.setUp()
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try! ModelContainer(for: schema, configurations: [config]))
        let c = ctx!
        ExerciseCatalog.registerCustomProvider { [c] in
            (try? c.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
    }

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak into another suite
        ctx = nil
        super.tearDown()
    }

    private func registry(_ unit: String = "kg") -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { Date() },
                          displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    private func seedTwinCustomExercises() {
        for id in [customB, customA] {   // inserted in REVERSE id order, so insertion order cannot be the reason a test passes
            ctx.insert(CustomExercise(id: id, name: "Twin Machine", dimensionsJSON: "[]",
                                      loadType: "barbell", loadKind: "external"))
        }
    }

    @discardableResult
    private func session(_ id: UUID, minutesAgo: Int, note: String? = nil) -> WorkoutSession {
        let started = Date().addingTimeInterval(-Double(minutesAgo) * 60)
        let s = WorkoutSession(id: id, startedAt: started,
                               finishedAt: started.addingTimeInterval(1800),
                               dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                               lastInteractionAt: started, note: note, bodyweightKg: 80)
        ctx.insert(s)
        return s
    }

    private func set(_ sessionID: UUID, _ exerciseID: String, load: Double, reps: Int,
                     order: Int, loggedAt: Date) {
        ctx.insert(WorkoutSet(sessionID: sessionID, exerciseID: exerciseID,
                              variationKey: "\(exerciseID)|k", externalLoadKg: load, reps: reps,
                              orderIndex: order, setKind: "working", loggedAt: loggedAt))
    }

    // MARK: - 1. list_exercises — two customs tie on BOTH sortOrder and name

    func testListExercises_twinCustomExercises_orderedById() async throws {
        seedTwinCustomExercises()
        let sid = UUID()
        session(sid, minutesAgo: 30)
        set(sid, customB, load: 50, reps: 5, order: 0, loggedAt: Date())
        set(sid, customA, load: 50, reps: 5, order: 1, loggedAt: Date())
        try ctx.save()

        let out = decode(try await registry().execute(name: "list_exercises", argumentsJSON: "{}"))
        let ids = (out["exercises"] as? [[String: Any]])?.compactMap { $0["exerciseId"] as? String }

        XCTAssertEqual(ids, [customA, customB],
                       "every custom shares customSortOrder and these share a name, so only the id "
                       + "separates them — without that tie-break the order is a per-process coin flip")
    }

    // MARK: - 2. get_training_summary — equal session counts AND equal names

    func testTrainingSummary_equalCountsAndNames_orderedById() async throws {
        seedTwinCustomExercises()
        let one = UUID(), two = UUID()
        session(one, minutesAgo: 60)
        session(two, minutesAgo: 30)
        set(one, customA, load: 50, reps: 5, order: 0, loggedAt: Date())
        set(two, customB, load: 50, reps: 5, order: 0, loggedAt: Date())
        try ctx.save()

        let out = decode(try await registry().execute(
            name: "get_training_summary", argumentsJSON: #"{"range":"last_90_days"}"#))
        let counts = out["perExerciseSessionCounts"] as? [[String: Any]]
        let ids = counts?.compactMap { $0["exerciseId"] as? String }

        XCTAssertEqual(ids, [customA, customB],
                       "one session each and the same name — the Build 5 name tie-break cannot "
                       + "separate these; the id must")
    }

    // MARK: - 3. get_noted_sessions — two sessions sharing startedAt to the instant

    /// This one changes WHICH sessions the model sees, not merely their order: the list is capped at 20,
    /// so an unstable tie at the boundary silently swaps a session in or out.
    func testNotedSessions_identicalStartedAt_orderedById() async throws {
        let started = Date().addingTimeInterval(-3600)
        let low = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let high = UUID(uuidString: "99999999-9999-9999-9999-999999999999")!
        for id in [high, low] {   // reverse order in, so insertion order cannot explain a pass
            let s = WorkoutSession(id: id, startedAt: started,
                                   finishedAt: started.addingTimeInterval(1800),
                                   dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                   lastInteractionAt: started, note: "A note.", bodyweightKg: 80)
            ctx.insert(s)
            set(id, "bench_press", load: 60, reps: 5, order: 0, loggedAt: started)
        }
        try ctx.save()

        let out = decode(try await registry().execute(
            name: "get_noted_sessions", argumentsJSON: #"{"range":"last_90_days"}"#))
        let ids = (out["sessions"] as? [[String: Any]])?.compactMap { $0["sessionId"] as? String }

        XCTAssertEqual(ids, [low.uuidString, high.uuidString],
                       "same startedAt → the id decides, and the source fetch has no sort descriptor")
    }

    // MARK: - 4. bestSetsPerVariation — two exercises sharing a display name

    /// One entry per variation, ordered by label, then variationKey: the twin customs have no dimensions, so both
    /// labels are "Twin Machine" and the variationKey (`custom_aaaa1111|k` before `custom_bbbb2222|k`) decides.
    func testBestSetsPerExercise_sameName_orderedById() async throws {
        seedTwinCustomExercises()
        let sid = UUID()
        session(sid, minutesAgo: 30, note: "A note.")
        let t = Date().addingTimeInterval(-1800)
        set(sid, customB, load: 50, reps: 5, order: 0, loggedAt: t)
        set(sid, customA, load: 50, reps: 5, order: 1, loggedAt: t)
        try ctx.save()

        let out = decode(try await registry().execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(sid.uuidString)\"}"))
        let entries = out["bestSetsPerVariation"] as? [[String: Any]]
        let ids = entries?.compactMap { $0["exerciseId"] as? String }
        XCTAssertEqual(entries?.compactMap { $0["label"] as? String }, ["Twin Machine", "Twin Machine"],
                       "the two entries share a label")
        XCTAssertEqual(entries?.compactMap { $0["variationKey"] as? String }, ["\(customA)|k", "\(customB)|k"],
                       "same label → the variationKey decides")
        XCTAssertEqual(ids, [customA, customB], "same name → the variationKey (and so the id) decides")
    }

    // MARK: - 5. bestSet — two sets identical in load, reps AND loggedAt

    /// A quick double: same load, same reps, logged in the same second. Both have the same e1RM, so the
    /// existing loggedAt tie-break cannot separate them either.
    func testBestSet_identicalSets_picksTheSameOneEveryRun() async throws {
        let sid = UUID()
        session(sid, minutesAgo: 30, note: "A note.")
        let t = Date().addingTimeInterval(-1800)
        for order in 0..<4 {
            set(sid, "bench_press", load: 60, reps: 8, order: order, loggedAt: t)
        }
        try ctx.save()

        // The chosen set is not directly identifiable in the payload, but its NOTATION is — and the
        // point is that repeated calls, and repeated processes, agree.
        let first = decode(try await registry().execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(sid.uuidString)\"}"))
        let second = decode(try await registry().execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(sid.uuidString)\"}"))
        let a = (first["bestSetsPerVariation"] as? [[String: Any]])?.first?["bestSet"] as? String
        let b = (second["bestSetsPerVariation"] as? [[String: Any]])?.first?["bestSet"] as? String

        XCTAssertEqual(a, "60 kg × 8")
        XCTAssertEqual(a, b, "four identical sets — the comparator must be total, not luck")
    }

    // MARK: - 6. exerciseNotes — the fetch has no sort descriptor at all

    func testExerciseNotes_orderedByNameThenId() async throws {
        let sid = UUID()
        session(sid, minutesAgo: 30, note: "Session note.")
        set(sid, "bench_press", load: 60, reps: 5, order: 0, loggedAt: Date())
        // Inserted deliberately OUT of the expected order.
        for (exercise, text) in [("squat", "Squat note."), ("bench_press", "Bench note."),
                                 ("deadlift", "Deadlift note.")] {
            ctx.insert(ExerciseNote(sessionID: sid, exerciseID: exercise,
                                    variationKey: "\(exercise)|k", text: text))
        }
        try ctx.save()

        let out = decode(try await registry().execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(sid.uuidString)\"}"))
        let names = (out["exerciseNotes"] as? [[String: Any]])?.compactMap { $0["name"] as? String }

        XCTAssertEqual(names, ["Bench Press", "Deadlift", "Squat"],
                       "alphabetical by display name — this fetch has NO sort descriptor, so without an "
                       + "explicit sort the order is whatever SwiftData happens to return")
    }

    // MARK: - 7. list_exercise_library — two customs tie on name (Build 7b)

    /// Two custom exercises sharing a NAME, with ZERO logged sets. `customExercises` sorts by name, and
    /// every custom shares `customSortOrder`, so name alone leaves them in whatever order the fetch
    /// returns — a per-process coin flip. The library tool's (name, id) tie-break must decide it. This
    /// also pins that a never-logged custom is VISIBLE (setsLogged 0), the absence-problem case.
    func testExerciseLibrary_twinCustomExercises_orderedById() async throws {
        seedTwinCustomExercises()   // no sets logged against either
        try ctx.save()

        let out = decode(try await registry().execute(name: "list_exercise_library", argumentsJSON: "{}"))
        let rows = out["exercises"] as? [[String: Any]] ?? []
        let customIDs = rows.filter { $0["isCustom"] as? Bool == true }.compactMap { $0["exerciseId"] as? String }

        XCTAssertEqual(customIDs, [customA, customB],
                       "same name and shared customSortOrder — only the id separates them; without that "
                       + "tie-break the order is a per-process coin flip")
        XCTAssertTrue(rows.contains { $0["exerciseId"] as? String == customA && $0["setsLogged"] as? Int == 0 },
                      "a never-logged custom exercise must be visible with setsLogged 0")
    }
}
