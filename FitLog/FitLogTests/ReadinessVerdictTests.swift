import XCTest
@testable import FitLog

/// Phase 5.4 slice 2b — the readiness verdict (HK1 as amended, HK15): every branch of the rule, the band's edge, the
/// 6-hour sleep line and its note (slice 3a: a note that never changes the colour, unless sleep also flags), learning,
/// waiting, a missing resting heart rate, training load never changing the colour, and every approved string, exactly.
/// Slice 3b: signs of strain (HK16) — their line in every outcome, and the raise to at least Take it easier, never
/// lowering. Pure inputs (display states and deviations built directly), an injected clock and calendar; no HealthKit.
@MainActor
final class ReadinessVerdictTests: XCTestCase {

    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func u(_ s: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = utc.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)!
    }

    /// 08:00 — before noon, so a signal last read yesterday is waiting.
    private var morning: Date { u("2026-05-01 08:00:00") }
    private var afternoon: Date { u("2026-05-01 15:00:00") }

    // MARK: - Builders

    /// One core signal: its reading (nil = none last night), its usual, its distance from usual in robust SDs (nil =
    /// not measured), its days of data, and the day of its last reading.
    private struct Core {
        var value: Double?
        var usual: Double
        var distance: Double?
        var days = 30
        var lastReading: String? = nil
    }

    private func state(_ signal: ReadinessSignal, _ core: Core) -> SignalDisplayState {
        let hasBaseline = core.days >= ReadinessLogic.baselineMinimumDays
        let dataState: ReadinessDataState
        if core.value != nil {
            dataState = hasBaseline ? .valueWithBaseline : .valueNoBaseline
        } else {
            dataState = core.days > 0 ? .noReadingLastNight : .signalUnavailable
        }
        let last = core.lastReading.map(u) ?? (core.value != nil ? u("2026-05-01 00:00:00") : nil)
        return SignalDisplayState(signal: signal, value: core.value, unit: signal.unit,
                                  baseline: dataState == .valueWithBaseline ? core.usual : nil,
                                  sampleDays: core.days, state: dataState, lastReadingDate: last)
    }

    /// The deviation the engine gives for that display state (`ReadinessLogic.deviation`): state 2 → `.noBaseline`,
    /// 3 → `.noReading`, 4 → `.unavailable`; state 1 with no distance → `.noSpread`; otherwise `.measured`.
    private func deviation(_ signal: ReadinessSignal, _ core: Core) -> SignalDeviation {
        let display = state(signal, core)
        func unmeasured(_ status: SignalDeviation.Status) -> SignalDeviation {
            SignalDeviation(signal: signal, status: status, value: nil, baseline: nil, spread: nil, delta: nil,
                            percentOfUsual: nil, distance: nil)
        }
        switch display.state {
        case .valueNoBaseline:    return unmeasured(.noBaseline(sampleDays: core.days))
        case .noReadingLastNight: return unmeasured(.noReading)
        case .signalUnavailable:  return unmeasured(.unavailable)
        case .valueWithBaseline:  break
        }
        guard let value = core.value, let distance = core.distance else { return unmeasured(.noSpread) }
        return SignalDeviation(signal: signal, status: .measured, value: value, baseline: core.usual, spread: 1,
                               delta: value - core.usual, percentOfUsual: value / core.usual * 100, distance: distance)
    }

    private let normalSleep = Core(value: 7.2, usual: 7.0, distance: 0.3)
    private let normalHRV = Core(value: 54, usual: 52, distance: 0.4)
    private let normalRHR = Core(value: 55, usual: 55, distance: 0)

    private func assess(sleep: Core? = nil, hrv: Core? = nil, rhr: Core? = nil, strain: ReadinessStrain? = nil,
                        trainingLoad: TrainingLoadSummary? = nil, asOf: Date? = nil) -> ReadinessAssessment {
        let cores: [(ReadinessSignal, Core)] = [(.sleep, sleep ?? normalSleep), (.hrv, hrv ?? normalHRV),
                                                (.restingHeartRate, rhr ?? normalRHR)]
        return ReadinessVerdictLogic.assess(signals: cores.map { state($0.0, $0.1) },
                                            deviations: cores.map { deviation($0.0, $0.1) }, strain: strain ?? .none,
                                            trainingLoad: trainingLoad, asOf: asOf ?? afternoon, calendar: utc)
    }

    /// A strain reading as the engine builds it, off or not.
    private func strainReading(_ signal: ReadinessSignal, mean: Double, usual: Double, nights: Int = 5,
                               off: Bool = true) -> StrainSignalReading {
        StrainSignalReading(signal: signal, direction: signal.strainDirection ?? .up, mean: mean, nights: nights,
                            usual: usual, spread: 1, distance: off ? 1 : 0.2, isOff: off)
    }

    /// Signs of strain: resting heart rate and respiratory rate off (and HRV counted, not off).
    private var strain: ReadinessStrain {
        ReadinessStrain(counted: [strainReading(.restingHeartRate, mean: 59, usual: 55),
                                  strainReading(.hrv, mean: 60, usual: 61, off: false),
                                  strainReading(.respiratoryRate, mean: 14.6, usual: 13.8)])
    }

    /// One signal off: not strain.
    private var oneSignalOff: ReadinessStrain {
        ReadinessStrain(counted: [strainReading(.restingHeartRate, mean: 59, usual: 55),
                                  strainReading(.hrv, mean: 60, usual: 61, off: false)])
    }

    private func verdict(_ assessment: ReadinessAssessment) -> ReadinessVerdict? {
        if case .verdict(let verdict) = assessment.outcome { return verdict }
        return nil
    }

    // MARK: - Every branch of the rule

    /// No flag → Ready to train, with the green reason.
    func testVerdict_noFlag_readyToTrain_withTheUsualRangeReason() {
        let a = assess()
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
        XCTAssertTrue(a.allInUsualRange)
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(a), "Sleep, HRV and resting heart rate in your normal range or better")
        XCTAssertNil(ReadinessVerdictCopy.basedOnNote(a))
    }

    /// HRV well below AND resting heart rate well above, together → Rest today; with sleep flagged too, still Rest.
    func testVerdict_hrvAndRestingHeartRateTogether_restToday() {
        let lowHRV = Core(value: 38, usual: 52, distance: -2.1)
        let highRHR = Core(value: 61, usual: 55, distance: 2.4)
        let a = assess(hrv: lowHRV, rhr: highRHR)
        XCTAssertEqual(a.outcome, .verdict(.restToday))
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(a),
                       "HRV well below your usual · Resting heart rate well above your usual")
        XCTAssertEqual(verdict(assess(sleep: Core(value: 5.0, usual: 7.0, distance: -3), hrv: lowHRV, rhr: highRHR)),
                       .restToday)
    }

    /// Any other flag → Take it easier: HRV alone, resting heart rate alone, sleep below usual alone, sleep below usual
    /// AND under 6 hours alone, and sleep with HRV.
    func testVerdict_anyOtherFlag_takeItEasier() {
        let lowHRV = Core(value: 38, usual: 52, distance: -2.1)
        let highRHR = Core(value: 61, usual: 55, distance: 2.4)
        let lowSleep = Core(value: 6.2, usual: 7.4, distance: -1.6)
        let shortSleep = Core(value: 5.4, usual: 7.0, distance: -1.8)
        XCTAssertEqual(verdict(assess(hrv: lowHRV)), .takeItEasier)
        XCTAssertEqual(verdict(assess(rhr: highRHR)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: lowSleep)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: shortSleep)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: lowSleep, hrv: lowHRV)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: shortSleep, rhr: highRHR)), .takeItEasier)
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(assess(sleep: lowSleep)), "Sleep well below your usual")
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(assess(sleep: shortSleep)), "Sleep under 6 hours")
        XCTAssertFalse(assess(hrv: lowHRV).allInUsualRange)
    }

    /// Sleep both well below its usual AND under 6 hours shows ONE sleep reason, "Sleep under 6 hours" — on the card
    /// and on the detail screen — alone (Take it easier) and beside HRV and resting heart rate (Rest today).
    func testSleepWellBelowAndUnderSixHours_onlyTheUnderSixHoursReason() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        let shortAndLow = Core(value: 5 + 20.0 / 60, usual: 7.5, distance: -3.4)
        let alone = assess(sleep: shortAndLow)
        XCTAssertEqual(alone.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(alone.flags, [ReadinessFlag(signal: .sleep, reason: .sleepUnderSixHours, value: 5 + 20.0 / 60,
                                                   usual: nil)])
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(alone), "Sleep under 6 hours")
        XCTAssertEqual(alone.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Sleep 5h 20m — under 6 hours"])
        // A reason, so not also a note.
        XCTAssertNil(alone.shortSleepNoteHours)
        XCTAssertNil(ReadinessVerdictCopy.cardShortSleepNote(alone))
        XCTAssertNil(ReadinessVerdictCopy.detailShortSleepNote(alone, format: format))

        let rest = assess(sleep: shortAndLow, hrv: Core(value: 38, usual: 52, distance: -2.1),
                          rhr: Core(value: 61, usual: 55, distance: 2.4))
        XCTAssertEqual(rest.outcome, .verdict(.restToday))
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(rest),
                       "Sleep under 6 hours · HRV well below your usual · Resting heart rate well above your usual")
        XCTAssertEqual(rest.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Sleep 5h 20m — under 6 hours", "HRV 38 ms — well below your usual 52 ms",
                        "Resting heart rate 61 bpm — well above your usual 55 bpm"])
    }

    /// The green reason needs a REAL comparison for all three: a core signal in display state 1 whose deviation is
    /// `.noSpread` (nothing was compared) still gives Ready to train, but not the green reason.
    func testGreenReason_needsEveryCoreDeviationMeasured_noSpreadWithholdsIt() {
        let cores: [(ReadinessSignal, Core)] = [(.sleep, normalSleep), (.hrv, normalHRV), (.restingHeartRate, normalRHR)]
        let signals = cores.map { state($0.0, $0.1) }
        XCTAssertTrue(ReadinessVerdictLogic.assess(signals: signals, deviations: cores.map { deviation($0.0, $0.1) },
                                                   trainingLoad: nil, asOf: afternoon, calendar: utc).allInUsualRange,
                      "all three measured: the green reason")
        for index in cores.indices {
            var deviations = cores.map { deviation($0.0, $0.1) }
            deviations[index] = SignalDeviation(signal: cores[index].0, status: .noSpread, value: nil, baseline: nil,
                                                spread: nil, delta: nil, percentOfUsual: nil, distance: nil)
            XCTAssertEqual(signals[index].state, .valueWithBaseline)
            let a = ReadinessVerdictLogic.assess(signals: signals, deviations: deviations, trainingLoad: nil,
                                                 asOf: afternoon, calendar: utc)
            XCTAssertEqual(a.outcome, .verdict(.readyToTrain), "\(cores[index].0)")
            XCTAssertFalse(a.allInUsualRange, "\(cores[index].0) .noSpread")
            XCTAssertNil(ReadinessVerdictCopy.cardReasons(a), "\(cores[index].0) .noSpread")
        }
    }

    /// A core signal with a reading but no baseline yet is NOT used — it can't flag, and a verdict without it can't
    /// claim it — and the note names it as still being learned. Sleep included: under 6 hours is only a note, so an
    /// unbaselined sleep judges nothing.
    func testUnbaselinedCoreSignal_notUsed_andNamedInTheNote() {
        let newRHR = Core(value: 72, usual: 0, distance: nil, days: 5)
        let a = assess(rhr: newRHR)
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertEqual(a.usedSignals, [.sleep, .hrv])
        XCTAssertEqual(a.learningSignals, [.restingHeartRate])
        XCTAssertTrue(a.missingSignals.isEmpty)
        XCTAssertFalse(a.allInUsualRange)
        XCTAssertNil(ReadinessVerdictCopy.cardReasons(a))
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(a),
                       "Based on sleep and HRV — still learning your normal resting heart rate")
        // An unbaselined HRV is left out the same way: the verdict is based on sleep and resting heart rate only.
        let newHRV = assess(hrv: Core(value: 41, usual: 0, distance: nil, days: 9))
        XCTAssertEqual(newHRV.outcome, .verdict(.readyToTrain))
        XCTAssertEqual(newHRV.usedSignals, [.sleep, .restingHeartRate])
        XCTAssertEqual(newHRV.learningSignals, [.hrv])
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(newHRV),
                       "Based on sleep and resting heart rate — still learning your normal HRV")

        let newSleep = assess(sleep: Core(value: 7.5, usual: 0, distance: nil, days: 6))
        XCTAssertEqual(newSleep.usedSignals, [.hrv, .restingHeartRate])
        XCTAssertEqual(newSleep.learningSignals, [.sleep])
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(newSleep),
                       "Based on HRV and resting heart rate — still learning your normal sleep")

        // The only reading is an unbaselined resting heart rate: nothing is measured, so no verdict.
        let none = Core(value: nil, usual: 50, distance: nil, lastReading: "2026-04-25 00:00:00")
        XCTAssertEqual(assess(sleep: none, hrv: none, rhr: newRHR).outcome, .notEnoughData)
    }

    /// A verdict needs at least TWO core signals measured against their usual last night (a `.measured` deviation);
    /// sleep under 6 hours with no baseline never counts toward the two. Fewer → "Not enough data from last night".
    func testVerdict_needsTwoCoreSignalsMeasuredLastNight() {
        let noReading = Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-29 00:00:00")
        // Two measured (sleep and HRV; no resting heart rate) → a verdict.
        XCTAssertEqual(assess(rhr: noReading).outcome, .verdict(.readyToTrain))
        // One measured (HRV; sleep and resting heart rate with no reading, after noon) → not enough data.
        XCTAssertEqual(assess(sleep: noReading, rhr: noReading).outcome, .notEnoughData)
        // HRV and resting heart rate with no reading after noon, sleep measured → no verdict.
        XCTAssertEqual(assess(hrv: noReading, rhr: noReading).outcome, .notEnoughData)
        // Sleep under 6 hours with no baseline beside ONE measured signal → no verdict: it doesn't count toward the two.
        let shortNewSleep = Core(value: 5.0, usual: 0, distance: nil, days: 8)
        XCTAssertEqual(assess(sleep: shortNewSleep, rhr: noReading).outcome, .notEnoughData)
        // Sleep under 6 hours alone: nothing measured → no verdict.
        XCTAssertEqual(assess(sleep: shortNewSleep, hrv: noReading, rhr: noReading).outcome, .notEnoughData)
        // A `.noSpread` deviation isn't measured either: with one other signal missing, no verdict.
        let noSpreadHRV = Core(value: 54, usual: 52, distance: nil)
        XCTAssertEqual(assess(hrv: noSpreadHRV, rhr: noReading).outcome, .notEnoughData)
        XCTAssertEqual(ReadinessVerdictCopy.notEnoughData, "Not enough data from last night")
        // No verdict, so no reasons and no note.
        let a = assess(sleep: noReading, rhr: noReading)
        XCTAssertNil(ReadinessVerdictCopy.cardReasons(a))
        XCTAssertNil(ReadinessVerdictCopy.basedOnNote(a))
        XCTAssertTrue(a.flags.isEmpty)
    }

    /// The order of the states: learning, then waiting, then not enough data, then the verdict.
    func testOrder_learningThenWaitingThenNotEnoughData() {
        let waiting = Core(value: nil, usual: 7, distance: nil, lastReading: "2026-04-30 00:00:00")
        let noReading = Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-29 00:00:00")
        // Learning beats not enough data: one baseline only, and nothing measured.
        XCTAssertEqual(assess(sleep: Core(value: nil, usual: 7, distance: nil, days: 5, lastReading: "2026-04-29 00:00:00"),
                              hrv: Core(value: 50, usual: 0, distance: nil, days: 6), rhr: noReading).outcome,
                       .learning(nights: 6))
        // Waiting beats not enough data: sleep waiting in the morning, only HRV measured.
        XCTAssertEqual(assess(sleep: waiting, rhr: noReading, asOf: morning).outcome, .waiting)
        // After noon the same readings are not enough data.
        XCTAssertEqual(assess(sleep: waiting, rhr: noReading, asOf: afternoon).outcome, .notEnoughData)
        // Two measured → past every state, to the verdict.
        XCTAssertEqual(assess(rhr: noReading, asOf: afternoon).outcome, .verdict(.readyToTrain))
    }

    /// Exactly at the band (±1.0 robust SD) is inside it — never a flag; just beyond it flags.
    func testFlag_exactlyAtTheBand_neverFlags() {
        let band = ReadinessLogic.singleDayDeviationBand
        XCTAssertEqual(verdict(assess(hrv: Core(value: 45, usual: 52, distance: -band))), .readyToTrain)
        XCTAssertEqual(verdict(assess(rhr: Core(value: 57, usual: 55, distance: band))), .readyToTrain)
        XCTAssertEqual(verdict(assess(sleep: Core(value: 6.5, usual: 7.0, distance: -band))), .readyToTrain)
        XCTAssertEqual(verdict(assess(hrv: Core(value: 45, usual: 52, distance: -band - 0.01))), .takeItEasier)
        XCTAssertEqual(verdict(assess(rhr: Core(value: 57, usual: 55, distance: band + 0.01))), .takeItEasier)
    }

    /// A move the BETTER way never flags, however far: HRV up, resting heart rate down, sleep up.
    func testFlag_aBetterDirectionMove_neverFlags() {
        let a = assess(sleep: Core(value: 9.0, usual: 7.0, distance: 4), hrv: Core(value: 80, usual: 52, distance: 3.5),
                       rhr: Core(value: 48, usual: 55, distance: -3.2))
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
    }

    /// The 6-hour line: 5 h 59 is under 6 hours, 6 h 00 is not — whatever its usual. Within its usual it is a NOTE
    /// (no flag); beyond its usual the worse way it is the one reason, "Sleep under 6 hours"; at 6 h 00 beyond its
    /// usual the reason is "well below your usual". With no baseline yet, it is still noted — the note needs no usual.
    func testSleepFloor_fiveFiftyNineIsUnderSixHours_sixHoursIsNot() {
        let fiveFiftyNine = 5 + 59.0 / 60
        let under = assess(sleep: Core(value: fiveFiftyNine, usual: 6.0, distance: 0))
        XCTAssertEqual(under.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(under.flags.isEmpty)
        XCTAssertEqual(under.shortSleepNoteHours, fiveFiftyNine)
        let six = assess(sleep: Core(value: 6.0, usual: 6.0, distance: 0))
        XCTAssertEqual(six.outcome, .verdict(.readyToTrain))
        XCTAssertNil(six.shortSleepNoteHours)
        XCTAssertNil(ReadinessVerdictCopy.cardShortSleepNote(six))

        let underAndLow = assess(sleep: Core(value: fiveFiftyNine, usual: 7.5, distance: -1.2))
        XCTAssertEqual(underAndLow.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(underAndLow.flags, [ReadinessFlag(signal: .sleep, reason: .sleepUnderSixHours,
                                                         value: fiveFiftyNine, usual: nil)])
        XCTAssertNil(underAndLow.shortSleepNoteHours)
        let sixAndLow = assess(sleep: Core(value: 6.0, usual: 7.5, distance: -1.2))
        XCTAssertEqual(sixAndLow.flags, [ReadinessFlag(signal: .sleep, reason: .wellBelowUsual, value: 6.0, usual: 7.5)])

        let noBaseline = assess(sleep: Core(value: 5.5, usual: 0, distance: nil, days: 8))
        XCTAssertEqual(noBaseline.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(noBaseline.flags.isEmpty)
        XCTAssertEqual(noBaseline.shortSleepNoteHours, 5.5)
    }

    /// Sleep under 6 hours but within its usual range, HRV and resting heart rate within theirs → Ready to train, with
    /// the note: "Sleep under 6 hours" on the card, "Sleep 4h 19m — under 6 hours" on the detail screen — never a
    /// reason (the green reason still shows), and read by VoiceOver after the suggestion.
    func testShortSleepWithinItsUsual_readyToTrain_withTheNote() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        let a = assess(sleep: Core(value: 4 + 19.0 / 60, usual: 4.5, distance: -0.6))
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
        XCTAssertTrue(a.allInUsualRange)
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(a), "Sleep, HRV and resting heart rate in your normal range or better")
        XCTAssertEqual(ReadinessVerdictCopy.cardShortSleepNote(a), "Sleep under 6 hours")
        XCTAssertEqual(ReadinessVerdictCopy.detailShortSleepNote(a, format: format), "Sleep 4h 19m — under 6 hours")
        XCTAssertNil(ReadinessVerdictCopy.basedOnNote(a))
        XCTAssertEqual(ReadinessSummaryView.spokenText(a),
                       "Ready to train. Sleep, HRV and resting heart rate in your normal range or better. Train as planned. Sleep under 6 hours")
        // No verdict, no note.
        let noReading = Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-29 00:00:00")
        let none = assess(sleep: Core(value: 4.5, usual: 4.6, distance: -0.2), hrv: noReading, rhr: noReading)
        XCTAssertEqual(none.outcome, .notEnoughData)
        XCTAssertNil(none.shortSleepNoteHours)
        XCTAssertNil(ReadinessVerdictCopy.cardShortSleepNote(none))
    }

    /// The note NEVER changes the colour: for every rule branch, sleep under 6 hours within its usual gives the same
    /// verdict and the same flags as a full night within its usual.
    func testShortSleepNote_neverChangesTheColour() {
        let fullNight = Core(value: 7.2, usual: 7.0, distance: 0.3)
        let shortNight = Core(value: 5.0, usual: 5.2, distance: -0.4)
        let lowHRV = Core(value: 38, usual: 52, distance: -2.1)
        let highRHR = Core(value: 61, usual: 55, distance: 2.4)
        for (hrv, rhr) in [(normalHRV, normalRHR), (lowHRV, normalRHR), (normalHRV, highRHR), (lowHRV, highRHR)] {
            let full = assess(sleep: fullNight, hrv: hrv, rhr: rhr)
            let short = assess(sleep: shortNight, hrv: hrv, rhr: rhr)
            XCTAssertEqual(short.outcome, full.outcome, "the note changed the verdict")
            XCTAssertEqual(short.flags, full.flags, "the note became a flag")
            XCTAssertEqual(short.shortSleepNoteHours, 5.0)
            XCTAssertNil(full.shortSleepNoteHours)
        }
    }

    // MARK: - Learning and waiting

    /// Fewer than two core signals with a baseline → learning, with the second-most days as progress; two → a verdict.
    func testLearning_zeroOneAndTwoBaselines() {
        let zero = assess(sleep: Core(value: 7, usual: 0, distance: nil, days: 9),
                          hrv: Core(value: 50, usual: 0, distance: nil, days: 6),
                          rhr: Core(value: 55, usual: 0, distance: nil, days: 4))
        XCTAssertEqual(zero.outcome, .learning(nights: 6))
        let one = assess(hrv: Core(value: 50, usual: 0, distance: nil, days: 10),
                         rhr: Core(value: 55, usual: 0, distance: nil, days: 3))
        XCTAssertEqual(one.outcome, .learning(nights: 10))
        XCTAssertEqual(ReadinessVerdictCopy.learning(nights: 10), "Learning your normal · 10 of 14 nights")
        let two = assess(rhr: Core(value: 55, usual: 0, distance: nil, days: 3))
        XCTAssertEqual(two.outcome, .verdict(.readyToTrain))
        let thirteen = assess(hrv: Core(value: 50, usual: 0, distance: nil, days: 13),
                              rhr: Core(value: 55, usual: 0, distance: nil, days: 13))
        XCTAssertEqual(thirteen.outcome, .learning(nights: 13))
    }

    /// Sleep or HRV waiting (no reading yet, last read yesterday, before noon) → waiting; resting heart rate waiting
    /// does NOT hold the verdict back — it's used without it, and the note says it isn't in yet.
    func testWaiting_sleepOrHRV_butNotRestingHeartRate() {
        let waitingCore = Core(value: nil, usual: 52, distance: nil, lastReading: "2026-04-30 00:00:00")
        XCTAssertEqual(assess(sleep: waitingCore, asOf: morning).outcome, .waiting)
        XCTAssertEqual(assess(hrv: waitingCore, asOf: morning).outcome, .waiting)
        XCTAssertEqual(ReadinessVerdictCopy.waiting, "Waiting for last night's data")

        let restingWaiting = assess(rhr: Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-30 00:00:00"),
                                    asOf: morning)
        XCTAssertEqual(restingWaiting.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(restingWaiting.restingHeartRateNotInYet)
        XCTAssertTrue(restingWaiting.missingSignals.isEmpty)
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(restingWaiting),
                       "Based on sleep and HRV — resting heart rate not in yet")
        // After noon, HRV last read yesterday isn't waiting: the verdict goes on without it.
        XCTAssertEqual(assess(hrv: waitingCore, asOf: afternoon).outcome, .verdict(.readyToTrain))
    }

    /// Learning comes before waiting: a signal waiting while two baselines are missing reads as learning.
    func testOrder_learningBeforeWaiting() {
        let a = assess(sleep: Core(value: nil, usual: 7, distance: nil, days: 5, lastReading: "2026-04-30 00:00:00"),
                       hrv: Core(value: 50, usual: 0, distance: nil, days: 5), asOf: morning)
        XCTAssertEqual(a.outcome, .learning(nights: 5))
    }

    // MARK: - A missing resting heart rate

    /// Resting heart rate with no reading last night → the verdict uses sleep and HRV, so Rest today is impossible
    /// even with HRV well below; the note names the signals actually used.
    func testRestingHeartRateMissing_restTodayImpossible_andTheNoteNamesTheSignalsUsed() {
        let missing = Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-28 00:00:00")
        let a = assess(hrv: Core(value: 38, usual: 52, distance: -3), rhr: missing, asOf: morning)
        XCTAssertEqual(a.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(a.usedSignals, [.sleep, .hrv])
        XCTAssertEqual(a.missingSignals, [.restingHeartRate])
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(a), "Based on sleep and HRV — no resting heart rate last night")
        let green = assess(rhr: missing)
        XCTAssertEqual(green.outcome, .verdict(.readyToTrain))
        XCTAssertFalse(green.allInUsualRange, "the green reason claims all three")
        XCTAssertNil(ReadinessVerdictCopy.cardReasons(green))
        // Another missing core signal is named the same way.
        let noSleep = assess(sleep: Core(value: nil, usual: 7, distance: nil, lastReading: "2026-04-28 00:00:00"))
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(noSleep), "Based on HRV and resting heart rate — no sleep last night")
    }

    /// No core reading at all → no verdict (nothing to judge).
    func testNoCoreReading_noVerdict() {
        let none = Core(value: nil, usual: 50, distance: nil, lastReading: "2026-04-25 00:00:00")
        XCTAssertEqual(assess(sleep: none, hrv: none, rhr: none).outcome, .notEnoughData)
    }

    // MARK: - Training load

    private func load(acute: Int, chronicPerWeek: Double?) -> TrainingLoadSummary {
        let window = TrainingLoadWindow(workingSets: acute, volumeKg: 0, excludedNonKgSetCount: 0,
                                        usedRepsOnlyFallback: false, sessions: 3)
        let chronic = chronicPerWeek.map {
            ChronicLoad(workingSetsPerWeek: $0, volumeKgPerWeek: 0, sessionsPerWeek: 2, excludedNonKgSetCount: 0,
                        usedRepsOnlyFallback: false)
        }
        let effort = EffortSummary(workingSets: acute, rirLoggedSets: 0, coverage: nil, meanRIR: nil, nearFailureSets: 0)
        return TrainingLoadSummary(acute: window, chronic: chronic, chronicWeeksWithData: chronic == nil ? 0 : 4,
                                   setsRatio: chronicPerWeek.map { Double(acute) / $0 }, volumeRatio: nil,
                                   daysSinceLastSession: 0, effort: effort)
    }

    /// Training load NEVER changes the colour: a huge, a tiny and no load give the same outcome for every rule branch.
    func testTrainingLoad_neverChangesTheColour() {
        let cases: [(Core?, Core?, Core?)] = [
            (nil, nil, nil),
            (nil, Core(value: 38, usual: 52, distance: -2.1), nil),
            (nil, Core(value: 38, usual: 52, distance: -2.1), Core(value: 61, usual: 55, distance: 2.4))
        ]
        let loads: [TrainingLoadSummary?] = [nil, load(acute: 120, chronicPerWeek: 20), load(acute: 0, chronicPerWeek: 40),
                                             load(acute: 30, chronicPerWeek: nil)]
        for (sleep, hrv, rhr) in cases {
            let outcomes = loads.map { assess(sleep: sleep, hrv: hrv, rhr: rhr, trainingLoad: $0).outcome }
            XCTAssertEqual(Set(outcomes.map { "\($0)" }).count, 1, "training load changed the verdict: \(outcomes)")
        }
    }

    /// The training context: a plain fact, and omitted without a chronic baseline.
    func testTrainingContext_wording_andOmittedWithoutAChronicBaseline() {
        let a = assess(trainingLoad: load(acute: 42, chronicPerWeek: 37.6))
        XCTAssertEqual(ReadinessVerdictCopy.trainingContext(a.trainingContext), "Last 7 days · 42 working sets · usual 38")
        XCTAssertEqual(ReadinessVerdictCopy.trainingContext(ReadinessTrainingContext(workingSets: 1, usualWorkingSets: 2)),
                       "Last 7 days · 1 working set · usual 2")
        XCTAssertNil(assess(trainingLoad: load(acute: 42, chronicPerWeek: nil)).trainingContext)
        XCTAssertNil(ReadinessVerdictCopy.trainingContext(nil))
    }

    // MARK: - Signs of strain (HK16)

    /// Signs of strain raise Ready to train to Take it easier — with no flag, so no reason and no green reason — and
    /// add their line; one signal off is not strain and raises nothing.
    func testStrain_raisesReadyToTrain_toTakeItEasier_withItsLine_andNoGreenReason() {
        let plain = assess()
        XCTAssertEqual(plain.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(plain.strainSignals.isEmpty)
        let strained = assess(strain: strain)
        XCTAssertEqual(strained.outcome, .verdict(.takeItEasier))
        XCTAssertTrue(strained.flags.isEmpty, "strain is not a flag")
        XCTAssertFalse(strained.allInUsualRange, "no green reason under a colour strain raised")
        XCTAssertNil(ReadinessVerdictCopy.cardReasons(strained))
        XCTAssertEqual(strained.strainSignals.map(\.signal), [.restingHeartRate, .respiratoryRate], "the off signals only")
        let one = assess(strain: oneSignalOff)
        XCTAssertEqual(one.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(one.strainSignals.isEmpty)
        XCTAssertTrue(one.allInUsualRange)
    }

    /// Strain NEVER lowers a colour: Take it easier and Rest today stay as they are, with the line added.
    func testStrain_neverLowersTheColour() {
        let lowHRV = Core(value: 38, usual: 52, distance: -2.1)
        let highRHR = Core(value: 61, usual: 55, distance: 2.4)
        XCTAssertEqual(assess(hrv: lowHRV, strain: strain).outcome, .verdict(.takeItEasier))
        XCTAssertEqual(assess(hrv: lowHRV, rhr: highRHR).outcome, .verdict(.restToday))
        let rest = assess(hrv: lowHRV, rhr: highRHR, strain: strain)
        XCTAssertEqual(rest.outcome, .verdict(.restToday), "strain never lowers Rest today")
        XCTAssertEqual(rest.flags.map(\.signal), [.hrv, .restingHeartRate])
        XCTAssertFalse(rest.strainSignals.isEmpty)
        // For every rule branch, strain gives the same colour or a higher one — never a lower one.
        let rank: [ReadinessVerdict: Int] = [.readyToTrain: 0, .takeItEasier: 1, .restToday: 2]
        for (hrv, rhr) in [(normalHRV, normalRHR), (lowHRV, normalRHR), (normalHRV, highRHR), (lowHRV, highRHR)] {
            guard let without = verdict(assess(hrv: hrv, rhr: rhr)),
                  let with = verdict(assess(hrv: hrv, rhr: rhr, strain: strain)) else {
                return XCTFail("expected verdicts")
            }
            XCTAssertGreaterThanOrEqual(rank[with] ?? -1, max(rank[without] ?? 0, 1), "\(without) → \(with)")
        }
    }

    /// Training load never raises the colour, with strain or without.
    func testStrain_trainingLoadNeverRaisesTheColour() {
        let loads: [TrainingLoadSummary?] = [nil, load(acute: 120, chronicPerWeek: 20), load(acute: 0, chronicPerWeek: 40)]
        for trainingLoad in loads {
            XCTAssertEqual(assess(trainingLoad: trainingLoad).outcome, .verdict(.readyToTrain))
            XCTAssertEqual(assess(strain: strain, trainingLoad: trainingLoad).outcome, .verdict(.takeItEasier))
        }
    }

    /// During learning, waiting and not enough data, strain shows its line alone — the outcome, and so the colour,
    /// unchanged.
    func testStrain_shownDuringLearningWaitingAndNotEnoughData_withNoColour() {
        let waiting = Core(value: nil, usual: 7, distance: nil, lastReading: "2026-04-30 00:00:00")
        let noReading = Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-29 00:00:00")
        let learning = assess(sleep: Core(value: nil, usual: 7, distance: nil, days: 5, lastReading: "2026-04-29 00:00:00"),
                              hrv: Core(value: 50, usual: 0, distance: nil, days: 6), rhr: noReading, strain: strain)
        let waitingNow = assess(sleep: waiting, rhr: noReading, strain: strain, asOf: morning)
        let notEnough = assess(sleep: waiting, rhr: noReading, strain: strain, asOf: afternoon)
        XCTAssertEqual(learning.outcome, .learning(nights: 6))
        XCTAssertEqual(waitingNow.outcome, .waiting)
        XCTAssertEqual(notEnough.outcome, .notEnoughData)
        for a in [learning, waitingNow, notEnough] {
            XCTAssertEqual(a.strainSignals.map(\.signal), [.restingHeartRate, .respiratoryRate], "\(a.outcome)")
            XCTAssertTrue(a.flags.isEmpty)
            XCTAssertEqual(ReadinessVerdictCopy.strainCardSignals(a), "Resting heart rate up · Respiratory rate up")
        }
        XCTAssertEqual(ReadinessSummaryView.spokenText(waitingNow),
                       "Waiting for last night's data. Signs of strain over the last few nights. Resting heart rate up · Respiratory rate up")
        XCTAssertTrue(assess(sleep: waiting, rhr: noReading, asOf: morning).strainSignals.isEmpty, "no strain, no line")
    }

    // MARK: - The approved strings, exactly

    func testApprovedStrings_verdictsSuggestionsAndStates() {
        XCTAssertEqual(ReadinessVerdict.readyToTrain.label, "Ready to train")
        XCTAssertEqual(ReadinessVerdict.readyToTrain.suggestion, "Train as planned")
        XCTAssertEqual(ReadinessVerdict.takeItEasier.label, "Take it easier")
        XCTAssertEqual(ReadinessVerdict.takeItEasier.suggestion, "Keep your top set — cut the back-off sets")
        XCTAssertEqual(ReadinessVerdict.restToday.label, "Rest today")
        XCTAssertEqual(ReadinessVerdict.restToday.suggestion, "Rest, or keep it to a short walk")
        XCTAssertEqual(ReadinessVerdictCopy.learning(nights: 3), "Learning your normal · 3 of 14 nights")
        XCTAssertEqual(ReadinessVerdictCopy.waiting, "Waiting for last night's data")
        XCTAssertEqual(ReadinessVerdictCopy.notEnoughData, "Not enough data from last night")
        XCTAssertEqual(ReadinessVerdictCopy.allInUsualRange, "Sleep, HRV and resting heart rate in your normal range or better")
        XCTAssertEqual(ReadinessVerdictCopy.comparedWith, "Compared with your last 60 days")
    }

    func testApprovedStrings_reasons_cardAndDetail() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        let hrv = ReadinessFlag(signal: .hrv, reason: .wellBelowUsual, value: 38, usual: 52)
        let rhr = ReadinessFlag(signal: .restingHeartRate, reason: .wellAboveUsual, value: 61, usual: 55)
        let sleepLow = ReadinessFlag(signal: .sleep, reason: .wellBelowUsual, value: 6 + 10.0 / 60, usual: 7.5)
        let sleepShort = ReadinessFlag(signal: .sleep, reason: .sleepUnderSixHours, value: 5 + 40.0 / 60, usual: nil)
        XCTAssertEqual(ReadinessVerdictCopy.cardReason(hrv), "HRV well below your usual")
        XCTAssertEqual(ReadinessVerdictCopy.cardReason(rhr), "Resting heart rate well above your usual")
        XCTAssertEqual(ReadinessVerdictCopy.cardReason(sleepLow), "Sleep well below your usual")
        XCTAssertEqual(ReadinessVerdictCopy.cardReason(sleepShort), "Sleep under 6 hours")
        XCTAssertEqual(ReadinessVerdictCopy.detailReason(hrv, format: format), "HRV 38 ms — well below your usual 52 ms")
        XCTAssertEqual(ReadinessVerdictCopy.detailReason(rhr, format: format),
                       "Resting heart rate 61 bpm — well above your usual 55 bpm")
        XCTAssertEqual(ReadinessVerdictCopy.detailReason(sleepLow, format: format),
                       "Sleep 6h 10m — well below your usual 7h 30m")
        XCTAssertEqual(ReadinessVerdictCopy.detailReason(sleepShort, format: format), "Sleep 5h 40m — under 6 hours")
    }

    func testApprovedStrings_howReadinessWorks() {
        XCTAssertEqual(ReadinessVerdictCopy.howItWorksTitle, "How readiness works")
        XCTAssertEqual(ReadinessVerdictCopy.howItWorksParagraphs, [
            "Readiness compares last night's sleep, HRV and resting heart rate with your own usual — the middle value of your last 60 days.",
            "A change counts only when it's bigger than your normal night-to-night swing. Small wobbles are ignored.",
            "Ready to train: all three are in your normal range or better. Take it easier: one or two are well off your usual. Rest today: HRV is down and resting heart rate is up together — a sign of strain. A night under 6 hours is always noted, but on its own doesn't change the colour.",
            "Signs of strain: when two or more of resting heart rate, HRV, respiratory rate and wrist temperature stay off your usual for several nights, FitLog says so — and the card is at least Take it easier.",
            "FitLog needs 14 days of data to learn your normal. Everything is worked out on your iPhone.",
            "These are signs, not a diagnosis. If you feel unwell, rest."
        ])
    }

    /// Signs of strain: the card's line and signals, each detail line with its figures (the temperature as a change in
    /// the user's unit), the reminder beneath, and the card's VoiceOver value — the operator-approved wording
    /// (2026-10-29), exactly.
    func testApprovedStrings_signsOfStrain() {
        XCTAssertEqual(ReadinessVerdictCopy.strainLine, "Signs of strain over the last few nights")
        XCTAssertEqual(ReadinessVerdictCopy.strainDisclaimer,
                       "These are signs, not a diagnosis — they can come from illness, poor sleep, stress, alcohol or travel.")
        let rhr = strainReading(.restingHeartRate, mean: 59.2, usual: 55)
        let hrv = strainReading(.hrv, mean: 52.4, usual: 61)
        let rr = strainReading(.respiratoryRate, mean: 14.6, usual: 13.8)
        let wrist = strainReading(.wristTemperature, mean: 35.133, usual: 34.8)   // 0.333 °C up
        XCTAssertEqual(ReadinessVerdictCopy.strainCardSignal(rhr), "Resting heart rate up")
        XCTAssertEqual(ReadinessVerdictCopy.strainCardSignal(hrv), "HRV down")
        XCTAssertEqual(ReadinessVerdictCopy.strainCardSignal(rr), "Respiratory rate up")
        XCTAssertEqual(ReadinessVerdictCopy.strainCardSignal(wrist), "Wrist temperature up")
        let us = Locale(identifier: "en_US")
        let gb = Locale(identifier: "en_GB")
        XCTAssertEqual(ReadinessFormat.strainDetailLine(rhr, locale: us),
                       "Resting heart rate — averaging 59 bpm over 5 nights, usual 55")
        XCTAssertEqual(ReadinessFormat.strainDetailLine(hrv, locale: us), "HRV — averaging 52 ms over 5 nights, usual 61")
        XCTAssertEqual(ReadinessFormat.strainDetailLine(rr, locale: us),
                       "Respiratory rate — averaging 14.6 over 5 nights, usual 13.8")
        XCTAssertEqual(ReadinessFormat.strainDetailLine(wrist, locale: us),
                       "Wrist temperature — averaging 0.6 °F above your usual over 5 nights")
        XCTAssertEqual(ReadinessFormat.strainDetailLine(wrist, locale: gb),
                       "Wrist temperature — averaging 0.3 °C above your usual over 5 nights")
        let all = assess(strain: ReadinessStrain(counted: [rhr, hrv, rr, wrist]))
        XCTAssertEqual(ReadinessVerdictCopy.strainCardSignals(all),
                       "Resting heart rate up · HRV down · Respiratory rate up · Wrist temperature up")
        XCTAssertEqual(ReadinessSummaryView.spokenText(all),
                       "Take it easier. Signs of strain over the last few nights. Resting heart rate up · HRV down · Respiratory rate up · Wrist temperature up. Keep your top set — cut the back-off sets")
        XCTAssertNil(ReadinessVerdictCopy.strainCardSignals(assess()), "no strain, no line")
    }

    // MARK: - The fixture variants

    #if DEBUG && targetEnvironment(simulator)
    /// Each named fixture variant, built through the logic from synthetic histories, gives its intended headline.
    func testFixtureVariants_eachGivesItsHeadline_throughTheLogic() {
        let expected: [UITestSeed.ReadinessFixtureVariant: ReadinessOutcome] = [
            .green: .verdict(.readyToTrain), .orange: .verdict(.takeItEasier), .red: .verdict(.restToday),
            .learning: .learning(nights: 10), .waiting: .waiting, .partial: .verdict(.readyToTrain),
            .shortSleep: .verdict(.readyToTrain), .strain: .verdict(.takeItEasier)
        ]
        for variant in UITestSeed.ReadinessFixtureVariant.allCases {
            let fixture = UITestSeed.readinessFixture(asOf: u("2026-05-01 19:30:00"), calendar: utc, variant: variant)
            XCTAssertEqual(fixture.asOf, u("2026-05-01 08:00:00"), "the fixture's own clock")
            let a = ReadinessVerdictLogic.assess(signals: fixture.signals, deviations: fixture.deviations,
                                                 strain: fixture.strain, trainingLoad: nil, asOf: fixture.asOf,
                                                 calendar: utc)
            XCTAssertEqual(a.outcome, expected[variant], "\(variant)")
            if variant != .shortSleep {
                XCTAssertNil(a.shortSleepNoteHours, "\(variant): no short-sleep note")
            }
            XCTAssertEqual(fixture.strain.isStrain, variant == .strain, "\(variant): signs of strain only in .strain")
        }
        // Strain: last night's core signals within their bands, so Take it easier comes from strain alone — resting
        // heart rate, respiratory rate and wrist temperature off; wrist temperature with a reading and a baseline.
        let strained = UITestSeed.readinessFixture(asOf: morning, calendar: utc, variant: .strain)
        let strainedAssessment = ReadinessVerdictLogic.assess(signals: strained.signals, deviations: strained.deviations,
                                                              strain: strained.strain, trainingLoad: nil,
                                                              asOf: strained.asOf, calendar: utc)
        XCTAssertEqual(strainedAssessment.outcome, .verdict(.takeItEasier))
        XCTAssertTrue(strainedAssessment.flags.isEmpty)
        XCTAssertEqual(strainedAssessment.strainSignals.map(\.signal), [.restingHeartRate, .respiratoryRate, .wristTemperature])
        XCTAssertEqual(strained.signals.first { $0.signal == .wristTemperature }?.state, .valueWithBaseline)
        XCTAssertEqual(ReadinessVerdictLogic.assess(signals: strained.signals, deviations: strained.deviations,
                                                    trainingLoad: nil, asOf: strained.asOf, calendar: utc).outcome,
                       .verdict(.readyToTrain), "without strain the same night is Ready to train")
        // Short sleep: under 6 hours but within its usual, so Ready to train with the note — and the green reason.
        let short = UITestSeed.readinessFixture(asOf: morning, calendar: utc, variant: .shortSleep)
        let shortAssessment = ReadinessVerdictLogic.assess(signals: short.signals, deviations: short.deviations,
                                                           trainingLoad: nil, asOf: short.asOf, calendar: utc)
        XCTAssertTrue(shortAssessment.flags.isEmpty)
        XCTAssertTrue(shortAssessment.allInUsualRange)
        XCTAssertEqual(ReadinessVerdictCopy.cardShortSleepNote(shortAssessment), "Sleep under 6 hours")
        XCTAssertEqual(ReadinessVerdictCopy.detailShortSleepNote(shortAssessment,
                                                                 format: { ReadinessFormat.text(for: $0, value: $1) }),
                       "Sleep 5h 30m — under 6 hours")
        let green = UITestSeed.readinessFixture(asOf: morning, calendar: utc, variant: .green)
        XCTAssertTrue(ReadinessVerdictLogic.assess(signals: green.signals, deviations: green.deviations, trainingLoad: nil,
                                                   asOf: green.asOf, calendar: utc).allInUsualRange)
        let partial = UITestSeed.readinessFixture(asOf: morning, calendar: utc, variant: .partial)
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(
            ReadinessVerdictLogic.assess(signals: partial.signals, deviations: partial.deviations, trainingLoad: nil,
                                         asOf: partial.asOf, calendar: utc)),
                       "Based on sleep and HRV — no resting heart rate last night")
    }
    #endif
}
