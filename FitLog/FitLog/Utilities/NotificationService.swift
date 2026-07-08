import UserNotifications

enum NotificationService {
    private static let staleWorkoutID = "com.fitlog.stale_workout"
    private static let staleInterval: TimeInterval = WorkoutRepository.staleActiveSessionThreshold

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
}
