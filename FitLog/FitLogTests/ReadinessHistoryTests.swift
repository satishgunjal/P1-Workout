import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.4 — the daily readiness history (docs/features/healthkit.md HK3 as amended 2026-11-01, "The daily readiness
/// history"). PURE where it can be: the record's coding (`ReadinessRecordCoding`) through its stable code table
/// (`ReadinessRecordCodes`), the write window (`ReadinessHistoryPolicy`) and the strip's cells (`ReadinessHistoryStrip`);
/// the one writer (`ReadinessHistoryStore`) against an in-memory store. Every clock and calendar is injected — no result
/// depends on the simulator's own time zone.
///
/// PLANTS: write after the 6 PM cutoff → `testWritePolicy_frozenFromSixPM_onItsWakingDay` RED; crash on an unknown
/// code → `testUnknownCodes_degradeToANeutralCell_neverACrash` RED.
@MainActor
final class ReadinessHistoryTests: XCTestCase {

    // MARK: - Fixtures

    /// Europe/London: British Summer Time ends 2026-10-25 (a 25-hour day) and begins 2026-03-29 (a 23-hour day).
    private var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0,
                    _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func reading(_ signal: ReadinessSignal, mean: Double, nights: Int, usual: Double) -> StrainSignalReading {
        StrainSignalReading(signal: signal, direction: signal.strainDirection ?? .up, mean: mean, nights: nights,
                            usual: usual, spread: 1.0, distance: 2.0, isOff: true)
    }

    private func assessment(
        _ outcome: ReadinessOutcome, flags: [ReadinessFlag] = [], used: [ReadinessSignal] = [],
        missing: [ReadinessSignal] = [], learning: [ReadinessSignal] = [], shortSleep: Double? = nil,
        notInYet: Bool = false, allInRange: Bool = false, training: ReadinessTrainingContext? = nil,
        strain: [StrainSignalReading] = [], notes: [ReadinessFlag] = []
    ) -> ReadinessAssessment {
        ReadinessAssessment(outcome: outcome, flags: flags, usedSignals: used, missingSignals: missing,
                            learningSignals: learning, shortSleepNoteHours: shortSleep,
                            restingHeartRateNotInYet: notInYet, allInUsualRange: allInRange,
                            trainingContext: training, strainSignals: strain, notes: notes)
    }

    private let triad: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]
    private let strainSet: [StrainSignalReading] = [
        StrainSignalReading(signal: .restingHeartRate, direction: .up, mean: 59.4, nights: 5, usual: 55,
                            spread: 1.48, distance: 2.97, isOff: true),
        StrainSignalReading(signal: .hrv, direction: .down, mean: 52.25, nights: 6, usual: 61,
                            spread: 0.1, distance: -1.55, isOff: true),
        StrainSignalReading(signal: .respiratoryRate, direction: .up, mean: 14.6, nights: 5, usual: 13.8,
                            spread: 0.5, distance: 1.6, isOff: true),
        StrainSignalReading(signal: .wristTemperature, direction: .up, mean: 35.4, nights: 4, usual: 34.8,
                            spread: 0.2, distance: 3.0, isOff: true)
    ]

    /// Every outcome, every flag reason — the rubric's and rule versions 1–2's — every note and every strain line.
    private var everyKind: [ReadinessAssessment] {
        let up = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateUp, value: 61, usual: 55)
        let wellUp = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateWellUp, value: 66, usual: 55)
        let hrvLowNow = ReadinessFlag(signal: .hrv, reason: .hrvLow, value: 40, usual: 52)
        let week = ReadinessFlag(signal: .hrv, reason: .hrvWeekLow, value: 46.5, usual: 52, nights: 6)
        let sleepUnder = ReadinessFlag(signal: .sleep, reason: .sleepUnderUsual, value: 5 + 10.0 / 60, usual: 7.25)
        let slightlyUp = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateSlightlyUp, value: 58,
                                       usual: 55)
        let unusuallyLow = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateUnusuallyLow, value: 44,
                                         usual: 55)
        let slightlyLow = ReadinessFlag(signal: .hrv, reason: .hrvSlightlyLow, value: 45, usual: 52)
        let rising = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateRising, value: 58.71, usual: 55,
                                   nights: 7)
        return everyOldKind + [
            assessment(.verdict(.restToday), flags: [sleepUnder, hrvLowNow, up], used: triad),
            assessment(.verdict(.restToday), flags: [wellUp], used: triad, notes: [slightlyLow, rising]),
            assessment(.verdict(.takeItEasier), flags: [week], used: triad, notes: [slightlyUp]),
            assessment(.verdict(.readyToTrain), used: triad, notes: [unusuallyLow]),
            assessment(.verdict(.readyToTrain), used: triad, allInRange: true, notes: [rising])
        ]
    }

    /// The kinds a record of rule version 1 or 2 could hold.
    private var everyOldKind: [ReadinessAssessment] {
        let hrvLow = ReadinessFlag(signal: .hrv, reason: .wellBelowUsual, value: 38, usual: 52)
        let restingHigh = ReadinessFlag(signal: .restingHeartRate, reason: .wellAboveUsual, value: 61, usual: 55)
        let sleepLow = ReadinessFlag(signal: .sleep, reason: .wellBelowUsual, value: 6 + 10.0 / 60, usual: 7.5)
        let sleepShort = ReadinessFlag(signal: .sleep, reason: .sleepUnderSixHours, value: 5 + 40.0 / 60, usual: nil)
        return [
            assessment(.learning(nights: 9), strain: Array(strainSet.prefix(2))),
            assessment(.waiting),
            assessment(.notEnoughData, strain: Array(strainSet.suffix(2))),
            assessment(.verdict(.readyToTrain), used: triad, allInRange: true,
                       training: ReadinessTrainingContext(workingSets: 18, usualWorkingSets: 12)),
            assessment(.verdict(.takeItEasier), flags: [hrvLow], used: [.sleep, .hrv], missing: [.restingHeartRate]),
            assessment(.verdict(.restToday), flags: [hrvLow, restingHigh], used: triad),
            assessment(.verdict(.takeItEasier), flags: [sleepLow], used: triad),
            assessment(.verdict(.takeItEasier), flags: [sleepShort], used: [.sleep, .hrv], learning: [.restingHeartRate]),
            assessment(.verdict(.readyToTrain), used: [.sleep, .hrv], shortSleep: 5.5, notInYet: true),
            assessment(.verdict(.takeItEasier), used: triad, strain: strainSet)
        ]
    }

    // MARK: - The pure round trip

    /// assessment → record → assessment: the same outcome, flags, signals, notes and strain readings for every kind,
    /// and the same lines drawn with today's copy and formatting — in °C and in °F. The training context is not stored
    /// (it is recomputed); a strain reading's spread and distance are not stored (nothing draws them). Read back and
    /// written again, a record is unchanged.
    func testRoundTrip_everyOutcomeFlagReasonNoteAndStrainLine_identical() throws {
        for original in everyKind {
            let fields = try ReadinessRecordCoding.fields(for: original)
            let back = try XCTUnwrap(ReadinessRecordCoding.assessment(from: fields), "\(original.outcome)")

            XCTAssertEqual(back.outcome, original.outcome)
            XCTAssertEqual(back.flags, original.flags, "every flag's signal, reason, value, usual and nights")
            XCTAssertEqual(back.notes, original.notes, "every note's signal, reason, value, usual and nights")
            XCTAssertEqual(back.usedSignals, original.usedSignals)
            XCTAssertEqual(back.missingSignals, original.missingSignals)
            XCTAssertEqual(back.learningSignals, original.learningSignals)
            XCTAssertEqual(back.shortSleepNoteHours, original.shortSleepNoteHours)
            XCTAssertEqual(back.restingHeartRateNotInYet, original.restingHeartRateNotInYet)
            XCTAssertEqual(back.allInUsualRange, original.allInUsualRange)
            XCTAssertNil(back.trainingContext, "the training context is recomputed, never stored")
            XCTAssertEqual(back.strainSignals.map(\.signal), original.strainSignals.map(\.signal))
            XCTAssertEqual(back.strainSignals.map(\.direction), original.strainSignals.map(\.direction))
            XCTAssertEqual(back.strainSignals.map(\.mean), original.strainSignals.map(\.mean))
            XCTAssertEqual(back.strainSignals.map(\.nights), original.strainSignals.map(\.nights))
            XCTAssertEqual(back.strainSignals.map(\.usual), original.strainSignals.map(\.usual))
            XCTAssertTrue(back.strainSignals.allSatisfy(\.isOff), "only off signals are stored")

            // Redrawn with today's copy: every line the card and the detail screen show.
            XCTAssertEqual(ReadinessSummaryView.headline(back.outcome)?.text,
                           ReadinessSummaryView.headline(original.outcome)?.text)
            XCTAssertEqual(ReadinessSummaryView.spokenText(back), ReadinessSummaryView.spokenText(original))
            XCTAssertEqual(ReadinessVerdictCopy.cardReasons(back), ReadinessVerdictCopy.cardReasons(original))
            XCTAssertEqual(ReadinessVerdictCopy.cardShortSleepNote(back), ReadinessVerdictCopy.cardShortSleepNote(original))
            XCTAssertEqual(ReadinessVerdictCopy.cardNotes(back), ReadinessVerdictCopy.cardNotes(original))
            XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(back), ReadinessVerdictCopy.basedOnNote(original))
            XCTAssertEqual(ReadinessVerdictCopy.strainCardSignals(back), ReadinessVerdictCopy.strainCardSignals(original))
            for localeID in ["en_GB", "en_US"] {
                let locale = Locale(identifier: localeID)
                let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1, locale: locale) }
                XCTAssertEqual(back.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                               original.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) })
                XCTAssertEqual(ReadinessVerdictCopy.detailShortSleepNote(back, format: format),
                               ReadinessVerdictCopy.detailShortSleepNote(original, format: format))
                XCTAssertEqual(ReadinessVerdictCopy.detailNotes(back, format: format),
                               ReadinessVerdictCopy.detailNotes(original, format: format))
                XCTAssertEqual(back.strainSignals.map { ReadinessFormat.strainDetailLine($0, locale: locale) },
                               original.strainSignals.map { ReadinessFormat.strainDetailLine($0, locale: locale) })
            }

            XCTAssertEqual(try ReadinessRecordCoding.fields(for: back), fields, "read back and written again: unchanged")
        }
    }

    /// The columns for each outcome, and the training context never in the record.
    func testFields_outcomeVerdictAndLearningNights_trainingContextNeverStored() throws {
        let learning = try ReadinessRecordCoding.fields(for: assessment(.learning(nights: 9)))
        XCTAssertEqual(learning.outcomeCode, "learning")
        XCTAssertNil(learning.verdictCode)
        XCTAssertEqual(learning.learningNights, 9)
        let rest = try ReadinessRecordCoding.fields(for: assessment(.verdict(.restToday)))
        XCTAssertEqual(rest.outcomeCode, "verdict")
        XCTAssertEqual(rest.verdictCode, "restToday")
        XCTAssertNil(rest.learningNights)
        XCTAssertEqual(try ReadinessRecordCoding.fields(for: assessment(.waiting)).outcomeCode, "waiting")
        XCTAssertEqual(try ReadinessRecordCoding.fields(for: assessment(.notEnoughData)).outcomeCode, "notEnoughData")

        let trained = try ReadinessRecordCoding.fields(for: assessment(
            .verdict(.readyToTrain), used: triad, allInRange: true,
            training: ReadinessTrainingContext(workingSets: 18, usualWorkingSets: 12)))
        XCTAssertFalse(trained.detailJSON.contains("18"), "no training figure in the record")
        XCTAssertFalse(trained.detailJSON.lowercased().contains("working"), "no training context in the record")
        XCTAssertEqual(trained.detailJSON,
                       #"{"allInUsualRange":true,"flags":[],"learning":[],"missing":[],"notes":[],"restingHeartRateNotInYet":false,"strain":[],"used":["sleep","hrv","restingHeartRate"]}"#,
                       "the detail's keys and form are pinned")
    }

    /// Temperatures are stored in °C (CLAUDE.md rule #4) and converted only when drawn: the record holds the °C mean
    /// and usual, never a °F figure or a unit, and the line reads in the locale's unit.
    func testWristTemperature_storedInCelsius_convertedOnlyAtDisplay() throws {
        let wrist = reading(.wristTemperature, mean: 35.4, nights: 4, usual: 34.8)
        let fields = try ReadinessRecordCoding.fields(for: assessment(.notEnoughData, strain: [wrist]))
        XCTAssertTrue(fields.detailJSON.contains(#""mean":35.4"#), fields.detailJSON)
        XCTAssertTrue(fields.detailJSON.contains(#""usual":34.8"#), fields.detailJSON)
        XCTAssertFalse(fields.detailJSON.contains("°"), "no unit is stored")
        XCTAssertFalse(fields.detailJSON.contains("95.7"), "no °F figure is stored")

        let back = try XCTUnwrap(ReadinessRecordCoding.assessment(from: fields)?.strainSignals.first)
        XCTAssertEqual(back.mean, 35.4)
        XCTAssertEqual(back.usual, 34.8)
        XCTAssertEqual(ReadinessFormat.strainDetailLine(back, locale: Locale(identifier: "en_GB")),
                       "Wrist temperature — averaging 0.6 °C above your usual over 4 nights")
        XCTAssertEqual(ReadinessFormat.strainDetailLine(back, locale: Locale(identifier: "en_US")),
                       "Wrist temperature — averaging 1.1 °F above your usual over 4 nights")
    }

    // MARK: - The stable code table

    /// The codes are part of the on-disk format: pinned literally, every case, both ways.
    func testCodeTable_isStable_everyCaseBothWays() {
        let signals: [(ReadinessSignal, String)] = [
            (.sleep, "sleep"), (.hrv, "hrv"), (.restingHeartRate, "restingHeartRate"),
            (.respiratoryRate, "respiratoryRate"), (.wristTemperature, "wristTemperature"),
            (.activeEnergy, "activeEnergy"), (.exerciseTime, "exerciseTime"), (.bloodOxygen, "bloodOxygen"),
            (.steps, "steps")
        ]
        XCTAssertEqual(signals.count, ReadinessSignal.allCases.count, "every signal has a code")
        for (signal, code) in signals {
            XCTAssertEqual(ReadinessRecordCodes.code(signal), code)
            XCTAssertEqual(ReadinessRecordCodes.signal(code), signal)
        }
        let verdicts: [(ReadinessVerdict, String)] = [
            (.readyToTrain, "readyToTrain"), (.takeItEasier, "takeItEasier"), (.restToday, "restToday")
        ]
        XCTAssertEqual(verdicts.count, ReadinessVerdict.allCases.count)
        for (verdict, code) in verdicts {
            XCTAssertEqual(ReadinessRecordCodes.code(verdict), code)
            XCTAssertEqual(ReadinessRecordCodes.verdict(code), verdict)
        }
        let reasons: [(ReadinessFlag.Reason, String)] = [
            (.wellBelowUsual, "wellBelowUsual"), (.wellAboveUsual, "wellAboveUsual"),
            (.sleepUnderSixHours, "sleepUnderSixHours"),
            (.restingHeartRateUp, "restingHeartRateUp"), (.restingHeartRateWellUp, "restingHeartRateWellUp"),
            (.hrvLow, "hrvLow"), (.hrvWeekLow, "hrvWeekLow"), (.sleepUnderUsual, "sleepUnderUsual"),
            (.restingHeartRateSlightlyUp, "restingHeartRateSlightlyUp"),
            (.restingHeartRateUnusuallyLow, "restingHeartRateUnusuallyLow"), (.hrvSlightlyLow, "hrvSlightlyLow"),
            (.restingHeartRateRising, "restingHeartRateRising")
        ]
        XCTAssertEqual(reasons.count, ReadinessRecordCodes.allReasons.count, "every reason has a code")
        XCTAssertEqual(Set(reasons.map(\.1)).count, reasons.count, "no two reasons share a code")
        for (reason, code) in reasons {
            XCTAssertEqual(ReadinessRecordCodes.code(reason), code)
            XCTAssertEqual(ReadinessRecordCodes.reason(code), reason)
        }
        XCTAssertEqual(ReadinessRecordCodes.code(StrainDirection.up), "up")
        XCTAssertEqual(ReadinessRecordCodes.code(StrainDirection.down), "down")
        XCTAssertEqual(ReadinessRecordCodes.direction("up"), .up)
        XCTAssertEqual(ReadinessRecordCodes.direction("down"), .down)
        XCTAssertEqual([ReadinessRecordCodes.learning, ReadinessRecordCodes.waiting, ReadinessRecordCodes.verdict,
                        ReadinessRecordCodes.notEnoughData], ["learning", "waiting", "verdict", "notEnoughData"])
        XCTAssertEqual(ReadinessRecordCoding.ruleVersion, 4, "version 4: the night-time resting heart rate (F3, 2026-11-08)")
    }

    /// An unknown stored code — from a newer app, or a damaged row — reads back as nil: a neutral, empty cell. Never
    /// a crash, never a guessed colour.
    func testUnknownCodes_degradeToANeutralCell_neverACrash() throws {
        XCTAssertNil(ReadinessRecordCoding.outcome(outcomeCode: "someNewOutcome", verdictCode: nil, learningNights: nil))
        XCTAssertNil(ReadinessRecordCoding.outcome(outcomeCode: "verdict", verdictCode: "greenish", learningNights: nil))
        XCTAssertNil(ReadinessRecordCoding.outcome(outcomeCode: "verdict", verdictCode: nil, learningNights: nil))
        XCTAssertNil(ReadinessRecordCoding.outcome(outcomeCode: "learning", verdictCode: nil, learningNights: nil))
        XCTAssertNil(ReadinessRecordCoding.outcome(outcomeCode: "", verdictCode: nil, learningNights: nil))
        XCTAssertNil(ReadinessRecordCodes.signal("heartRate"))
        XCTAssertNil(ReadinessRecordCodes.reason("wellOff"))
        XCTAssertNil(ReadinessRecordCodes.direction("sideways"))

        let good = try ReadinessRecordCoding.fields(for: assessment(
            .verdict(.takeItEasier), flags: [ReadinessFlag(signal: .hrv, reason: .wellBelowUsual, value: 38, usual: 52)],
            used: triad, strain: strainSet))
        func with(_ json: String) -> ReadinessRecordFields {
            ReadinessRecordFields(outcomeCode: good.outcomeCode, verdictCode: good.verdictCode,
                                  learningNights: good.learningNights, detailJSON: json)
        }
        XCTAssertNotNil(ReadinessRecordCoding.assessment(from: good))
        XCTAssertNil(ReadinessRecordCoding.assessment(from: with(good.detailJSON.replacingOccurrences(
            of: #""signal":"hrv","usual":52"#, with: #""signal":"heartRate","usual":52"#))), "an unknown flag signal")
        XCTAssertNil(ReadinessRecordCoding.assessment(from: with(good.detailJSON.replacingOccurrences(
            of: "wellBelowUsual", with: "wellOff"))), "an unknown reason")
        XCTAssertNil(ReadinessRecordCoding.assessment(from: with(good.detailJSON.replacingOccurrences(
            of: #""direction":"down""#, with: #""direction":"sideways""#))), "an unknown direction")
        XCTAssertNil(ReadinessRecordCoding.assessment(from: with(good.detailJSON.replacingOccurrences(
            of: #""used":["sleep""#, with: #""used":["naps""#))), "an unknown used signal")
        XCTAssertNil(ReadinessRecordCoding.assessment(from: with("{not json")), "a detail that won't decode")
        XCTAssertNil(ReadinessRecordCoding.assessment(from: ReadinessRecordFields(
            outcomeCode: "someNewOutcome", verdictCode: nil, learningNights: nil, detailJSON: good.detailJSON)))

        // On the strip: the unknown record's day is an empty cell, read as "no record".
        let calendar = london
        let today = at(2026, 10, 27, 8, 0, calendar)
        let cells = ReadinessHistoryStrip.cells(
            today: today, todayOutcome: .verdict(.readyToTrain),
            records: [(dayKey: "2026-10-26", outcome: ReadinessRecordCoding.outcome(
                outcomeCode: "someNewOutcome", verdictCode: nil, learningNights: nil))],
            calendar: calendar)
        XCTAssertNil(cells[5].outcome)
        XCTAssertEqual(ReadinessHistoryStripView.spokenText(cells[5], calendar: calendar,
                                                            locale: Locale(identifier: "en_US")),
                       "Monday, no record")
    }

    // MARK: - Old records, new rules (rule version 3, 2026-11-08)

    /// A record written under rule version 2 — its detail exactly as that version wrote it, with no `notes` and no
    /// `nights` — still decodes and redraws with its OWN strings: "Sleep under 6 hours", "well below / well above your
    /// usual", and the short-sleep note.
    func testVersionTwoRecord_stillRendersItsOldStrings() throws {
        let format: (ReadinessSignal, Double) -> String = {
            ReadinessFormat.text(for: $0, value: $1, locale: Locale(identifier: "en_GB"))
        }
        let rest = try XCTUnwrap(ReadinessRecordCoding.assessment(from: ReadinessRecordFields(
            outcomeCode: "verdict", verdictCode: "restToday", learningNights: nil,
            detailJSON: #"{"allInUsualRange":false,"flags":[{"reason":"sleepUnderSixHours","signal":"sleep","value":5.5},{"reason":"wellBelowUsual","signal":"hrv","usual":52,"value":38},{"reason":"wellAboveUsual","signal":"restingHeartRate","usual":55,"value":61}],"learning":[],"missing":[],"restingHeartRateNotInYet":false,"strain":[],"used":["sleep","hrv","restingHeartRate"]}"#)))
        XCTAssertEqual(rest.outcome, .verdict(.restToday))
        XCTAssertTrue(rest.notes.isEmpty)
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(rest),
                       "Sleep under 6 hours · HRV well below your usual · Resting heart rate well above your usual")
        XCTAssertEqual(rest.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Sleep 5h 30m — under 6 hours", "HRV 38 ms — well below your usual 52 ms",
                        "Resting heart rate 61 bpm — well above your usual 55 bpm"])

        let noted = try XCTUnwrap(ReadinessRecordCoding.assessment(from: ReadinessRecordFields(
            outcomeCode: "verdict", verdictCode: "readyToTrain", learningNights: nil,
            detailJSON: #"{"allInUsualRange":true,"flags":[],"learning":[],"missing":[],"restingHeartRateNotInYet":false,"shortSleepHours":5.5,"strain":[],"used":["sleep","hrv","restingHeartRate"]}"#)))
        XCTAssertEqual(noted.shortSleepNoteHours, 5.5)
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(noted), ["Sleep under 6 hours"])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(noted, format: format), ["Sleep 5h 30m — under 6 hours"])
        XCTAssertEqual(ReadinessSummaryView.spokenText(noted),
                       "Ready to train. Sleep, HRV and resting heart rate in your normal range or better. Train as planned. Sleep under 6 hours")

        // A rubric reason stored without the figures it is drawn with is damaged: nil, a neutral cell — never a guess.
        func detail(_ flag: String) -> ReadinessRecordFields {
            ReadinessRecordFields(outcomeCode: "verdict", verdictCode: "takeItEasier", learningNights: nil,
                                  detailJSON: #"{"allInUsualRange":false,"flags":["# + flag + #"],"learning":[],"missing":[],"notes":[],"restingHeartRateNotInYet":false,"strain":[],"used":["sleep","hrv","restingHeartRate"]}"#)
        }
        XCTAssertNotNil(ReadinessRecordCoding.assessment(from: detail(#"{"reason":"hrvLow","signal":"hrv","usual":52,"value":40}"#)))
        XCTAssertNil(ReadinessRecordCoding.assessment(from: detail(#"{"reason":"hrvLow","signal":"hrv","value":40}"#)),
                     "no usual")
        XCTAssertNotNil(ReadinessRecordCoding.assessment(from: detail(#"{"nights":5,"reason":"hrvWeekLow","signal":"hrv","usual":52,"value":45}"#)))
        XCTAssertNil(ReadinessRecordCoding.assessment(from: detail(#"{"reason":"hrvWeekLow","signal":"hrv","usual":52,"value":45}"#)),
                     "no nights")
    }

    /// A NEW record never carries an old code or the short-sleep note: across a grid of sleep, HRV and resting heart
    /// rate readings — each far beyond the band the worse way, where the old rules flagged — with and without the
    /// trends, `assess` writes only the rubric's codes.
    func testNewRecord_neverWritesAnOldCode() throws {
        let asOf = at(2026, 10, 27, 15, 0, london)
        func state(_ signal: ReadinessSignal, _ value: Double, _ usual: Double) -> SignalDisplayState {
            SignalDisplayState(signal: signal, value: value, unit: signal.unit, baseline: usual, sampleDays: 30,
                               state: .valueWithBaseline, lastReadingDate: asOf)
        }
        func deviation(_ signal: ReadinessSignal, _ value: Double, _ usual: Double) -> SignalDeviation {
            // 3 robust SD from usual, the way the reading moved — far beyond the old single-day band.
            let distance = value == usual ? 0 : (value > usual ? 3.0 : -3.0)
            return SignalDeviation(signal: signal, status: .measured, value: value, baseline: usual, spread: 1,
                                   delta: value - usual, percentOfUsual: value / usual * 100, distance: distance)
        }
        let trendSets: [ReadinessTrends] = [
            .none,
            ReadinessTrends(hrvWeek: HRVWeekTrend(mean: 44, nights: 6, usual: 52),
                            restingHeartRateRise: RestingHeartRateRise(mean: 60, days: 7, usual: 55, slope: 1,
                                                                       slopeDays: 5))
        ]
        var written = 0
        for sleep in [4.0, 5.5, 5.95, 6.0, 7.0, 8.5] {
            for hrv in [30.0, 41.0, 46.0, 52.0, 70.0] {
                for rhr in [44.0, 52.0, 57.0, 58.0, 60.0, 66.0] {
                    for trends in trendSets {
                        let cores: [(ReadinessSignal, Double, Double)] = [(.sleep, sleep, 7.0), (.hrv, hrv, 52),
                                                                          (.restingHeartRate, rhr, 55)]
                        let a = ReadinessVerdictLogic.assess(signals: cores.map { state($0.0, $0.1, $0.2) },
                                                             deviations: cores.map { deviation($0.0, $0.1, $0.2) },
                                                             trends: trends, trainingLoad: nil, asOf: asOf,
                                                             calendar: london)
                        XCTAssertNil(a.shortSleepNoteHours)
                        let json = try ReadinessRecordCoding.fields(for: a).detailJSON
                        for old in ["wellBelowUsual", "wellAboveUsual", "sleepUnderSixHours", "shortSleepHours"] {
                            XCTAssertFalse(json.contains(old), "\(old) in \(json)")
                        }
                        written += 1
                    }
                }
            }
        }
        XCTAssertEqual(written, 360)
    }

    // MARK: - The write policy (one writer, injected clock and calendar)

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func records(_ container: ModelContainer) throws -> [ReadinessDay] {
        try ModelContext(container).fetch(FetchDescriptor<ReadinessDay>(sortBy: [SortDescriptor(\.dayKey)]))
    }

    /// One record per sleep day: a later refresh the same day OVERWRITES it (outcome, detail, time), and the next
    /// day gets its own. Learning, waiting and not-enough-data days are recorded too.
    func testWritePolicy_oneRecordPerDay_overwrittenByALaterRefresh() throws {
        let container = try makeContainer()
        let store = ReadinessHistoryStore(container: container)
        let calendar = london

        XCTAssertEqual(store.record(assessment(.waiting), accessState: .connected,
                                    asOf: at(2026, 10, 27, 7, 0, calendar), calendar: calendar), .written)
        XCTAssertEqual(store.record(assessment(.verdict(.takeItEasier),
                                               flags: [ReadinessFlag(signal: .hrv, reason: .wellBelowUsual,
                                                                     value: 38, usual: 52)], used: triad),
                                    accessState: .connected, asOf: at(2026, 10, 27, 9, 30, calendar),
                                    calendar: calendar), .written)
        var all = try records(container)
        XCTAssertEqual(all.count, 1, "one record for the day — overwritten, never a second")
        let day = try XCTUnwrap(all.first)
        XCTAssertEqual(day.dayKey, "2026-10-27")
        XCTAssertEqual(day.day, calendar.startOfDay(for: at(2026, 10, 27, 9, 30, calendar)))
        XCTAssertEqual(day.recordedAt, at(2026, 10, 27, 9, 30, calendar), "the later refresh's time")
        XCTAssertEqual(day.outcomeCode, "verdict")
        XCTAssertEqual(day.verdictCode, "takeItEasier")
        XCTAssertEqual(day.ruleVersion, ReadinessRecordCoding.ruleVersion)
        XCTAssertTrue(day.detailJSON.contains("wellBelowUsual"))

        // The next days, each its own — learning and not enough data recorded too.
        store.record(assessment(.learning(nights: 9)), accessState: .connected,
                     asOf: at(2026, 10, 28, 0, 30, calendar), calendar: calendar)
        store.record(assessment(.notEnoughData), accessState: .connected,
                     asOf: at(2026, 10, 29, 11, 0, calendar), calendar: calendar)
        all = try records(container)
        XCTAssertEqual(all.map(\.dayKey), ["2026-10-27", "2026-10-28", "2026-10-29"])
        XCTAssertEqual(all.map(\.outcomeCode), ["verdict", "learning", "notEnoughData"])
        XCTAssertEqual(all[1].learningNights, 9)
    }

    /// From 6 PM local on its waking day a record is FINAL: a later refresh that day writes nothing; before 6 PM it
    /// still overwrites. The next morning's refresh writes the next day's record.
    func testWritePolicy_frozenFromSixPM_onItsWakingDay() throws {
        let container = try makeContainer()
        let store = ReadinessHistoryStore(container: container)
        let calendar = london

        XCTAssertEqual(store.record(assessment(.verdict(.takeItEasier)), accessState: .connected,
                                    asOf: at(2026, 10, 27, 17, 59, calendar), calendar: calendar), .written)
        for (hour, minute) in [(18, 0), (18, 1), (23, 59)] {
            XCTAssertEqual(store.record(assessment(.verdict(.restToday)), accessState: .connected,
                                        asOf: at(2026, 10, 27, hour, minute, calendar), calendar: calendar),
                           .skipped, "\(hour):\(minute) — the day is final")
        }
        var all = try records(container)
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.verdictCode, "takeItEasier", "the 5:59 PM record stands")
        XCTAssertEqual(all.first?.recordedAt, at(2026, 10, 27, 17, 59, calendar))

        XCTAssertEqual(store.record(assessment(.verdict(.restToday)), accessState: .connected,
                                    asOf: at(2026, 10, 28, 6, 0, calendar), calendar: calendar), .written)
        all = try records(container)
        XCTAssertEqual(all.map(\.dayKey), ["2026-10-27", "2026-10-28"])
        XCTAssertEqual(all.map { $0.verdictCode ?? "" }, ["takeItEasier", "restToday"])

        // The pure window itself.
        XCTAssertEqual(ReadinessHistoryPolicy.dayToWrite(accessState: .connected,
                                                         asOf: at(2026, 10, 27, 17, 59, calendar), calendar: calendar),
                       calendar.startOfDay(for: at(2026, 10, 27, 12, 0, calendar)))
        XCTAssertNil(ReadinessHistoryPolicy.dayToWrite(accessState: .connected,
                                                       asOf: at(2026, 10, 27, 18, 0, calendar), calendar: calendar))
    }

    /// No record while Health is not connected, loading, off or unavailable — whatever the outcome.
    func testWritePolicy_noRecordInTheExcludedStates() throws {
        let container = try makeContainer()
        let store = ReadinessHistoryStore(container: container)
        let calendar = london
        for state in [ReadinessAccessState.notConnected, .loading, .accessOff, .unavailable] {
            XCTAssertEqual(store.record(assessment(.learning(nights: 0)), accessState: state,
                                        asOf: at(2026, 10, 27, 9, 0, calendar), calendar: calendar), .skipped, "\(state)")
            XCTAssertNil(ReadinessHistoryPolicy.dayToWrite(accessState: state, asOf: at(2026, 10, 27, 9, 0, calendar),
                                                           calendar: calendar))
        }
        XCTAssertEqual(try records(container).count, 0)
    }

    /// Across daylight saving the cutoff stays 6 PM on the wall clock and the day is the calendar day: on the 25-hour
    /// day (BST ends 2026-10-25) and the 23-hour day (BST begins 2026-03-29), 5:59 PM writes and 6 PM doesn't; just
    /// after midnight that follows names the next day.
    func testWritePolicy_acrossDaylightSaving() throws {
        let container = try makeContainer()
        let store = ReadinessHistoryStore(container: container)
        let calendar = london
        for (month, day) in [(10, 25), (3, 29)] {
            XCTAssertEqual(store.record(assessment(.waiting), accessState: .connected,
                                        asOf: at(2026, month, day, 9, 0, calendar), calendar: calendar), .written)
            XCTAssertEqual(store.record(assessment(.verdict(.readyToTrain)), accessState: .connected,
                                        asOf: at(2026, month, day, 17, 59, calendar), calendar: calendar), .written)
            XCTAssertEqual(store.record(assessment(.verdict(.restToday)), accessState: .connected,
                                        asOf: at(2026, month, day, 18, 0, calendar), calendar: calendar), .skipped)
            XCTAssertEqual(store.record(assessment(.notEnoughData), accessState: .connected,
                                        asOf: at(2026, month, day + 1, 0, 15, calendar), calendar: calendar), .written)
        }
        let all = try records(container)
        XCTAssertEqual(all.map(\.dayKey), ["2026-03-29", "2026-03-30", "2026-10-25", "2026-10-26"])
        XCTAssertEqual(all.map(\.outcomeCode), ["verdict", "notEnoughData", "verdict", "notEnoughData"])
        XCTAssertEqual(all.map { $0.verdictCode ?? "" }, ["readyToTrain", "", "readyToTrain", ""])
        for record in all {
            XCTAssertEqual(record.day, calendar.startOfDay(for: record.day), "\(record.dayKey) is a day's start")
            XCTAssertEqual(ReadinessRecordCoding.dayKey(for: record.day, calendar: calendar), record.dayKey)
        }
    }

    /// The key is the local "yyyy-MM-dd" of the injected calendar's zone, in Gregorian digits — the same as
    /// `DateFormatter.localDayKey` in the device's zone.
    func testDayKey_localDayInTheCalendarsZone() {
        let calendar = london
        XCTAssertEqual(ReadinessRecordCoding.dayKey(for: at(2026, 10, 25, 23, 30, calendar), calendar: calendar),
                       "2026-10-25")
        XCTAssertEqual(ReadinessRecordCoding.dayKey(for: at(2026, 3, 29, 0, 30, calendar), calendar: calendar),
                       "2026-03-29")
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        XCTAssertEqual(ReadinessRecordCoding.dayKey(for: at(2026, 10, 25, 12, 0, calendar), calendar: buddhist),
                       "2026-10-25", "Gregorian digits whatever the calendar")
        XCTAssertEqual(ReadinessRecordCoding.dayKey(for: Date(), calendar: .current), DateFormatter.localDayKey(from: Date()))
    }

    // MARK: - The strip's cells

    /// Seven cells, oldest first: the six days before today from their records — an EMPTY cell for a day with no
    /// record — and today from the live card (a stored record for today never replaces it). Calendar days, across the
    /// 25-hour day.
    func testStripCells_sevenDays_todayFromTheLiveCard_aGapIsEmpty() {
        let calendar = london
        let today = at(2026, 10, 27, 8, 0, calendar)
        let cells = ReadinessHistoryStrip.cells(
            today: today, todayOutcome: .verdict(.readyToTrain),
            records: [
                (dayKey: "2026-10-27", outcome: .verdict(.restToday)),       // today's stored record — the live card wins
                (dayKey: "2026-10-26", outcome: .verdict(.takeItEasier)),
                // 2026-10-25 — no record: the gap
                (dayKey: "2026-10-24", outcome: .learning(nights: 9)),
                (dayKey: "2026-10-23", outcome: .waiting),
                (dayKey: "2026-10-22", outcome: .notEnoughData),
                (dayKey: "2026-10-21", outcome: .verdict(.restToday)),
                (dayKey: "2026-10-20", outcome: .verdict(.takeItEasier))      // the eighth day back — outside the strip
            ],
            calendar: calendar)

        XCTAssertEqual(cells.count, 7)
        XCTAssertEqual(cells.map { ReadinessRecordCoding.dayKey(for: $0.day, calendar: calendar) },
                       ["2026-10-21", "2026-10-22", "2026-10-23", "2026-10-24", "2026-10-25", "2026-10-26", "2026-10-27"])
        XCTAssertEqual(cells.map(\.outcome), [.verdict(.restToday), .notEnoughData, .waiting, .learning(nights: 9), nil,
                                              .verdict(.takeItEasier), .verdict(.readyToTrain)])
        XCTAssertEqual(cells.map(\.isToday), [false, false, false, false, false, false, true])
        for cell in cells { XCTAssertEqual(cell.day, calendar.startOfDay(for: cell.day)) }

        // Today with no live card (not connected) is empty too — never a stored or a fake colour.
        let unconnected = ReadinessHistoryStrip.cells(today: today, todayOutcome: nil,
                                                      records: [(dayKey: "2026-10-27", outcome: .verdict(.restToday))],
                                                      calendar: calendar)
        XCTAssertNil(unconnected.last?.outcome)
        XCTAssertTrue(unconnected.allSatisfy { $0.outcome == nil }, "no records → seven empty cells")

        // VoiceOver, per cell: the weekday, then the headline's own words.
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(cells.map { ReadinessHistoryStripView.spokenText($0, calendar: calendar, locale: us) }, [
            "Wednesday, Rest today",
            "Thursday, Not enough data from last night",
            "Friday, Waiting for last night's data",
            "Saturday, Learning your normal · 9 of 14 nights",
            "Sunday, no record",
            "Monday, Take it easier",
            "Tuesday, Ready to train"
        ])
    }
}
