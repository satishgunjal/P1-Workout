import XCTest
@testable import FitLog

/// Phase 5.4 slice 2b — the readiness verdict (HK1 as amended, HK15 as amended 2026-11-08, the rubric): every branch of
/// the rule, every tier boundary on both sides, the rounded numbers it reads, the HRV week trend, resting heart rate
/// rising as a message only, no "under 6 hours" reason or note any more, learning, waiting, a missing resting heart rate,
/// training load never changing the colour, and every approved string, exactly.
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
    /// HRV 27% below usual — Low.
    private let lowHRV = Core(value: 38, usual: 52, distance: -2.1)
    /// Resting heart rate +6 bpm — Up.
    private let upRHR = Core(value: 61, usual: 55, distance: 2.4)
    /// Sleep 96 minutes under usual (5h 24m against 7h) — it counts.
    private let shortSleep = Core(value: 5.4, usual: 7.0, distance: -1.8)
    /// The HRV week averaging 45 ms against 52 — 13% below, so it counts.
    private let weekLow = ReadinessTrends(hrvWeek: HRVWeekTrend(mean: 45, nights: 5, usual: 52), restingHeartRateRise: nil)
    /// Resting heart rate rising: 59 bpm over 7 nights against 55, +0.8 bpm a night over 5.
    private let rising = ReadinessTrends(hrvWeek: nil, restingHeartRateRise: RestingHeartRateRise(
        mean: 59, days: 7, usual: 55, slope: 0.8, slopeDays: 5))

    /// The start of the day `n` days before `morning`'s.
    private func daysBack(_ n: Int) -> Date {
        utc.date(byAdding: .day, value: -n, to: utc.startOfDay(for: morning))!
    }

    private func assess(sleep: Core? = nil, hrv: Core? = nil, rhr: Core? = nil, strain: ReadinessStrain? = nil,
                        trends: ReadinessTrends? = nil, trainingLoad: TrainingLoadSummary? = nil,
                        asOf: Date? = nil) -> ReadinessAssessment {
        let cores: [(ReadinessSignal, Core)] = [(.sleep, sleep ?? normalSleep), (.hrv, hrv ?? normalHRV),
                                                (.restingHeartRate, rhr ?? normalRHR)]
        return ReadinessVerdictLogic.assess(signals: cores.map { state($0.0, $0.1) },
                                            deviations: cores.map { deviation($0.0, $0.1) }, strain: strain ?? .none,
                                            trends: trends ?? .none, trainingLoad: trainingLoad, asOf: asOf ?? afternoon,
                                            calendar: utc)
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

    /// Nothing counts → Ready to train, with the green reason.
    func testVerdict_noFlag_readyToTrain_withTheUsualRangeReason() {
        let a = assess()
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
        XCTAssertTrue(a.notes.isEmpty)
        XCTAssertTrue(a.allInUsualRange)
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(a), "Sleep, HRV and resting heart rate in your normal range or better")
        XCTAssertNil(ReadinessVerdictCopy.basedOnNote(a))
    }

    /// Resting heart rate Up (+6 bpm) together with HRV Low (27% below) → Rest today; with sleep counting too, still Rest.
    func testVerdict_restingHeartRateUpWithHRVLow_restToday() {
        let a = assess(hrv: lowHRV, rhr: upRHR)
        XCTAssertEqual(a.outcome, .verdict(.restToday))
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(a), "HRV 27% below your usual · Resting heart rate up 6 bpm")
        XCTAssertEqual(verdict(assess(sleep: Core(value: 5.0, usual: 7.0, distance: -3), hrv: lowHRV, rhr: upRHR)),
                       .restToday)
    }

    /// Rest today: resting heart rate Well up (+10) alone, or Up (+5) with HRV Low (20%). Up with HRV only Slightly low,
    /// or with only the HRV week trend, or with sleep, is Take it easier; Well up needs no HRV at all.
    func testVerdict_restCombinations() {
        let wellUp = Core(value: 65, usual: 55, distance: 3)
        let up = Core(value: 60, usual: 55, distance: 2)
        let low = Core(value: 40, usual: 50, distance: -2)
        let slightlyLow = Core(value: 41, usual: 50, distance: -1.5)
        XCTAssertEqual(verdict(assess(rhr: wellUp)), .restToday, "Well up alone")
        XCTAssertEqual(verdict(assess(hrv: low, rhr: up)), .restToday, "Up with HRV Low")
        XCTAssertEqual(verdict(assess(hrv: slightlyLow, rhr: up)), .takeItEasier, "Up with HRV only Slightly low")
        XCTAssertEqual(verdict(assess(rhr: up)), .takeItEasier, "Up alone")
        XCTAssertEqual(verdict(assess(hrv: low)), .takeItEasier, "HRV Low alone")
        XCTAssertEqual(verdict(assess(rhr: up, trends: weekLow)), .takeItEasier, "Up with only the HRV week trend")
        XCTAssertEqual(verdict(assess(sleep: shortSleep, rhr: up)), .takeItEasier, "Up with sleep")
        XCTAssertEqual(verdict(assess(sleep: shortSleep, hrv: low)), .takeItEasier, "HRV Low with sleep")
        let noHRV = Core(value: nil, usual: 50, distance: nil, lastReading: "2026-04-28 00:00:00")
        XCTAssertEqual(verdict(assess(hrv: noHRV, rhr: wellUp)), .restToday, "Well up needs no HRV")
        XCTAssertEqual(verdict(assess(hrv: noHRV, rhr: up)), .takeItEasier)
    }

    /// Any other counting signal → Take it easier: HRV Low, resting heart rate Up, sleep 90 minutes or more under its
    /// usual, the HRV week trend — alone or together (short of Rest today).
    func testVerdict_anyOtherCountingSignal_takeItEasier() {
        XCTAssertEqual(verdict(assess(hrv: lowHRV)), .takeItEasier)
        XCTAssertEqual(verdict(assess(rhr: upRHR)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: shortSleep)), .takeItEasier)
        XCTAssertEqual(verdict(assess(trends: weekLow)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: shortSleep, hrv: lowHRV)), .takeItEasier)
        XCTAssertEqual(verdict(assess(sleep: shortSleep, rhr: upRHR)), .takeItEasier)
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(assess(sleep: shortSleep)), "Sleep 1h 36m under your usual")
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(assess(trends: weekLow)), "HRV down over the last week")
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(assess(rhr: upRHR)), "Resting heart rate up 6 bpm")
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(assess(rhr: Core(value: 65, usual: 55, distance: 3))),
                       "Resting heart rate well up — 10 bpm")
        XCTAssertFalse(assess(hrv: lowHRV).allInUsualRange)
    }

    /// Sleep counts only at 90 minutes or more under its usual, as its one reason; there is no "under 6 hours" reason or
    /// note any more — 5h 59m against a 6h usual is nothing, and a short night with no baseline is not judged.
    func testSleep_countsAtNinetyMinutesUnderItsUsual_noUnderSixHoursReasonOrNote() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        let short = Core(value: 5 + 20.0 / 60, usual: 7.5, distance: -3.4)     // 450 − 320 = 130 minutes
        let alone = assess(sleep: short)
        XCTAssertEqual(alone.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(alone.flags, [ReadinessFlag(signal: .sleep, reason: .sleepUnderUsual, value: 5 + 20.0 / 60,
                                                   usual: 7.5)])
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(alone), "Sleep 2h 10m under your usual")
        XCTAssertEqual(alone.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Sleep 5h 20m — 2h 10m under your usual 7h 30m"])
        XCTAssertTrue(alone.notes.isEmpty)
        XCTAssertNil(alone.shortSleepNoteHours)
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(alone), [])

        let fiveFiftyNine = assess(sleep: Core(value: 5 + 59.0 / 60, usual: 6.0, distance: -0.1))
        XCTAssertEqual(fiveFiftyNine.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(fiveFiftyNine.flags.isEmpty)
        XCTAssertTrue(fiveFiftyNine.notes.isEmpty)
        XCTAssertNil(fiveFiftyNine.shortSleepNoteHours)
        XCTAssertTrue(fiveFiftyNine.allInUsualRange)
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(fiveFiftyNine), [])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(fiveFiftyNine, format: format), [])

        let noBaseline = assess(sleep: Core(value: 4.5, usual: 0, distance: nil, days: 8))
        XCTAssertEqual(noBaseline.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(noBaseline.flags.isEmpty)
        XCTAssertTrue(noBaseline.notes.isEmpty)
        XCTAssertNil(noBaseline.shortSleepNoteHours)

        let rest = assess(sleep: short, hrv: lowHRV, rhr: upRHR)
        XCTAssertEqual(rest.outcome, .verdict(.restToday))
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(rest),
                       "Sleep 2h 10m under your usual · HRV 27% below your usual · Resting heart rate up 6 bpm")
        XCTAssertEqual(rest.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Sleep 5h 20m — 2h 10m under your usual 7h 30m", "HRV 38 ms — 27% below your usual 52 ms",
                        "Resting heart rate 61 bpm — up 6 from your usual 55"])
    }

    /// A short night less than 90 minutes under its usual NEVER changes the colour: for every rule branch, it gives the
    /// same verdict, flags and notes as a full night.
    func testSleepUnderNinetyMinutesShort_neverChangesTheColour() {
        let fullNight = Core(value: 7.2, usual: 7.0, distance: 0.3)
        let shortNight = Core(value: 5.0, usual: 6.4, distance: -2.5)        // 384 − 300 = 84 minutes
        for (hrv, rhr) in [(normalHRV, normalRHR), (lowHRV, normalRHR), (normalHRV, upRHR), (lowHRV, upRHR)] {
            let full = assess(sleep: fullNight, hrv: hrv, rhr: rhr)
            let short = assess(sleep: shortNight, hrv: hrv, rhr: rhr)
            XCTAssertEqual(short.outcome, full.outcome, "the short night changed the verdict")
            XCTAssertEqual(short.flags, full.flags, "the short night became a reason")
            XCTAssertEqual(short.notes, full.notes, "the short night became a note")
            XCTAssertNil(short.shortSleepNoteHours)
        }
    }

    // MARK: - Every tier boundary, both sides

    /// Resting heart rate against a usual of 55: +2 Normal / +3 Slightly up, +4 Slightly up / +5 Up, +9 Up / +10 Well
    /// up, −9 Normal / −10 Unusually low — and every Δ from −12 to +12 through the tier function itself.
    func testRestingHeartRate_everyTierBoundary_bothSides() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        func rhr(_ delta: Double) -> ReadinessAssessment {
            assess(rhr: Core(value: 55 + delta, usual: 55, distance: delta / 2))
        }
        func reasons(_ a: ReadinessAssessment) -> [ReadinessFlag.Reason] { a.flags.map(\.reason) }
        func noteReasons(_ a: ReadinessAssessment) -> [ReadinessFlag.Reason] { a.notes.map(\.reason) }

        XCTAssertEqual(reasons(rhr(2)), []); XCTAssertEqual(noteReasons(rhr(2)), [])
        XCTAssertTrue(rhr(2).allInUsualRange)
        XCTAssertEqual(reasons(rhr(3)), []); XCTAssertEqual(noteReasons(rhr(3)), [.restingHeartRateSlightlyUp])
        XCTAssertEqual(rhr(3).outcome, .verdict(.readyToTrain))
        XCTAssertFalse(rhr(3).allInUsualRange, "a one-night note withholds the green reason")
        XCTAssertEqual(noteReasons(rhr(4)), [.restingHeartRateSlightlyUp])
        XCTAssertEqual(rhr(4).outcome, .verdict(.readyToTrain))
        XCTAssertEqual(reasons(rhr(5)), [.restingHeartRateUp]); XCTAssertEqual(noteReasons(rhr(5)), [])
        XCTAssertEqual(rhr(5).outcome, .verdict(.takeItEasier))
        XCTAssertEqual(reasons(rhr(9)), [.restingHeartRateUp])
        XCTAssertEqual(rhr(9).outcome, .verdict(.takeItEasier))
        XCTAssertEqual(reasons(rhr(10)), [.restingHeartRateWellUp])
        XCTAssertEqual(rhr(10).outcome, .verdict(.restToday))
        XCTAssertEqual(reasons(rhr(-9)), []); XCTAssertEqual(noteReasons(rhr(-9)), [])
        XCTAssertEqual(rhr(-9).outcome, .verdict(.readyToTrain))
        XCTAssertEqual(reasons(rhr(-10)), []); XCTAssertEqual(noteReasons(rhr(-10)), [.restingHeartRateUnusuallyLow])
        XCTAssertEqual(rhr(-10).outcome, .verdict(.readyToTrain))

        let tiers = (-12...12).map { ReadinessRubric.restingTier(delta: $0) }
        let expected: [RestingHeartRateTier] = Array(repeating: .unusuallyLow, count: 3) + Array(repeating: .normal, count: 12)
            + [.slightlyUp, .slightlyUp] + Array(repeating: .up, count: 5) + Array(repeating: .wellUp, count: 3)
        XCTAssertEqual(tiers, expected)

        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(rhr(3)), ["Resting heart rate slightly up — 3 bpm"])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(rhr(3), format: format),
                       ["Resting heart rate 58 bpm — slightly up from your usual 55"])
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(rhr(-11)), ["Resting heart rate unusually low — 11 bpm under"])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(rhr(-11), format: format),
                       ["Resting heart rate 44 bpm — 11 under your usual 55"])
        XCTAssertEqual(rhr(10).flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Resting heart rate 65 bpm — up 10 from your usual 55"])
    }

    /// HRV against a usual of 50 ms: P 9 Normal / 10 Slightly low, 19 Slightly low / 20 Low; a rise is Normal.
    func testHRV_everyTierBoundary_bothSides() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        func hrv(_ value: Double) -> ReadinessAssessment { assess(hrv: Core(value: value, usual: 50, distance: -1)) }
        XCTAssertEqual(ReadinessRubric.dropPercent(value: 45.5, usual: 50), 9)
        XCTAssertTrue(hrv(45.5).flags.isEmpty); XCTAssertTrue(hrv(45.5).notes.isEmpty)
        XCTAssertTrue(hrv(45.5).allInUsualRange)
        XCTAssertEqual(ReadinessRubric.dropPercent(value: 45, usual: 50), 10)
        XCTAssertEqual(hrv(45).notes.map(\.reason), [.hrvSlightlyLow]); XCTAssertTrue(hrv(45).flags.isEmpty)
        XCTAssertEqual(hrv(45).outcome, .verdict(.readyToTrain))
        XCTAssertEqual(ReadinessRubric.dropPercent(value: 40.5, usual: 50), 19)
        XCTAssertEqual(hrv(40.5).notes.map(\.reason), [.hrvSlightlyLow])
        XCTAssertEqual(hrv(40.5).outcome, .verdict(.readyToTrain))
        XCTAssertEqual(ReadinessRubric.dropPercent(value: 40, usual: 50), 20)
        XCTAssertEqual(hrv(40).flags.map(\.reason), [.hrvLow]); XCTAssertTrue(hrv(40).notes.isEmpty)
        XCTAssertEqual(hrv(40).outcome, .verdict(.takeItEasier))
        XCTAssertTrue(hrv(70).flags.isEmpty, "a rise never counts"); XCTAssertTrue(hrv(70).notes.isEmpty)

        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(hrv(40)), "HRV 20% below your usual")
        XCTAssertEqual(hrv(40).flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["HRV 40 ms — 20% below your usual 50 ms"])
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(hrv(44)), ["HRV slightly below your usual — 12%"])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(hrv(44), format: format), ["HRV 44 ms — 12% below your usual 50 ms"])
    }

    /// Sleep against a usual of 7h 30m: 89 minutes under never counts; 90 does.
    func testSleep_boundary_eightyNineAndNinetyMinutes() {
        let eightyNine = assess(sleep: Core(value: 361.0 / 60, usual: 7.5, distance: -3))
        XCTAssertTrue(eightyNine.flags.isEmpty); XCTAssertTrue(eightyNine.notes.isEmpty)
        XCTAssertEqual(eightyNine.outcome, .verdict(.readyToTrain))
        let ninety = assess(sleep: Core(value: 6.0, usual: 7.5, distance: -3))
        XCTAssertEqual(ninety.flags.map(\.reason), [.sleepUnderUsual])
        XCTAssertEqual(ninety.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(ninety), "Sleep 1h 30m under your usual")
    }

    /// The HRV week trend counts at a 10% drop, not at 9%; it needs 3 nights, not 2; and it counts only while HRV is
    /// itself used — never beside a verdict that says it left HRV out.
    func testHRVWeekTrend_boundaries_threeNights_andOnlyWhileHRVIsUsed() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        // From the histories: 30 older nights at 50 ms (the usual), then the last nights of the week.
        func history(_ recent: [Int: Double]) -> [ReadingSample] {
            (7...36).map { ReadingSample(value: 50, date: daysBack($0)) }
                + recent.map { ReadingSample(value: $0.value, date: daysBack($0.key)) }
        }
        func trend(_ recent: [Int: Double]) -> HRVWeekTrend? {
            ReadinessRubric.hrvWeekTrend(history: history(recent), asOf: morning, calendar: utc)
        }
        let ten = try? XCTUnwrap(trend([0: 45, 2: 45, 6: 45]))
        XCTAssertEqual(ten?.usual, 50); XCTAssertEqual(ten?.nights, 3); XCTAssertEqual(ten?.dropPercent, 10)
        XCTAssertEqual(ten?.counts, true)
        let nine = trend([0: 45.5, 2: 45.5, 6: 45.5])
        XCTAssertEqual(nine?.dropPercent, 9); XCTAssertEqual(nine?.counts, false)
        XCTAssertNil(trend([0: 40, 2: 40]), "two nights: no trend")
        XCTAssertNil(trend([0: 40, 2: 40, 7: 40]), "a night 7 days back is outside the week")
        XCTAssertNotNil(trend([1: 40, 3: 40, 5: 40]), "last night is not required")

        let a = assess(trends: weekLow)
        XCTAssertEqual(a.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(a.flags, [ReadinessFlag(signal: .hrv, reason: .hrvWeekLow, value: 45, usual: 52, nights: 5)])
        XCTAssertEqual(a.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["HRV — averaging 45 ms over 5 nights, 13% below your usual 52 ms"])
        XCTAssertEqual(verdict(assess(trends: ReadinessTrends(hrvWeek: HRVWeekTrend(mean: 47.3, nights: 5, usual: 52),
                                                              restingHeartRateRise: nil))),
                       .readyToTrain, "9% below: no")
        // Both HRV Low last night and the week: two reasons, last night's first.
        XCTAssertEqual(assess(hrv: lowHRV, trends: weekLow).flags.map(\.reason), [.hrvLow, .hrvWeekLow])
        // HRV not used (no reading last night, after noon): the week is not judged.
        let noHRV = Core(value: nil, usual: 52, distance: nil, lastReading: "2026-04-28 00:00:00")
        let left = assess(hrv: noHRV, trends: weekLow)
        XCTAssertEqual(left.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(left.flags.isEmpty)
    }

    /// Every rule reads the WHOLE numbers the card shows (half away from zero), never the exact figures.
    func testClassification_usesTheRoundedNumbersTheCardShows() {
        XCTAssertEqual(ReadinessRubric.whole(2.5), 3)
        XCTAssertEqual(ReadinessRubric.whole(-2.5), -3)
        // Resting heart rate 59.5 against 55.4: the card shows 60 and 55, so Δ is +5 (Up) — the exact gap is 4.1.
        let up = assess(rhr: Core(value: 59.5, usual: 55.4, distance: 2))
        XCTAssertEqual(up.flags.map(\.reason), [.restingHeartRateUp])
        XCTAssertEqual(up.outcome, .verdict(.takeItEasier))
        // 59.4 against 54.6: the card shows 59 and 55, so Δ is +4 (Slightly up) — the exact gap is 4.8.
        let slightly = assess(rhr: Core(value: 59.4, usual: 54.6, distance: 2))
        XCTAssertEqual(slightly.notes.map(\.reason), [.restingHeartRateSlightlyUp])
        XCTAssertEqual(slightly.outcome, .verdict(.readyToTrain))
        // HRV 80.4 against 100: 19.6% rounds to 20 — Low; 80.6: 19.4% rounds to 19 — Slightly low.
        XCTAssertEqual(assess(hrv: Core(value: 80.4, usual: 100, distance: -1)).flags.map(\.reason), [.hrvLow])
        XCTAssertEqual(assess(hrv: Core(value: 80.6, usual: 100, distance: -1)).notes.map(\.reason), [.hrvSlightlyLow])
        // Sleep: a usual of 389.6 minutes shows as 6h 30m, last night's 300.4 as 5h — M = 90, it counts; the exact
        // gap is 89.2 minutes.
        let sleep = assess(sleep: Core(value: 300.4 / 60, usual: 389.6 / 60, distance: -3))
        XCTAssertEqual(sleep.flags.map(\.reason), [.sleepUnderUsual])
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(sleep), "Sleep 1h 30m under your usual")
    }

    // MARK: - Resting heart rate rising — a message only

    /// Rising is a note, last, that NEVER changes the colour — for every rule branch, the same verdict and reasons with
    /// it or without it. Just under usual + 3 bpm, or a slope just under +0.5 bpm a day, is not rising.
    func testRestingHeartRateRising_aMessageOnly_neverTheColour() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        let a = assess(trends: rising)
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
        XCTAssertEqual(a.notes.map(\.reason), [.restingHeartRateRising])
        XCTAssertTrue(a.allInUsualRange, "last night is in range; the trend is only a message")
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(a), ["Resting heart rate rising over the last 5 nights · worth watching"])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(a, format: format),
                       ["Resting heart rate — averaging 59 bpm over 7 nights, usual 55, rising over the last 5 nights"])
        XCTAssertEqual(ReadinessSummaryView.spokenText(a),
                       "Ready to train. Sleep, HRV and resting heart rate in your normal range or better. Train as planned. Resting heart rate rising over the last 5 nights · worth watching")
        for (hrv, rhr) in [(normalHRV, normalRHR), (lowHRV, normalRHR), (normalHRV, upRHR), (lowHRV, upRHR)] {
            let without = assess(hrv: hrv, rhr: rhr)
            let with = assess(hrv: hrv, rhr: rhr, trends: rising)
            XCTAssertEqual(with.outcome, without.outcome, "rising changed the colour")
            XCTAssertEqual(with.flags, without.flags, "rising became a reason")
        }
        // With a one-night note, rising comes last.
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(assess(rhr: Core(value: 58, usual: 55, distance: 1.5), trends: rising)),
                       ["Resting heart rate slightly up — 3 bpm",
                        "Resting heart rate rising over the last 5 nights · worth watching"])
        func rise(mean: Double, slope: Double) -> RestingHeartRateRise {
            RestingHeartRateRise(mean: mean, days: 7, usual: 55, slope: slope, slopeDays: 5)
        }
        XCTAssertTrue(rise(mean: 58, slope: 0.5).isRising, "both at their edge")
        XCTAssertFalse(rise(mean: 57.9, slope: 0.8).isRising)
        XCTAssertFalse(rise(mean: 59, slope: 0.49).isRising)
        XCTAssertTrue(assess(trends: ReadinessTrends(hrvWeek: nil, restingHeartRateRise: rise(mean: 57.9, slope: 0.8)))
            .notes.isEmpty)
    }

    /// Rising from the daily history: the 7-day mean and the 5-day least-squares slope on the exact values; at least 4
    /// of the last 5 days (and so of the last 7) with a value. The 7-day minimum of 4 can't bind alone — 4 of the last 5
    /// days are also 4 of the last 7 — so the 5-day minimum is the one tested at its edge.
    func testRestingHeartRateRising_fromTheHistory_minimumDays() throws {
        func history(_ recent: [Int: Double], olderDays: ClosedRange<Int> = 8...37) -> [ReadingSample] {
            olderDays.map { ReadingSample(value: 55, date: daysBack($0)) }
                + recent.map { ReadingSample(value: $0.value, date: daysBack($0.key)) }
        }
        func rise(_ recent: [Int: Double], olderDays: ClosedRange<Int> = 8...37) -> RestingHeartRateRise? {
            ReadinessRubric.restingHeartRateRise(history: history(recent, olderDays: olderDays), asOf: morning, calendar: utc)
        }
        let week: [Int: Double] = [0: 62, 1: 61, 2: 60, 3: 59, 4: 58, 5: 57, 6: 57]
        let full = try XCTUnwrap(rise(week))
        XCTAssertEqual(full.usual, 55)
        XCTAssertEqual(full.days, 7)
        XCTAssertEqual(full.slopeDays, 5)
        XCTAssertEqual(full.mean, 414.0 / 7, accuracy: 1e-9)
        XCTAssertEqual(full.slope, 1, accuracy: 1e-9)
        XCTAssertTrue(full.isRising)

        var fourOfFive = week; fourOfFive[2] = nil
        let four = try XCTUnwrap(rise(fourOfFive), "4 of the last 5 days: computed")
        XCTAssertEqual(four.slopeDays, 4)
        var threeOfFive = week; threeOfFive[1] = nil; threeOfFive[2] = nil
        XCTAssertNil(rise(threeOfFive), "3 of the last 5 days (5 of 7): no trend")
        XCTAssertNil(rise([0: 62, 1: 61, 2: 60]), "3 of the last 7 days: no trend")
        XCTAssertNil(rise(week, olderDays: 8...13), "13 days of history: no usual, no trend")
        // A falling week is not rising, whatever its mean.
        let falling = try XCTUnwrap(rise([0: 57, 1: 58, 2: 59, 3: 60, 4: 61, 5: 62, 6: 62]))
        XCTAssertFalse(falling.isRising)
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
    /// claim it — and the note names it as still being learned. Sleep included: an unbaselined
    /// sleep judges nothing.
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
    /// a short night with no baseline never counts toward the two. Fewer → "Not enough data from last night".
    func testVerdict_needsTwoCoreSignalsMeasuredLastNight() {
        let noReading = Core(value: nil, usual: 55, distance: nil, lastReading: "2026-04-29 00:00:00")
        // Two measured (sleep and HRV; no resting heart rate) → a verdict.
        XCTAssertEqual(assess(rhr: noReading).outcome, .verdict(.readyToTrain))
        // One measured (HRV; sleep and resting heart rate with no reading, after noon) → not enough data.
        XCTAssertEqual(assess(sleep: noReading, rhr: noReading).outcome, .notEnoughData)
        // HRV and resting heart rate with no reading after noon, sleep measured → no verdict.
        XCTAssertEqual(assess(hrv: noReading, rhr: noReading).outcome, .notEnoughData)
        // A short night with no baseline beside ONE measured signal → no verdict: it doesn't count toward the two.
        let shortNewSleep = Core(value: 5.0, usual: 0, distance: nil, days: 8)
        XCTAssertEqual(assess(sleep: shortNewSleep, rhr: noReading).outcome, .notEnoughData)
        // A short night with no baseline alone: nothing measured → no verdict.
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

    /// A move the BETTER way never counts, however far: HRV up, resting heart rate down (−7, Normal), sleep up.
    func testFlag_aBetterDirectionMove_neverFlags() {
        let a = assess(sleep: Core(value: 9.0, usual: 7.0, distance: 4), hrv: Core(value: 80, usual: 52, distance: 3.5),
                       rhr: Core(value: 48, usual: 55, distance: -3.2))
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
        XCTAssertTrue(a.notes.isEmpty)
    }

    /// A short night within its usual — 4h 19m against 4h 30m — is Ready to train with the green reason and NO note:
    /// the "Sleep under 6 hours" note is gone (HK15 as amended 2026-11-08), and VoiceOver reads no note.
    func testShortNightWithinItsUsual_readyToTrain_noNote() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        let a = assess(sleep: Core(value: 4 + 19.0 / 60, usual: 4.5, distance: -0.6))
        XCTAssertEqual(a.outcome, .verdict(.readyToTrain))
        XCTAssertTrue(a.flags.isEmpty)
        XCTAssertTrue(a.notes.isEmpty)
        XCTAssertTrue(a.allInUsualRange)
        XCTAssertNil(a.shortSleepNoteHours)
        XCTAssertNil(ReadinessVerdictCopy.cardShortSleepNote(a))
        XCTAssertNil(ReadinessVerdictCopy.detailShortSleepNote(a, format: format))
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(a), [])
        XCTAssertEqual(ReadinessSummaryView.spokenText(a),
                       "Ready to train. Sleep, HRV and resting heart rate in your normal range or better. Train as planned")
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

    /// Sleep or HRV waiting (no reading yet, last read yesterday, before noon) → waiting. Resting heart rate NEVER
    /// waits (F3, rule version 4): with no reading last night — even last read yesterday, before noon — it is missing,
    /// named "no resting heart rate last night", and never "not in yet". A record of rule versions 1–3 that carries
    /// "not in yet" still draws it.
    func testWaiting_sleepOrHRV_restingHeartRateNeverWaits() {
        let waitingCore = Core(value: nil, usual: 52, distance: nil, lastReading: "2026-04-30 00:00:00")
        XCTAssertEqual(assess(sleep: waitingCore, asOf: morning).outcome, .waiting)
        XCTAssertEqual(assess(hrv: waitingCore, asOf: morning).outcome, .waiting)
        XCTAssertEqual(ReadinessVerdictCopy.waiting, "Waiting for last night's data")

        let restingLastReadYesterday = assess(rhr: Core(value: nil, usual: 55, distance: nil,
                                                        lastReading: "2026-04-30 00:00:00"), asOf: morning)
        XCTAssertEqual(restingLastReadYesterday.outcome, .verdict(.readyToTrain))
        XCTAssertFalse(restingLastReadYesterday.restingHeartRateNotInYet)
        XCTAssertEqual(restingLastReadYesterday.missingSignals, [.restingHeartRate])
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(restingLastReadYesterday),
                       "Based on sleep and HRV — no resting heart rate last night")
        // An old record (rule versions 1–3) that says resting heart rate wasn't in yet still draws it.
        let oldRecord = ReadinessAssessment(outcome: .verdict(.readyToTrain), flags: [], usedSignals: [.sleep, .hrv],
                                            missingSignals: [], learningSignals: [], shortSleepNoteHours: nil,
                                            restingHeartRateNotInYet: true, allInUsualRange: false,
                                            trainingContext: nil, strainSignals: [])
        XCTAssertEqual(ReadinessVerdictCopy.basedOnNote(oldRecord),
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

    /// The reasons of rule versions 1 and 2 — never produced now, but a record written then still redraws with them.
    func testApprovedStrings_oldReasons_stillDrawnForOldRecords() {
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

    /// The rubric's reasons and notes (operator-approved 2026-11-08), on the card and the detail screen, with the
    /// approved example figures — each figure the whole number the rubric judged.
    func testApprovedStrings_rubricReasonsAndNotes_cardAndDetail() {
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        func both(_ flag: ReadinessFlag) -> [String] {
            [ReadinessVerdictCopy.cardReason(flag), ReadinessVerdictCopy.detailReason(flag, format: format)]
        }
        XCTAssertEqual(both(ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateUp, value: 61, usual: 55)),
                       ["Resting heart rate up 6 bpm", "Resting heart rate 61 bpm — up 6 from your usual 55"])
        XCTAssertEqual(both(ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateWellUp, value: 67,
                                          usual: 55)),
                       ["Resting heart rate well up — 12 bpm", "Resting heart rate 67 bpm — up 12 from your usual 55"])
        XCTAssertEqual(both(ReadinessFlag(signal: .hrv, reason: .hrvLow, value: 46, usual: 58)),
                       ["HRV 21% below your usual", "HRV 46 ms — 21% below your usual 58 ms"])
        XCTAssertEqual(both(ReadinessFlag(signal: .hrv, reason: .hrvWeekLow, value: 51, usual: 58, nights: 6)),
                       ["HRV down over the last week", "HRV — averaging 51 ms over 6 nights, 12% below your usual 58 ms"])
        XCTAssertEqual(both(ReadinessFlag(signal: .sleep, reason: .sleepUnderUsual, value: 243.0 / 60, usual: 343.0 / 60)),
                       ["Sleep 1h 40m under your usual", "Sleep 4h 3m — 1h 40m under your usual 5h 43m"])
        XCTAssertEqual(both(ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateSlightlyUp, value: 58,
                                          usual: 55)),
                       ["Resting heart rate slightly up — 3 bpm", "Resting heart rate 58 bpm — slightly up from your usual 55"])
        XCTAssertEqual(both(ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateUnusuallyLow, value: 44,
                                          usual: 55)),
                       ["Resting heart rate unusually low — 11 bpm under", "Resting heart rate 44 bpm — 11 under your usual 55"])
        XCTAssertEqual(both(ReadinessFlag(signal: .hrv, reason: .hrvSlightlyLow, value: 51, usual: 58)),
                       ["HRV slightly below your usual — 12%", "HRV 51 ms — 12% below your usual 58 ms"])
        XCTAssertEqual(both(ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateRising, value: 58.6,
                                          usual: 55, nights: 7)),
                       ["Resting heart rate rising over the last 5 nights · worth watching",
                        "Resting heart rate — averaging 59 bpm over 7 nights, usual 55, rising over the last 5 nights"])
    }

    /// The card's lines in order: the reasons, then the suggestion, then the notes (rising last), then "Based on…".
    func testCardOrder_reasonsSuggestionNotesThenBasedOn() {
        let noSleep = Core(value: nil, usual: 7, distance: nil, lastReading: "2026-04-28 00:00:00")
        let a = assess(sleep: noSleep, hrv: Core(value: 44, usual: 50, distance: -1.2),
                       rhr: Core(value: 58, usual: 55, distance: 1.5), trends: weekLow)
        XCTAssertEqual(a.outcome, .verdict(.takeItEasier))
        XCTAssertEqual(ReadinessSummaryView.spokenText(a),
                       "Take it easier. HRV down over the last week. Keep your top set — cut the back-off sets. HRV slightly below your usual — 12%. Resting heart rate slightly up — 3 bpm. Based on HRV and resting heart rate — no sleep last night")
        let withRising = assess(hrv: Core(value: 44, usual: 50, distance: -1.2), trends: rising)
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(withRising),
                       ["HRV slightly below your usual — 12%",
                        "Resting heart rate rising over the last 5 nights · worth watching"])
    }

    func testApprovedStrings_howReadinessWorks() {
        XCTAssertEqual(ReadinessVerdictCopy.howItWorksTitle, "How readiness works")
        XCTAssertEqual(ReadinessVerdictCopy.howItWorksParagraphs, [
            "Readiness compares last night's sleep, HRV and resting heart rate with your own usual — the middle value of your last 60 days. Resting heart rate is your calmest 30 minutes while asleep.",
            "Resting heart rate: within 2 bpm of your usual is normal. 3–4 bpm up is noted. 5–9 bpm up suggests taking it easier. 10 or more up — common when you're getting ill — suggests rest.",
            "HRV is the small variation in time between heartbeats; higher than your usual means you've recovered well. Up to 9% below usual is normal. 10–19% below is noted. 20% or more below, or a week averaging 10% or more below, suggests taking it easier.",
            "Sleep counts only when you slept 90 minutes or more under your usual.",
            "Ready to train: nothing past those limits. Take it easier: one thing past them. Rest today: resting heart rate 10 or more up, or 5 or more up together with HRV 20% or more below.",
            "Trends: when your resting heart rate has been rising over the last 5 nights and averages 3 bpm or more above usual, Priority One Workout tells you. It's worth watching, but it doesn't change the colour.",
            "Signs of strain: when two or more of resting heart rate, HRV, respiratory rate and wrist temperature stay off your usual for several nights, Priority One Workout says so — and the card is at least Take it easier.",
            "Priority One Workout needs 14 days of data to learn your normal. Everything is worked out on your iPhone.",
            "These are signs, not a diagnosis. If you feel unwell, rest. Chest pain, fainting, or a resting heart rate above 100 at rest — see a doctor."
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
            .shortSleep: .verdict(.takeItEasier), .strain: .verdict(.takeItEasier)
        ]
        for variant in UITestSeed.ReadinessFixtureVariant.allCases {
            let fixture = UITestSeed.readinessFixture(asOf: u("2026-05-01 19:30:00"), calendar: utc, variant: variant)
            XCTAssertEqual(fixture.asOf, u("2026-05-01 08:00:00"), "the fixture's own clock")
            let a = ReadinessVerdictLogic.assess(signals: fixture.signals, deviations: fixture.deviations,
                                                 strain: fixture.strain, trends: fixture.trends, trainingLoad: nil,
                                                 asOf: fixture.asOf, calendar: utc)
            XCTAssertEqual(a.outcome, expected[variant], "\(variant)")
            XCTAssertNil(a.shortSleepNoteHours, "\(variant): no short-sleep note, ever")
            XCTAssertEqual(a.notes.isEmpty, variant != .shortSleep, "\(variant): only shortsleep carries a note")
            XCTAssertEqual(fixture.trends.restingHeartRateRise?.isRising ?? false, false, "\(variant): never rising")
            XCTAssertEqual(fixture.trends.hrvWeek?.counts ?? false, false, "\(variant): no HRV week trend")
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
        // Short sleep: 1h 40m under its usual — the reason — and resting heart rate 3 bpm up — the note.
        let short = UITestSeed.readinessFixture(asOf: morning, calendar: utc, variant: .shortSleep)
        let shortAssessment = ReadinessVerdictLogic.assess(signals: short.signals, deviations: short.deviations,
                                                           trends: short.trends, trainingLoad: nil, asOf: short.asOf,
                                                           calendar: utc)
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1) }
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(shortAssessment), "Sleep 1h 40m under your usual")
        XCTAssertEqual(shortAssessment.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["Sleep 4h 3m — 1h 40m under your usual 5h 43m"])
        XCTAssertEqual(ReadinessVerdictCopy.cardNotes(shortAssessment), ["Resting heart rate slightly up — 3 bpm"])
        XCTAssertEqual(ReadinessVerdictCopy.detailNotes(shortAssessment, format: format),
                       ["Resting heart rate 59 bpm — slightly up from your usual 56"])
        XCTAssertFalse(shortAssessment.allInUsualRange)
        // Orange and red: the rubric's reasons, from the logic.
        func fixtureAssessment(_ variant: UITestSeed.ReadinessFixtureVariant) -> ReadinessAssessment {
            let f = UITestSeed.readinessFixture(asOf: morning, calendar: utc, variant: variant)
            return ReadinessVerdictLogic.assess(signals: f.signals, deviations: f.deviations, strain: f.strain,
                                                trends: f.trends, trainingLoad: nil, asOf: f.asOf, calendar: utc)
        }
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(fixtureAssessment(.orange)), "HRV 21% below your usual")
        XCTAssertEqual(fixtureAssessment(.orange).flags.map { ReadinessVerdictCopy.detailReason($0, format: format) },
                       ["HRV 46 ms — 21% below your usual 58 ms"])
        XCTAssertEqual(ReadinessVerdictCopy.cardReasons(fixtureAssessment(.red)),
                       "HRV 21% below your usual · Resting heart rate up 5 bpm")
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
