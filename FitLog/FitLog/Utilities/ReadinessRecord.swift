import Foundation

// MARK: - The daily readiness record's coding (Phase 5.4, the daily readiness history) — PURE, no SwiftData
//
// What a `ReadinessDay` row holds, and how it is read back (docs/features/healthkit.md HK3 as amended 2026-11-01): the
// MEANING of what the Readiness card showed — its outcome, verdict, flags (signal, reason, value, usual), the used,
// missing and learning signals, the short-sleep note, resting-heart-rate-not-in-yet, allInUsualRange and the strain
// readings (signal, direction, mean, nights, usual) — as codes and figures in internal units (°C, hours, ms, bpm). It
// is redrawn at display with today's `ReadinessVerdictCopy` and `ReadinessFormat`, so a figure is converted only
// there (CLAUDE.md rule #4). NOT stored: raw readings, the training context (recomputed), a strain reading's spread and
// distance (nothing draws them), any score, the AI analysis.
//
// Every code goes through `ReadinessRecordCodes` — a stable table written out literally, never an enum's raw value, so
// renaming a case can't change what is on disk. An UNKNOWN stored code (or a detail that won't decode) reads back as
// nil — a neutral cell — never a crash.

/// The stable persistence table: every code a `ReadinessDay` row stores. The strings are part of the on-disk format —
/// never change one; add a new code instead.
enum ReadinessRecordCodes {
    // The outcome (`ReadinessDay.outcomeCode`).
    static let learning = "learning"
    static let waiting = "waiting"
    static let verdict = "verdict"
    static let notEnoughData = "notEnoughData"

    /// The verdict's code (`ReadinessDay.verdictCode`).
    static func code(_ verdict: ReadinessVerdict) -> String {
        switch verdict {
        case .readyToTrain: return "readyToTrain"
        case .takeItEasier: return "takeItEasier"
        case .restToday:    return "restToday"
        }
    }

    static func verdict(_ code: String) -> ReadinessVerdict? {
        ReadinessVerdict.allCases.first { self.code($0) == code }
    }

    /// A signal's code — in the flags, the used, missing and learning lists and the strain readings.
    static func code(_ signal: ReadinessSignal) -> String {
        switch signal {
        case .sleep:            return "sleep"
        case .hrv:              return "hrv"
        case .restingHeartRate: return "restingHeartRate"
        case .respiratoryRate:  return "respiratoryRate"
        case .wristTemperature: return "wristTemperature"
        case .activeEnergy:     return "activeEnergy"
        case .exerciseTime:     return "exerciseTime"
        case .bloodOxygen:      return "bloodOxygen"
        case .steps:            return "steps"
        }
    }

    static func signal(_ code: String) -> ReadinessSignal? {
        ReadinessSignal.allCases.first { self.code($0) == code }
    }

    /// A flag's reason code.
    static func code(_ reason: ReadinessFlag.Reason) -> String {
        switch reason {
        case .wellBelowUsual:     return "wellBelowUsual"
        case .wellAboveUsual:     return "wellAboveUsual"
        case .sleepUnderSixHours: return "sleepUnderSixHours"
        }
    }

    static func reason(_ code: String) -> ReadinessFlag.Reason? {
        let reasons: [ReadinessFlag.Reason] = [.wellBelowUsual, .wellAboveUsual, .sleepUnderSixHours]
        return reasons.first { self.code($0) == code }
    }

    /// A strain reading's direction code.
    static func code(_ direction: StrainDirection) -> String {
        switch direction {
        case .up:   return "up"
        case .down: return "down"
        }
    }

    static func direction(_ code: String) -> StrainDirection? {
        let directions: [StrainDirection] = [.up, .down]
        return directions.first { self.code($0) == code }
    }
}

/// `ReadinessDay.detailJSON` — the record's detail, as codes and figures. Its keys are pinned (`CodingKeys`), so
/// renaming a property can't change what is on disk.
struct ReadinessRecordDetail: Codable, Equatable {
    struct Flag: Codable, Equatable {
        let signal: String
        let reason: String
        /// Last night's reading, in the signal's internal unit.
        let value: Double
        /// The usual it was compared with; nil for sleep under 6 hours.
        let usual: Double?

        enum CodingKeys: String, CodingKey { case signal, reason, value, usual }
    }

    struct Strain: Codable, Equatable {
        let signal: String
        let direction: String
        /// The window's mean, in the signal's internal unit (wrist temperature in °C).
        let mean: Double
        let nights: Int
        let usual: Double

        enum CodingKeys: String, CodingKey { case signal, direction, mean, nights, usual }
    }

    let flags: [Flag]
    let used: [String]
    let missing: [String]
    let learning: [String]
    /// Sleep under 6 hours that didn't flag, in hours; nil without the note.
    let shortSleepHours: Double?
    let restingHeartRateNotInYet: Bool
    let allInUsualRange: Bool
    let strain: [Strain]

    enum CodingKeys: String, CodingKey {
        case flags, used, missing, learning, shortSleepHours, restingHeartRateNotInYet, allInUsualRange, strain
    }
}

/// The columns of one `ReadinessDay` row that describe the card — everything but its day and times.
struct ReadinessRecordFields: Equatable {
    let outcomeCode: String
    let verdictCode: String?
    let learningNights: Int?
    let detailJSON: String
}

enum ReadinessRecordCoding {
    /// The readiness rule version stamped on every record (`ReadinessDay.ruleVersion`). Bump it when a rule that decides
    /// the card changes, so an old record can be told apart. A record keeps the version it was written under: a final
    /// day is never rewritten, and only the still-open day's record is overwritten whole, with the version of the rules
    /// that decided its new content.
    /// - 1: the rules of HK15 and HK16 as of 2026-11-01.
    /// - 2 (2026-11-05, bundle B6): resting heart rate's spread floor 2 bpm (was 1), and signs of strain counting
    ///   resting heart rate and wrist temperature only with a 7-night shift of at least +2 bpm and +0.2 °C (HK16 as
    ///   amended).
    static let ruleVersion = 2

    /// An assessment as a record's columns. Throws only when a figure can't be written as JSON (not finite).
    static func fields(for assessment: ReadinessAssessment) throws -> ReadinessRecordFields {
        let outcomeCode: String
        var verdictCode: String?
        var learningNights: Int?
        switch assessment.outcome {
        case .learning(let nights):
            outcomeCode = ReadinessRecordCodes.learning
            learningNights = nights
        case .waiting:
            outcomeCode = ReadinessRecordCodes.waiting
        case .verdict(let verdict):
            outcomeCode = ReadinessRecordCodes.verdict
            verdictCode = ReadinessRecordCodes.code(verdict)
        case .notEnoughData:
            outcomeCode = ReadinessRecordCodes.notEnoughData
        }
        let detail = ReadinessRecordDetail(
            flags: assessment.flags.map {
                .init(signal: ReadinessRecordCodes.code($0.signal), reason: ReadinessRecordCodes.code($0.reason),
                      value: $0.value, usual: $0.usual)
            },
            used: assessment.usedSignals.map { ReadinessRecordCodes.code($0) },
            missing: assessment.missingSignals.map { ReadinessRecordCodes.code($0) },
            learning: assessment.learningSignals.map { ReadinessRecordCodes.code($0) },
            shortSleepHours: assessment.shortSleepNoteHours,
            restingHeartRateNotInYet: assessment.restingHeartRateNotInYet,
            allInUsualRange: assessment.allInUsualRange,
            strain: assessment.strainSignals.map {
                .init(signal: ReadinessRecordCodes.code($0.signal), direction: ReadinessRecordCodes.code($0.direction),
                      mean: $0.mean, nights: $0.nights, usual: $0.usual)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(detail), as: UTF8.self)
        return ReadinessRecordFields(outcomeCode: outcomeCode, verdictCode: verdictCode,
                                     learningNights: learningNights, detailJSON: json)
    }

    /// The headline a record shows, from its columns alone — what the strip draws. nil for an unknown outcome or
    /// verdict code, or a learning record without its nights: a neutral cell, never a crash.
    static func outcome(outcomeCode: String, verdictCode: String?, learningNights: Int?) -> ReadinessOutcome? {
        switch outcomeCode {
        case ReadinessRecordCodes.learning:
            return learningNights.map { .learning(nights: $0) }
        case ReadinessRecordCodes.waiting:
            return .waiting
        case ReadinessRecordCodes.verdict:
            return verdictCode.flatMap { ReadinessRecordCodes.verdict($0) }.map { .verdict($0) }
        case ReadinessRecordCodes.notEnoughData:
            return .notEnoughData
        default:
            return nil
        }
    }

    /// A record read back as the assessment the card showed, ready to redraw with today's copy and formatting. The
    /// training context is not stored, so it is nil; a strain reading's spread and distance are not stored either (0 —
    /// nothing draws them), and every stored strain reading was off. nil when any code is unknown or the detail won't
    /// decode — never a crash.
    static func assessment(from fields: ReadinessRecordFields) -> ReadinessAssessment? {
        guard let outcome = outcome(outcomeCode: fields.outcomeCode, verdictCode: fields.verdictCode,
                                    learningNights: fields.learningNights),
              let detail = try? JSONDecoder().decode(ReadinessRecordDetail.self, from: Data(fields.detailJSON.utf8))
        else { return nil }

        func signals(_ codes: [String]) -> [ReadinessSignal]? {
            let decoded = codes.compactMap { ReadinessRecordCodes.signal($0) }
            return decoded.count == codes.count ? decoded : nil
        }
        var flags: [ReadinessFlag] = []
        for flag in detail.flags {
            guard let signal = ReadinessRecordCodes.signal(flag.signal),
                  let reason = ReadinessRecordCodes.reason(flag.reason) else { return nil }
            flags.append(ReadinessFlag(signal: signal, reason: reason, value: flag.value, usual: flag.usual))
        }
        var strain: [StrainSignalReading] = []
        for reading in detail.strain {
            guard let signal = ReadinessRecordCodes.signal(reading.signal),
                  let direction = ReadinessRecordCodes.direction(reading.direction) else { return nil }
            strain.append(StrainSignalReading(signal: signal, direction: direction, mean: reading.mean,
                                              nights: reading.nights, usual: reading.usual,
                                              spread: 0, distance: 0, isOff: true))
        }
        guard let used = signals(detail.used), let missing = signals(detail.missing),
              let learning = signals(detail.learning) else { return nil }
        return ReadinessAssessment(outcome: outcome, flags: flags, usedSignals: used, missingSignals: missing,
                                   learningSignals: learning, shortSleepNoteHours: detail.shortSleepHours,
                                   restingHeartRateNotInYet: detail.restingHeartRateNotInYet,
                                   allInUsualRange: detail.allInUsualRange, trainingContext: nil,
                                   strainSignals: strain)
    }

    /// A waking day's key, local "yyyy-MM-dd" in `calendar`'s time zone, Gregorian digits whatever the calendar — the
    /// same form as `DateFormatter.localDayKey` (and `WorkoutSession.dayKey`) gives in the device's zone.
    static func dayKey(for date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
