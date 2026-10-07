import Foundation
import UserNotifications

enum NotificationService {
    /// Internal so the AppDelegate `didReceive` tap handler can match it (both this and
    /// `restDoneID` route a tap to the active workout).
    static let staleWorkoutID = "com.fitlog.stale_workout"
    private static let staleInterval: TimeInterval = WorkoutRepository.staleActiveSessionThreshold

    /// Rest-done alert id — DISTINCT from the stale-workout id so the two are scheduled,
    /// cancelled, and (in the foreground) suppressed independently. Internal so the
    /// AppDelegate can identify it in `willPresent` for foreground suppression.
    static let restDoneID = "com.fitlog.rest_done"

    // MARK: - Permission

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - Schedule / Cancel

    /// Schedule (or reschedule) the stale workout reminder 2 hours from now.
    /// Call this whenever a set is logged or a session starts.
    static func scheduleStaleWorkoutAlert() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [staleWorkoutID])

        let content = UNMutableNotificationContent()
        content.title = "Workout Still in Progress"
        content.body = "You haven't logged a set in 2 hours. Finish or save your workout when you're ready."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: staleInterval, repeats: false)
        let request = UNNotificationRequest(identifier: staleWorkoutID, content: content, trigger: trigger)

        center.add(request) { _ in }
    }

    /// Cancel the stale workout reminder. Call when the session is finished or discarded.
    static func cancelStaleWorkoutAlert() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [staleWorkoutID])
    }

    // MARK: - Rest-done alert

    /// The PURE scheduling decision (unit-testable, no UNUserNotificationCenter): the
    /// positive seconds from `now` until `endsAt`, or `nil` when `endsAt` is already
    /// at/​past `now` (nothing to schedule). Notification DELIVERY itself is device-only.
    static func restDoneInterval(endsAt: Date, now: Date = Date()) -> TimeInterval? {
        let interval = endsAt.timeIntervalSince(now)
        return interval > 0 ? interval : nil
    }

    /// Schedule (replacing any pending) a one-shot rest-done alert to fire at `endsAt`.
    /// No-op if `endsAt` is already in the past. Foreground suppression is handled by
    /// the AppDelegate (`willPresent`) — this always schedules; iOS delivers it only if
    /// the app is backgrounded when it fires (per the LOCKED Option-A behavior).
    static func scheduleRestDoneAlert(at endsAt: Date) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [restDoneID])
        guard let interval = restDoneInterval(endsAt: endsAt) else { return }

        let content = UNMutableNotificationContent()
        content.title = "Rest complete"
        content.body = "Time for your next set."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: restDoneID, content: content, trigger: trigger)

        center.add(request) { _ in }
    }

    /// Cancel the pending rest-done alert. Call on endRest, on logging the next set, and
    /// on finish/discard.
    static func cancelRestDoneAlert() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [restDoneID])
    }
}

/// The notification side effects of a WORKOUT write (follow-up aw): the four calls `WriteCommandExecutor` makes
/// after a successful start, finish, discard, set log or set edit — so Today, the finish sheet, the logger and
/// Coach all get them from one place. Injectable so a test can record the calls; production uses
/// `LiveWorkoutNotifier`. The rest timer's own schedule/cancel calls are NOT here — they stay in the logger.
protocol WorkoutNotifying {
    func requestPermission()
    func scheduleStaleWorkoutAlert()
    func cancelStaleWorkoutAlert()
    func cancelRestDoneAlert()
}

/// The production notifier: each call goes straight to `NotificationService`, unchanged.
///
/// INERT IN TEST RUNS (DEBUG simulator builds only, 2026-10-06): when the process is a UI-test launch or a unit-test
/// host, every call does nothing — no permission request, no schedule, no cancel. WHY: a Coach start card confirmed in
/// a UI test raised the real iOS permission prompt, and the screenshot captured only that prompt while the test still
/// passed; unit tests that confirm start cards reached the real notification centre too. Tests that check WHICH calls
/// a write makes inject their own recording notifier, so they are unaffected. A Release or device build has no guard.
struct LiveWorkoutNotifier: WorkoutNotifying {
    func requestPermission() { if Self.isActive { NotificationService.requestPermission() } }
    func scheduleStaleWorkoutAlert() { if Self.isActive { NotificationService.scheduleStaleWorkoutAlert() } }
    func cancelStaleWorkoutAlert() { if Self.isActive { NotificationService.cancelStaleWorkoutAlert() } }
    func cancelRestDoneAlert() { if Self.isActive { NotificationService.cancelRestDoneAlert() } }

    #if DEBUG && targetEnvironment(simulator)
    /// Decided once per process; logs one line when inert. A UI-test launch is any `-uitest…` argument (the same rule
    /// as `UITestSeed`). A unit-test host is detected by the XCTest runtime being loaded into the app process — the
    /// test bundle is injected into its host, so `XCTestCase` resolves there and nowhere else; this does not depend on
    /// the environment-variable names Xcode sets, which have changed between versions.
    private static let isActive: Bool = {
        let uiTestLaunch = UITestSeed.isUITestLaunch(ProcessInfo.processInfo.arguments)
        let unitTestHost = NSClassFromString("XCTestCase") != nil
        guard uiTestLaunch || unitTestHost else { return true }
        print("[FitLog] Notifications are off in this test run (\(uiTestLaunch ? "UI test" : "unit test")) — no permission request, schedule or cancel.")
        return false
    }()
    #else
    private static let isActive = true
    #endif
}
