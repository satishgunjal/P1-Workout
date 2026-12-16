// SIMULATOR-ONLY, like `UITestSeed.swift` (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator, so a
// physical-device build compiles it out. Kept in its own file so `seedHistory` grows by no line (at its ceiling).
#if DEBUG && targetEnvironment(simulator)
import Foundation

extension UITestSeed {
    /// `-uitestHistoryLonePeriod` (with `-uitestSeedHistory`): the Dip workout (S4) on the 15th of the month TWO months
    /// back and the old bench workout (S5) on the 15th of the month THREE months back, so on every date the Dip
    /// workout is alone in its period ("<Month> <Year>"), below This Week, Last Week and this month's rows — the list
    /// must be scrolled to reach it. Without the argument the seed is unchanged (12 and 40 days ago).
    static let historyLonePeriodArgument = "-uitestHistoryLonePeriod"

    static func historyDipDaysAgo(arguments: [String] = ProcessInfo.processInfo.arguments) -> Int {
        arguments.contains(historyLonePeriodArgument) ? daysAgoToMidMonth(monthsBack: 2) : 12
    }

    static func historyOldBenchDaysAgo(arguments: [String] = ProcessInfo.processInfo.arguments) -> Int {
        arguments.contains(historyLonePeriodArgument) ? daysAgoToMidMonth(monthsBack: 3) : 40
    }

    /// Whole days from the 15th of the month `monthsBack` months before `now` to `now`.
    static func daysAgoToMidMonth(monthsBack: Int, now: Date = Date()) -> Int {
        let cal = Calendar.current
        let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let month = cal.date(byAdding: .month, value: -monthsBack, to: thisMonth) ?? thisMonth
        let mid = cal.date(byAdding: .day, value: 14, to: month) ?? month
        return cal.dateComponents([.day], from: cal.startOfDay(for: mid), to: cal.startOfDay(for: now)).day ?? 30 * monthsBack
    }
}
#endif
