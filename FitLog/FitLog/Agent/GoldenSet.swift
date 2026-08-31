import Foundation

/// The golden set (agent-layer component #19, Phase 5.2 Build 11): a FIXED list of questions with
/// known-good answers, run on demand so a model/prompt change can be MEASURED rather than guessed. It is
/// the fourth swap-safety mechanism (the other three — config-driven model id, per-turn stamps, provider
/// capabilities — already exist; see agent-layer.md "Forward compatibility").
///
/// **Where it lives: a versioned BUNDLED JSON ASSET, not a `@Model`** (the `exercise-catalog.json`
/// precedent). A new model would mean schema v13 + a fixture + a migration test + a backup DTO, and v13 is
/// allocated to 5.5's rollups; the golden CASES are static REFERENCE data (question + known-good +
/// provenance), not user data — exactly what a bundled catalog is for. Editable as data, versioned, no
/// migration. See `docs/decisions.md` 2026-08-25 (Build 11).
struct GoldenCase: Codable, Identifiable, Equatable {
    /// Stable id (used to pair a run's answer back to its case); also the screenshot/test handle.
    let id: String
    /// The question sent to Coach verbatim.
    let question: String
    /// The KNOWN-CORRECT behaviour, in prose — what a good answer does, and (often) what a WRONG one did
    /// on the device turn this case was seeded from. Read side-by-side against a new answer (Q10: manual).
    let knownGood: String
    /// Where the case came from — a real device turn and the build that recorded it.
    let source: String
}

struct GoldenSet: Codable, Equatable {
    let version: String
    let cases: [GoldenCase]
}

/// Loads and exposes the bundled golden set. Mirrors `ExerciseCatalog`'s bundled-asset loading exactly
/// (fatalError on a missing/corrupt asset — it is a BUILD defect, never a runtime condition to handle).
enum GoldenSetCatalog {
    private static let resourceName = "golden-set"

    static let shared: GoldenSet = load()
    static var version: String { shared.version }
    static var cases: [GoldenCase] { shared.cases }

    /// Thrown when the `GOLDEN_CASE` single-case filter names an id that no case matches. A bad id must FAIL
    /// the run loudly — never degrade to a silent empty run (which would look like a clean pass).
    struct UnknownCaseID: Error, CustomStringConvertible {
        let id: String
        var description: String { "GOLDEN_CASE '\(id)' matched no golden case" }
    }

    /// Pure case selection for the harness's single-case filter (`GOLDEN_CASE`). Kept a pure function so the
    /// three branches are unit-tested without a run:
    /// - `caseID` nil or empty (after trimming) → ALL cases (the default path, byte-for-byte unchanged).
    /// - `caseID` matching exactly one case → just that case (run one case in isolation, N times, for a
    ///   frequency read on the two 5.3 prompt-adherence findings).
    /// - `caseID` set but matching none → THROWS `UnknownCaseID`; never returns `[]`.
    static func filteredCases(all: [GoldenCase], caseID: String?) throws -> [GoldenCase] {
        let trimmed = (caseID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        let matches = all.filter { $0.id == trimmed }
        guard !matches.isEmpty else { throw UnknownCaseID(id: trimmed) }
        return matches
    }

    /// A rough PER-CASE token estimate, from observed multi-step device runs, used ONLY to preview the
    /// cost of a run before it starts (`GoldenTokenEstimate`). Not a measurement — the real per-turn
    /// tokens are recorded per case when a run actually happens.
    static let estimatedTokensPerCase = (input: 15_000, output: 2_000, reasoning: 3_000)

    static func load() -> GoldenSet {
        guard let url = Bundle(for: GoldenSetBundleToken.self)
            .url(forResource: resourceName, withExtension: "json") else {
            fatalError("[FitLog] golden-set.json is missing from the app bundle — a build defect (the JSON "
                + "asset must be in Copy Bundle Resources).")
        }
        do {
            return try JSONDecoder().decode(GoldenSet.self, from: Data(contentsOf: url))
        } catch {
            fatalError("[FitLog] Failed to decode golden-set.json: \(error). A build defect.")
        }
    }
}

/// Locates the app bundle for `Bundle(for:)` (the `CatalogBundleToken` pattern — more robust than
/// `Bundle.main` under a non-hosted test runner).
private final class GoldenSetBundleToken {}
