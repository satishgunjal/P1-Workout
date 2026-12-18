import SwiftUI
import SwiftData

// MARK: - History overview (Screen 1)

struct HistoryView: View {
    /// All finished sessions, newest first. The list below the calendar is driven by
    /// this and is independent of the calendar's viewed month.
    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "finished" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    )
    private var sessions: [WorkoutSession]

    @Environment(\.modelContext) private var modelContext

    /// First-of-month for the calendar's currently-viewed month. Paged independently
    /// with the chevrons; paging does NOT re-scope the session list.
    @State private var viewedMonth: Date = HistoryView.startOfMonth(Date())

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            MonthCalendarView(
                                viewedMonth: $viewedMonth,
                                trainedDays: trainedDays,
                                workoutCount: monthWorkoutCount
                            )
                            .padding(.horizontal)

                            sessionList
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("History")
        }
    }

    // MARK: Calendar data (via repository derivations, scoped to the viewed month)

    private var viewedComps: DateComponents {
        Calendar.current.dateComponents([.year, .month], from: viewedMonth)
    }

    private var trainedDays: Set<Int> {
        guard let y = viewedComps.year, let m = viewedComps.month else { return [] }
        return (try? repo.trainedDays(year: y, month: m)) ?? []
    }

    private var monthWorkoutCount: Int {
        guard let y = viewedComps.year, let m = viewedComps.month else { return 0 }
        return (try? repo.finishedSessions(year: y, month: m).count) ?? 0
    }

    // MARK: Session list, grouped by week

    /// One lazy child per period title and per row — never one child per whole period: a period's removal (its last
    /// workout deleted) must not take a tall child out of the lazy stack. Without this, deleting the only workout of a
    /// period while the list was scrolled down froze the app on the next scroll: the stack placed its children again
    /// and again and never settled. The spacing is the same as before: 8 between a title and its rows and between
    /// rows, 16 above every title but the first.
    private var sessionList: some View {
        let groups = groupedSessions
        return LazyVStack(alignment: .leading, spacing: 8, pinnedViews: []) {
            ForEach(groups, id: \.title) { group in
                Text(group.title)
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.top, group.title == groups.first?.title ? 0 : 8)

                ForEach(group.sessions) { session in
                    NavigationLink {
                        SessionDetailView(session: session)
                    } label: {
                        SessionRow(session: session)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                }
            }
        }
    }

    private var groupedSessions: [(title: String, sessions: [WorkoutSession])] {
        var order: [String] = []
        var map: [String: [WorkoutSession]] = [:]
        for session in sessions {
            let title = Self.weekBucketTitle(for: session)
            if map[title] == nil { order.append(title); map[title] = [] }
            map[title]?.append(session)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No Workouts Yet")
                .font(.title3).fontWeight(.semibold)
            Text("Finished workouts will appear here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Date helpers

    static func startOfMonth(_ date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    /// The group title of `session`, read from the WORKOUT'S DAY (`WorkoutDay`: its stored day, or for an unreadable
    /// one the moment's day in the calendar's zone) against the phone's week (`WorkoutDay.weekPlace`): "This Week",
    /// "Last Week", or else the month and year of that day, "LLLL yyyy" (e.g. "November 2026") — so a workout stored a
    /// day ahead of this week stands under its month. The clock, calendar and locale default to the device's; only a
    /// test passes others (docs/features/history.md "The weeks").
    static func weekBucketTitle(for session: WorkoutSession, now: Date = Date(), calendar: Calendar = .current,
                                locale: Locale = .autoupdatingCurrent) -> String {
        let day = WorkoutDay(session, timeZone: calendar.timeZone)
        switch day.weekPlace(now: now, calendar: calendar) {
        case .thisWeek: return "This Week"
        case .lastWeek: return "Last Week"
        case .other:
            let f = DateFormatter()
            f.calendar = WorkoutDay.fixedCalendar
            f.timeZone = WorkoutDay.fixedCalendar.timeZone
            f.locale = locale
            f.dateFormat = "LLLL yyyy"
            return f.string(from: day.fixedDate)
        }
    }
}

// MARK: - Month calendar

private struct MonthCalendarView: View {
    @Binding var viewedMonth: Date
    let trainedDays: Set<Int>
    let workoutCount: Int

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible()), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            eyebrow
            weekdayHeader
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    dayCell(day)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    private var header: some View {
        HStack {
            Text(monthTitle)
                .font(.headline)
            Spacer()
            Button { page(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous month")
            Button { page(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next month")
                .padding(.leading, 12)
        }
    }

    private var eyebrow: some View {
        Text("\(workoutCount) \(workoutCount == 1 ? "workout" : "workouts") in \(monthNameOnly)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var weekdayHeader: some View {
        HStack {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2).fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Int?) -> some View {
        if let day {
            let trained = trainedDays.contains(day)
            let today = isToday(day)
            Text("\(day)")
                .font(.callout)
                .fontWeight(trained ? .semibold : .regular)
                .foregroundStyle(trained ? Color.white : Color.primary)
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(trained ? Color.accentColor : Color.clear)
                )
                .overlay(
                    Circle().strokeBorder(Color.accentColor, lineWidth: today ? 1.5 : 0)
                )
                .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(height: 34).frame(maxWidth: .infinity)
        }
    }

    // MARK: derivations

    /// Weekday symbols rotated to the locale's first weekday.
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Leading nil padding + day numbers for the viewed month.
    private var cells: [Int?] {
        guard let range = calendar.range(of: .day, in: .month, for: viewedMonth),
              let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: viewedMonth))
        else { return [] }
        let leading = (calendar.component(.weekday, from: firstOfMonth) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + range.map { Optional($0) }
    }

    private func isToday(_ day: Int) -> Bool {
        let now = Date()
        let comps = calendar.dateComponents([.year, .month], from: viewedMonth)
        let nowComps = calendar.dateComponents([.year, .month, .day], from: now)
        return comps.year == nowComps.year && comps.month == nowComps.month && nowComps.day == day
    }

    private func page(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: viewedMonth) {
            viewedMonth = next
        }
    }

    private var monthTitle: String {
        let f = DateFormatter(); f.dateFormat = "LLLL yyyy"
        return f.string(from: viewedMonth)
    }

    private var monthNameOnly: String {
        let f = DateFormatter(); f.dateFormat = "LLLL"
        return f.string(from: viewedMonth)
    }
}

// The session detail (Screen 2) — `SessionDetailView` and its `VariationCard` — lives in `Views/SessionDetailView.swift`.
