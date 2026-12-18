import Foundation

// MARK: - Training load (Phase 5.4 slice 1) — PURE logic, no SwiftData
//
// LOCKED (docs/metrics.md "Training load", 2026-10-25): rolling days, never calendar weeks — the working-set count
// of the last 7 days against the average 7-day count of the 4 weeks before it, as a plain ratio with no target zone.
// Kg volume is secondary and carries the excluded stack/band count. Effort is RIR coverage and the count of sets at
// RIR 1 or less — a missing RIR is never 0. Days are keyed by the session's start. No e1RM is ever combined into load.
//
// The rows come from `WorkoutRepository.loadSetRows(since:calendar:)`, which applies the locked volume and load-mode
// rules (`movedLoadKg`, `resolvedLoadMode`); this file only counts. No screen reads it yet.

/// One logged set, reduced to what training load needs.
struct LoadSetRow: Equatable {
    /// The set's session — sessions are counted by it, since a day may hold several.
    let sessionID: UUID
    /// The first moment of the workout's stored day in the gatherer's calendar; the start's day if unreadable (never a set's time).
    let day: Date
    let isWorking: Bool
    /// The set's moved load in kg (`WorkoutRepository.movedLoadKg`): nil for stack/band, and for a kg-bearing set
    /// that can't be weighted (a bodyweight exercise with no session bodyweight).
    let movedKg: Double?
    let reps: Int
    /// Reps in reserve; nil = not logged, which is never 0.
    let rir: Int?
    /// Whether the set's load mode carries kilograms (`LoadMode.isKgBearing`) — false for stack and band.
    let isKgBearing: Bool
}

/// One window's raw load: its working sets, kg volume and sessions.
struct TrainingLoadWindow: Equatable {
    let workingSets: Int
    /// Σ movedKg × reps over the kg-bearing working sets that could be weighted.
    let volumeKg: Double
    /// Working sets that are stack or band — counted in `workingSets`, never in `volumeKg`.
    let excludedNonKgSetCount: Int
    /// True if a kg-bearing working set couldn't be weighted, so `volumeKg` is understated (never counted as 0).
    let usedRepsOnlyFallback: Bool
    /// Distinct sessions with at least one set in the window.
    let sessions: Int
}

/// The chronic baseline: the mean per 7-day block over days 8–35 (the 4 weeks before the acute week).
struct ChronicLoad: Equatable {
    let workingSetsPerWeek: Double
    let volumeKgPerWeek: Double
    let sessionsPerWeek: Double
    /// The four blocks' stack/band working sets, summed — counted in `workingSetsPerWeek`, never in `volumeKgPerWeek`,
    /// as on the acute side.
    let excludedNonKgSetCount: Int
    /// True if any block held a kg-bearing working set that couldn't be weighted, so `volumeKgPerWeek` is understated.
    let usedRepsOnlyFallback: Bool
}

/// Effort over the acute 7 days, from RIR.
struct EffortSummary: Equatable {
    let workingSets: Int
    /// Working sets with a logged RIR.
    let rirLoggedSets: Int
    /// rirLoggedSets ÷ workingSets; nil with no working sets.
    let coverage: Double?
    /// The mean of the LOGGED RIRs only; nil when none was logged.
    let meanRIR: Double?
    /// Working sets with a logged RIR of `TrainingLoadLogic.nearFailureRIR` or less.
    let nearFailureSets: Int
}

struct TrainingLoadSummary: Equatable {
    /// The last 7 days, today included (days 1–7).
    let acute: TrainingLoadWindow
    /// Days 8–35 as a mean per 7-day block; nil when fewer than `TrainingLoadLogic.chronicMinimumWeeks` of its 4
    /// blocks hold any session.
    let chronic: ChronicLoad?
    /// How many of the 4 chronic blocks hold at least one session.
    let chronicWeeksWithData: Int
    /// acute working sets ÷ chronic working sets per week — a plain ratio, no target zone. nil without a chronic
    /// baseline, or when it is 0.
    let setsRatio: Double?
    /// The same for kg volume — also nil whenever EITHER side used the reps-only fallback (an unweightable set, so its
    /// kg is genuinely understated). A stack/band exclusion alone doesn't blank it: both sides carry their count.
    let volumeRatio: Double?
    /// Whole days from the latest session's day to today (0 = a session today); nil with no session.
    let daysSinceLastSession: Int?
    let effort: EffortSummary
}

enum TrainingLoadLogic {
    /// The acute window: the last 7 days, today included.
    static let acuteDays = 7
    /// The chronic window: this many 7-day blocks right before the acute week (days 8–35).
    static let chronicWeeks = 4
    /// Fewer blocks with data than this → no chronic baseline.
    static let chronicMinimumWeeks = 2
    /// A logged RIR at or below this is a near-failure set.
    static let nearFailureRIR = 1

    /// Days back from `asOf`'s day to `day` (0 = today, 1 = yesterday), in `calendar`. nil if it can't be computed.
    static func dayIndex(of day: Date, asOf: Date, calendar: Calendar) -> Int? {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: asOf)).day
    }

    /// The load summary as of `asOf`. Rolling days, never calendar weeks; a row dated after today is ignored.
    static func summary(rows: [LoadSetRow], asOf: Date, calendar: Calendar) -> TrainingLoadSummary {
        let indexed: [(index: Int, row: LoadSetRow)] = rows.compactMap { row in
            guard let index = dayIndex(of: row.day, asOf: asOf, calendar: calendar), index >= 0 else { return nil }
            return (index, row)
        }
        let acuteRows = indexed.filter { $0.index < acuteDays }.map(\.row)
        let acute = window(acuteRows)

        // Uncoupled: the chronic blocks start the day AFTER the acute week ends, so the acute week is never in them.
        let blocks: [[LoadSetRow]] = (0..<chronicWeeks).map { block in
            let first = acuteDays * (block + 1)
            return indexed.filter { $0.index >= first && $0.index < first + acuteDays }.map(\.row)
        }
        let blockWindows = blocks.map { window($0) }
        let weeksWithData = blockWindows.filter { $0.sessions > 0 }.count
        let weeks = Double(chronicWeeks)
        let chronic: ChronicLoad? = weeksWithData >= chronicMinimumWeeks
            ? ChronicLoad(
                workingSetsPerWeek: Double(blockWindows.map(\.workingSets).reduce(0, +)) / weeks,
                volumeKgPerWeek: blockWindows.map(\.volumeKg).reduce(0, +) / weeks,
                sessionsPerWeek: Double(blockWindows.map(\.sessions).reduce(0, +)) / weeks,
                excludedNonKgSetCount: blockWindows.map(\.excludedNonKgSetCount).reduce(0, +),
                usedRepsOnlyFallback: blockWindows.contains { $0.usedRepsOnlyFallback })
            : nil
        // An understated side (the reps-only fallback) makes the kg ratio meaningless, so it is left out.
        let volumeComparable = !acute.usedRepsOnlyFallback && chronic?.usedRepsOnlyFallback == false

        return TrainingLoadSummary(
            acute: acute,
            chronic: chronic,
            chronicWeeksWithData: weeksWithData,
            setsRatio: ratio(Double(acute.workingSets), chronic?.workingSetsPerWeek),
            volumeRatio: volumeComparable ? ratio(acute.volumeKg, chronic?.volumeKgPerWeek) : nil,
            daysSinceLastSession: indexed.map(\.index).min(),
            effort: effort(acuteRows)
        )
    }

    /// One window's working sets, kg volume (the locked stack/band and fallback rules, as `sessionVolume`) and
    /// sessions.
    static func window(_ rows: [LoadSetRow]) -> TrainingLoadWindow {
        var workingSets = 0
        var volume = 0.0
        var excludedNonKg = 0
        var fallback = false
        for row in rows where row.isWorking {
            workingSets += 1
            if !row.isKgBearing {
                excludedNonKg += 1                      // stack/band: a set, never kilograms
            } else if let moved = row.movedKg {
                volume += moved * Double(row.reps)
            } else {
                fallback = true                         // kg-bearing but unweightable — understated, never 0
            }
        }
        return TrainingLoadWindow(workingSets: workingSets, volumeKg: volume, excludedNonKgSetCount: excludedNonKg,
                                  usedRepsOnlyFallback: fallback, sessions: Set(rows.map(\.sessionID)).count)
    }

    /// RIR coverage, the mean of the logged RIRs and the near-failure count, over working sets. A nil RIR is
    /// skipped — never read as 0.
    static func effort(_ rows: [LoadSetRow]) -> EffortSummary {
        let working = rows.filter(\.isWorking)
        let logged = working.compactMap(\.rir)
        return EffortSummary(
            workingSets: working.count,
            rirLoggedSets: logged.count,
            coverage: working.isEmpty ? nil : Double(logged.count) / Double(working.count),
            meanRIR: logged.isEmpty ? nil : Double(logged.reduce(0, +)) / Double(logged.count),
            nearFailureSets: logged.filter { $0 <= nearFailureRIR }.count
        )
    }

    private static func ratio(_ acute: Double, _ chronic: Double?) -> Double? {
        guard let chronic, chronic > 0 else { return nil }
        return acute / chronic
    }
}
