import Foundation

// MARK: - Is the Health reading in memory fresh enough? (docs/features/healthkit.md "Refresh.")
//
// Today, the Readiness detail screen and Settings each ask for a Health read when they come on screen. A reading less
// than five minutes old, or a read still running, serves them, so they start no second one — never a reading that left
// the card waiting or Health access off. The rule is PURE: the caller gives the clock and the calendar. Which requests
// are passive: `ReadinessRefreshTrigger.isPassive`, and Settings' on appearing. Coach's own refreshes never ask. What a
// served request still records: `ReadinessRefresh`.

nonisolated enum ReadinessFreshness {
    /// How long a read serves a passive request: LESS than five minutes; exactly five reads again.
    static let window: TimeInterval = 5 * 60

    /// The last read that ended.
    nonisolated struct FinishedRead: Equatable {
        /// The read's own clock — the `asOf` `RefreshGate` handed to it: the day its figures are for.
        let clock: Date
        /// When it ended: its age counts from here.
        let finished: Date
    }

    nonisolated enum Answer: Equatable {
        /// The read in memory, or the one running, serves the request: nothing starts.
        case skip
        /// Start a read (or queue one behind the read running).
        case read
    }

    /// Whether a request starts a Health read. In order: a request that is not passive reads; a card left waiting for
    /// last night's data reads, also while a read runs, and so does a last read that left Health access off
    /// (`leftAccessOff`: the user may just have turned it on in iOS Settings); a read running serves while it began less
    /// than `window` ago and the day has not changed since its clock; a finished read serves while it FINISHED less than
    /// `window` ago and the day has not changed since its CLOCK; anything else reads.
    static func answer(
        isPassive: Bool,
        runningClock: Date?,
        lastFinished: FinishedRead?,
        leftCardWaiting: Bool,
        leftAccessOff: Bool = false,
        now: Date,
        calendar: Calendar
    ) -> Answer {
        guard isPassive, !leftCardWaiting, !leftAccessOff else { return .read }
        // The moment the age counts from, and the clock the day counts from: a read running is newer than any finished.
        let since: Date
        let clock: Date
        if let runningClock {
            since = runningClock
            clock = runningClock
        } else if let lastFinished {
            since = lastFinished.finished
            clock = lastFinished.clock
        } else {
            return .read
        }
        let isFresh = now.timeIntervalSince(since) < window
        return isFresh && !dayHasChanged(since: clock, now: now, calendar: calendar) ? .skip : .read
    }

    /// Whether the card these signals make is waiting for last night's data as of `asOf` (`ReadinessLogic.isWaiting`).
    static func leavesCardWaiting(_ signals: [SignalDisplayState], asOf: Date, calendar: Calendar) -> Bool {
        signals.contains { ReadinessLogic.isWaiting($0, asOf: asOf, calendar: calendar) }
    }

    /// Another calendar day, or 6 PM — where one sleep day ends and the next begins — passed since `clock`.
    private static func dayHasChanged(since clock: Date, now: Date, calendar: Calendar) -> Bool {
        guard calendar.isDate(clock, inSameDayAs: now) else { return true }
        let boundary = ReadinessLogic.sleepDayBoundaryHour
        return calendar.component(.hour, from: clock) < boundary && calendar.component(.hour, from: now) >= boundary
    }
}

extension HealthKitManager {
    /// The rule's answer now, for a passive or a not passive request, from this manager's own reads.
    func freshnessAnswer(isPassive: Bool) -> ReadinessFreshness.Answer {
        let now = Date()
        let calendar = Calendar.current
        let isWaiting = ReadinessFreshness.leavesCardWaiting(
            signals, asOf: waitingQuestionClock(now: now, calendar: calendar), calendar: calendar)
        return ReadinessFreshness.answer(isPassive: isPassive, runningClock: runningReadClock,
                                         lastFinished: lastFinishedRead, leftCardWaiting: isWaiting,
                                         leftAccessOff: accessState == .accessOff, now: now, calendar: calendar)
    }

    /// The clock of the waiting question: now. With the readiness fixture, the fixture's own 08:00 — `isWaiting` is false
    /// from noon on, and the fixture's waiting card must behave the same at any hour of a test run.
    private func waitingQuestionClock(now: Date, calendar: Calendar) -> Date {
        #if DEBUG && targetEnvironment(simulator)
        if UITestSeed.readinessFixtureActive { return UITestSeed.readinessFixtureClock(asOf: now, calendar: calendar) }
        #endif
        return now
    }
}
