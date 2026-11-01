import Foundation
import SwiftData

// MARK: - The daily readiness history — when a record is written, the one writer, and the strip's cells
//
// docs/features/healthkit.md HK3 (as amended 2026-11-01) and "The daily readiness history": ONE record per sleep day
// (HK11), upserted on each Today refresh while that sleep day is current, until 6 PM local on its waking day — then
// final. Learning, waiting and not-enough-data days ARE recorded; nothing is written while Health is not connected,
// loading, off or unavailable. A failed write is logged only — no toast (CLAUDE.md "CRUD-failure surfacing":
// recomputable, like the rest timer — the next refresh writes it again).

/// The write window — PURE, on the injected clock and calendar.
enum ReadinessHistoryPolicy {
    /// The waking day (its start) whose record a refresh at `asOf` may write, or nil when it may write none: only while
    /// connected, and only before 6 PM on that waking day (`ReadinessLogic.sleepDayBoundaryHour`, wall clock, so a
    /// daylight-saving change can't move it) — from 6 PM the day's record is final.
    static func dayToWrite(accessState: ReadinessAccessState, asOf: Date, calendar: Calendar) -> Date? {
        guard accessState == .connected,
              let sleepDay = ReadinessLogic.sleepDayBounds(forDayOf: asOf, calendar: calendar),
              asOf < sleepDay.end else {
            return nil
        }
        return calendar.startOfDay(for: asOf)
    }
}

/// The ONE writer of `ReadinessDay` — called by `TodayView` after its readiness refresh, never by the fetch layer
/// (HK10). It writes through its OWN context on the app's container, so a write that fails never leaves a pending
/// change in the main context to break a later save of the user's workouts.
struct ReadinessHistoryStore {
    enum Outcome: Equatable {
        /// The day's record was inserted or overwritten.
        case written
        /// Nothing may be written now (not connected, or the day's record is final).
        case skipped
        /// The write failed; it was logged, and nothing was shown.
        case failed
    }

    let container: ModelContainer

    /// Upsert the card's assessment as the record of `asOf`'s sleep day, when the policy allows it. `asOf` is the
    /// refresh the assessment was computed at (`HealthKitManager.lastRefreshed`).
    @discardableResult
    func record(_ assessment: ReadinessAssessment, accessState: ReadinessAccessState,
                asOf: Date, calendar: Calendar) -> Outcome {
        guard let day = ReadinessHistoryPolicy.dayToWrite(accessState: accessState, asOf: asOf, calendar: calendar) else {
            return .skipped
        }
        let key = ReadinessRecordCoding.dayKey(for: day, calendar: calendar)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            let fields = try ReadinessRecordCoding.fields(for: assessment)
            let existing = try context.fetch(FetchDescriptor<ReadinessDay>(predicate: #Predicate { $0.dayKey == key }))
            if let record = existing.first {
                record.day = day
                record.recordedAt = asOf
                record.ruleVersion = ReadinessRecordCoding.ruleVersion
                record.outcomeCode = fields.outcomeCode
                record.verdictCode = fields.verdictCode
                record.learningNights = fields.learningNights
                record.detailJSON = fields.detailJSON
            } else {
                context.insert(ReadinessDay(dayKey: key, day: day, recordedAt: asOf,
                                            ruleVersion: ReadinessRecordCoding.ruleVersion,
                                            outcomeCode: fields.outcomeCode, verdictCode: fields.verdictCode,
                                            learningNights: fields.learningNights, detailJSON: fields.detailJSON))
            }
            try context.save()
            return .written
        } catch {
            print("[FitLog] ⚠️ readiness history write failed for \(key): \(error)")
            return .failed
        }
    }
}

/// One cell of the detail screen's "Last 7 days" strip.
struct ReadinessHistoryCell: Equatable, Identifiable {
    /// The waking day's start.
    let day: Date
    /// The headline that day showed; nil for a day with no record — or a record whose code this app can't read — an
    /// EMPTY cell, never a fake colour.
    let outcome: ReadinessOutcome?
    let isToday: Bool

    var id: Date { day }
}

enum ReadinessHistoryStrip {
    /// The strip's length: the last seven sleep days, today's included.
    static let days = 7

    /// The cells, oldest first: the six sleep days before `today` from their records, then today from the live card
    /// (`todayOutcome`, nil without one). Days are calendar days in `calendar`, so a daylight-saving change can't skip
    /// or repeat one. PURE.
    static func cells(today: Date, todayOutcome: ReadinessOutcome?,
                      records: [(dayKey: String, outcome: ReadinessOutcome?)], calendar: Calendar) -> [ReadinessHistoryCell] {
        let start = calendar.startOfDay(for: today)
        var byKey: [String: ReadinessOutcome?] = [:]
        for record in records { byKey[record.dayKey] = record.outcome }
        return (0..<days).reversed().compactMap { back -> ReadinessHistoryCell? in
            guard let day = calendar.date(byAdding: .day, value: -back, to: start) else { return nil }
            if back == 0 { return ReadinessHistoryCell(day: day, outcome: todayOutcome, isToday: true) }
            let key = ReadinessRecordCoding.dayKey(for: day, calendar: calendar)
            return ReadinessHistoryCell(day: day, outcome: byKey[key] ?? nil, isToday: false)
        }
    }
}
