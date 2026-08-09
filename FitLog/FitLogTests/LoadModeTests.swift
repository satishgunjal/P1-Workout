import XCTest
@testable import FitLog

/// Phase 4 Build 1 — pure `resolveLoadMode` + `LoadMode` + the read-time accessor.
///
/// The committed real-data fixture (`store-v8.sqlite`) contains ZERO assisted (negative-load) and
/// ZERO nil-load rows, so those branches have NO real-data coverage — these synthetic tests are the
/// ONLY proof of them (see docs/decisions.md, the coverage-gap entry).
final class LoadModeTests: XCTestCase {

    // MARK: resolveLoadMode — every branch

    func testExternalLoadKind_alwaysExternal_regardlessOfSign() {
        XCTAssertEqual(resolveLoadMode(loadKind: "external", externalLoadKg: 100), .external)
        XCTAssertEqual(resolveLoadMode(loadKind: "external", externalLoadKg: 0), .external)
        XCTAssertEqual(resolveLoadMode(loadKind: "external", externalLoadKg: -5), .external)
        XCTAssertEqual(resolveLoadMode(loadKind: "external", externalLoadKg: nil), .external)
    }

    func testExternalAdded_zero_isBodyweight() {
        XCTAssertEqual(resolveLoadMode(loadKind: "externalAdded", externalLoadKg: 0), .bodyweight)
    }

    func testExternalAdded_positive_isAdded() {
        XCTAssertEqual(resolveLoadMode(loadKind: "externalAdded", externalLoadKg: 25), .added)
        XCTAssertEqual(resolveLoadMode(loadKind: "externalAdded", externalLoadKg: 0.5), .added)
    }

    /// SYNTHETIC — no assisted row exists in the fixture; this is the only proof of the branch.
    func testExternalAdded_negative_isAssisted() {
        XCTAssertEqual(resolveLoadMode(loadKind: "externalAdded", externalLoadKg: -20), .assisted)
        XCTAssertEqual(resolveLoadMode(loadKind: "externalAdded", externalLoadKg: -0.1), .assisted)
    }

    /// SYNTHETIC — the documented nil case: reserved "no kilograms" sentinel → neutral `.external`.
    func testExternalAdded_nil_isExternal_documentedNeutralChoice() {
        XCTAssertEqual(resolveLoadMode(loadKind: "externalAdded", externalLoadKg: nil), .external)
    }

    func testUnknownLoadKind_defaultsExternal() {
        XCTAssertEqual(resolveLoadMode(loadKind: "somethingNew", externalLoadKg: 0), .external)
        XCTAssertEqual(resolveLoadMode(loadKind: "", externalLoadKg: nil), .external)
    }

    /// REVISED in Build 3b (was "resolveLoadMode NEVER returns .stack/.band"). The invariant is now
    /// narrower and still true: for the KG loadKinds (external/externalAdded) and any unrecognized
    /// value, it never returns .stack/.band — no existing kg data can be reinterpreted. .stack/.band
    /// arise ONLY from loadKind "stack"/"band" (tested in testStackLoadKind / testBandLoadKind).
    func testResolve_kgLoadKinds_neverReturnStackOrBand() {
        for kind in ["external", "externalAdded", "weird"] {
            for kg: Double? in [nil, -30, -0.001, 0, 0.001, 5, 1000] {
                let m = resolveLoadMode(loadKind: kind, externalLoadKg: kg)
                XCTAssertNotEqual(m, .stack)
                XCTAssertNotEqual(m, .band)
            }
        }
    }

    // MARK: Build 3b — the two new declared-mode branches

    func testStackLoadKind_isStack_ignoresExternalLoadKg() {
        // loadKind "stack" → .stack for ANY externalLoadKg (incl. a stray non-nil kg value).
        for kg: Double? in [nil, 0, 100, -20] {
            XCTAssertEqual(resolveLoadMode(loadKind: "stack", externalLoadKg: kg), .stack,
                           "stack ignores externalLoadKg entirely (kg=\(String(describing: kg)))")
        }
    }

    func testBandLoadKind_isBand_ignoresExternalLoadKg() {
        for kg: Double? in [nil, 0, 100, -20] {
            XCTAssertEqual(resolveLoadMode(loadKind: "band", externalLoadKg: kg), .band,
                           "band ignores externalLoadKg entirely (kg=\(String(describing: kg)))")
        }
    }

    func testLoadKindVocabulary_isTheSourceOfTruth() {
        XCTAssertEqual(LoadKind.allCases.map(\.rawValue), ["external", "externalAdded", "stack", "band"])
        XCTAssertTrue(LoadKind.isValid("stack"))
        XCTAssertTrue(LoadKind.isValid("band"))
        XCTAssertFalse(LoadKind.isValid("machine"))
    }

    // MARK: Build 3b — write-path normalizer (per-mode field invariant)

    func testNormalizedLoadFields_perMode() {
        // kg-bearing: keep kg, drop position/label.
        for mode in [LoadMode.external, .bodyweight, .added, .assisted] {
            let f = mode.normalizedLoadFields(externalLoadKg: 50, stackPosition: 9, bandLabel: "Red")
            XCTAssertEqual(f.externalLoadKg, 50)
            XCTAssertNil(f.stackPosition); XCTAssertNil(f.bandLabel)
        }
        // stack: keep position, drop kg/label.
        let s = LoadMode.stack.normalizedLoadFields(externalLoadKg: 50, stackPosition: 9, bandLabel: "Red")
        XCTAssertNil(s.externalLoadKg); XCTAssertEqual(s.stackPosition, 9); XCTAssertNil(s.bandLabel)
        // band: keep label, drop kg/position.
        let b = LoadMode.band.normalizedLoadFields(externalLoadKg: 50, stackPosition: 9, bandLabel: "Red")
        XCTAssertNil(b.externalLoadKg); XCTAssertNil(b.stackPosition); XCTAssertEqual(b.bandLabel, "Red")
    }

    // MARK: LoadMode.isKgBearing

    func testIsKgBearing() {
        XCTAssertTrue(LoadMode.external.isKgBearing)
        XCTAssertTrue(LoadMode.bodyweight.isKgBearing)
        XCTAssertTrue(LoadMode.added.isKgBearing)
        XCTAssertTrue(LoadMode.assisted.isKgBearing)
        XCTAssertFalse(LoadMode.stack.isKgBearing)
        XCTAssertFalse(LoadMode.band.isKgBearing)
    }

    func testRawValuesStable() {
        XCTAssertEqual(LoadMode.allCases.map(\.rawValue),
                       ["external", "bodyweight", "added", "assisted", "stack", "band"])
    }

    // MARK: WorkoutSet.resolvedLoadMode — stored wins, else resolves via catalog loadKind

    func testAccessor_storedModeWins() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: "bench_press",
                             externalLoadKg: 100, reps: 5, orderIndex: 0, loadMode: LoadMode.stack.rawValue,
                             stackPosition: 7)
        XCTAssertEqual(set.resolvedLoadMode, .stack, "an explicitly stored mode is honoured verbatim")
    }

    func testAccessor_nilResolvesViaCatalog_barbellIsExternal() {
        // bench_press has loadKind "external" → .external even at a positive load.
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: "bench_press",
                             externalLoadKg: 100, reps: 5, orderIndex: 0)
        XCTAssertNil(set.loadMode)
        XCTAssertEqual(set.resolvedLoadMode, .external)
    }

    func testAccessor_nilResolvesViaCatalog_pullupBodyweightAndAssisted() {
        // pull_up has loadKind "externalAdded".
        let bw = WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: "pull_up",
                            externalLoadKg: 0, reps: 8, orderIndex: 0)
        XCTAssertEqual(bw.resolvedLoadMode, .bodyweight)
        let added = WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: "pull_up",
                               externalLoadKg: 15, reps: 5, orderIndex: 0)
        XCTAssertEqual(added.resolvedLoadMode, .added)
        let assisted = WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: "pull_up",
                                  externalLoadKg: -20, reps: 8, orderIndex: 0)
        XCTAssertEqual(assisted.resolvedLoadMode, .assisted)
    }

    func testAccessor_unknownExerciseID_fallsBackExternal() {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "not_in_catalog", variationKey: "x",
                             externalLoadKg: nil, reps: 5, orderIndex: 0)
        XCTAssertEqual(set.resolvedLoadMode, .external)
    }
}
