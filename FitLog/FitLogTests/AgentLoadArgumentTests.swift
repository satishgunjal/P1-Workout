import XCTest
import SwiftData
@testable import FitLog

/// The four set tools take the load as the user said it — `load`, with `loadUnit` only when the user named a unit — and
/// the app converts it to kilograms once, when the card is made (`AgentLoadArgument`, P1–P5). Driven through the REAL
/// `WriteToolExecutor(context:sink:displayUnitProvider:).execute(name:argumentsJSON:)` with a fixed display unit, in a
/// fresh in-memory store per case; the recorded card is read from `sink.proposals`. Every expected kilogram figure is
/// `UnitConversion.fromDisplay(...)` computed here, compared with accuracy 1e-9.
///
/// The description and schema checks are STRING-LEVEL ONLY — NOT proof of model behaviour (whether Coach really passes
/// the user's number unconverted is MODEL behaviour; its only proof is the device run).
///
/// NO live network: no provider is involved — the tools are called directly.
@MainActor
final class AgentLoadArgumentTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)), as every Coach suite has.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private let bench = "bench_press|angle=flat|equipment=barbell"
    private let fourTools = ["log_set", "log_sets", "edit_set", "copy_workout"]
    private let loadKgLine = "loadKg is not accepted: pass load, and loadUnit only when the user named a unit."
    private let loadUnitLine = "loadUnit must be kg or lbs."
    private let notANumberLine = "load must be a number."

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A workout in progress holding one external flat-bench set, 60 kg × 5, saved.
    private func activeWorkout(_ ctx: ModelContext) throws -> (session: WorkoutSession, set: WorkoutSet) {
        let session = WorkoutSession(dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: bench, externalLoadKg: 60,
                             reps: 5, rir: nil, orderIndex: 0, setKind: "working", loggedAt: Date(), loadMode: "external")
        ctx.insert(set)
        try ctx.save()
        return (session, set)
    }

    /// A FINISHED workout holding one external flat-bench set, 70 kg × 8 — and no workout in progress — saved.
    private func finishedSource(_ ctx: ModelContext) throws -> (session: WorkoutSession, set: WorkoutSet) {
        let start = Date(timeIntervalSince1970: 1_797_876_000)   // 2026-12-21 18:00 UTC
        let session = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600), dayKey: "2026-12-21",
                                     status: "finished", lastInteractionAt: start.addingTimeInterval(3600))
        ctx.insert(session)
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: bench, externalLoadKg: 70,
                             reps: 8, rir: nil, orderIndex: 0, setKind: "working", loggedAt: start.addingTimeInterval(60),
                             loadMode: "external")
        ctx.insert(set)
        try ctx.save()
        return (session, set)
    }

    /// One flat-bench set as `log_set` / `log_sets` take it, with `load` merged in.
    private func benchSet(reps: Int = 5, _ load: [String: Any] = [:]) -> [String: Any] {
        let set: [String: Any] = ["exerciseId": "bench_press", "variationKey": bench, "reps": reps]
        return set.merging(load) { _, new in new }
    }

    /// `["setId": id]` with `load` merged in — edit_set's arguments, or a copy_workout change.
    private func setTarget(_ id: UUID, _ load: [String: Any]) -> [String: Any] {
        let target: [String: Any] = ["setId": id.uuidString]
        return target.merging(load) { _, new in new }
    }

    /// A copy_workout call for `source` changing its set with `load` merged into the change.
    private func copyArgs(_ source: (session: WorkoutSession, set: WorkoutSet), _ load: [String: Any]) -> [String: Any] {
        let change = setTarget(source.set.id, load)
        return ["sourceSessionId": source.session.id.uuidString, "durationMinutes": 60, "noteMode": "none",
                "changes": [change]]
    }

    /// An otherwise valid call of `tool` in a fresh store of its own, `load` merged into the load's place: the tool's
    /// arguments (log_set, edit_set), the SECOND of two sets (log_sets), the one change (copy_workout).
    private func validCall(_ tool: String, load: [String: Any]) throws -> (ctx: ModelContext, args: [String: Any]) {
        let ctx = try makeContext()
        if tool == "copy_workout" { return (ctx, copyArgs(try finishedSource(ctx), load)) }
        let active = try activeWorkout(ctx)
        let sessionID = active.session.id.uuidString
        switch tool {
        case "log_set":
            return (ctx, benchSet(load).merging(["sessionId": sessionID]) { _, new in new })
        case "log_sets":
            return (ctx, ["sessionId": sessionID, "sets": [benchSet(reps: 3, ["load": 50]), benchSet(load)]])
        default:   // edit_set
            return (ctx, setTarget(active.set.id, load))
        }
    }

    /// Runs the REAL write tool `tool` with `args` in `unit` and returns its result as a JSON object.
    private func run(_ ctx: ModelContext, _ sink: WriteProposalSink, _ tool: String, _ args: [String: Any],
                     unit: String) async throws -> [String: Any] {
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider(unit))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: tool, argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any], out)
    }

    /// The recorded log_set card's arguments and summary.
    private func logSetCard(_ sink: WriteProposalSink, file: StaticString = #filePath,
                            line: UInt = #line) throws -> (args: LogSetArgs, summary: String) {
        guard case .logSet(let args)? = sink.proposals.first?.payload, sink.proposals.count == 1 else {
            XCTFail("expected one log_set card — got \(sink.proposals)", file: file, line: line)
            throw CardMissing()
        }
        return (args, sink.proposals[0].summary)
    }

    /// The kilograms of every set of the recorded sets card, in order.
    private func setsCardLoads(_ sink: WriteProposalSink, file: StaticString = #filePath,
                               line: UInt = #line) throws -> [Double?] {
        guard case .logSets(let args)? = sink.proposals.first?.payload, sink.proposals.count == 1 else {
            XCTFail("expected one log_sets card — got \(sink.proposals)", file: file, line: line)
            throw CardMissing()
        }
        return args.sets.map(\.loadKg)
    }

    /// The kilograms of the recorded edit_set card.
    private func editCardLoad(_ sink: WriteProposalSink, file: StaticString = #filePath,
                              line: UInt = #line) throws -> Double? {
        guard case .editSet(let args)? = sink.proposals.first?.payload, sink.proposals.count == 1 else {
            XCTFail("expected one edit_set card — got \(sink.proposals)", file: file, line: line)
            throw CardMissing()
        }
        return args.loadKg
    }

    /// The kilograms the recorded copy card's plan saves for the source set `setID`.
    private func copiedLoad(_ sink: WriteProposalSink, setID: UUID, file: StaticString = #filePath,
                            line: UInt = #line) throws -> Double? {
        guard case .copyWorkout(let card)? = sink.proposals.first?.payload, sink.proposals.count == 1 else {
            XCTFail("expected one copy_workout card — got \(sink.proposals)", file: file, line: line)
            throw CardMissing()
        }
        let row = try XCTUnwrap(card.plan.rows.first { $0.sourceSetID == setID }, "the set's row", file: file, line: line)
        return row.values.externalLoadKg
    }
    private struct CardMissing: Error {}

    /// Asserts a load refusal: status `error`, exactly `line`, NO card recorded.
    private func assertRefused(_ result: [String: Any], _ sink: WriteProposalSink, _ line: String, _ tool: String,
                               file: StaticString = #filePath, lineNumber: UInt = #line) {
        XCTAssertEqual(result["status"] as? String, "error", "\(tool): \(result)", file: file, line: lineNumber)
        XCTAssertEqual(result["message"] as? String, line, "\(tool)", file: file, line: lineNumber)
        XCTAssertTrue(sink.proposals.isEmpty, "\(tool): no card — got \(sink.proposals)", file: file, line: lineNumber)
    }

    // MARK: - P1, P2 — log_set

    /// P1 — THE APP CONVERTS A NAMED UNIT: `load` 225 with `loadUnit` "lbs" in a kg display makes a card of
    /// `fromDisplay(225, "lbs")` kilograms (checked FIRST, so a reader that takes `load` as kilograms whatever
    /// `loadUnit` says goes RED here); `load` 100 with `loadUnit` "kg" in an lbs display makes a card of 100 kg whose
    /// text reads "220.5 lbs".
    func testLogSet_namedUnit_convertsWithUnitConversion() async throws {
        let ctx = try makeContext()
        let active = try activeWorkout(ctx)
        let sink = WriteProposalSink()
        let args = benchSet(["load": 225, "loadUnit": "lbs"]).merging(["sessionId": active.session.id.uuidString]) { $1 }
        _ = try await run(ctx, sink, "log_set", args, unit: "kg")
        let kg = try XCTUnwrap(try logSetCard(sink).args.loadKg)
        XCTAssertEqual(kg, UnitConversion.fromDisplay(225, unit: "lbs"), accuracy: 1e-9)

        let ctx2 = try makeContext()
        let active2 = try activeWorkout(ctx2)
        let sink2 = WriteProposalSink()
        let args2 = benchSet(["load": 100, "loadUnit": "kg"]).merging(["sessionId": active2.session.id.uuidString]) { $1 }
        _ = try await run(ctx2, sink2, "log_set", args2, unit: "lbs")
        let card2 = try logSetCard(sink2)
        XCTAssertEqual(try XCTUnwrap(card2.args.loadKg), 100, accuracy: 1e-9)
        XCTAssertTrue(card2.summary.contains("220.5 lbs"), card2.summary)
    }

    /// P2 — A BARE NUMBER IS THE USER'S UNIT: `load` 225 with no `loadUnit` is 225 kg in a kg display, and
    /// `fromDisplay(225, "lbs")` kilograms in an lbs display (a reader that takes a bare number as kilograms always goes
    /// RED at the lbs check), whose card text reads "225 lbs".
    func testLogSet_bareNumber_isTheDisplayUnit() async throws {
        let ctx = try makeContext()
        let active = try activeWorkout(ctx)
        let sink = WriteProposalSink()
        let args = benchSet(["load": 225]).merging(["sessionId": active.session.id.uuidString]) { $1 }
        _ = try await run(ctx, sink, "log_set", args, unit: "kg")
        XCTAssertEqual(try XCTUnwrap(try logSetCard(sink).args.loadKg), 225, accuracy: 1e-9)

        let ctx2 = try makeContext()
        let active2 = try activeWorkout(ctx2)
        let sink2 = WriteProposalSink()
        let args2 = benchSet(["load": 225]).merging(["sessionId": active2.session.id.uuidString]) { $1 }
        _ = try await run(ctx2, sink2, "log_set", args2, unit: "lbs")
        let card2 = try logSetCard(sink2)
        XCTAssertEqual(try XCTUnwrap(card2.args.loadKg), UnitConversion.fromDisplay(225, unit: "lbs"), accuracy: 1e-9)
        XCTAssertTrue(card2.summary.contains("225 lbs"), card2.summary)
    }

    // MARK: - P3 — every set tool converts the same way

    /// P3 (log_sets) — EACH SET CONVERTS: in a kg display, [225 named "lbs", 100 bare] → [fromDisplay(225, "lbs"), 100];
    /// in an lbs display, [100 named "kg", 225 bare] → [100, fromDisplay(225, "lbs")]. A sets tool that reads its load
    /// unconverted goes RED.
    func testLogSets_eachSetConverts() async throws {
        let cases: [(unit: String, sets: [[String: Any]], expected: [Double])] = [
            ("kg", [["load": 225, "loadUnit": "lbs"], ["load": 100]], [UnitConversion.fromDisplay(225, unit: "lbs"), 100]),
            ("lbs", [["load": 100, "loadUnit": "kg"], ["load": 225]], [100, UnitConversion.fromDisplay(225, unit: "lbs")]),
        ]
        for c in cases {
            let ctx = try makeContext()
            let active = try activeWorkout(ctx)
            let sink = WriteProposalSink()
            let args: [String: Any] = ["sessionId": active.session.id.uuidString,
                                       "sets": [benchSet(reps: 5, c.sets[0]), benchSet(reps: 4, c.sets[1])]]
            _ = try await run(ctx, sink, "log_sets", args, unit: c.unit)
            let loads = try setsCardLoads(sink)
            XCTAssertEqual(loads.count, 2, "\(c.unit): two sets")
            for (index, expected) in c.expected.enumerated() where index < loads.count {
                XCTAssertEqual(try XCTUnwrap(loads[index], "\(c.unit) set \(index + 1)"), expected, accuracy: 1e-9,
                               "\(c.unit) set \(index + 1)")
            }
        }
    }

    /// P3 (edit_set) — THE EDIT CONVERTS: an active workout's external set edited with 225 named "lbs" in a kg display,
    /// or bare 225 in an lbs display, carries fromDisplay(225, "lbs") kilograms; bare 100 in a kg display carries 100.
    func testEditSet_converts() async throws {
        let cases: [(unit: String, load: [String: Any], expected: Double)] = [
            ("kg", ["load": 225, "loadUnit": "lbs"], UnitConversion.fromDisplay(225, unit: "lbs")),
            ("lbs", ["load": 225], UnitConversion.fromDisplay(225, unit: "lbs")),
            ("kg", ["load": 100], 100),
        ]
        for c in cases {
            let ctx = try makeContext()
            let active = try activeWorkout(ctx)
            let sink = WriteProposalSink()
            _ = try await run(ctx, sink, "edit_set", setTarget(active.set.id, c.load), unit: c.unit)
            XCTAssertEqual(try XCTUnwrap(try editCardLoad(sink), "\(c.unit) \(c.load)"), c.expected, accuracy: 1e-9,
                           "\(c.unit) \(c.load)")
        }
    }

    /// P3 (copy_workout) — A CHANGE CONVERTS: a finished source's external bench set, no workout in progress, changed
    /// with 225 named "lbs" in a kg display, or bare 225 in an lbs display → the planned copy's set carries
    /// fromDisplay(225, "lbs") kilograms; bare 100 in a kg display → 100.
    func testCopyWorkoutChange_converts() async throws {
        let cases: [(unit: String, load: [String: Any], expected: Double)] = [
            ("kg", ["load": 225, "loadUnit": "lbs"], UnitConversion.fromDisplay(225, unit: "lbs")),
            ("lbs", ["load": 225], UnitConversion.fromDisplay(225, unit: "lbs")),
            ("kg", ["load": 100], 100),
        ]
        for c in cases {
            let ctx = try makeContext()
            let source = try finishedSource(ctx)
            let sink = WriteProposalSink()
            let result = try await run(ctx, sink, "copy_workout", copyArgs(source, c.load), unit: c.unit)
            XCTAssertEqual(result["status"] as? String, "awaiting_confirmation", "\(c.unit) \(c.load): \(result)")
            XCTAssertEqual(try XCTUnwrap(try copiedLoad(sink, setID: source.set.id), "\(c.unit) \(c.load)"), c.expected,
                           accuracy: 1e-9, "\(c.unit) \(c.load)")
        }
    }

    // MARK: - P4 — refusals

    /// P4 — THE OLD ARGUMENT IS REFUSED: each of the four tools, called otherwise validly (the same call with `load`
    /// makes a card) but carrying `loadKg` — inside a set for log_sets, inside a change for copy_workout — answers
    /// `error` with exactly the loadKg line and records no card; so does a call carrying both `load` and `loadKg`.
    func testOldArgument_loadKg_refusedByEachTool() async throws {
        for tool in fourTools {
            let control = try validCall(tool, load: ["load": 100])
            let controlSink = WriteProposalSink()
            let controlResult = try await run(control.ctx, controlSink, tool, control.args, unit: "kg")
            XCTAssertEqual(controlResult["status"] as? String, "awaiting_confirmation", "\(tool) control: \(controlResult)")
            XCTAssertEqual(controlSink.proposals.count, 1, "\(tool) control: the call is otherwise valid")

            let call = try validCall(tool, load: ["loadKg": 100])
            let sink = WriteProposalSink()
            assertRefused(try await run(call.ctx, sink, tool, call.args, unit: "kg"), sink, loadKgLine, tool)
        }
        let both = try validCall("log_set", load: ["load": 100, "loadKg": 100])
        let sink = WriteProposalSink()
        assertRefused(try await run(both.ctx, sink, "log_set", both.args, unit: "kg"), sink, loadKgLine, "log_set, both")
    }

    /// P4 — AN UNKNOWN UNIT IS REFUSED: each of the four tools with `loadUnit` "stone" answers `error` with exactly
    /// "loadUnit must be kg or lbs." and records no card.
    func testUnknownUnit_refusedByEachTool() async throws {
        for tool in fourTools {
            let call = try validCall(tool, load: ["load": 100, "loadUnit": "stone"])
            let sink = WriteProposalSink()
            assertRefused(try await run(call.ctx, sink, tool, call.args, unit: "kg"), sink, loadUnitLine, tool)
        }
    }

    /// Decision 1 — A LOAD THAT IS NOT A NUMBER IS REFUSED: each of the four tools with `load` "225" (a string) answers
    /// `error` with exactly "load must be a number." and records no card.
    func testLoadNotANumber_refusedByEachTool() async throws {
        for tool in fourTools {
            let call = try validCall(tool, load: ["load": "225"])
            let sink = WriteProposalSink()
            assertRefused(try await run(call.ctx, sink, tool, call.args, unit: "kg"), sink, notANumberLine, tool)
        }
    }

    // MARK: - P5 — descriptions and schemas (string-level)

    private func schema(_ name: String) throws -> LLMToolSchema {
        let exec = WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink(),
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        return try XCTUnwrap(exec.schemas.first { $0.name == name }, "\(name) schema present")
    }

    /// Each tool's new load words, and the old words they replaced.
    private let descriptionWords: [String: (new: [String], old: [String])] = [
        "log_set": (
            ["and the load exactly as the user said it — pass load (the number; positive added load, 0 for bodyweight) and, ONLY when the user named a unit, loadUnit (kg or lbs); with no loadUnit the app reads the number in the user's own unit. NEVER convert a load yourself."],
            ["and the load in the user's own unit is NOT accepted here — pass loadKg (kilograms, the app's internal unit; positive added load, 0 for bodyweight)."]),
        "log_sets": (
            ["Each set's load is load and loadUnit, exactly as in log_set: the number as the user said it, and the unit ONLY when they named one — NEVER convert a load yourself."],
            ["Each set's load is loadKg (kilograms, the app's internal unit; positive added load, 0 for bodyweight) — the load in the user's own unit is NOT accepted."]),
        "edit_set": (
            ["Load is load and loadUnit, exactly as in log_set (the number as the user said it; the unit ONLY when they named one; NEVER convert). It works on any set that carries a weight:",
             "a bodyweight-added set's ADDED weight IS a weight you edit the same way. To change a Dip/Pull-up added weight, pass the new load ONLY",
             "Machine-stack and band sets have no weight, so load does not apply to them."],
            ["Load is loadKg (kilograms, the app's internal unit). It works on any set that carries a kilogram load:",
             "a bodyweight-added set's ADDED weight IS a kilogram load you edit the same way. To change a Dip/Pull-up added weight, pass the new loadKg ONLY",
             "Machine-stack and band sets have no kilogram load, so loadKg does not apply to them."]),
        "copy_workout": (
            ["reps, load with loadUnit (exactly as in edit_set: the number as the user said it, the unit ONLY when they named one, NEVER converted; a machine-stack or band set has no weight), setKind"],
            ["reps, loadKg (KILOGRAMS, the app's internal unit, as in edit_set; a machine-stack or band set has no kilogram load), setKind"]),
    ]

    /// P5 — THE DESCRIPTIONS: each of the four holds every one of its new load words exactly and none of the old ones.
    /// A word of them changed → RED.
    func testDescriptions_holdDecision4Words_andNoOldWords() throws {
        for tool in fourTools {
            let description = try schema(tool).description
            let words = try XCTUnwrap(descriptionWords[tool], tool)
            for text in words.new {
                XCTAssertTrue(description.contains(text), "\(tool) misses: \(text)\n— in: \(description)")
            }
            for text in words.old {
                XCTAssertFalse(description.contains(text), "\(tool) still holds: \(text)")
            }
        }
    }

    /// Each tool's `load` property, exactly.
    private let loadProperty: [String: [String: Any]] = [
        "log_set": ["type": "number", "description": "The load as the user said it, never converted. Omit or 0 for bodyweight."],
        "log_sets": ["type": "number", "description": "The load as the user said it, never converted. Omit or 0 for bodyweight."],
        "edit_set": ["type": "number", "description": "New load as the user said it, never converted; same load type only. Omit to leave the load unchanged."],
        "copy_workout": ["type": "number", "description": "New load as the user said it, never converted (as in edit_set). Omit to keep it."],
    ]
    private let loadUnitProperty: [String: Any] = [
        "type": "string", "enum": ["kg", "lbs"],
        "description": "ONLY when the user named a unit; omit otherwise and the app reads load in the user's own unit.",
    ]

    /// P5 — THE SCHEMAS: for each of the four, neither the description nor the parameters hold "loadKg"; the `load`
    /// property (log_sets: a set's; copy_workout: a change's) is exactly that tool's, and `loadUnit` is exactly the
    /// shared one. `loadKg` left in one schema, or a word of a property changed → RED.
    func testSchemas_loadAndLoadUnitProperties_noLoadKg() throws {
        for tool in fourTools {
            let s = try schema(tool)
            XCTAssertFalse(s.description.contains("loadKg"), "\(tool)'s description holds loadKg")
            XCTAssertFalse(s.parametersJSON.contains("loadKg"), "\(tool)'s parameters hold loadKg")
            let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(s.parametersJSON.utf8)) as? [String: Any],
                                     "\(tool)'s parameters are a JSON object")
            var properties = try XCTUnwrap(root["properties"] as? [String: Any], "\(tool) properties")
            let container: String? = tool == "log_sets" ? "sets" : (tool == "copy_workout" ? "changes" : nil)
            if let container {
                let list = try XCTUnwrap(properties[container] as? [String: Any], "\(tool) \(container)")
                let items = try XCTUnwrap(list["items"] as? [String: Any], "\(tool) \(container) items")
                properties = try XCTUnwrap(items["properties"] as? [String: Any], "\(tool) item properties")
            }
            let load = try XCTUnwrap(properties["load"] as? [String: Any], "\(tool) load")
            let expectedLoad = try XCTUnwrap(loadProperty[tool], tool)
            XCTAssertEqual(load as NSDictionary, expectedLoad as NSDictionary, "\(tool) load")
            let loadUnit = try XCTUnwrap(properties["loadUnit"] as? [String: Any], "\(tool) loadUnit")
            XCTAssertEqual(loadUnit as NSDictionary, loadUnitProperty as NSDictionary, "\(tool) loadUnit")
        }
    }
}
