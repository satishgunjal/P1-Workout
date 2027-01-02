import XCTest
import SwiftData
@testable import FitLog

/// History's set sheet's pure draft, `FinishedWorkoutEditDraft` (docs/features/history.md "Editing a finished
/// workout"; property P8 of "history-edit-finished-workout"), and the sheet's naming line,
/// `FinishedWorkoutEdit.namingLine`. Built from a set of each load mode — barbell, dumbbell, bodyweight as BW, Added
/// and Assisted, stack, band — the draft holds the set's kind, reps, RIR and its load in the display unit; stored back
/// with the load untouched it gives EXACTLY the set's stored `loadMode`, `externalLoadKg`, `stackPosition` and
/// `bandLabel`, also for a kg value that is not a round figure in the display unit (61.2 kg shown as 135 lbs). A
/// changed load is stored the logger's way, the bodyweight sign taken only from the mode. Every test is CODE-level;
/// the PLANT line names the change that turns it red.
///
/// The fixture: sets built in memory (never inserted — the draft reads only their values), in a finished workout's
/// session id; the unit is "lbs" unless a test says otherwise.
@MainActor
final class FinishedWorkoutEditDraftTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Fixture

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let flatDumbbell = "bench_press|angle=flat|equipment=dumbbell"
    private let pullUp = "pull_up|grip_direction=neutral|grip_width=standard"
    private let lbsPerKg = 2.20462
    private let session = UUID()

    private func set(_ key: String, exerciseID: String = "bench_press", attributes: [String: String] = [:],
                     kg: Double?, reps: Int = 8, rir: Int? = 2, kind: String = "working", mode: String?,
                     stack: Int? = nil, band: String? = nil) -> WorkoutSet {
        WorkoutSet(sessionID: session, exerciseID: exerciseID, variationKey: key, attributes: attributes,
                   externalLoadKg: kg, reps: reps, rir: rir, orderIndex: 1, setKind: kind, loadMode: mode,
                   stackPosition: stack, bandLabel: band)
    }

    /// Bench Press · Flat · Barbell, 61.2 kg × 8, RIR 2, working — 135 lbs on screen, not a round figure in kg.
    private func barbell61(unit: String = "lbs") -> FinishedWorkoutEditDraft {
        FinishedWorkoutEditDraft(set: set(flat, kg: 61.2, mode: "external"), displayUnit: unit,
                                 loadKind: "external", loadType: "dumbbell-capable")
    }

    /// A pull-up set (loadKind "externalAdded") with the signed `kg`.
    private func bodyweight(_ kg: Double, mode: String) -> FinishedWorkoutEditDraft {
        FinishedWorkoutEditDraft(set: set(pullUp, exerciseID: "pull_up", kg: kg, reps: 6, mode: mode),
                                 displayUnit: "lbs", loadKind: "externalAdded", loadType: "bodyweight")
    }

    private func stack7() -> FinishedWorkoutEditDraft {
        FinishedWorkoutEditDraft(set: set("lat_pulldown", exerciseID: "lat_pulldown", kg: nil, reps: 10,
                                          mode: "stack", stack: 7),
                                 displayUnit: "lbs", loadKind: "stack", loadType: "stack")
    }

    private func bandGreen() -> FinishedWorkoutEditDraft {
        FinishedWorkoutEditDraft(set: set("band_row", exerciseID: "band_row", kg: nil, reps: 12, mode: "band",
                                          band: "Green"),
                                 displayUnit: "lbs", loadKind: "band", loadType: "band")
    }

    private func fields(_ mode: String, _ kg: Double?, _ stack: Int?, _ band: String?, reps: Int, kind: String = "working",
                        rir: Int?) -> FinishedWorkoutEditDraft.StoredFields {
        .init(loadMode: mode, externalLoadKg: kg, stackPosition: stack, bandLabel: band, reps: reps, setKind: kind,
              rir: rir)
    }

    // MARK: - 1 Built from a barbell set

    /// PLANT: build the weight from the kg without `toDisplay`, or start with `loadTouched` true → RED.
    func testBarbell_builtFromTheSet_holdsItsValuesInTheDisplayUnit() {
        let d = barbell61()
        XCTAssertEqual(d.style, .barbell)
        XCTAssertEqual(d.weightDisplay, 135)
        XCTAssertEqual(d.weightText, "135")
        XCTAssertEqual(d.reps, 8)
        XCTAssertEqual(d.rir, 2)
        XCTAssertEqual(d.setKind, "working")
        XCTAssertFalse(d.loadTouched)
    }

    // MARK: - 2 The untouched load is stored exactly

    /// P8 — only the reps changed, and the weight field committed with its own text: the load is the stored 61.2 kg,
    /// EXACTLY. PLANT: re-read the kg from the rounded "135" (`fromDisplay(135)` = 61.235…) → RED.
    func testBarbell_untouchedLoad_storesTheOriginal61Point2Exactly() {
        var d = barbell61()
        d.stepReps(by: 1)
        d.setWeightText("135")
        XCTAssertFalse(d.loadTouched, "a text that is the current value changes nothing")
        let f = d.storedFields()
        XCTAssertEqual(f, fields("external", 61.2, nil, nil, reps: 9, rir: 2))
        XCTAssertEqual(f.externalLoadKg, 61.2, "exactly the stored kg, no accuracy")
    }

    // MARK: - 3 Changing the weight

    /// PLANT: step by 1, let a text below 0 through, or store a touched weight as the original → RED.
    func testBarbell_stepAndText_changeTheLoad_badTextChangesNothing() throws {
        var d = barbell61()
        d.stepWeight(by: d.weightStep)
        XCTAssertEqual(d.weightDisplay, 135.5)
        XCTAssertTrue(d.loadTouched)
        XCTAssertEqual(try XCTUnwrap(d.storedFields().externalLoadKg), 135.5 / lbsPerKg, accuracy: 1e-9)
        XCTAssertEqual(d.storedFields().loadMode, "external")

        d.setWeightText("140,5")
        XCTAssertEqual(d.weightDisplay, 140.5, "a comma reads as a point")
        for bad in ["abc", "", "-5"] {
            d.setWeightText(bad)
            XCTAssertEqual(d.weightDisplay, 140.5, "'\(bad)' leaves the weight as it was")
        }
        XCTAssertEqual(try XCTUnwrap(d.storedFields().externalLoadKg), 140.5 / lbsPerKg, accuracy: 1e-9)

        var zero = FinishedWorkoutEditDraft(set: set(flat, kg: 0, mode: "external"), displayUnit: "lbs",
                                            loadKind: "external", loadType: "dumbbell-capable")
        zero.stepWeight(by: -zero.weightStep)
        XCTAssertEqual(zero.weightDisplay, 0, "never below 0")
        XCTAssertFalse(zero.loadTouched, "nothing changed")

        var kg = barbell61(unit: "kg")
        XCTAssertEqual(kg.weightStep, 0.25)
        XCTAssertEqual(kg.weightText, "61.25")
        kg.setWeightText(kg.weightText)
        XCTAssertFalse(kg.loadTouched, "the field's own text changes nothing")
        XCTAssertEqual(kg.storedFields().externalLoadKg, 61.2)
    }

    // MARK: - 4 Dumbbell from the key

    /// PLANT: read Dumbbell from `set.attributes` → RED (the attributes deliberately say Barbell).
    func testDumbbell_readFromTheKey_neverTheAttributes() {
        let s = set(flatDumbbell, attributes: ["equipment": "Barbell"], kg: 22.7, mode: "external")
        let d = FinishedWorkoutEditDraft(set: s, displayUnit: "lbs", loadKind: "external", loadType: "dumbbell-capable")
        XCTAssertEqual(d.style, .dumbbell)
        XCTAssertEqual(d.weightDisplay, 50)
        let f = d.storedFields()
        XCTAssertEqual(f.loadMode, "external")
        XCTAssertEqual(f.externalLoadKg, 22.7)
        XCTAssertNil(f.stackPosition)
        XCTAssertNil(f.bandLabel)

        XCTAssertEqual(FinishedWorkoutEditDraft.entryStyle(loadKind: "external", loadType: "dumbbell-capable",
                                                           variationKey: flat), .barbell)
        XCTAssertEqual(FinishedWorkoutEditDraft.entryStyle(loadKind: "external", loadType: "barbell",
                                                           variationKey: "mystery_lift"), .barbell)
    }

    // MARK: - 5–7 Bodyweight built from the set

    /// PLANT: build BW with a magnitude, or store it as anything but ("bodyweight", 0) → RED.
    func testBodyweight_BW_builtAndStoredUnchanged() {
        let d = bodyweight(0, mode: "bodyweight")
        XCTAssertEqual(d.style, .bodyweight)
        XCTAssertEqual(d.bodyweightMode, .bodyweight)
        XCTAssertEqual(d.magnitudeDisplay, 0)
        XCTAssertEqual(d.magnitudeText, "")
        XCTAssertEqual(d.storedFields(), fields("bodyweight", 0, nil, nil, reps: 6, rir: 2))
    }

    /// PLANT: re-read the untouched kg from "25" (`fromDisplay(25)` = 11.339…) → RED.
    func testBodyweight_added_builtAndStoredUnchangedExactly() {
        let d = bodyweight(11.3, mode: "added")
        XCTAssertEqual(d.bodyweightMode, .added)
        XCTAssertEqual(d.magnitudeDisplay, 25)
        XCTAssertEqual(d.magnitudeText, "25")
        XCTAssertEqual(d.storedFields(), fields("added", 11.3, nil, nil, reps: 6, rir: 2))
        XCTAssertEqual(d.storedFields().externalLoadKg, 11.3)
    }

    /// PLANT: build the magnitude without `abs`, or store the untouched kg re-read → RED.
    func testBodyweight_assisted_builtWithAPositiveMagnitude_storedUnchangedExactly() {
        let d = bodyweight(-9.1, mode: "assisted")
        XCTAssertEqual(d.bodyweightMode, .assisted)
        XCTAssertEqual(d.magnitudeDisplay, 20, "positive: the sign is the mode's")
        XCTAssertEqual(d.magnitudeText, "20")
        XCTAssertEqual(d.storedFields(), fields("assisted", -9.1, nil, nil, reps: 6, rir: 2))
        XCTAssertEqual(d.storedFields().externalLoadKg, -9.1)
    }

    // MARK: - 8–10 Bodyweight changed

    /// P8 — Assisted with 20 lbs is a NEGATIVE kg and the mode "assisted". PLANT: drop the sign → RED.
    func testBodyweight_fromBW_assisted20_isNegative() throws {
        var d = bodyweight(0, mode: "bodyweight")
        d.setBodyweightMode(.assisted)
        d.setMagnitudeText("20")
        let f = d.storedFields()
        XCTAssertEqual(f.loadMode, "assisted")
        let kg = try XCTUnwrap(f.externalLoadKg)
        XCTAssertLessThan(kg, 0)
        XCTAssertEqual(kg, -20 / lbsPerKg, accuracy: 1e-9)
        XCTAssertNil(f.stackPosition)
        XCTAssertNil(f.bandLabel)
    }

    /// PLANT: let BW keep the magnitude in the stored kg → RED.
    func testBodyweight_fromAssisted_BW_isZero() {
        var d = bodyweight(-9.1, mode: "assisted")
        d.setBodyweightMode(.bodyweight)
        XCTAssertEqual(d.storedFields(), fields("bodyweight", 0, nil, nil, reps: 6, rir: 2))
    }

    /// P10's sign rule — Added with no typing is the positive 20; a typed "-10" is refused (the sign comes ONLY from
    /// the mode); back to Assisted is negative again. PLANT: take a sign from typed text → RED.
    func testBodyweight_signComesOnlyFromTheMode() throws {
        var d = bodyweight(-9.1, mode: "assisted")
        d.setBodyweightMode(.added)
        XCTAssertEqual(d.storedFields().loadMode, "added")
        XCTAssertEqual(try XCTUnwrap(d.storedFields().externalLoadKg), 20 / lbsPerKg, accuracy: 1e-9)

        d.setMagnitudeText("-10")
        XCTAssertEqual(d.magnitudeDisplay, 20, "'-10' is refused")
        XCTAssertEqual(d.storedFields().loadMode, "added")
        XCTAssertEqual(try XCTUnwrap(d.storedFields().externalLoadKg), 20 / lbsPerKg, accuracy: 1e-9)

        d.setBodyweightMode(.assisted)
        XCTAssertEqual(d.storedFields().loadMode, "assisted")
        XCTAssertEqual(try XCTUnwrap(d.storedFields().externalLoadKg), -20 / lbsPerKg, accuracy: 1e-9)
    }

    // MARK: - 11 Stack

    /// P8 — stack 7 is `stackPosition` 7 and no kg. PLANT: write kg for a stack set, or let it go below 1 → RED.
    func testStack_positionStoredWithNoKg_neverBelow1() {
        var d = stack7()
        XCTAssertEqual(d.style, .stack)
        XCTAssertEqual(d.stackPosition, 7)
        XCTAssertEqual(d.storedFields(), fields("stack", nil, 7, nil, reps: 10, rir: 2))

        d.stepStack(by: 1)
        XCTAssertEqual(d.stackPosition, 8)
        XCTAssertEqual(d.storedFields(), fields("stack", nil, 8, nil, reps: 10, rir: 2))

        d.stepStack(by: -20)
        XCTAssertEqual(d.stackPosition, 1)
        XCTAssertNil(d.storedFields().externalLoadKg)
    }

    // MARK: - 12 Band

    /// P8 — band "Green" is `bandLabel` "Green" and no kg; a label of spaces only cannot be saved. PLANT: store the
    /// label untrimmed, write kg for a band set, or let an empty label save → RED.
    func testBand_labelStoredTrimmedWithNoKg_spacesOnlyCannotSave() {
        var d = bandGreen()
        XCTAssertEqual(d.style, .band)
        XCTAssertEqual(d.storedFields(), fields("band", nil, nil, "Green", reps: 12, rir: 2))
        XCTAssertTrue(d.canSave)

        d.setBandLabel("Blue ")
        XCTAssertEqual(d.storedFields(), fields("band", nil, nil, "Blue", reps: 12, rir: 2))

        for empty in ["   ", ""] {
            d.setBandLabel(empty)
            XCTAssertFalse(d.canSave, "'\(empty)' cannot be saved")
        }

        let others = [barbell61(),
                      FinishedWorkoutEditDraft(set: set(flatDumbbell, kg: 22.7, mode: "external"), displayUnit: "lbs",
                                               loadKind: "external", loadType: "dumbbell-capable"),
                      bodyweight(0, mode: "bodyweight"), stack7()]
        for other in others {
            XCTAssertTrue(other.canSave, "\(other.style) can always be saved")
        }
    }

    // MARK: - 13 Kind and RIR alone

    /// PLANT: let the kind or RIR touch the load, make the selected chip re-select, or let reps go below 1 → RED.
    func testKindAndRIR_changeAlone_loadUnchanged() {
        var d = barbell61()
        d.setKind = "warmup"
        d.toggleRIR(2)
        XCTAssertNil(d.rir, "tapping the selected RIR clears it")
        d.toggleRIR(4)
        XCTAssertEqual(d.rir, 4)
        let f = d.storedFields()
        XCTAssertEqual(f.setKind, "warmup")
        XCTAssertEqual(f.rir, 4)
        XCTAssertEqual(f.externalLoadKg, 61.2)
        XCTAssertFalse(d.loadTouched)

        d.stepReps(by: -20)
        XCTAssertEqual(d.reps, 1, "never below 1")
    }

    /// The Add draft (a later slice): the same values, with no RIR. PLANT: carry the RIR → RED.
    func testAddingAfter_sameValues_noRIR() {
        let d = FinishedWorkoutEditDraft(addingAfter: set(flat, kg: 61.2, mode: "external"), displayUnit: "lbs",
                                         loadKind: "external", loadType: "dumbbell-capable")
        XCTAssertEqual(d.storedFields(), fields("external", 61.2, nil, nil, reps: 8, rir: nil))
    }

    // MARK: - 14 The naming line

    /// PLANT: join with a hyphen, keep an empty variation, or drop the set number → RED.
    func testNamingLine_fourCases() {
        XCTAssertEqual(FinishedWorkoutEdit.namingLine(exerciseName: "Bench Press", variation: "Flat · Barbell",
                                                      setNumber: 1), "Bench Press · Flat · Barbell · Set 1")
        XCTAssertEqual(FinishedWorkoutEdit.namingLine(exerciseName: "Dip", variation: "", setNumber: 2), "Dip · Set 2")
        XCTAssertEqual(FinishedWorkoutEdit.namingLine(exerciseName: "Bench Press", variation: "Flat · Barbell",
                                                      setNumber: nil), "Bench Press · Flat · Barbell")
        XCTAssertEqual(FinishedWorkoutEdit.namingLine(exerciseName: "Dip", variation: "", setNumber: nil), "Dip")
    }
}
