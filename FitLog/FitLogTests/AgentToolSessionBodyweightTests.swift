import XCTest
import SwiftData
@testable import FitLog

/// P28 — A WORKOUT'S BODY WEIGHT IS SHOWN, NEVER INVENTED (feature "coach-figures-from-the-app", slice 7, decision 30).
/// The session summary of `get_session_detail` and `get_noted_sessions` carries the body weight the workout stored when
/// it started, in the display unit, under `bodyweightKg` / `bodyweightLbs`; a workout that stored none has neither key —
/// never a 0, never a null. The description of `get_session_detail` says what that body weight is.
@MainActor
final class AgentToolSessionBodyweightTests: XCTestCase {

    /// A fixed instant so the workouts' days are stable across runs.
    private let now = Date(timeIntervalSince1970: 1_787_000_000)   // 2026-08-17T…Z
    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext, unit: String) -> AgentToolRegistry {
        let clock = now
        return AgentToolRegistry(context: ctx, now: { clock }, displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    /// A finished workout `daysAgo` days before `now` with one working bench set; `note` makes get_noted_sessions
    /// list it.
    private func workout(_ ctx: ModelContext, daysAgo: Double, bodyweightKg: Double?, note: String?) -> WorkoutSession {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        let session = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(45 * 60),
                                     dayKey: DateFormatter.localDayKey(from: start), status: "finished",
                                     lastInteractionAt: start, note: note, bodyweightKg: bodyweightKg)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: benchKey,
                              externalLoadKg: 60, reps: 8, rir: 2, orderIndex: 0, setKind: "working",
                              loggedAt: start))
        return session
    }

    /// The seeded pair: one that stored 80 kg (with a note), one that stored none.
    private func seed(_ ctx: ModelContext) throws -> (stored: WorkoutSession, none: WorkoutSession) {
        let stored = workout(ctx, daysAgo: 3, bodyweightKg: 80, note: "Felt strong.")
        let none = workout(ctx, daysAgo: 5, bodyweightKg: nil, note: nil)
        try ctx.save()
        return (stored, none)
    }

    private func detail(_ ctx: ModelContext, _ session: WorkoutSession, unit: String) async throws -> [String: Any] {
        let raw = try await registry(ctx, unit: unit).execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(session.id.uuidString)\"}")
        let out = decode(raw)
        XCTAssertEqual(out["status"] as? String, "data", raw)
        return out
    }

    // MARK: - get_session_detail

    func testSessionDetail_kg_carriesTheStoredBodyweight() async throws {
        let ctx = try makeContext()
        let (stored, _) = try seed(ctx)
        let out = try await detail(ctx, stored, unit: "kg")
        XCTAssertEqual(out["bodyweightKg"] as? Double, 80)
        XCTAssertNil(out["bodyweightLbs"])
    }

    func testSessionDetail_lbs_carriesTheStoredBodyweight_noKgKey() async throws {
        let ctx = try makeContext()
        let (stored, _) = try seed(ctx)
        let out = try await detail(ctx, stored, unit: "lbs")
        XCTAssertEqual(out["bodyweightLbs"] as? Double, 176.5, "80 kg in lbs, through the one conversion point")
        // The summary's own keys (the detail is the summary plus `variations`).
        let kgKeys = out.keys.filter { $0.hasSuffix("Kg") }
        XCTAssertEqual(kgKeys, [], "no key of the summary ends Kg in an lbs result")
    }

    func testWorkoutThatStoredNone_hasNoBodyweightKey_inEitherUnit() async throws {
        let ctx = try makeContext()
        let (_, none) = try seed(ctx)
        for unit in ["kg", "lbs"] {
            let out = try await detail(ctx, none, unit: unit)
            XCTAssertNil(out["bodyweightKg"], "\(unit): absent, never 0, never null")
            XCTAssertNil(out["bodyweightLbs"], "\(unit): absent, never 0, never null")
        }
    }

    // MARK: - get_noted_sessions

    func testNotedSessions_carriesTheStoredBodyweight() async throws {
        let ctx = try makeContext()
        let (stored, _) = try seed(ctx)
        let raw = try await registry(ctx, unit: "kg").execute(name: "get_noted_sessions",
                                                              argumentsJSON: #"{"range":"all"}"#)
        let sessions = try XCTUnwrap(decode(raw)["sessions"] as? [[String: Any]], raw)
        XCTAssertEqual(sessions.count, 1, "only the noted workout")
        let summary = try XCTUnwrap(sessions.first)
        XCTAssertEqual(summary["sessionId"] as? String, stored.id.uuidString)
        XCTAssertEqual(summary["bodyweightKg"] as? Double, 80)
    }

    // MARK: - One stored value, one number in both tools

    /// R7-2:F1 — a workout stores the latest weigh-in's kilograms (AN3), so a weigh-in of 80.25 kg (the log shows
    /// "80.2 kg") and the workout that stored it must give ONE number: the summary's `bodyweightKg` is 80.2 — never
    /// `w()`'s 80.3 — and equals `get_body_weight`'s `latest.weightKg` for that weigh-in.
    func testSessionBodyweight_isTheNumberGetBodyWeightGives() async throws {
        let ctx = try makeContext()
        let session = workout(ctx, daysAgo: 2, bodyweightKg: 80.25, note: nil)
        ctx.insert(BodyweightEntry(weightKg: 80.25, loggedAt: now.addingTimeInterval(-3 * 86_400)))
        try ctx.save()

        let summary = try await detail(ctx, session, unit: "kg")
        XCTAssertEqual(summary["bodyweightKg"] as? Double, 80.2, "the number the Analytics log shows")

        let raw = try await registry(ctx, unit: "kg").execute(name: "get_body_weight", argumentsJSON: "{}")
        let weighIns = decode(raw)
        let latest = try XCTUnwrap(weighIns["latest"] as? [String: Any], "\(weighIns)")
        let latestWeight = try XCTUnwrap(latest["weightKg"] as? Double, "\(latest)")
        XCTAssertEqual(summary["bodyweightKg"] as? Double, latestWeight, "one stored value, one number in both tools")
    }

    // MARK: - The description

    func testSessionDetailDescription_saysWhatTheBodyweightIs() throws {
        let description = try XCTUnwrap(
            AgentToolRegistry.schemas.first { $0.name == "get_session_detail" }?.description)
        XCTAssertTrue(description.contains(
            "The summary's bodyweight is the body weight this workout stored when it started — the one inside a "
            + "pull-up's or a dip's volume. Each variation also carries `setRefs`"), description)
        XCTAssertTrue(description.hasSuffix("Never show an id to the user."), description)
    }
}
