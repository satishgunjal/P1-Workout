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
