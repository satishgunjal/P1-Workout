import Foundation

/// Pure input-handling logic for the custom-exercise CRUD UI (Build 3c). View-free + fully unit
/// tested — the SwiftUI screens (`CustomExercisesView`) call these so parsing/validation lives in one
/// tested place. See docs/features/exercise-catalog.md.
enum CustomExerciseInput {

    // MARK: Name

    /// Trim whitespace/newlines; return nil for a name with no letter or digit — empty, whitespace-only, or
    /// punctuation-only like "---" (`NameRule.isBlank`, 2026-10-02: such a name has nothing to compare, so it is NO name).
    static func trimmedName(_ raw: String) -> String? {
        guard !NameRule.isBlank(raw) else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Options list

    /// Parse a comma- OR newline-separated options list: split on `,`/newline, trim each, drop empties.
    /// (Order preserved; the FIRST option becomes a dimension's `defaultValue`.)
    static func parseOptions(_ raw: String) -> [String] {
        raw.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    // MARK: Dimensions

    enum DimensionInputError: Error, Equatable {
        /// A dimension row has a label but zero usable options (index of the offending row).
        case labelWithoutOptions(row: Int)
        /// Two dimension rows have the same name (`isSameName`) — their indexes in the rows as passed.
        case sameName(first: Int, second: Int)
    }

    /// The key a dimension is stored under: its label lowercased, spaces as underscores.
    private static func storedKey(_ label: String) -> String {
        label.lowercased().replacingOccurrences(of: " ", with: "_")
    }

    /// Two variation names are the same when they match under the app-wide `NameRule`, or would be stored under one
    /// key. The second half covers names with no letter or digit ("—"), which `NameRule` has nothing to compare by.
    private static func isSameName(_ a: String, _ b: String) -> Bool {
        let key = NameRule.key(a)
        return (!key.isEmpty && key == NameRule.key(b)) || storedKey(a) == storedKey(b)
    }

    /// Resolve up to-N dimension input rows into ordered `[Dimension]`:
    /// - both label + options empty → the row is ABSENT (skipped; zero dimensions is valid).
    /// - options present but no label → skipped (a dimension needs a label).
    /// - **label present but zero options → REJECTED** (`.labelWithoutOptions`), before any shared name.
    /// - **two rows of the same name → REJECTED** (`.sameName`, the first such pair), unless `refusingSameNames` is
    ///   false — for an exercise whose stored variations can no longer be changed.
    /// - otherwise → a `Dimension` with `key` = label lowercased + underscores, `options` parsed in
    ///   order, `defaultValue` = the FIRST option.
    static func resolveDimensions(_ rows: [(label: String, optionsRaw: String)], refusingSameNames: Bool = true)
        -> Result<[Dimension], DimensionInputError> {
        var dims: [Dimension] = []
        var named: [(row: Int, label: String)] = []
        for (i, row) in rows.enumerated() {
            let label = row.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let opts = parseOptions(row.optionsRaw)
            if label.isEmpty && opts.isEmpty { continue }        // absent — fine
            if label.isEmpty { continue }                        // options but no label → skip
            guard !opts.isEmpty else { return .failure(.labelWithoutOptions(row: i)) }
            dims.append(Dimension(key: storedKey(label), label: label, options: opts, defaultValue: opts[0]))
            named.append((row: i, label: label))
        }
        if refusingSameNames {
            for (position, later) in named.enumerated() {
                if let earlier = named[..<position].first(where: { isSameName($0.label, later.label) }) {
                    return .failure(.sameName(first: earlier.row, second: later.row))
                }
            }
        }
        return .success(dims)
    }

    // MARK: Frozen-state derivation

    /// A custom exercise's load-kind + dimensions are FROZEN once any set references it (refCount > 0).
    static func isFrozen(referenceCount: Int) -> Bool { referenceCount > 0 }

    /// Inline usage string, or nil when unreferenced (nothing to show).
    static func usageText(referenceCount: Int) -> String? {
        guard referenceCount > 0 else { return nil }
        return "Used in \(referenceCount) set\(referenceCount == 1 ? "" : "s")"
    }

    /// The inline reason shown next to disabled frozen controls.
    static func frozenReason(referenceCount: Int) -> String {
        "Used in \(referenceCount) set\(referenceCount == 1 ? "" : "s"). "
            + "Load type and variations can't be changed."
    }
}

/// The four `loadKind` values presented in PLAIN LANGUAGE (Build 3c) — the user never sees a raw enum
/// string. Bidirectional: `loadKind` (String) ⇆ option. Also derives the `loadType` the UI does NOT
/// ask for separately (external → barbell; the rest → bodyweight; irrelevant for stack/band, which are
/// excluded from kg metrics regardless). See docs/decisions.md.
enum LoadKindOption: String, CaseIterable, Identifiable {
    case external
    case externalAdded
    case stack
    case band

    var id: String { rawValue }
    /// The stored `loadKind` (matches `LoadKind` rawValue).
    var loadKind: String { rawValue }

    /// Plain-language label shown on screen (no jargon, no raw enum).
    var label: String {
        switch self {
        case .external:      return "Barbell / plate weight"
        case .externalAdded: return "Bodyweight, can add or assist"
        case .stack:         return "Machine stack"
        case .band:          return "Band"
        }
    }

    /// One-line explanation shown under each option.
    var explanation: String {
        switch self {
        case .external:      return "You log the total weight lifted."
        case .externalAdded: return "Bodyweight base; log added or assisting weight."
        case .stack:         return "A pin-selected weight stack — you log the pin position."
        case .band:          return "A resistance band, identified by its colour or label."
        }
    }

    /// The `loadType` stored on `CustomExercise` (the UI doesn't ask for it separately).
    var loadType: String {
        switch self {
        case .external:                     return "barbell"
        case .externalAdded, .stack, .band: return "bodyweight"
        }
    }

    /// Map a stored `loadKind` back to its option (nil if unrecognized).
    static func from(loadKind: String) -> LoadKindOption? { LoadKindOption(rawValue: loadKind) }
}
