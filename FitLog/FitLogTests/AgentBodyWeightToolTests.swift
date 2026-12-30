import XCTest
import SwiftData
@testable import FitLog

/// P27 — THE WEIGH-IN READ (feature "coach-figures-from-the-app", slice 7, decision 29; docs/features/agent-layer.md
/// "Read tools"). `get_body_weight` reads the user's weigh-ins above 0: with no period only `latest`; with a period
/// `entries` newest first (at most 60), the true `entryCount`, and — for two weigh-ins or more — `change`, the oldest as
/// `first`, the newest as `last`, the difference last minus first, the lowest and the highest.
///
/// The registry runs on an injected clock (2026-12-29 12:00 UTC), an injected Gregorian calendar (UTC, weeks from
/// Sunday, en_US_POSIX) and an injected display unit, so nothing reads the machine. The fixture: 82.0 kg on
/// 2026-12-01, 81.0 on 2026-12-10, 80.5 on 2026-12-20 (each 08:00Z), and a 0 on 2026-12-25 — the newest of all, so a
/// zero that counted would show up as `latest` and in `entries`. The expected `time` is built by a DateFormatter set the
/// same way, never typed by hand.
@MainActor
final class AgentBodyWeightToolTests: XCTestCase {

    private let now = AgentBodyWeightToolTests.utc("2026-12-29T12:00:00Z")
    private let id82 = UUID(uuidString: "82000000-0000-0000-0000-000000000001")!
    private let id81 = UUID(uuidString: "81000000-0000-0000-0000-000000000001")!
    private let id805 = UUID(uuidString: "80500000-0000-0000-0000-000000000001")!
    private let idZero = UUID(uuidString: "00000000-0000-0000-0000-000000000025")!

    /// `nonisolated`: a stored property's initial value (`now`) reads it outside the main actor.
    nonisolated private static func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text) ?? Date(timeIntervalSince1970: 0)
    }

    nonisolated private static func calendar(_ zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
        calendar.firstWeekday = 1
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// The expected short time of `date`, formatted as the tool is specified to: short time, the zone, en_US_POSIX.
    private func expectedTime(_ date: Date, zone: String = "UTC") -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = TimeZone(identifier: zone) ?? .gmt
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func seed(_ ctx: ModelContext) throws {
        ctx.insert(BodyweightEntry(id: id82, weightKg: 82.0, loggedAt: Self.utc("2026-12-01T08:00:00Z")))
        ctx.insert(BodyweightEntry(id: id81, weightKg: 81.0, loggedAt: Self.utc("2026-12-10T08:00:00Z")))
        ctx.insert(BodyweightEntry(id: id805, weightKg: 80.5, loggedAt: Self.utc("2026-12-20T08:00:00Z")))
        ctx.insert(BodyweightEntry(id: idZero, weightKg: 0, loggedAt: Self.utc("2026-12-25T08:00:00Z")))
        try ctx.save()
    }

    private func run(_ ctx: ModelContext, _ args: String, unit: String = "kg",
                     zone: String = "UTC") async throws -> [String: Any] {
        let clock = now
        let registry = AgentToolRegistry(context: ctx, now: { clock }, calendar: Self.calendar(zone),
                                         displayUnitProvider: FixedDisplayUnitProvider(unit))
        let raw = try await registry.execute(name: "get_body_weight", argumentsJSON: args)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], raw)
    }

    /// Every key of `value`, at every depth.
    private func allKeys(_ value: Any) -> [String] {
        if let object = value as? [String: Any] {
            return object.keys + object.values.flatMap { allKeys($0) }
        }
        if let array = value as? [Any] { return array.flatMap { allKeys($0) } }
        return []
    }

    private func object(_ value: Any?, _ label: String) throws -> [String: Any] {
        try XCTUnwrap(value as? [String: Any], label)
    }

    // MARK: - No period: `latest` alone

    func testNoPeriod_givesLatestOnly_theNewestAboveZero() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, "{}")

        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["unit"] as? String, "kg")
        let latest = try object(out["latest"], "latest")
        XCTAssertEqual(latest["weightKg"] as? Double, 80.5, "the newest weigh-in above 0, never the 0")
        XCTAssertEqual(latest["date"] as? String, "2026-12-20")
        XCTAssertEqual(latest["id"] as? String, id805.uuidString)
        XCTAssertEqual(latest["time"] as? String, expectedTime(Self.utc("2026-12-20T08:00:00Z")))
        for key in ["entries", "entryCount", "change", "period", "entriesNote"] {
            XCTAssertNil(out[key], "\(key) is absent with no period — no default period is taken")
        }
    }

    // MARK: - A period holding all three

    func testCustomPeriod_listsTheThreeNewestFirst_withChange() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"from":"2026-12-01","to":"2026-12-29"}"#)

        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["entryCount"] as? Int, 3)
        let entries = try XCTUnwrap(out["entries"] as? [[String: Any]], "entries")
        XCTAssertEqual(entries.compactMap { $0["weightKg"] as? Double }, [80.5, 81.0, 82.0], "newest first")
        XCTAssertEqual(entries.compactMap { $0["date"] as? String }, ["2026-12-20", "2026-12-10", "2026-12-01"])
        XCTAssertEqual(entries.compactMap { $0["id"] as? String }, [id805, id81, id82].map(\.uuidString))
        XCTAssertFalse(entries.contains { ($0["weightKg"] as? Double) == 0 }, "no entry of weight 0")
        XCTAssertNil(out["entriesNote"], "nothing was cut")

        let change = try object(out["change"], "change")
        let first = try object(change["first"], "first")
        XCTAssertEqual(first["weightKg"] as? Double, 82.0)
        XCTAssertEqual(first["date"] as? String, "2026-12-01")
        let last = try object(change["last"], "last")
        XCTAssertEqual(last["weightKg"] as? Double, 80.5)
        XCTAssertEqual(last["date"] as? String, "2026-12-20")
        XCTAssertEqual(change["differenceKg"] as? Double, -1.5, "last minus first, never first minus last")
        let lowest = try object(change["lowest"], "lowest")
        XCTAssertEqual(lowest["weightKg"] as? Double, 80.5)
        XCTAssertEqual(lowest["date"] as? String, "2026-12-20")
        let highest = try object(change["highest"], "highest")
        XCTAssertEqual(highest["weightKg"] as? Double, 82.0)
        XCTAssertEqual(highest["date"] as? String, "2026-12-01")

        let period = try object(out["period"], "period")
        XCTAssertEqual(period["name"] as? String, "custom")
        XCTAssertEqual(period["from"] as? String, "2026-12-01")
        XCTAssertEqual(period["to"] as? String, "2026-12-29")
        XCTAssertEqual(try object(out["latest"], "latest")["weightKg"] as? Double, 80.5)
    }

    func testNamedPeriod_last30Days_listsTheSameThree() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"range":"last_30_days"}"#)

        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["entryCount"] as? Int, 3)
        let entries = try XCTUnwrap(out["entries"] as? [[String: Any]], "entries")
        XCTAssertEqual(entries.compactMap { $0["weightKg"] as? Double }, [80.5, 81.0, 82.0])
        let change = try object(out["change"], "change")
        XCTAssertEqual(change["differenceKg"] as? Double, -1.5)
        XCTAssertEqual(try object(out["period"], "period")["name"] as? String, "last_30_days")
    }

    func testPounds_weightsAndDifferenceInLbs_noKgKey() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"from":"2026-12-01","to":"2026-12-29"}"#, unit: "lbs")

        XCTAssertEqual(out["unit"] as? String, "lbs")
        let entries = try XCTUnwrap(out["entries"] as? [[String: Any]], "entries")
        XCTAssertEqual(entries.compactMap { $0["weightLbs"] as? Double }, [177.5, 178.5, 181.0])
        let change = try object(out["change"], "change")
        XCTAssertEqual(try object(change["first"], "first")["weightLbs"] as? Double, 181.0)
        XCTAssertEqual(try object(change["last"], "last")["weightLbs"] as? Double, 177.5)
        XCTAssertEqual(change["differenceLbs"] as? Double, -3.5, "from the two weights as shown: 177.5 − 181.0")
        XCTAssertEqual(try object(out["latest"], "latest")["weightLbs"] as? Double, 177.5)
        let kgKeys = allKeys(out).filter { $0.hasSuffix("Kg") }
        XCTAssertEqual(kgKeys, [], "no key ending Kg in an lbs result")
    }

    // MARK: - The weight the Analytics weigh-in log shows

    /// R7-1:F1 — a weigh-in of 80.25 kg is shown by the Analytics weigh-in log as "80.2 kg" (`formatWeight` prints with
    /// "%.1f", an exact tie rounded to even). Coach gives that same number — never 80.3, which `w()`'s half-away-from-zero
    /// rounding would give — in `entries`, `latest` and `change`, and the difference is taken from it: 80.2 − 82 = −1.8.
    func testKgWeighInOnAQuarterStep_isTheNumberTheLogShows() async throws {
        let ctx = try makeContext()
        ctx.insert(BodyweightEntry(weightKg: 82.0, loggedAt: Self.utc("2026-12-05T08:00:00Z")))
        ctx.insert(BodyweightEntry(weightKg: 80.25, loggedAt: Self.utc("2026-12-15T08:00:00Z")))
        try ctx.save()

        let logText = UnitConversion.formatWeight(80.25, unit: "kg")
        XCTAssertEqual(logText, "80.2 kg", "the fixture's premise: the log shows 80.2 kg")
        let logNumber = try XCTUnwrap(Double(logText.replacingOccurrences(of: " kg", with: "")), logText)

        let out = try await run(ctx, #"{"from":"2026-12-01","to":"2026-12-29"}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        let entries = try XCTUnwrap(out["entries"] as? [[String: Any]], "entries")
        XCTAssertEqual(entries.first?["weightKg"] as? Double, 80.2, "the newer weigh-in, as the log shows it")
        XCTAssertEqual(entries.first?["weightKg"] as? Double, logNumber, "exactly the log's number")
        XCTAssertEqual(entries.last?["weightKg"] as? Double, 82.0)
        XCTAssertEqual(try object(out["latest"], "latest")["weightKg"] as? Double, 80.2)

        let change = try object(out["change"], "change")
        XCTAssertEqual(change["differenceKg"] as? Double, -1.8, "80.2 − 82.0, from the weights as shown")
        XCTAssertEqual(try object(change["lowest"], "lowest")["weightKg"] as? Double, 80.2)
        XCTAssertEqual(try object(change["last"], "last")["weightKg"] as? Double, 80.2)
        XCTAssertEqual(try object(change["highest"], "highest")["weightKg"] as? Double, 82.0)
    }

    // MARK: - One weigh-in, none, nothing at all

    func testPeriodWithOneWeighIn_hasNoChange() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"from":"2026-12-10","to":"2026-12-15"}"#)

        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["entryCount"] as? Int, 1)
        XCTAssertEqual((out["entries"] as? [[String: Any]])?.first?["weightKg"] as? Double, 81.0)
        XCTAssertNil(out["change"], "one weigh-in: no change")
    }

    func testPeriodWithNoWeighIn_isEmpty_butCarriesLatest() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"from":"2026-11-01","to":"2026-11-30"}"#)

        XCTAssertEqual(out["status"] as? String, "empty")
        XCTAssertEqual(out["message"] as? String, "No weigh-ins in this period.")
        XCTAssertEqual(out["unit"] as? String, "kg")
        XCTAssertEqual(try object(out["latest"], "latest")["weightKg"] as? Double, 80.5)
        XCTAssertNil(out["entries"])
        XCTAssertNil(out["change"])
    }

    func testNoWeighInAboveZero_isEmpty_withOrWithoutAPeriod() async throws {
        let emptyStore = try makeContext()
        let zeroOnly = try makeContext()
        zeroOnly.insert(BodyweightEntry(weightKg: 0, loggedAt: Self.utc("2026-12-25T08:00:00Z")))
        try zeroOnly.save()

        for (label, ctx) in [("empty store", emptyStore), ("only a 0", zeroOnly)] {
            for args in ["{}", #"{"from":"2026-12-01","to":"2026-12-29"}"#, #"{"range":"all"}"#] {
                let out = try await run(ctx, args)
                XCTAssertEqual(out["status"] as? String, "empty", "\(label) \(args)")
                XCTAssertEqual(out["message"] as? String, "No weigh-ins logged yet.", "\(label) \(args)")
                XCTAssertNil(out["latest"], "\(label) \(args)")
            }
        }
    }

    // MARK: - The cap

    func testSixtyOneWeighIns_listsTheSixtyNewest_withTheNote() async throws {
        let ctx = try makeContext()
        let start = Self.utc("2026-10-01T08:00:00Z")
        for day in 0..<61 {
            ctx.insert(BodyweightEntry(weightKg: 70 + Double(day) * 0.25,
                                       loggedAt: start.addingTimeInterval(Double(day) * 86_400)))
        }
        try ctx.save()
        let out = try await run(ctx, #"{"from":"2026-10-01","to":"2026-12-29"}"#)

        XCTAssertEqual(out["entryCount"] as? Int, 61, "the true number")
        let entries = try XCTUnwrap(out["entries"] as? [[String: Any]], "entries")
        XCTAssertEqual(entries.count, 60)
        let dates = entries.compactMap { $0["date"] as? String }
        XCTAssertEqual(dates.first, "2026-11-30", "the newest first")
        XCTAssertEqual(dates.last, "2026-10-02", "the oldest is the one left out")
        XCTAssertEqual(dates, dates.sorted(by: >), "newest first throughout")
        XCTAssertEqual(out["entriesNote"] as? String,
                       "Showing the 60 most recent of 61 weigh-ins. Ask for a shorter period to see the others.")
        let change = try object(out["change"], "change")
        XCTAssertEqual(try object(change["first"], "first")["date"] as? String, "2026-10-01",
                       "change is over the whole period, not the listed sixty")
    }

    // MARK: - The phone's day

    func testTheDayIsThePhonesDay() async throws {
        let ctx = try makeContext()
        let moment = Self.utc("2026-12-02T05:00:00Z")   // 2026-12-01 21:00 in Los Angeles
        ctx.insert(BodyweightEntry(weightKg: 80, loggedAt: moment))
        try ctx.save()
        let zone = "America/Los_Angeles"
        let out = try await run(ctx, #"{"from":"2026-12-01","to":"2026-12-01"}"#, zone: zone)

        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["entryCount"] as? Int, 1)
        let entry = try XCTUnwrap((out["entries"] as? [[String: Any]])?.first, "the entry")
        XCTAssertEqual(entry["date"] as? String, "2026-12-01")
        XCTAssertEqual(entry["time"] as? String, expectedTime(moment, zone: zone))
    }

    // MARK: - Refusals

    func testUnknownRange_isRefused() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"range":"fortnight"}"#)
        XCTAssertEqual(out["status"] as? String, "unavailable")
        XCTAssertEqual(out["message"] as? String,
                       "Unknown period 'fortnight'. Use this_week, last_week, this_month, last_month, this_year, last_year, last_7_days, last_30_days, last_90_days, last_365_days or all — or pass from and to.")
    }

    func testFromWithoutTo_isRefused() async throws {
        let ctx = try makeContext(); try seed(ctx)
        let out = try await run(ctx, #"{"from":"2026-12-01"}"#)
        XCTAssertEqual(out["status"] as? String, "unavailable")
        XCTAssertEqual(out["message"] as? String,
                       "Pass either range, or from and to together: two dates written yyyy-MM-dd, from on or before to.")
    }

    // MARK: - The schema

    func testSchema_nameDescriptionAndParameters() throws {
        let schema = try XCTUnwrap(AgentToolRegistry.schemas.first { $0.name == "get_body_weight" },
                                   "get_body_weight is a read tool of the registry")
        XCTAssertEqual(schema.description, "The user's body weight from their weigh-ins. With no period: `latest`, the newest weigh-in. With a period (`range`, or `from` and `to`, as in get_training_summary): every weigh-in of the period newest first (`entries`, at most 60), and `change` — the first and the last weigh-in of the period, the difference between them, the lowest and the highest — all computed by the app. Report the numbers as given: NEVER work out a difference or an average yourself, and never call a trend good or bad. Weights are in the user's display unit (a `unit` field; weight keys unit-suffixed). Each entry's `id` is for delete_weigh_in only: never show an id to the user. A weigh-in is the user's own entry in this app, not an Apple Health figure.")
        let parameters = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(schema.parametersJSON.utf8)) as? [String: Any], "parameters")
        let properties = try XCTUnwrap(parameters["properties"] as? [String: Any], "properties")
        XCTAssertEqual(Set(properties.keys), ["range", "from", "to"])
        XCTAssertEqual(parameters["required"] as? [String], [])
        XCTAssertEqual(parameters["additionalProperties"] as? Bool, false)
        XCTAssertEqual(AgentToolRegistry.schemas.last?.name, "get_body_weight", "added at the end of the list")
    }
}
