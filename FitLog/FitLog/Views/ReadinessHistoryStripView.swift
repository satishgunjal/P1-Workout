import SwiftUI
import SwiftData

/// The Readiness detail screen's "Last 7 days" strip (Phase 5.4, the daily readiness history; docs/features/healthkit.md
/// "The daily readiness history"): seven cells, the last seven sleep days oldest first, today's from the live card and
/// the six before it from their `ReadinessDay` records. Each cell shows its verdict's icon in its colour, or the
/// learning, waiting or not-enough-data icon in grey; a day with no record — or a record this app can't read — is an
/// EMPTY cell, never a fake colour. Not tappable. VoiceOver reads each cell: "Monday, Take it easier", "Tuesday, no
/// record". Reads only; the one writer is `ReadinessHistoryStore`.
struct ReadinessHistoryStripView: View {
    /// The current sleep day — the refresh the live card was computed at.
    let today: Date
    /// Today's headline, from the live card; nil without one (Health not connected).
    let todayOutcome: ReadinessOutcome?

    @Query private var records: [ReadinessDay]

    private let calendar = Calendar.current

    init(today: Date, todayOutcome: ReadinessOutcome?) {
        self.today = today
        self.todayOutcome = todayOutcome
        let start = Calendar.current.startOfDay(for: today)
        let from = Calendar.current.date(byAdding: .day, value: -ReadinessHistoryStrip.days, to: start) ?? start
        _records = Query(FetchDescriptor<ReadinessDay>(predicate: #Predicate { $0.day >= from }))
    }

    private var cells: [ReadinessHistoryCell] {
        ReadinessHistoryStrip.cells(
            today: today, todayOutcome: todayOutcome,
            records: records.map { record in
                (record.dayKey, ReadinessRecordCoding.outcome(outcomeCode: record.outcomeCode,
                                                              verdictCode: record.verdictCode,
                                                              learningNights: record.learningNights))
            },
            calendar: calendar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Last 7 days")
                .font(.subheadline)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.element.id) { index, cell in
                    cellView(cell)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Self.spokenText(cell, calendar: calendar))
                        .accessibilityIdentifier("readiness-history-cell-\(index)")
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("readiness-history-strip")
    }

    private func cellView(_ cell: ReadinessHistoryCell) -> some View {
        VStack(spacing: 6) {
            if let outcome = cell.outcome, let line = ReadinessSummaryView.headline(outcome) {
                Image(systemName: line.icon)
                    .font(.title3)
                    .foregroundStyle(line.color)
                    .frame(width: 26, height: 26)
            } else {
                // No record: an empty ring — never a colour the day didn't have.
                Circle()
                    .strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5)
                    .frame(width: 22, height: 22)
                    .frame(width: 26, height: 26)
            }
            Text(cell.day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption2)
                .fontWeight(cell.isToday ? .semibold : .regular)
                .foregroundStyle(cell.isToday ? .primary : .secondary)
        }
    }

    /// What VoiceOver reads for a cell: the weekday, then the headline's own words — "Monday, Take it easier",
    /// "Wednesday, Waiting for last night's data" — or "Tuesday, no record".
    static func spokenText(_ cell: ReadinessHistoryCell, calendar: Calendar, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar,
                                     timeZone: calendar.timeZone).weekday(.wide)
        let weekday = cell.day.formatted(style)
        guard let outcome = cell.outcome, let line = ReadinessSummaryView.headline(outcome) else {
            return "\(weekday), no record"
        }
        return "\(weekday), \(line.text)"
    }
}
