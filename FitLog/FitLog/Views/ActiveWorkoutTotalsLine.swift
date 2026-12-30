import Foundation

/// The logger's totals strip line — "exercise · set count · total volume" (LG10, amended 2026-11-26).
///
/// The rule:
/// - The set count names the warm-ups as the shared count words do. With no warm-up set of the exercise it is
///   `SetFormatting.setCountLabel(working, working: true)` ("1 working set", "3 working sets"); with warm-up sets
///   it is `SetFormatting.setCountText(working:warmup:)` ("1 warmup set", "2 warmup sets", "3 sets · 2 warmup").
///   Never "0 working sets".
/// - The volume is shown only when there is one to show: with no working sets, or with a kg total of 0 while
///   some working set could not be weighed (stack/band or the reps-only fallback), the volume element is left
///   out together with its separator, so the line ends after the set count — never a trailing " · ", never "—".
///   Otherwise the volume reads exactly as the strip always showed it (the display-unit figure through
///   `UnitConversion.formatValue`, a space, the unit) — also when some sets were stack or band, and a weighed
///   zero reads "0" with the unit.
/// - Parts are joined by the middle dot U+00B7 with one space each side.
///
/// `SetFormatting`'s helpers are used unchanged. The variation cards keep their own Volume "—".
enum ActiveWorkoutTotalsLine {

    /// The volume element, or nil when there is no volume to show (no working sets, or 0 kg with some working
    /// set unweighable).
    static func volumeText(volumeKg: Double, hadUnweighted: Bool, workingCount: Int, displayUnit: String) -> String? {
        if workingCount == 0 { return nil }
        if volumeKg == 0 && hadUnweighted { return nil }
        return "\(UnitConversion.formatValue(UnitConversion.toDisplay(volumeKg, unit: displayUnit))) \(displayUnit)"
    }

    /// The set-count words: "N working set(s)" with no warm-up, else the shared count text naming the warm-ups.
    /// Also the count of the "Totals so far:" line of Coach's active-workout block.
    static func countText(working: Int, warmup: Int) -> String {
        warmup == 0
            ? SetFormatting.setCountLabel(working, working: true)
            : SetFormatting.setCountText(working: working, warmup: warmup)
    }

    /// The line from its parts: exercise, the set count, and the volume only when non-nil.
    static func text(exercise: String, working: Int, warmup: Int, volumeText: String?) -> String {
        let count = countText(working: working, warmup: warmup)
        return ([exercise, count] + [volumeText].compactMap { $0 }).joined(separator: " \u{00B7} ")
    }

    /// The strip's line — `volumeText` and `text` composed. This is what the logger calls.
    static func line(exercise: String, working: Int, warmup: Int, volumeKg: Double, hadUnweighted: Bool,
                     displayUnit: String) -> String {
        text(exercise: exercise, working: working, warmup: warmup,
             volumeText: volumeText(volumeKg: volumeKg, hadUnweighted: hadUnweighted, workingCount: working,
                                    displayUnit: displayUnit))
    }
}
