import Foundation
import SwiftData

// MARK: - A readiness refresh and the day's record (Phase 5.4 slice 2, F3, 2026-11-08)
//
// docs/features/healthkit.md "When it is written": the ONE writer of the daily readiness history is
// `ReadinessHistoryStore.record`, with its own policy (connected only; before 6 PM on the waking day). Today's refreshes
// write — on appearing, on returning to the foreground, after the primer — and so does EVERY refresh the user starts:
// Today's pull-to-refresh and the detail screen's Refresh button, which writes even when the detail screen was opened
// from Settings. The detail screen's refresh on appearing and Settings' refreshes still don't write. Both
// screens go through `ReadinessRefresh.run`, so the decision lives in ONE table (`ReadinessRefreshTrigger.writesRecord`)
// the tests read. Never the fetch layer (HK10). A passive request (`isPassive`) that is served starts no refresh. Served
// by the last FINISHED read, a request of Today's records that reading if it has not been recorded yet — one the detail
// screen made, for instance — so the day's record follows the card; served by a read still RUNNING, it writes nothing.

/// What started a readiness refresh.
enum ReadinessRefreshTrigger: CaseIterable, Equatable {
    /// Today appeared.
    case todayAppears
    /// The app returned to the foreground on Today.
    case todayForeground
    /// The Health primer closed on Today.
    case primerClosed
    /// The user pulled Today down to refresh.
    case pullToRefresh
    /// The detail screen appeared (passive).
    case detailAppears
    /// The user tapped the detail screen's Refresh button.
    case detailRefreshButton

    /// A refresh the user started themselves.
    var isUserStarted: Bool {
        switch self {
        case .pullToRefresh, .detailRefreshButton: return true
        case .todayAppears, .todayForeground, .primerClosed, .detailAppears: return false
        }
    }

    /// Whether the request writes the day's record: every one of Today's, and every user-started one; never the detail
    /// screen's passive one on appearing.
    var writesRecord: Bool {
        switch self {
        case .todayAppears, .todayForeground, .primerClosed, .pullToRefresh, .detailRefreshButton: return true
        case .detailAppears: return false
        }
    }

    /// Whether the request is passive — a screen that came on screen, not something the user asked for: a fresh reading,
    /// or a read still running, serves it, and no read starts (`ReadinessFreshness`).
    var isPassive: Bool {
        switch self {
        case .todayAppears, .todayForeground, .detailAppears: return true
        case .pullToRefresh, .detailRefreshButton, .primerClosed: return false
        }
    }
}

/// What the card shows after a refresh — the inputs of `ReadinessVerdictLogic.assess` and of the writer.
struct ReadinessCardInputs {
    let signals: [SignalDisplayState]
    let deviations: [SignalDeviation]
    let strain: ReadinessStrain
    let trends: ReadinessTrends
    let accessState: ReadinessAccessState
    /// The refresh the rest was computed at; nil before the first completed refresh.
    let lastRefreshed: Date?
}

/// What the shared step needs of the readiness source. `HealthKitManager` conforms; the tests give a fake with its own
/// clock.
@MainActor
protocol ReadinessRefreshSource: AnyObject {
    var isHealthDataAvailable: Bool { get }
    var hasRequestedAuthorization: Bool { get }
    /// A read is running (or a queued re-run is still to come).
    var isRefreshing: Bool { get }
    /// The last read that ended, whoever started it.
    var lastFinishedRead: ReadinessFreshness.FinishedRead? { get }
    /// The finished read last handed to the writer, kept by `ReadinessRefresh` alone. In memory only.
    var lastRecordedRead: ReadinessFreshness.FinishedRead? { get set }
    /// What the card shows now — the last finished read's figures.
    var cardInputs: ReadinessCardInputs { get }
    func freshnessAnswer(isPassive: Bool) -> ReadinessFreshness.Answer
    func refresh() async
}

@MainActor
enum ReadinessRefresh {
    /// Runs `refresh`, then — when `trigger` writes — records what the card now shows (`record`). Returns the writer's
    /// outcome, or nil when nothing was asked of it.
    @discardableResult
    static func run(
        _ trigger: ReadinessRefreshTrigger,
        refresh: () async -> Void,
        inputs: () -> ReadinessCardInputs,
        trainingLoad: TrainingLoadSummary?,
        store: ReadinessHistoryStore,
        calendar: Calendar
    ) async -> ReadinessHistoryStore.Outcome? {
        await refresh()
        guard trigger.writesRecord else { return nil }
        return record(inputs(), trainingLoad: trainingLoad, store: store, calendar: calendar)
    }

    /// The card's assessment — the same pure `assess` the card runs, as of the refresh it was computed at — through the
    /// one writer. nil before the first completed refresh. Training load never changes what is recorded (it fills only
    /// the training context, which is never stored).
    @discardableResult
    static func record(
        _ inputs: ReadinessCardInputs,
        trainingLoad: TrainingLoadSummary?,
        store: ReadinessHistoryStore,
        calendar: Calendar
    ) -> ReadinessHistoryStore.Outcome? {
        guard let asOf = inputs.lastRefreshed else { return nil }
        let assessment = ReadinessVerdictLogic.assess(signals: inputs.signals, deviations: inputs.deviations,
                                                      strain: inputs.strain, trends: inputs.trends,
                                                      trainingLoad: trainingLoad, asOf: asOf, calendar: calendar)
        return store.record(assessment, accessState: inputs.accessState, asOf: asOf, calendar: calendar)
    }

    /// The whole step for one request, over `source`: nothing unless Health is available and has been asked. A request
    /// that needs a read (`ReadinessFreshness`) refreshes, then records when its trigger writes. A SERVED one starts no
    /// read; when its trigger writes, no read is running, and the last finished read has not been recorded yet, it
    /// records what the card shows, as of that reading. Either way the read recorded is marked
    /// (`lastRecordedRead`), so a served request records each read at most once; a write that FAILED leaves it
    /// unmarked, for the next request to try again. Returns the writer's outcome, or nil when nothing was asked of it.
    @discardableResult
    static func run(
        _ trigger: ReadinessRefreshTrigger,
        source: ReadinessRefreshSource,
        trainingLoad: TrainingLoadSummary?,
        store: ReadinessHistoryStore,
        calendar: Calendar
    ) async -> ReadinessHistoryStore.Outcome? {
        guard source.isHealthDataAvailable, source.hasRequestedAuthorization else { return nil }
        /// The read whose figures the writer is given — taken together with them.
        var recorded: ReadinessFreshness.FinishedRead?
        let outcome: ReadinessHistoryStore.Outcome?
        switch source.freshnessAnswer(isPassive: trigger.isPassive) {
        case .read:
            outcome = await run(trigger, refresh: { await source.refresh() },
                                inputs: {
                                    recorded = source.lastFinishedRead
                                    return source.cardInputs
                                },
                                trainingLoad: trainingLoad, store: store, calendar: calendar)
        case .skip:
            guard trigger.writesRecord, !source.isRefreshing, let finished = source.lastFinishedRead,
                  finished != source.lastRecordedRead else { return nil }
            recorded = finished
            outcome = record(source.cardInputs, trainingLoad: trainingLoad, store: store, calendar: calendar)
        }
        if outcome == .written || outcome == .skipped { source.lastRecordedRead = recorded }
        return outcome
    }

    /// The live step both screens call: the app's Health manager, its container and the device's calendar.
    static func run(_ trigger: ReadinessRefreshTrigger, health: HealthKitManager, container: ModelContainer,
                    trainingLoad: TrainingLoadSummary?) async {
        await run(trigger, source: health, trainingLoad: trainingLoad,
                  store: ReadinessHistoryStore(container: container), calendar: .current)
    }
}

extension HealthKitManager: ReadinessRefreshSource {
    /// What the card shows now.
    var cardInputs: ReadinessCardInputs {
        ReadinessCardInputs(signals: signals, deviations: deviations, strain: strain, trends: trends,
                            accessState: accessState, lastRefreshed: lastRefreshed)
    }
}
