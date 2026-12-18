import SwiftUI

/// The logger's "Last time" block (docs/features/logger.md, "The Last time block"): the working sets of the last finished
/// session of the current variation, with the set to do next highlighted. Pure — the view passes the sets it already
/// holds (`previousWorkoutSets` and the session's live set query); nothing here reads the store.
enum LastTimeRecap {

    /// The block's one line when this variation has no earlier session.
    static let firstTimeLine = "First time with this variation"

    /// How one of last time's sets reads against today's progress.
    enum Mark: Equatable {
        /// Matched by a working set already logged today — dimmed.
        case done
        /// The set to do next — highlighted (a tinted capsule AND semibold, never colour alone).
        case next
        /// Still ahead — normal.
        case ahead
    }

    struct Item: Equatable {
        let text: String
        let mark: Mark
    }

    struct Recap: Equatable {
        /// "Last time · Tue · Oct 28", or "Last time · Today".
        let heading: String
        /// Last time's working sets in logged order, each through `SetFormatting.notation`.
        let items: [Item]
        /// The one VoiceOver label for the whole block, in words.
        let accessibilityLabel: String
    }

    /// Today's WORKING sets of `variationKey` among the session's sets — the logger's `workingSetsThisVariation`.
    /// Warm-ups never count, so the highlight stays put while Warmup is selected, and an edit from working to warm-up
    /// or a delete moves it back.
    static func todaysWorkingSets(_ sessionSets: [WorkoutSet], variationKey: String) -> [WorkoutSet] {
        sessionSets.filter { $0.variationKey == variationKey && $0.setKind == "working" }
    }

    /// N — how many of them there are: the block highlights last time's (N+1)th set.
    static func doneCount(_ sessionSets: [WorkoutSet], variationKey: String) -> Int {
        todaysWorkingSets(sessionSets, variationKey: variationKey).count
    }

    /// The marks for `count` sets of last time with `done` already logged today: the first `done` dimmed, the next one
    /// highlighted, the rest normal; at or past `count`, all dimmed and nothing highlighted.
    static func marks(count: Int, done: Int) -> [Mark] {
        (0..<count).map { index -> Mark in
            if index < done { return .done }
            return index == done ? .next : .ahead
        }
    }

    /// The block for last time's sets, or nil when there are none — the view then shows `firstTimeLine`. `lastSets`
    /// are filtered to working sets and kept in logged order (`orderIndex`). `lastDay` is that session's STORED DAY
    /// (`dayKey`) and its START, one for one; the heading's day is the workout's day (`WorkoutDay` — the stored day,
    /// or for an unreadable one the start's day in the phone's zone, `calendar.timeZone`) read against the phone's day
    /// of now. nil (its session couldn't be read) leaves the heading as "Last time".
    static func recap(lastSets: [WorkoutSet], lastDay: (dayKey: String, startedAt: Date)?, done: Int,
                      displayUnit: String, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent,
                      locale: Locale = .autoupdatingCurrent) -> Recap? {
        let working = lastSets.filter { $0.setKind == "working" }.sorted { $0.orderIndex < $1.orderIndex }
        guard !working.isEmpty else { return nil }
        let marks = marks(count: working.count, done: done)
        let items = zip(working, marks).map { Item(text: SetFormatting.notation(for: $0, displayUnit: displayUnit), mark: $1) }

        let zone = calendar.timeZone
        let day = lastDay.map { WorkoutDay(dayKey: $0.dayKey, startedAt: $0.startedAt, timeZone: zone) }
        let today = WorkoutDay.today(now: now, timeZone: zone)
        let heading = day.map {
            "Last time · \(dayLabel($0, today: today, now: now, timeZone: zone, locale: locale))"
        } ?? "Last time"
        let spokenDay = day.map { ", \(spokenDayLabel($0, today: today, locale: locale))" } ?? ""
        let spokenSets = working.map { spoken($0, displayUnit: displayUnit) }.joined(separator: ", ")
        let count = "\(working.count) \(working.count == 1 ? "set" : "sets")"
        let next = done < working.count ? " Next: set \(done + 1)." : ""
        return Recap(heading: heading, items: items,
                     accessibilityLabel: "Last time\(spokenDay). \(count): \(spokenSets).\(next)")
    }

    /// "Today" when the workout's day `day` (its stored day) equals `today`, the phone's day of now; else the app's
    /// date line of that day — "Tue · Oct 28", with the year only when the day's year is not the year of the phone's
    /// day of now (`SessionFormatting.dateLabel(for:)`, from `now` in `timeZone`).
    static func dayLabel(_ day: WorkoutDay, today: WorkoutDay, now: Date, timeZone: TimeZone,
                         locale: Locale) -> String {
        if day == today { return "Today" }
        return SessionFormatting.dateLabel(for: day, now: now, timeZone: timeZone, locale: locale)
    }

    /// The day in words for VoiceOver — "today" when the workout's day `day` equals `today`, the phone's day of now;
    /// else "Tuesday, October 28", with ", 2025" only when the day's year is not today's year. Formatted from the
    /// day's `fixedDate` in `WorkoutDay.fixedCalendar`, so no time zone moves it.
    static func spokenDayLabel(_ day: WorkoutDay, today: WorkoutDay, locale: Locale) -> String {
        if day == today { return "today" }
        let f = DateFormatter()
        f.locale = locale
        f.calendar = WorkoutDay.fixedCalendar
        f.timeZone = WorkoutDay.fixedCalendar.timeZone
        f.dateFormat = day.year == today.year ? "EEEE, MMMM d" : "EEEE, MMMM d, y"
        return f.string(from: day.fixedDate)
    }

    /// One set in words — "175 pounds for 7", "bodyweight plus 25 pounds for 6", "stack 7 for 10", "Green for 12".
    static func spoken(_ set: WorkoutSet, displayUnit: String) -> String {
        func weight(_ kg: Double) -> String {
            let value = UnitConversion.toDisplay(abs(kg), unit: displayUnit)
            let word = displayUnit == "kg" ? (value == 1 ? "kilogram" : "kilograms") : (value == 1 ? "pound" : "pounds")
            return "\(UnitConversion.formatValue(value)) \(word)"
        }
        let load: String
        switch set.resolvedLoadMode {
        case .stack: load = "stack \(set.stackPosition.map(String.init) ?? "unknown")"
        case .band: load = set.bandLabel.flatMap { $0.isEmpty ? nil : $0 } ?? "Band"   // as `SetFormatting.notation`
        case .bodyweight: load = "bodyweight"
        case .added: load = set.externalLoadKg.map { "bodyweight plus \(weight($0))" } ?? "bodyweight"
        case .assisted: load = set.externalLoadKg.map { "bodyweight minus \(weight($0))" } ?? "bodyweight"
        case .external: load = set.externalLoadKg.map(weight) ?? "no weight"
        }
        return "\(load) for \(set.reps)"
    }

    /// Which items go on which line: at most `maxPerLine`, and fewer when the next one wouldn't fit in `available`
    /// (an item wider than a whole line gets a line to itself, and wraps inside it). Indices, line by line.
    static func lines(widths: [CGFloat], available: CGFloat, maxPerLine: Int, spacing: CGFloat) -> [[Int]] {
        var lines: [[Int]] = []
        var current: [Int] = []
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            let needed = current.isEmpty ? width : used + spacing + width
            if !current.isEmpty && (current.count == maxPerLine || needed > available) {
                lines.append(current)
                current = []
                used = 0
            }
            used = current.isEmpty ? width : used + spacing + width
            current.append(index)
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}

/// Lays its subviews out left to right, at most `maxPerLine` to a line, wrapping earlier when the next one doesn't fit
/// (`LastTimeRecap.lines`). Never truncates: a subview wider than the line is offered the line's width, so its text
/// wraps inside it.
struct LastTimeWrapLayout: Layout {
    var maxPerLine: Int = 4
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    private func sizes(_ subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { subview in
            let ideal = subview.sizeThatFits(.unspecified)
            return ideal.width <= width ? ideal : subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let sizes = sizes(subviews, width: width)
        let lines = LastTimeRecap.lines(widths: sizes.map(\.width), available: width, maxPerLine: maxPerLine,
                                        spacing: spacing)
        var height: CGFloat = 0
        var widest: CGFloat = 0
        for (n, line) in lines.enumerated() {
            let lineWidth = line.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(line.count - 1, 0))
            widest = max(widest, lineWidth)
            height += (line.map { sizes[$0].height }.max() ?? 0) + (n > 0 ? lineSpacing : 0)
        }
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(subviews, width: bounds.width)
        let lines = LastTimeRecap.lines(widths: sizes.map(\.width), available: bounds.width, maxPerLine: maxPerLine,
                                        spacing: spacing)
        var y = bounds.minY
        for line in lines {
            let lineHeight = line.map { sizes[$0].height }.max() ?? 0
            var x = bounds.minX
            for index in line {
                subviews[index].place(at: CGPoint(x: x, y: y + (lineHeight - sizes[index].height) / 2),
                                      proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += lineHeight + lineSpacing
        }
    }
}
