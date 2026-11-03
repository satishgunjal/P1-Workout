import XCTest
import SwiftData
@testable import FitLog

/// The session title's exercise entries (docs/features/history.md HI7, amended 2026-11-02):
/// `VariationFormatting.sessionExerciseEntries` — one entry per exercise, its name followed by the variation parts
/// EVERY one of its sets in that session shares, in catalog dimension order, read from the `variationKey` — and the
/// exercise line `SessionFormatting.exerciseTitle` builds from them (cap 2, then "· +N more").
///
/// Sets are unattached `WorkoutSet`s: the function is pure, so no store is needed except for the custom-exercise
/// tests, which register a provider bound to their own in-memory context and clear it in tearDown.
final class SessionExerciseEntriesTests: XCTestCase {

    private var ctx: ModelContext?

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak into other suites
        ctx = nil
        super.tearDown()
    }

    /// Builds a session's sets in the order given; `orderIndex` follows that order unless an explicit one is passed.
    private struct Builder {
        var sets: [WorkoutSet] = []
        private let sessionID = UUID()

        mutating func add(_ exerciseID: String, _ variationKey: String, attributes: [String: String] = [:],
                          kind: String = "working", order: Int? = nil) {
            sets.append(WorkoutSet(sessionID: sessionID, exerciseID: exerciseID, variationKey: variationKey,
                                   attributes: attributes, externalLoadKg: 60, reps: 5,
                                   orderIndex: order ?? sets.count + 1, setKind: kind))
        }
    }

    private func labels(_ sets: [WorkoutSet]) -> [String] {
        VariationFormatting.sessionExerciseEntries(sets).map(\.label)
    }

    private func title(_ sets: [WorkoutSet]) -> String {
        SessionFormatting.exerciseTitle(labels(sets))
    }

    // The catalog's keys: dimension keys sorted alphabetically, values lowercased with underscores.
    private func bench(_ angle: String, _ equipment: String) -> String { "bench_press|angle=\(angle)|equipment=\(equipment)" }
    private func pullUp(_ width: String, _ direction: String) -> String {
        "pull_up|grip_direction=\(direction)|grip_width=\(width)"
    }
    private func ohp(_ position: String, _ equipment: String) -> String {
        "overhead_press|equipment=\(equipment)|position=\(position)"
    }

    /// Pull-ups in three grips — no part shared, so the bare name.
    private func threeGripPullUps(_ b: inout Builder) {
        b.add("pull_up", pullUp("wide", "overhand"))
        b.add("pull_up", pullUp("standard", "neutral"))
        b.add("pull_up", pullUp("narrow", "underhand"))
    }

    // MARK: - Typical sessions

    /// Four typical session shapes, exactly.
    func testOperatorsSessions_exactTitles() {
        var dumbbellWeek = Builder()
        threeGripPullUps(&dumbbellWeek)
        for angle in ["flat", "incline", "decline"] { dumbbellWeek.add("bench_press", bench(angle, "dumbbell")) }
        XCTAssertEqual(title(dumbbellWeek.sets), "Pull-up, Bench Press · Dumbbell")

        var barbellWeek = Builder()
        threeGripPullUps(&barbellWeek)
        for angle in ["flat", "incline", "decline"] { barbellWeek.add("bench_press", bench(angle, "barbell")) }
        XCTAssertEqual(title(barbellWeek.sets), "Pull-up, Bench Press · Barbell")

        var pressDay = Builder()
        threeGripPullUps(&pressDay)
        pressDay.add("overhead_press", ohp("standing", "barbell"))
        pressDay.add("overhead_press", ohp("standing", "barbell"))
        XCTAssertEqual(title(pressDay.sets), "Pull-up, Overhead Press · Standing · Barbell")

        var legDay = Builder()
        legDay.add("dip", "dip")
        legDay.add("dip", "dip")
        legDay.add("squat", "squat|bar_position=high_bar")
        legDay.add("squat", "squat|bar_position=high_bar")
        XCTAssertEqual(title(legDay.sets), "Dip, Squat · High bar")
    }

    // MARK: - The rule

    /// A part every set shares is kept; a part that differs is dropped.
    func testSharedPartKept_differingPartDropped() {
        var b = Builder()
        b.add("bench_press", bench("flat", "barbell"))
        b.add("bench_press", bench("incline", "barbell"))
        b.add("pull_up", pullUp("wide", "overhand"))
        b.add("pull_up", pullUp("wide", "neutral"))
        XCTAssertEqual(labels(b.sets), ["Bench Press · Barbell", "Pull-up · Wide"])
    }

    /// One variation throughout → every part, in full.
    func testOneVariationThroughout_everyPart() {
        var b = Builder()
        b.add("bench_press", bench("incline", "dumbbell"))
        b.add("bench_press", bench("incline", "dumbbell"))
        XCTAssertEqual(labels(b.sets), ["Bench Press · Incline · Dumbbell"])
    }

    /// No part shared → the bare name, no trailing separator.
    func testNothingShared_bareName() {
        var b = Builder()
        b.add("bench_press", bench("flat", "barbell"))
        b.add("bench_press", bench("incline", "dumbbell"))
        XCTAssertEqual(labels(b.sets), ["Bench Press"])
    }

    /// An exercise with no dimensions stays bare.
    func testDimensionlessExercise_bareName() {
        var b = Builder()
        b.add("dip", "dip")
        b.add("bench_press", bench("flat", "barbell"))
        b.add("dip", "dip")
        XCTAssertEqual(labels(b.sets), ["Dip", "Bench Press · Flat · Barbell"])
    }

    /// The label is read from the `variationKey`, never `set.attributes`: empty attributes are still labelled, and
    /// attributes that disagree with the key lose to it.
    func testEmptyAttributes_stillLabelledFromTheKey() {
        var b = Builder()
        b.add("bench_press", bench("flat", "dumbbell"), attributes: [:])
        b.add("bench_press", bench("flat", "dumbbell"), attributes: [:])
        b.add("overhead_press", ohp("seated", "dumbbell"), attributes: ["position": "Standing", "equipment": "Barbell"])
        XCTAssertEqual(labels(b.sets), ["Bench Press · Flat · Dumbbell", "Overhead Press · Seated · Dumbbell"])
    }

    /// Parts follow the CATALOG's dimension order, not the key's alphabetical order: pull-up is width then
    /// direction, overhead press position then equipment.
    func testParts_inCatalogDimensionOrder() {
        var b = Builder()
        b.add("pull_up", pullUp("narrow", "underhand"))
        b.add("overhead_press", ohp("seated", "dumbbell"))
        XCTAssertEqual(labels(b.sets), ["Pull-up · Narrow · Underhand", "Overhead Press · Seated · Dumbbell"])
    }

    /// The SET SELECTION is all of the session's sets, warm-ups included: a barbell warm-up before dumbbell working
    /// sets means equipment is not shared.
    func testWarmUpsCount_asTheSessionsSets() {
        var b = Builder()
        b.add("bench_press", bench("flat", "barbell"), kind: "warmup")
        b.add("bench_press", bench("flat", "dumbbell"))
        b.add("bench_press", bench("flat", "dumbbell"))
        XCTAssertEqual(labels(b.sets), ["Bench Press · Flat"])
    }

    /// One entry per exercise, in FIRST-APPEARANCE order by `orderIndex` — not the array's order.
    func testOneEntryPerExercise_firstAppearanceByOrderIndex() {
        var b = Builder()
        b.add("squat", "squat|bar_position=low_bar", order: 3)
        b.add("dip", "dip", order: 1)
        b.add("squat", "squat|bar_position=low_bar", order: 2)
        b.add("dip", "dip", order: 4)
        let entries = VariationFormatting.sessionExerciseEntries(b.sets)
        XCTAssertEqual(entries.map(\.exerciseID), ["dip", "squat"])
        XCTAssertEqual(entries.map(\.label), ["Dip", "Squat · Low bar"])
        XCTAssertEqual(VariationFormatting.sessionExerciseEntries([]), [])
    }

    // MARK: - Custom exercises

    private func registerCustoms(_ customs: [CustomExercise]) throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        customs.forEach(context.insert)
        try context.save()
        ctx = context
        ExerciseCatalog.registerCustomProvider { [context] in
            (try? context.fetch(FetchDescriptor<CustomExercise>())) ?? []
        }
    }

    /// A custom exercise follows the same rule, in ITS dimension order — archived as well as active; one with no
    /// dimensions stays bare.
    func testCustomExercises_sameRule_archivedIncluded() throws {
        let row = CustomExercise(
            name: "Cable Row",
            dimensionsJSON: CustomExercise.encodeDimensions([
                Dimension(key: "handle", label: "Handle", options: ["V-bar", "Wide bar"], defaultValue: "V-bar"),
                Dimension(key: "seat", label: "Seat", options: ["High", "Low"], defaultValue: "High"),
            ]),
            loadType: "machine", loadKind: "external")
        let sled = CustomExercise(name: "Sled Push", dimensionsJSON: "[]", loadType: "machine", loadKind: "external",
                                  archivedAt: Date())
        let oldPress = CustomExercise(
            name: "Old Press",
            dimensionsJSON: CustomExercise.encodeDimensions([
                Dimension(key: "grip", label: "Grip", options: ["Close", "Wide"], defaultValue: "Close"),
            ]),
            loadType: "machine", loadKind: "external", archivedAt: Date())
        try registerCustoms([row, sled, oldPress])

        func key(_ id: String, _ attrs: [String: String]) -> String {
            VariationKeyGenerator.key(exerciseID: id, attributes: attrs)
        }
        var b = Builder()
        b.add(row.id, key(row.id, ["handle": "Wide bar", "seat": "Low"]))
        b.add(row.id, key(row.id, ["handle": "V-bar", "seat": "Low"]))
        b.add(sled.id, sled.id)
        b.add(oldPress.id, key(oldPress.id, ["grip": "Wide"]))
        XCTAssertEqual(labels(b.sets), ["Cable Row · Low", "Sled Push", "Old Press · Wide"])
    }

    // MARK: - The cap

    /// Cap 2, then "· +N more", with entries that carry their parts; exercises joined by ", ".
    func testCap_twoThenMore_withLongerEntries() {
        var b = Builder()
        threeGripPullUps(&b)
        b.add("bench_press", bench("flat", "dumbbell"))
        b.add("overhead_press", ohp("standing", "barbell"))
        b.add("dip", "dip")
        XCTAssertEqual(title(b.sets), "Pull-up, Bench Press · Flat · Dumbbell · +2 more")

        var two = Builder()
        two.add("bench_press", bench("flat", "dumbbell"))
        two.add("overhead_press", ohp("standing", "barbell"))
        XCTAssertEqual(title(two.sets), "Bench Press · Flat · Dumbbell, Overhead Press · Standing · Barbell")
        XCTAssertEqual(title([]), "")
    }

    /// The cap marker comes back SEPARATELY from the names, so `SessionTitleLine` can shorten the names and never the
    /// marker; joined by one space, the two are exactly `exerciseTitle`'s text.
    func testCapMarker_comesBackSeparatelyFromTheNames() {
        let three = ["Bench Press · Flat · Barbell", "Squat · Low bar", "Deadlift · Standard"]
        let parts = SessionFormatting.exerciseTitleParts(three)
        XCTAssertEqual(parts.names, "Bench Press · Flat · Barbell, Squat · Low bar")
        XCTAssertEqual(parts.more, "· +1 more")
        XCTAssertEqual(SessionFormatting.exerciseTitle(three), "Bench Press · Flat · Barbell, Squat · Low bar · +1 more")

        XCTAssertEqual(SessionFormatting.exerciseTitleParts(three + ["Dip", "Pull-up"]).more, "· +3 more")
        let two = SessionFormatting.exerciseTitleParts(Array(three.prefix(2)))
        XCTAssertEqual(two.names, "Bench Press · Flat · Barbell, Squat · Low bar")
        XCTAssertNil(two.more, "no marker at 2 or fewer")
        let none = SessionFormatting.exerciseTitleParts([])
        XCTAssertEqual(none.names, "")
        XCTAssertNil(none.more)
    }
}
