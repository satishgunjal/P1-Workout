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
// the tests read. Never the fetch layer (HK10). A passive request (`isPassive`) served by a fresh reading or a read
// still running starts no refresh, and so writes nothing either.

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

    /// Whether the refresh writes the day's record afterwards: every one of Today's, and every user-started one; never
    /// the detail screen's passive refresh on appearing.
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

    /// The live refresh both screens call: only once Health is available and has been asked, and never for a passive
    /// request that a fresh reading or a read still running serves (`ReadinessFreshness`) — that one returns at once,
    /// with no refresh and no record. The record, when the trigger writes one, goes to the app's container.
    static func run(_ trigger: ReadinessRefreshTrigger, health: HealthKitManager, container: ModelContainer,
                    trainingLoad: TrainingLoadSummary?) async {
        guard health.isHealthDataAvailable, health.hasRequestedAuthorization else { return }
        guard health.freshnessAnswer(isPassive: trigger.isPassive) == .read else { return }
        await run(trigger, refresh: { await health.refresh() }, inputs: { health.cardInputs },
                  trainingLoad: trainingLoad, store: ReadinessHistoryStore(container: container), calendar: .current)
    }
}

extension HealthKitManager {
    /// What the card shows now.
    var cardInputs: ReadinessCardInputs {
        ReadinessCardInputs(signals: signals, deviations: deviations, strain: strain, trends: trends,
                            accessState: accessState, lastRefreshed: lastRefreshed)
    }
}
