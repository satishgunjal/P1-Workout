import XCTest
import SwiftData
@testable import FitLog

/// P6 — nicknames (feature "coach-finds-things-and-talks", decision 10; agent-layer "Exercise matching"). The
/// candidates carry the BUNDLED catalog's own nicknames (`ExerciseCatalog.bundled`, never a hand-typed list), plus the
/// operator's three customs. A nickname that beats an exercise's own exact name, or a nickname step placed after the
/// sound-alike step (which reports "bench" as a sound match), turns these RED.
@MainActor
final class ExerciseMatcherNicknameTests: XCTestCase {

    private typealias C = ExerciseMatcher.Candidate

    /// The bundled six in sortOrder order, each with its catalog nicknames, then the three customs (none).
    private func candidates(extraCustoms: [String] = []) -> [C] {
        let bundled = ExerciseCatalog.bundled
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { C(id: $0.id, name: $0.name, isArchived: false, aliases: $0.aliases) }
        let customs = (["Barbell Row", "Leg Press", "Pull-up Assist Band"] + extraCustoms).map {
            C(id: "custom_\($0)", name: $0, isArchived: false)
        }
        return bundled + customs
    }

    private func assertExact(_ input: String, _ id: String, in list: [C],
                             file: StaticString = #filePath, line: UInt = #line) {
        let match = ExerciseMatcher.match(input, in: list)
        guard case .confident(let c, let via) = match else {
            XCTFail("'\(input)' expected confident \(id), got \(match)", file: file, line: line)
            return
        }
        XCTAssertEqual(c.id, id, "'\(input)' → wrong exercise", file: file, line: line)
        XCTAssertEqual(via, .exact, "'\(input)' → not an exact match", file: file, line: line)
    }

    func testNicknames_areConfident_viaExact() {
        let list = candidates()
        for said in ["ohp", "military press", "strict press"] { assertExact(said, "overhead_press", in: list) }
        assertExact("bench", "bench_press", in: list)
        for said in ["chins", "chin-up"] { assertExact(said, "pull_up", in: list) }
        for said in ["deads", "dl"] { assertExact(said, "deadlift", in: list) }
    }

    /// "bench" is a nickname, so an exact match — a nickname step after Soundex would report `.soundex`.
    func testBench_isAnExactMatch_notASoundMatch() {
        let match = ExerciseMatcher.match("bench", in: candidates())
        guard case .confident(let c, let via) = match else { return XCTFail("'bench' → \(match)") }
        XCTAssertEqual(c.id, "bench_press")
        XCTAssertEqual(via, .exact, "'bench' was reported as a \(via) match, not an exact one")
    }

    /// "press" is no exercise's name or nickname: it stays ambiguous.
    func testPress_staysAmbiguous() {
        let match = ExerciseMatcher.match("press", in: candidates())
        guard case .ambiguous(let found) = match else { return XCTFail("'press' → \(match), not ambiguous") }
        XCTAssertGreaterThan(found.count, 1)
    }

    /// An exercise's own exact name beats another's nickname: a custom named "Chins" wins "chins".
    func testCustomExerciseNamedChins_beatsTheNickname() {
        assertExact("chins", "custom_Chins", in: candidates(extraCustoms: ["Chins"]))
    }

    /// Two candidates carrying the same nickname: ambiguous with both, never a pick.
    func testSharedNickname_isAmbiguous() {
        let first = C(id: "one", name: "First Thing", isArchived: false, aliases: ["shared nick"])
        let second = C(id: "two", name: "Second Thing", isArchived: false, aliases: ["shared nick"])
        XCTAssertEqual(ExerciseMatcher.match("shared nick", in: [first, second]), .ambiguous([first, second]))
    }

    /// Through the registry: `resolve_exercise` "ohp" and "chin-up" are confident, `matchedVia` "exact"; "chin-up"
    /// carries Pull-up's two grip dimensions.
    func testResolveExercise_nickname_reportsExact() async throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let registry = AgentToolRegistry(context: ctx, now: Date.init, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        func resolve(_ name: String) async throws -> [String: Any] {
            let raw = try await registry.execute(name: "resolve_exercise", argumentsJSON: "{\"name\":\"\(name)\"}")
            return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], raw)
        }

        let ohp = try await resolve("ohp")
        XCTAssertEqual(ohp["resolution"] as? String, "confident", "\(ohp)")
        let ohpMatch = try XCTUnwrap(ohp["match"] as? [String: Any], "\(ohp)")
        XCTAssertEqual(ohpMatch["exerciseId"] as? String, "overhead_press")
        XCTAssertEqual(ohpMatch["matchedVia"] as? String, "exact")

        let chinUp = try await resolve("chin-up")
        XCTAssertEqual(chinUp["resolution"] as? String, "confident", "\(chinUp)")
        let chinMatch = try XCTUnwrap(chinUp["match"] as? [String: Any], "\(chinUp)")
        XCTAssertEqual(chinMatch["exerciseId"] as? String, "pull_up")
        XCTAssertEqual(chinMatch["matchedVia"] as? String, "exact")
        let dimensions = try XCTUnwrap(chinMatch["dimensions"] as? [[String: Any]], "\(chinUp)")
        XCTAssertEqual(dimensions.map { $0["key"] as? String }, ["grip_width", "grip_direction"])
    }
}
