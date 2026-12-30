import XCTest
import SwiftData
@testable import FitLog

/// P23 — THE BLOCK'S TOTALS ARE THE LOGGER'S (decision 26; docs/features/agent-layer.md "Messages sent each turn").
/// For an active workout of two exercises with a warm-up and a stack set (`ActiveWorkoutTotalsFixture`), Coach's
/// ACTIVE WORKOUT SESSION block carries, between "Started:" and "Logged so far:", the "Totals so far:" line, the
/// stack/band note, "By exercise:" and one line per exercise in first-set order — each equal to what the logger's
/// shared function (`WorkoutTotals.of`) and `ActiveWorkoutTotalsLine` give for the same sets, with "{m} min" from the
/// injected clock. A workout with no set has none of these lines.
/// PLANT: count a warm-up into the shared function's volume → RED here and in `WorkoutTotalsTests`.
@MainActor
final class ActiveSessionContextTotalsTests: XCTestCase {

    private func block(_ ctx: ModelContext, now: Date) -> String {
        let context = StoreActiveSessionContext(context: ctx, displayUnitProvider: FixedDisplayUnitProvider("kg"))
            .current()
        return ActiveSessionContext.block(for: context, now: now, timeZone: TimeZone(identifier: "UTC") ?? .gmt,
                                          locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// The lines strictly between the "Started:" line and the "Logged so far:" line.
    private func totalsLines(_ block: String) throws -> [String] {
        let lines = block.components(separatedBy: "\n")
        let started = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("Started: ") }, block)
        let logged = try XCTUnwrap(lines.firstIndex { $0 == "Logged so far:" }, block)
        return Array(lines[(started + 1)..<logged])
    }

    func testBlock_totalsLines_areTheLoggersFigures() throws {
        let f = try ActiveWorkoutTotalsFixture.make()
        let now = f.session.startedAt.addingTimeInterval(25 * 60 + 30)
        let lines = try totalsLines(block(f.context, now: now))

        // The approved texts, as literals. Bench comes before Squat: first-set order, though Squat's set lies
        // before Bench's last.
        XCTAssertEqual(lines, [
            "Totals so far: 4 sets · 1 warmup · 862.5 kg · 25 min",
            "1 set not counted (stack/band)",
            "By exercise:",
            "  Bench Press · 3 sets · 1 warmup · 862.5 kg",
            "  Squat · 1 working set",
        ])

        // And each one is the logger's own figure for the same sets.
        let bw = f.session.bodyweightKg
        let whole = WorkoutTotals.of(f.sets, bodyweightKg: bw, repo: f.repo)
        let volume = try XCTUnwrap(ActiveWorkoutTotalsLine.volumeText(
            volumeKg: whole.volumeKg, hadUnweighted: whole.hadUnweighted, workingCount: whole.workingCount,
            displayUnit: "kg"))
        let count = ActiveWorkoutTotalsLine.countText(working: whole.workingCount, warmup: whole.warmupCount)
        let note = try XCTUnwrap(SetFormatting.excludedVolumeNote(whole.excludedCount))
        func line(_ name: String, _ sets: [WorkoutSet]) -> String {
            let t = WorkoutTotals.of(sets, bodyweightKg: bw, repo: f.repo)
            return ActiveWorkoutTotalsLine.line(exercise: name, working: t.workingCount, warmup: t.warmupCount,
                                                volumeKg: t.volumeKg, hadUnweighted: t.hadUnweighted, displayUnit: "kg")
        }
        XCTAssertEqual(lines, [
            "Totals so far: \(count) · \(volume) · 25 min",
            note,
            "By exercise:",
            "  " + line("Bench Press", f.benchSets),
            "  " + line("Squat", f.squatSets),
        ])
    }

    /// An active workout with no set keeps "nothing logged yet" and gains none of the totals lines.
    func testBlock_noSet_hasNoTotalsLines() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        ctx.insert(WorkoutSession(startedAt: start, dayKey: "2026-12-22", status: "active",
                                  lastInteractionAt: start, bodyweightKg: 80))
        try ctx.save()

        let text = block(ctx, now: start.addingTimeInterval(25 * 60 + 30))
        XCTAssertTrue(text.hasPrefix("ACTIVE WORKOUT SESSION"), text)
        XCTAssertFalse(text.contains("Totals so far:"), text)
        XCTAssertFalse(text.contains("not counted (stack/band)"), text)
        XCTAssertFalse(text.contains("By exercise:"), text)
        XCTAssertTrue(text.hasSuffix("Logged so far: nothing logged yet"), text)
    }
}
