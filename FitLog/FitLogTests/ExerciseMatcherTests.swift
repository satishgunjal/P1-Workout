import XCTest
@testable import FitLog

/// Phase 5.2 Build 7e — the phonetic exercise matcher (agent-layer LOCKED #6). PURE, no store, no network.
/// Every case from the 7e investigation table is pinned here, with the LAYER that produced it asserted, so
/// a later change that breaks one is attributable to Soundex vs Levenshtein vs the exact gate.
final class ExerciseMatcherTests: XCTestCase {

    typealias C = ExerciseMatcher.Candidate

    /// The operator's real catalog: the six bundled + three custom (one archived, for that test).
    private let candidates: [C] = [
        C(id: "bench_press", name: "Bench Press", isArchived: false),
        C(id: "squat", name: "Squat", isArchived: false),
        C(id: "deadlift", name: "Deadlift", isArchived: false),
        C(id: "overhead_press", name: "Overhead Press", isArchived: false),
        C(id: "pull_up", name: "Pull-up", isArchived: false),
        C(id: "dip", name: "Dip", isArchived: false),
        C(id: "custom_row", name: "Barbell Row", isArchived: false),
        C(id: "custom_legpress", name: "Leg Press", isArchived: false),
        C(id: "custom_band", name: "Pull-up Assist Band", isArchived: false),
        C(id: "custom_old", name: "Old Machine", isArchived: true),
    ]

    private func assertConfident(_ input: String, _ id: String, via: ExerciseMatcher.Layer,
                                 file: StaticString = #filePath, line: UInt = #line) {
        switch ExerciseMatcher.match(input, in: candidates) {
        case .confident(let c, let v):
            XCTAssertEqual(c.id, id, "'\(input)' → wrong exercise", file: file, line: line)
            XCTAssertEqual(v, via, "'\(input)' → wrong layer", file: file, line: line)
        default:
            XCTFail("'\(input)' expected confident \(id), got \(ExerciseMatcher.match(input, in: candidates))",
                    file: file, line: line)
        }
    }

    // MARK: - The investigation cases, with the layer that produced each

    func testDictationCases_resolve_withAttributableLayer() {
        assertConfident("deep", "dip", via: .soundex)          // D100 unique
        assertConfident("squad", "squat", via: .soundex)       // S300
        assertConfident("Scott", "squat", via: .soundex)       // S300 (edit distance is only 0.40 here)
        assertConfident("deadly", "deadlift", via: .levenshtein) // Soundex misses (D340≠D341); sim 0.62
        assertConfident("bench press", "bench_press", via: .exact) // correct full name → exact gate
    }

    func testNonExercise_dictation_misses() {
        // "rep range" is a concept, not an exercise — both dictations must MISS, not match an exercise.
        XCTAssertEqual(ExerciseMatcher.match("rap range", in: candidates), .miss)
        XCTAssertEqual(ExerciseMatcher.match("rape range", in: candidates), .miss)
    }

    // MARK: - The near-collision that actually failed

    func testDeep_resolvesToDip_notDeadlift() {
        // THE case: Coach answered about deadlift. Soundex maps deep→dip uniquely (D100); deadlift is D341.
        assertConfident("deep", "dip", via: .soundex)
        XCTAssertEqual(ExerciseMatcher.soundex("deep"), "D100")
        XCTAssertEqual(ExerciseMatcher.soundex("dip"), "D100")
        XCTAssertEqual(ExerciseMatcher.soundex("deadlift"), "D341", "deep does NOT share deadlift's code")
        // Levenshtein would ALSO prefer dip (it is length-penalised) — deadlift is not even a contender.
        XCTAssertGreaterThan(ExerciseMatcher.similarity("deep", "dip"),
                             ExerciseMatcher.similarity("deep", "deadlift"))
    }

    // MARK: - Controls: every correct spelling resolves to itself

    func testControls_resolveToThemselves() {
        assertConfident("dip", "dip", via: .exact)
        assertConfident("squat", "squat", via: .exact)
        assertConfident("deadlift", "deadlift", via: .exact)
        assertConfident("bench press", "bench_press", via: .exact)
        assertConfident("overhead press", "overhead_press", via: .exact)
        assertConfident("pull-up", "pull_up", via: .exact)   // NOT the custom "Pull-up Assist Band"
    }

    // MARK: - Ambiguity returns candidates, never a pick

    func testSharedToken_isAmbiguous_notAPick() {
        // "pull" is in BOTH Pull-up and Pull-up Assist Band (P400) → the model must ASK.
        guard case .ambiguous(let cands) = ExerciseMatcher.match("pull", in: candidates) else {
            return XCTFail("'pull' must be ambiguous, got \(ExerciseMatcher.match("pull", in: candidates))")
        }
        XCTAssertEqual(Set(cands.map(\.id)), ["pull_up", "custom_band"])
    }

    // MARK: - Custom + archived

    func testArchived_resolves_andIsFlagged() {
        switch ExerciseMatcher.match("old machine", in: candidates) {
        case .confident(let c, _):
            XCTAssertEqual(c.id, "custom_old")
            XCTAssertTrue(c.isArchived, "an archived exercise resolves and is flagged archived")
        default:
            XCTFail("archived custom should resolve by name")
        }
    }

    func testCustom_resolvesByName_notAPressCollision() {
        assertConfident("barbell row", "custom_row", via: .exact)
        // "Leg Press" must resolve to the custom, NOT Bench/Overhead Press despite the shared "press".
        assertConfident("leg press", "custom_legpress", via: .exact)
    }

    // MARK: - Joined-exact layer: spaced/cased variants of a single-token name (the "dead lift" fix)

    func testJoinedExact_spacedVariantsOfDeadlift_resolveConfident() {
        // THE on-device failure: "Deadlift" is one token, so a spaced/cased input never reached it. The
        // joined-exact layer (space-stripped compare) now resolves the whole spacing class.
        assertConfident("dead lift", "deadlift", via: .exact)
        assertConfident("DeadLift", "deadlift", via: .exact)
        assertConfident("dead-lift", "deadlift", via: .exact)
        assertConfident("DEAD LIFT", "deadlift", via: .exact)
        // The inverse also holds: a spaceless input for a two-word name resolves (bench press ↔ benchpress).
        assertConfident("benchpress", "bench_press", via: .exact)
    }

    func testJoinedExact_doesNotRegressExistingContract() {
        // Multi-word correct name still resolves (Layer 0 exact, before the joined layer).
        assertConfident("bench press", "bench_press", via: .exact)
        // A single-token typo still resolves via the fuzzy layers, UNCHANGED (Soundex D341 == deadlift).
        switch ExerciseMatcher.match("dedlift", in: candidates) {
        case .confident(let c, _): XCTAssertEqual(c.id, "deadlift", "typo still resolves to deadlift")
        default: XCTFail("'dedlift' should resolve confident to deadlift")
        }
        // Shared token stays AMBIGUOUS — the joined layer does not collapse "press" to one exercise. All three
        // "…Press" candidates (incl. the custom Leg Press) share the Soundex "press" token, so the model asks.
        guard case .ambiguous(let cands) = ExerciseMatcher.match("press", in: candidates) else {
            return XCTFail("'press' must stay ambiguous, got \(ExerciseMatcher.match("press", in: candidates))")
        }
        XCTAssertEqual(Set(cands.map(\.id)), ["bench_press", "overhead_press", "custom_legpress"])
        // A genuine non-exercise still misses.
        XCTAssertEqual(ExerciseMatcher.match("banana", in: candidates), .miss)
    }

    func testJoinedExact_collisionIsAmbiguous_notAWrongPick() {
        // Two candidates sharing a JOINED form ("deadlift") + an input that Layer-0-matches NEITHER (odd
        // internal spacing) → the joined layer must return AMBIGUOUS, never a wrong confident pick.
        let colliding: [C] = [
            C(id: "bundled_deadlift", name: "Deadlift", isArchived: false),      // joined "deadlift"
            C(id: "custom_dead_lift", name: "Dead Lift", isArchived: false),     // joined "deadlift"
        ]
        guard case .ambiguous(let cands) = ExerciseMatcher.match("de adlift", in: colliding) else {
            return XCTFail("a joined collision must be ambiguous, got \(ExerciseMatcher.match("de adlift", in: colliding))")
        }
        XCTAssertEqual(Set(cands.map(\.id)), ["bundled_deadlift", "custom_dead_lift"])
    }

    // MARK: - Boundaries validated against the measured numbers

    func testBoundaries_matchTheInvestigation() {
        // deadly→deadlift: over the confident floor with a wide gap → confident (via Levenshtein).
        XCTAssertGreaterThanOrEqual(ExerciseMatcher.similarity("deadly", "deadlift"),
                                    ExerciseMatcher.confidentSimilarity)
        // rap/rape sit below the miss ceiling → miss (a safe band under deadly's 0.62).
        XCTAssertLessThan(ExerciseMatcher.similarity("rap", "row"), ExerciseMatcher.missSimilarityCeiling)
        XCTAssertLessThan(ExerciseMatcher.similarity("rape", "barbell"), ExerciseMatcher.missSimilarityCeiling)
    }

    // MARK: - Determinism (the 7a discipline — the multi-process runs are driven by the build)

    func testDeterministic_sameInputSameResult() {
        for _ in 0..<50 {
            XCTAssertEqual(ExerciseMatcher.match("deep", in: candidates),
                           .confident(C(id: "dip", name: "Dip", isArchived: false), via: .soundex))
            XCTAssertEqual(ExerciseMatcher.match("pull", in: candidates),
                           ExerciseMatcher.match("pull", in: candidates))
        }
    }
}
