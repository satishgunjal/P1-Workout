import XCTest
import SwiftData
@testable import FitLog

/// The Progress overview row's variation (docs/features/progress.md PR1): `ProgressUI.chosenVariationKey` — among an
/// exercise's working sets of finished sessions inside the range, the variationKey with the most sets; a tie goes to
/// the catalog default, then to the most recent; nothing in range → the default — and `ProgressUI.chosenAttributes`,
/// which the row's subtitle and the detail's initial pickers read.
///
/// Sets are unattached `WorkoutSet`s: the chooser is pure, so no store is needed except for the custom-exercise test,
/// which registers a provider bound to its own in-memory context and clears it in tearDown.
final class ProgressChosenVariationTests: XCTestCase {

    private var ctx: ModelContext?
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let finished = UUID()
    private let active = UUID()

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak into other suites
        ctx = nil
        super.tearDown()
    }

    private func exercise(_ id: String) throws -> ExerciseDefinition {
        try XCTUnwrap(ExerciseCatalog.exercise(id: id), "\(id) is in the catalog")
    }

    private func set(_ exerciseID: String, _ variationKey: String, daysAgo: Int, kind: String = "working",
                     session: UUID? = nil) -> WorkoutSet {
        WorkoutSet(sessionID: session ?? finished, exerciseID: exerciseID, variationKey: variationKey, attributes: [:],
                   externalLoadKg: 60, reps: 5, orderIndex: 1, setKind: kind,
                   loggedAt: now.addingTimeInterval(-Double(daysAgo) * 86_400))
    }

    private func sets(_ exerciseID: String, _ variationKey: String, daysAgo: [Int], kind: String = "working",
                      session: UUID? = nil) -> [WorkoutSet] {
        daysAgo.map { set(exerciseID, variationKey, daysAgo: $0, kind: kind, session: session) }
    }

    private func chosen(_ ex: ExerciseDefinition, _ sets: [WorkoutSet], _ range: ProgressRange) -> String {
        ProgressUI.chosenVariationKey(for: ex, sets: sets, finishedSessionIDs: [finished],
                                      range: range.interval(now: now))
    }

    // The catalog's keys: dimension keys sorted alphabetically, values lowercased with underscores.
    private let lowBar = "squat|bar_position=low_bar"        // the catalog default
    private let highBar = "squat|bar_position=high_bar"
    private let front = "squat|bar_position=front"
    private let standardNeutral = "pull_up|grip_direction=neutral|grip_width=standard"   // the catalog default
    private let narrowNeutral = "pull_up|grip_direction=neutral|grip_width=narrow"

    // MARK: - The rule

    /// The variation with the most sets in the range wins — High bar over the Low bar default.
    func testMostSets_wins() throws {
        let squat = try exercise("squat")
        let log = sets("squat", highBar, daysAgo: [3, 10, 20]) + sets("squat", lowBar, daysAgo: [5])
        XCTAssertEqual(chosen(squat, log, .threeMonths), highBar)
    }

    /// A tie that includes the catalog default goes to the default, even when the other variation is more recent.
    func testTie_withTheDefault_goesToTheDefault() throws {
        let squat = try exercise("squat")
        let log = sets("squat", lowBar, daysAgo: [30, 40]) + sets("squat", highBar, daysAgo: [2, 5])
        XCTAssertEqual(chosen(squat, log, .threeMonths), lowBar)
    }

    /// A tie without the default goes to the tied variation logged most recently — whichever order the sets come in.
    func testTie_withoutTheDefault_goesToTheMostRecent() throws {
        let squat = try exercise("squat")
        let highNewer = sets("squat", front, daysAgo: [20, 30]) + sets("squat", highBar, daysAgo: [2, 40])
            + sets("squat", lowBar, daysAgo: [10])
        XCTAssertEqual(chosen(squat, highNewer, .threeMonths), highBar)
        let frontNewer = sets("squat", highBar, daysAgo: [20, 30]) + sets("squat", front, daysAgo: [1, 40])
            + sets("squat", lowBar, daysAgo: [10])
        XCTAssertEqual(chosen(squat, frontNewer, .threeMonths), front)
        XCTAssertEqual(chosen(squat, frontNewer.reversed(), .threeMonths), front, "the input order never decides")
    }

    /// No set in the range → the catalog default, so the row still reads "No data in range"; no set at all, the same.
    func testNothingInRange_theDefault() throws {
        let squat = try exercise("squat")
        XCTAssertEqual(chosen(squat, sets("squat", highBar, daysAgo: [120, 200]), .threeMonths), lowBar)
        XCTAssertEqual(chosen(squat, [], .threeMonths), lowBar)
        XCTAssertEqual(chosen(squat, [], .all), lowBar)
    }

    /// The range changes the answer: High bar inside 3M; Low bar, trained more often but only before then, over 1Y
    /// and all time.
    func testRange_changesTheAnswer() throws {
        let squat = try exercise("squat")
        let log = sets("squat", highBar, daysAgo: [20]) + sets("squat", lowBar, daysAgo: [150, 240])
        XCTAssertEqual(chosen(squat, log, .threeMonths), highBar)
        XCTAssertEqual(chosen(squat, log, .oneYear), lowBar)
        XCTAssertEqual(chosen(squat, log, .all), lowBar)
    }

    /// One stray set in the default grip — the most recent one — does not take the row from the grip trained.
    func testOneStrayDefaultSet_doesNotTakeOver() throws {
        let pullUp = try exercise("pull_up")
        let log = sets("pull_up", narrowNeutral, daysAgo: [5, 12, 19, 26]) + sets("pull_up", standardNeutral, daysAgo: [1])
        XCTAssertEqual(chosen(pullUp, log, .threeMonths), narrowNeutral)
    }

    /// Dip has no dimensions: its one key, with sets or without, and no attributes.
    func testDip_noDimensions() throws {
        let dip = try exercise("dip")
        XCTAssertEqual(chosen(dip, sets("dip", "dip", daysAgo: [3, 8]), .threeMonths), "dip")
        XCTAssertEqual(chosen(dip, [], .threeMonths), "dip")
        XCTAssertEqual(ProgressUI.chosenAttributes(for: dip, variationKey: "dip"), [:])
    }

    /// A custom exercise follows the same rule, in its own dimensions.
    func testCustomExercise_sameRule() throws {
        let row = CustomExercise(
            name: "Cable Row",
            dimensionsJSON: CustomExercise.encodeDimensions([
                Dimension(key: "handle", label: "Handle", options: ["V-bar", "Wide bar"], defaultValue: "V-bar"),
                Dimension(key: "seat", label: "Seat", options: ["High", "Low"], defaultValue: "High"),
            ]),
            loadType: "machine", loadKind: "external")
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        context.insert(row)
        try context.save()
        ctx = context
        ExerciseCatalog.registerCustomProvider { [context] in
            (try? context.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
        let ex = try exercise(row.id)
        let trained = VariationKeyGenerator.key(exerciseID: row.id, attributes: ["handle": "Wide bar", "seat": "Low"])
        let fallback = VariationKeyGenerator.key(exerciseID: row.id, attributes: ["handle": "V-bar", "seat": "High"])
        XCTAssertEqual(ProgressUI.defaultVariationKey(ex), fallback)
        let log = sets(row.id, trained, daysAgo: [4, 9]) + sets(row.id, fallback, daysAgo: [2])
        XCTAssertEqual(chosen(ex, log, .threeMonths), trained)
        XCTAssertEqual(chosen(ex, [], .threeMonths), fallback)
        XCTAssertEqual(ProgressUI.chosenAttributes(for: ex, variationKey: trained), ["handle": "Wide bar", "seat": "Low"])
    }

    /// An active session's sets never count — only finished sessions' do.
    func testActiveSessionsSets_ignored() throws {
        let squat = try exercise("squat")
        let log = sets("squat", highBar, daysAgo: [10]) + sets("squat", front, daysAgo: [1, 1, 1], session: active)
        XCTAssertEqual(chosen(squat, log, .threeMonths), highBar)
    }

    /// Warm-ups never count — only working sets do.
    func testWarmUps_ignored() throws {
        let squat = try exercise("squat")
        let log = sets("squat", highBar, daysAgo: [10]) + sets("squat", front, daysAgo: [3, 3, 3], kind: "warmup")
        XCTAssertEqual(chosen(squat, log, .threeMonths), highBar)
    }

    // MARK: - The chosen variation's attributes (the row's subtitle, the detail's initial pickers)

    /// Read from the key: the row's subtitle and the detail open on the grip trained, not the default.
    func testChosenAttributes_readFromTheKey() throws {
        let pullUp = try exercise("pull_up")
        let attrs = ProgressUI.chosenAttributes(for: pullUp, variationKey: narrowNeutral)
        XCTAssertEqual(attrs, ["grip_width": "Narrow", "grip_direction": "Neutral"])
        XCTAssertEqual(ProgressUI.variationSubtitle(exercise: pullUp, attributes: attrs), "Narrow · Neutral")
        XCTAssertEqual(VariationKeyGenerator.key(exerciseID: "pull_up", attributes: attrs), narrowNeutral,
                       "the detail's key, rebuilt from its pickers, is the row's key")
    }
}
