import Foundation
import Observation

/// Runs one async operation at a time, on the main actor, and never drops a newer request: a `run` made while an
/// earlier one is in flight QUEUES its operation and returns at once; when the run in flight ends, the queued
/// operation runs ONCE MORE, with a fresh `now()`. Several calls during one run coalesce into that one re-run (the
/// latest call's operation). So a refresh suspended overnight can't leave yesterday's `asOf` on screen after the
/// morning's foreground refresh arrived during it. Main-actor isolation makes the check-and-set atomic between
/// suspension points.
///
/// **Observable.** `isRunning` is both the gate's own check and what it reports: true from the moment the first
/// operation starts until no queued operation is left (every queued re-run included), false before and after. A view
/// that reads it — through `HealthKitManager.isRefreshing` — updates by itself.
@MainActor
@Observable
final class RefreshGate {
    typealias Operation = @MainActor (_ asOf: Date) async -> Void

    private(set) var isRunning = false
    /// The latest call's operation, made while a run was in flight; it runs once that run ends.
    @ObservationIgnored private var pending: Operation?
    @ObservationIgnored private let now: @MainActor () -> Date

    init(now: @escaping @MainActor () -> Date = { Date() }) {
        self.now = now
    }

    /// Runs `operation` with `now()`, then the operation queued meanwhile (if any), with a fresh `now()`, until none
    /// is queued. A call made while a run is in flight queues its operation and returns false at once; otherwise it
    /// returns true once everything has run.
    @discardableResult
    func run(_ operation: @escaping Operation) async -> Bool {
        guard !isRunning else {
            pending = operation
            return false
        }
        isRunning = true
        defer { isRunning = false }
        var next: Operation? = operation
        while let current = next {
            await current(now())
            next = pending
            pending = nil
        }
        return true
    }
}
