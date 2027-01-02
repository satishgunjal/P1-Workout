// SIMULATOR-ONLY (data safety, 2026-10-04): the readiness fixture. Moved out of `UITestSeed.swift` on 2026-11-08 to keep
// that file under its size ceiling, then changed for the readiness rubric in the same slice: the variants retuned
// (orange, red and shortsleep), its trends added, and the history seed's flags given the rubric's reasons; F3
// (2026-11-08) added `-uitestHeartRateNotAsked`. Like
// `UITestSeed.swift`, it requires BOTH `DEBUG` and the simulator.
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData
import UIKit

// MARK: - Readiness fixture (`-uitestReadinessFixture`) — the Readiness detail screen's screenshots (2026-10-10)

extension UITestSeed {
    /// Shows the readiness screens CONNECTED, with fixed values, so the detail screen (and its Sleep ⓘ) can be
    /// captured: the simulator has no real HealthKit data. Read in memory by `HealthKitManager` (its "have we
    /// asked?" bit and `refresh()`); nothing is written to UserDefaults or HealthKit. SYNTHETIC figures, not the
    /// operator's.
    static let readinessFixtureArgument = "-uitestReadinessFixture"

    static var readinessFixtureActive: Bool {
        ProcessInfo.processInfo.arguments.contains(readinessFixtureArgument)
    }

    /// The named fixture variants (Phase 5.4 slice 2b), one per readiness headline, plus sleep under its usual with a
    /// note (the rubric, 2026-11-08), each chosen by a launch argument
    /// `-uitestReadinessVariant<Name>` beside `-uitestReadinessFixture` (`-uitestReadinessVariantOrange`, …); none →
    /// `.green`. Every variant's figures go through the logic — never hand-set.
    enum ReadinessFixtureVariant: String, CaseIterable {
        /// Sleep and resting heart rate better than usual, HRV within the band → Ready to train.
        case green
        /// HRV 21% below its usual (Low) → Take it easier.
        case orange
        /// HRV Low and resting heart rate 5 bpm up (Up), together → Rest today.
        case red
        /// HRV and resting heart rate with only 10 nights each → Learning your normal · 10 of 14 nights.
        case learning
        /// No HRV last night, last read yesterday, before noon → Waiting for last night's data.
        case waiting
        /// No resting heart rate last night, last read 2 days ago → a verdict from sleep and HRV, with its note.
        case partial
        /// Sleep 1h 40m under its usual (it counts) and resting heart rate 3 bpm up (a note) → Take it easier, with
        /// the reason "Sleep 1h 40m under your usual" and the note "Resting heart rate slightly up — 3 bpm"
        /// (`-uitestReadinessVariantShortSleep`; lowercase, as the argument is read).
        case shortSleep = "shortsleep"
        /// Signs of strain (HK16, slice 3b): resting heart rate, respiratory rate and wrist temperature up over the last
        /// several nights, last night's core signals within their bands → Take it easier, raised by strain alone. The
        /// one variant whose wrist temperature has a reading last night and a history long enough for a baseline.
        case strain
    }

    static let readinessVariantArgumentPrefix = "-uitestReadinessVariant"

    /// The variant this launch asked for; `.green` when none is named.
    static var readinessFixtureVariant: ReadinessFixtureVariant {
        for argument in ProcessInfo.processInfo.arguments where argument.hasPrefix(readinessVariantArgumentPrefix) {
            let name = argument.dropFirst(readinessVariantArgumentPrefix.count).lowercased()
            if let variant = ReadinessFixtureVariant(rawValue: name) { return variant }
        }
        return .green
    }

    /// The fixture's clock: 08:00 on `asOf`'s day, so "waiting" (before noon) and every screenshot are the same
    /// whenever the test runs. `HealthKitManager` records it as the refresh time.
    static func readinessFixtureClock(asOf: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: 8, minute: 0, second: 0, of: asOf) ?? asOf
    }

    /// The fixture's display states, deviations, signs of strain and trends (`ReadinessRubric.trends`), produced by the same pure logic a real refresh uses
    /// (`ReadinessLogic.currentReading`, `displayState`, then `deviation(from:)`) from SYNTHETIC histories — never
    /// hand-set — so the screenshots show real arrows and a real verdict. Each history holds 30 nights around the
    /// signal's usual (10 below, 10 at, 10 above it — so the median is the usual and the MAD is the step) plus the
    /// current reading; HRV's steps are on the ln scale its spread uses. In `.green`, the triad and five More signals
    /// read as state 1; wrist temperature, its last reading 3 days old, is the one "no reading last night". The other
    /// variants change only the core signals (`ReadinessFixtureVariant`) — except `.strain`, which shifts the most
    /// recent nights of resting heart rate, respiratory rate and wrist temperature and gives wrist temperature a
    /// history. The signs-of-strain check (`ReadinessLogic.strain`) and the trends run on the same histories. Computed as of
    /// `readinessFixtureClock`, returned as `asOf`.
    static func readinessFixture(
        asOf now: Date,
        calendar: Calendar,
        variant: ReadinessFixtureVariant = readinessFixtureVariant
    ) -> (signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain, trends: ReadinessTrends,
          asOf: Date) {
        let asOf = readinessFixtureClock(asOf: now, calendar: calendar)
        let today = calendar.startOfDay(for: asOf)
        func day(_ daysBack: Int) -> Date { calendar.date(byAdding: .day, value: -daysBack, to: today) ?? today }

        /// The current reading (nil = none last night), the usual, the step (ln-scale for HRV), how many past nights,
        /// how many days back the most recent past night is, and a shift added to the most recent `shiftedNights` past
        /// nights (the strain variant's run of nights off usual).
        struct Figure {
            var value: Double?; let usual: Double; let step: Double; var nights = 30; var newest = 1
            var shift = 0.0; var shiftedNights = 0
        }
        var figures: [ReadinessSignal: Figure] = [
            .sleep:            Figure(value: 7.2, usual: 6.9, step: 0.15),     // 1.35 robust SD above → beyond the band
            .hrv:              Figure(value: 64, usual: 58, step: 0.08),       // 0.83 robust SD above → within the band
            .restingHeartRate: Figure(value: 53, usual: 56, step: 1),          // 1.5 robust SD below (its 2 bpm floor) → beyond
            .respiratoryRate:  Figure(value: 14.2, usual: 14.6, step: 0.3),    // either way → never tinted
            .activeEnergy:     Figure(value: 612, usual: 540, step: 60),
            .exerciseTime:     Figure(value: 34, usual: 28, step: 8),
            .bloodOxygen:      Figure(value: 97, usual: 96, step: 1),          // 0.67 robust SD above → within the band
            .steps:            Figure(value: 8420, usual: 7600, step: 1200)
        ]
        switch variant {
        case .green:
            break
        case .orange:
            figures[.hrv]?.value = 46                                          // 21% below → Low
        case .red:
            figures[.hrv]?.value = 46
            figures[.restingHeartRate]?.value = 61                             // +5 bpm → Up
        case .learning:
            figures[.hrv]?.nights = 9                                          // 10 nights with last night's
            figures[.restingHeartRate]?.nights = 9
        case .waiting:
            figures[.hrv]?.value = nil                                         // last read yesterday
        case .partial:
            figures[.restingHeartRate]?.value = nil                            // last read 2 days ago
            figures[.restingHeartRate]?.newest = 2
        case .shortSleep:
            figures[.sleep] = Figure(value: 243.0 / 60, usual: 343.0 / 60, step: 0.15)   // 4h 3m against 5h 43m: 100 min
            figures[.restingHeartRate]?.value = 59                             // +3 bpm → Slightly up, a note
        case .strain:
            // Last night within the single-day band; the 7-night means beyond the strain band (0.5 robust SD) above,
            // and resting heart rate's and wrist temperature's at least their minimum shifts (+2 bpm: +2.29; +0.2 °C:
            // +0.26 — HK16 as amended 2026-11-05).
            figures[.restingHeartRate] = Figure(value: 57, usual: 56, step: 1, shift: 3, shiftedNights: 5)
            figures[.respiratoryRate] = Figure(value: 15.4, usual: 14.6, step: 0.3, shift: 0.8, shiftedNights: 5)
            figures[.wristTemperature] = Figure(value: 35.1, usual: 34.8, step: 0.1, shift: 0.3, shiftedNights: 5)
        }

        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strainHistories: [ReadinessSignal: [ReadingSample]] = [:]
        for signal in ReadinessSignal.allCases {
            let history: [ReadingSample]
            if let figure = figures[signal] {
                // A last-night signal's reading is today's; a yesterday signal's is yesterday's, its history before it.
                let readingDay = signal.window == .lastNight ? 0 : 1
                let past: [ReadingSample] = (0..<figure.nights).map { n in
                    let offset = Double((n + 1) % 3 - 1) * figure.step   // 0, +step, −step in turn
                    let value = signal.spreadUsesLogScale ? figure.usual * exp(offset) : figure.usual + offset
                    let shift = n < figure.shiftedNights ? figure.shift : 0
                    return ReadingSample(value: value + shift, date: day(readingDay + figure.newest + n))
                }
                history = past + (figure.value.map { [ReadingSample(value: $0, date: day(readingDay))] } ?? [])
            } else {
                // Wrist temperature: 12 nights, the last 3 days ago — never "last night" (today's sleep day only).
                history = (3...14).map { ReadingSample(value: 34.8, date: day($0)) }
            }
            if signal.strainDirection != nil { strainHistories[signal] = history }
            // The same selector a real refresh uses.
            let latest = ReadinessLogic.currentReading(for: signal, history: history, asOf: asOf, calendar: calendar)
            let display = ReadinessLogic.displayState(signal: signal, latest: latest, history: history,
                                                      asOf: asOf, calendar: calendar)
            signals.append(display)
            deviations.append(ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: calendar))
        }
        let trends = ReadinessRubric.trends(hrv: strainHistories[.hrv], restingHeartRate: strainHistories[.restingHeartRate],
                                            asOf: asOf, calendar: calendar)
        return (signals, deviations, ReadinessLogic.strain(histories: strainHistories, asOf: asOf, calendar: calendar),
                trends, asOf)
    }

    /// `-uitestReadinessAccessOffUntilBackground` (with `-uitestReadinessFixture`): the user who turns Health access on in
    /// iOS Settings. Every fixture read gives the nine signals as never read — so `HealthKitManager.accessState` is
    /// `.accessOff` — until the app has been in the background once; from then on the reads give the launch's variant.
    /// In memory only; nothing is written. Without it, a fixture read is the variant's, as always.
    static let readinessAccessOffUntilBackgroundArgument = "-uitestReadinessAccessOffUntilBackground"

    static var readinessAccessOffUntilBackgroundActive: Bool {
        ProcessInfo.processInfo.arguments.contains(readinessAccessOffUntilBackgroundArgument)
    }

    /// The app has been in the background since the launch's first fixture read.
    private static var hasBeenInBackground = false
    /// The observer behind it, set at the launch's first fixture read and kept for the whole launch.
    private static var backgroundObserver: (any NSObjectProtocol)?

    /// One fixture read, as `HealthKitManager` makes it: the launch's variant, or — with
    /// `-uitestReadinessAccessOffUntilBackground`, before the app has been in the background — nothing at all.
    static func readinessFixtureRead(
        asOf now: Date,
        calendar: Calendar
    ) -> (signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain, trends: ReadinessTrends,
          asOf: Date) {
        guard readinessAccessOffUntilBackgroundActive else { return readinessFixture(asOf: now, calendar: calendar) }
        if backgroundObserver == nil {
            // iOS posts this on the main thread; `queue: nil` runs the block inside the post, so the flag is set before
            // the app can come back and read.
            backgroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
            ) { _ in
                MainActor.assumeIsolated { UITestSeed.hasBeenInBackground = true }
            }
        }
        return hasBeenInBackground ? readinessFixture(asOf: now, calendar: calendar)
                                   : readinessNeverRead(asOf: now, calendar: calendar)
    }

    /// What a read gives with Health access off: every signal from an EMPTY history, through the same logic functions as
    /// `readinessFixture`, on the same 08:00 clock.
    static func readinessNeverRead(
        asOf now: Date,
        calendar: Calendar
    ) -> (signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain, trends: ReadinessTrends,
          asOf: Date) {
        let asOf = readinessFixtureClock(asOf: now, calendar: calendar)
        let signals = ReadinessSignal.allCases.map { signal in
            ReadinessLogic.displayState(
                signal: signal,
                latest: ReadinessLogic.currentReading(for: signal, history: [], asOf: asOf, calendar: calendar),
                history: [], asOf: asOf, calendar: calendar)
        }
        let deviations = signals.map { ReadinessLogic.deviation(from: $0, history: [], asOf: asOf, calendar: calendar) }
        return (signals, deviations, ReadinessLogic.strain(histories: [:], asOf: asOf, calendar: calendar),
                ReadinessRubric.trends(hrv: [], restingHeartRate: [], asOf: asOf, calendar: calendar), asOf)
    }

    /// `-uitestHealthNotAsked`: Health behaves as NEVER ASKED, in memory only (`HealthKitManager`'s "have we asked?"
    /// bit), so the Today card offers "Connect Apple Health" and its tap opens the primer for its screenshot — whatever
    /// an earlier launch on this simulator wrote to UserDefaults. Nothing is written.
    static let healthNotAskedArgument = "-uitestHealthNotAsked"

    static var healthNotAskedActive: Bool {
        ProcessInfo.processInfo.arguments.contains(healthNotAskedArgument)
    }

    /// `-uitestHeartRateNotAsked` (with `-uitestReadinessFixture`): a user connected before heart rate was asked (F3) —
    /// `HealthKitManager.needsHeartRatePermission` set, in memory only — so the connected card shows "Allow heart rate
    /// for your morning reading" and its tap opens the primer. Nothing is asked and nothing is written.
    static let heartRateNotAskedArgument = "-uitestHeartRateNotAsked"

    static var heartRateNotAskedActive: Bool {
        ProcessInfo.processInfo.arguments.contains(heartRateNotAskedArgument)
    }

    /// `-uitestReadinessHoldRefresh` (with `-uitestReadinessFixture`): the first refresh of the launch completes as
    /// usual, so Today and the detail screen show the fixture's values and "Read at 8:00 AM"; every later refresh stays
    /// RUNNING for the rest of the launch, also when the screen that started it closes (`holdReadinessRefresh`, in
    /// `HealthKitManager`'s fixture path), so the detail screen's toolbar shows its spinner for a UI test to capture —
    /// and a screen that should have started no read can be told from one that did. Nothing is written and no HealthKit
    /// call is made. Without it, a fixture refresh gains no suspension point.
    static let readinessHoldRefreshArgument = "-uitestReadinessHoldRefresh"

    static var readinessHoldRefreshActive: Bool {
        ProcessInfo.processInfo.arguments.contains(readinessHoldRefreshArgument)
    }

    /// Holds a fixture refresh open for the rest of the launch, whatever happens to the caller's task — a real Health read
    /// doesn't end with the screen that started it either. It awaits a task of its own, which nothing cancels and which
    /// sleeps a minute at a time, so no continuation is ever left behind.
    static func holdReadinessRefresh() async {
        let held = Task<Void, Never> {
            while true { try? await Task.sleep(for: .seconds(60)) }
        }
        await held.value
    }

    /// `-uitestSeedReadinessHistory`: the daily readiness history behind the detail screen's "Last 7 days" strip — one
    /// record of each kind but today's over the six sleep days before today, and a gap: 1 day back Take it easier, 2
    /// Rest today, 3 none (an empty cell), 4 learning, 5 waiting, 6 not enough data. Today's cell is the live card's
    /// (the fixture's). Each record goes through the real coding (`ReadinessRecordCoding`). SYNTHETIC figures.
    static let readinessHistoryArgument = "-uitestSeedReadinessHistory"

    static func seedReadinessHistory(into container: ModelContainer, now: Date = Date(), calendar: Calendar = .current) {
        let context = ModelContext(container)
        let today = calendar.startOfDay(for: now)
        let hrvLow = ReadinessFlag(signal: .hrv, reason: .hrvLow, value: 46, usual: 58)
        let restingHigh = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateUp, value: 61, usual: 56)
        let days: [(back: Int, outcome: ReadinessOutcome, flags: [ReadinessFlag])] = [
            (1, .verdict(.takeItEasier), [hrvLow]),
            (2, .verdict(.restToday), [hrvLow, restingHigh]),
            (4, .learning(nights: 9), []),
            (5, .waiting, []),
            (6, .notEnoughData, [])
        ]
        for entry in days {
            guard let day = calendar.date(byAdding: .day, value: -entry.back, to: today) else { continue }
            let isVerdict: Bool
            if case .verdict = entry.outcome { isVerdict = true } else { isVerdict = false }
            let assessment = ReadinessAssessment(
                outcome: entry.outcome, flags: entry.flags,
                usedSignals: isVerdict ? [.sleep, .hrv, .restingHeartRate] : [], missingSignals: [],
                learningSignals: [], shortSleepNoteHours: nil, restingHeartRateNotInYet: false,
                allInUsualRange: false, trainingContext: nil, strainSignals: [])
            guard let fields = try? ReadinessRecordCoding.fields(for: assessment),
                  let recordedAt = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) else { continue }
            context.insert(ReadinessDay(dayKey: ReadinessRecordCoding.dayKey(for: day, calendar: calendar), day: day,
                                        recordedAt: recordedAt, ruleVersion: ReadinessRecordCoding.ruleVersion,
                                        outcomeCode: fields.outcomeCode, verdictCode: fields.verdictCode,
                                        learningNights: fields.learningNights, detailJSON: fields.detailJSON))
        }
        do {
            try context.save()
        } catch {
            print("[FitLog] ⚠️ UI-test readiness history seed failed: \(error)")
        }
    }

    /// `-uitestSeedReadinessTraining`: finished bench sessions for the verdict's training context — three in the last
    /// 7 days (18 working sets) and two a week in the 4 weeks before (12 a week) → "Last 7 days · 18 working sets ·
    /// usual 12". Relative to now; clean slate first.
    static func seedReadinessTraining(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }
        let lb = { (x: Double) in x / 2.20462 }
        for daysAgo in [1, 3, 5, 8, 10, 15, 17, 22, 24, 29, 31] {
            let session = makeSession(context, daysAgo: daysAgo, durationMin: 50, bodyweightKg: 80)
            addSets(context, session: session, exerciseID: "bench_press",
                    variationKey: "bench_press|angle=flat|equipment=barbell",
                    attributes: ["angle": "Flat", "equipment": "Barbell"],
                    entries: Array(repeating: (lb(135), 8, 2), count: 6), startOrder: 1)
        }
        try? context.save()
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }
}
#endif
