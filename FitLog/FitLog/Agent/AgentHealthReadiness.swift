import Foundation
import SwiftData

/// `get_readiness`'s result (feature "coach-health-readiness"; agent-layer "Health tools") — today's readiness as the
/// Readiness detail screen shows it, built after the consent gate by the screen's own functions (`ReadinessVerdictLogic`,
/// `ReadinessVerdictCopy`, `ReadinessFormat`, `ReadinessSignal.displayName`), never rebuilt by hand, with the Health
/// seam's clock, calendar and display locale.
///
/// - **Which reading.** A reading from today (`lastRefreshed` on the clock's day in the seam's calendar) is used at
///   once, from memory — no refresh, no wait, even while a refresh runs. Otherwise — no reading, or one from an earlier
///   day — the source's `refresh()` is awaited once, and then, while a refresh is still running (one already running
///   queued ours and returned at once, `RefreshGate`), its end is awaited; only then is any figure read, so "last
///   night" is never an earlier night's figure (HK14). A cancelled wait throws `CancellationError` and reads nothing.
///   A `data` result from the reading in memory marks a re-read due on the seam (decision 16, `reread`).
/// - **Access**, read after that: unavailable, not connected, off — or still loading after the refresh — give
///   `unavailable` with that state's sentence and no figure; connected gives `data`.
/// - **The data.** `readAt`, `headline`; with a verdict `comparedWith`, `reasons`, `suggestion`, `notes`, `basedOn`;
///   `trainingContext`; `strain` (`line`, `signals`, `reminder`); and `signals`, one entry per signal in the screen's
///   order (`name`, `period`, `value`, `usual`). A key with nothing to say is absent — never empty, never null — and no
///   key holds a raw sample, a spread, a distance, a delta, a percent or a score.
@MainActor
enum AgentHealthReadiness {
    /// How long the wait for a refresh already running sleeps between looks at `isRefreshing`.
    static let pollInterval: Duration = .milliseconds(100)

    /// The detail screen's signal order: its front triad, then "More signals" (`ReadinessDetailView.triad`, `.more`).
    static let screenOrder: [ReadinessSignal] = [
        .sleep, .hrv, .restingHeartRate,
        .respiratoryRate, .wristTemperature, .activeEnergy, .exerciseTime, .bloodOxygen, .steps
    ]

    /// The result, for a call that passed the consent gate.
    static func result(seam: AgentHealthSeam, context: ModelContext) async throws -> String {
        let source = seam.readiness
        let fromMemory = try await settleReading(source, seam: seam)
        switch source.accessState {
        case .unavailable:
            return AgentHealthResult.unavailable(AgentHealthWords.unavailable)
        case .accessOff:
            return AgentHealthResult.unavailable(HealthCopy.accessOffGuidance)
        case .notConnected, .loading:
            return AgentHealthResult.unavailable(AgentHealthWords.notConnected)
        case .connected:
            let fields = data(source, seam: seam, context: context)
            // Decision 16: today's reading served from memory — a re-read is due once the answer settles.
            if fromMemory { seam.markRecheckDue(with: fields) }
            return AgentHealthResult.data(fields)
        }
    }

    /// Today's reading at once (true: from memory); otherwise one awaited refresh, then the end of any refresh still
    /// running (false).
    private static func settleReading(_ source: AgentHealthReadinessSource, seam: AgentHealthSeam) async throws -> Bool {
        if let last = source.lastRefreshed, seam.calendar.isDate(last, inSameDayAs: seam.now()) { return true }
        try await refreshAndWait(source)
        return false
    }

    /// One awaited `refresh()`, then — while a refresh is still running (one already running queued ours and returned
    /// at once, `RefreshGate`) — its end, looking every `pollInterval`. A cancelled wait throws `CancellationError`.
    private static func refreshAndWait(_ source: AgentHealthReadinessSource) async throws {
        await source.refresh()
        while source.isRefreshing {
            try await Task.sleep(for: pollInterval)
        }
    }

    // MARK: - The re-read after an answer (decisions 24, 25 and 29)

    /// Coach's re-read after a typed turn whose answer used today's reading from memory: ONE refresh of the seam's
    /// source and the end of any refresh still running, then decision 15's `data` result built again by the same
    /// function `get_readiness` uses, with the same seam (source, clock, calendar, locale) and context. nil when the
    /// source is then not connected — the result would be `unavailable`. No consent check: nothing here is sent.
    static func reread(seam: AgentHealthSeam, context: ModelContext) async throws -> [String: Any]? {
        let source = seam.readiness
        try await refreshAndWait(source)
        guard source.accessState == .connected else { return nil }
        return data(source, seam: seam, context: context)
    }

    /// PURE (decision 25): does the re-read say the same as the result the answer used, `readAt` left out? An
    /// `unavailable` re-read (nil) never does (decision 29).
    static func sameReading(_ used: [String: Any], _ reread: [String: Any]?) -> Bool {
        guard var reread else { return false }
        var used = used
        used["readAt"] = nil
        reread["readAt"] = nil
        return NSDictionary(dictionary: used).isEqual(to: reread)
    }

    // MARK: - The data result

    private static func data(_ source: AgentHealthReadinessSource, seam: AgentHealthSeam,
                             context: ModelContext) -> [String: Any] {
        let calendar = seam.calendar
        let locale = seam.locale
        let now = seam.now()
        let lastRefreshed = source.lastRefreshed
        let signals = source.signals
        let assessment = ReadinessVerdictLogic.assess(
            signals: signals, deviations: source.deviations, strain: source.strain, trends: source.trends,
            trainingLoad: trainingLoad(context: context, now: now, calendar: calendar),
            asOf: lastRefreshed ?? now, calendar: calendar)

        var object = verdictFields(assessment, locale: locale)
        object["headline"] = headline(assessment.outcome)
        if case .verdict = assessment.outcome {
            object["comparedWith"] = ReadinessVerdictCopy.comparedWith
        }
        if let readAt = ReadinessFormat.readAt(lastRefreshed, locale: locale, timeZone: calendar.timeZone) {
            object["readAt"] = readAt
        }
        if let training = ReadinessVerdictCopy.trainingContext(assessment.trainingContext) {
            object["trainingContext"] = training
        }
        let strain = strainLines(assessment, locale: locale)
        if !strain.isEmpty {
            object["strain"] = ["line": ReadinessVerdictCopy.strainLine, "signals": strain,
                                "reminder": ReadinessVerdictCopy.strainDisclaimer] as [String: Any]
        }
        let entries = signalEntries(signals, locale: locale)
        if !entries.isEmpty { object["signals"] = entries }
        return object
    }

    /// The training load as `TodayView` computes it for the card: the 35 days `TrainingLoadLogic` reads, as of now. A
    /// read; a failure is logged and the training context left out.
    private static func trainingLoad(context: ModelContext, now: Date, calendar: Calendar) -> TrainingLoadSummary? {
        let days = TrainingLoadLogic.acuteDays * (TrainingLoadLogic.chronicWeeks + 1)
        guard let since = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) else {
            return nil
        }
        do {
            let rows = try WorkoutRepository(context: context).loadSetRows(since: since, calendar: calendar)
            return TrainingLoadLogic.summary(rows: rows, asOf: now, calendar: calendar)
        } catch {
            print("[FitLog] ⚠️ Coach's readiness: training load read failed: \(error)")
            return nil
        }
    }

    // MARK: - Shared with get_readiness_history

    /// The headline's words: the verdict's label, or the learning, waiting or not-enough-data line
    /// (`ReadinessSummaryView.headline`'s text).
    static func headline(_ outcome: ReadinessOutcome) -> String {
        switch outcome {
        case .verdict(let verdict):   return verdict.label
        case .learning(let nights):   return ReadinessVerdictCopy.learning(nights: nights)
        case .waiting:                return ReadinessVerdictCopy.waiting
        case .notEnoughData:          return ReadinessVerdictCopy.notEnoughData
        }
    }

    /// A verdict's keys, as the detail screen's verdict card shows them (`ReadinessSummaryView.detailBody`): `reasons`
    /// (the green reason, then each flag's detail reason), `suggestion`, `notes` and `basedOn`, each absent with
    /// nothing to say. Empty without a verdict.
    static func verdictFields(_ assessment: ReadinessAssessment, locale: Locale) -> [String: Any] {
        guard case .verdict(let verdict) = assessment.outcome else { return [:] }
        let format: (ReadinessSignal, Double) -> String = { ReadinessFormat.text(for: $0, value: $1, locale: locale) }
        var fields: [String: Any] = ["suggestion": verdict.suggestion]
        let reasons = (assessment.allInUsualRange ? [ReadinessVerdictCopy.allInUsualRange] : [])
            + assessment.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) }
        if !reasons.isEmpty { fields["reasons"] = reasons }
        let notes = ReadinessVerdictCopy.detailNotes(assessment, format: format)
        if !notes.isEmpty { fields["notes"] = notes }
        if let basedOn = ReadinessVerdictCopy.basedOnNote(assessment) { fields["basedOn"] = basedOn }
        return fields
    }

    /// One detail line per strain signal off, in order (`ReadinessFormat.strainDetailLine`); empty without signs of
    /// strain.
    static func strainLines(_ assessment: ReadinessAssessment, locale: Locale) -> [String] {
        assessment.strainSignals.map { ReadinessFormat.strainDetailLine($0, locale: locale) }
    }

    // MARK: - The signals

    /// One entry per signal the source has a display state for, in the screen's order; a signal without one is skipped,
    /// as the screen's rows skip it.
    static func signalEntries(_ states: [SignalDisplayState], locale: Locale) -> [[String: Any]] {
        screenOrder.compactMap { signal in
            states.first { $0.signal == signal }.map { entry($0, locale: locale) }
        }
    }

    /// A signal as its row shows it (`ReadinessRow`): its name and period, then by display state — 1: the value and
    /// the usual; 2: the value; 3: "no reading last night"; 4: the state's own copy. Wrist temperature with a value is
    /// "{value} (sleeping)" and never has a usual. A missing reading is never a 0 or an empty string: with no value
    /// to show, there is no `value` key.
    private static func entry(_ state: SignalDisplayState, locale: Locale) -> [String: Any] {
        let signal = state.signal
        var entry: [String: Any] = [
            "name": signal.displayName,
            "period": signal.window == .yesterday ? AgentHealthWords.yesterday : AgentHealthWords.lastNight
        ]
        switch state.state {
        case .valueWithBaseline, .valueNoBaseline:
            guard let value = state.value else { break }
            let text = ReadinessFormat.text(for: signal, value: value, locale: locale)
            if signal.isAbsoluteOnly {
                entry["value"] = "\(text) \(AgentHealthWords.sleeping)"
                break
            }
            entry["value"] = text
            if state.state == .valueWithBaseline, let baseline = state.baseline {
                entry["usual"] = ReadinessFormat.text(for: signal, value: baseline, locale: locale)
            }
        case .noReadingLastNight:
            entry["value"] = AgentHealthWords.noReadingLastNight
        case .signalUnavailable:
            entry["value"] = state.unavailableCopy
        }
        return entry
    }
}
