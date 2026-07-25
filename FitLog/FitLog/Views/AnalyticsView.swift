import SwiftUI
import SwiftData
import Charts

/// Analytics tab. First and only metric this phase: bodyweight over time.
/// Plots every `BodyweightEntry` as-is (no averaging, no interpolation, never 0).
/// Reuses `ProgressRange` for the range control so ranges match the Progress tab.
struct AnalyticsView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    /// Most-recent first (drives the list); re-sorted ascending for the chart.
    @Query(sort: \BodyweightEntry.loggedAt, order: .reverse)
    private var entries: [BodyweightEntry]

    @State private var range: ProgressRange = .threeMonths

    private var interval: DateInterval? { range.interval() }

    // MARK: - Derived data

    private struct PlotPoint: Identifiable {
        let id: UUID
        let date: Date
        let value: Double   // in display unit
    }

    /// Entries within the range, oldest→newest, converted to the display unit.
    /// Weights are always > 0, so nothing is ever plotted at zero.
    private var points: [PlotPoint] {
        entriesInRange
            .sorted { $0.loggedAt < $1.loggedAt }
            .map { PlotPoint(id: $0.id, date: $0.loggedAt,
                             value: UnitConversion.toDisplay($0.weightKg, unit: displayUnit)) }
    }

    /// Range-scoped entries, most-recent first (list + delete operate on these).
    private var entriesInRange: [BodyweightEntry] {
        entries.filter { $0.weightKg > 0 && (interval?.contains($0.loggedAt) ?? true) }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                Section {
                    rangeControl
                    chartRow
                } header: {
                    Text("Bodyweight · \(range.eyebrow)")
                }

                if !entriesInRange.isEmpty {
                    Section("Recent weigh-ins") {
                        ForEach(entriesInRange) { entry in
                            HStack {
                                Text(UnitConversion.formatWeight(entry.weightKg, unit: displayUnit))
                                    .fontWeight(.medium)
                                Spacer()
                                Text(Self.rowDate(entry.loggedAt))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete(perform: deleteEntries)
                    }
                }

                restSection
            }
            .navigationTitle("Analytics")
        }
    }

    private var rangeControl: some View {
        Picker("Range", selection: $range) {
            ForEach(ProgressRange.allCases) { r in Text(r.label).tag(r) }
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private var chartRow: some View {
        if points.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No bodyweight data yet. Log it in Settings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .listRowSeparator(.hidden)
        } else {
            Chart(points) { p in
                // Linear only — no smoothing, so the line never implies a value
                // that wasn't measured. Gaps are simply where no entry exists.
                LineMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                    .foregroundStyle(Color.accentColor)
                    .interpolationMethod(.linear)
                PointMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                    .foregroundStyle(Color.accentColor)
                    .symbolSize(50)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(displayUnit)
            .frame(height: 260)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: - Rest time (average per exercise; DURATION — never unit-converted)

    /// Per-exercise average rest, range-scoped. Rest candidates only (see repository).
    private var restAverages: [ExerciseRestAverage] {
        (try? WorkoutRepository(context: modelContext).averageRestByExercise(range: interval)) ?? []
    }

    @ViewBuilder
    private var restSection: some View {
        Section {
            if restAverages.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "timer")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No rest data yet. Log a few sets.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 120)
                .listRowSeparator(.hidden)
            } else {
                ForEach(restAverages) { avg in
                    HStack {
                        Text(ExerciseCatalog.exercise(id: avg.exerciseID)?.name ?? avg.exerciseID)
                            .fontWeight(.medium)
                        Spacer()
                        if avg.sampleCount >= 1 {
                            Text("\(Self.formatRest(avg.averageSeconds)) avg")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        } else {
                            // Low-data: ≥1 valid gap required to show a number — never 0:00.
                            Text("Not enough data")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        } header: {
            Text("Rest time · \(range.eyebrow)")
        }
    }

    /// m:ss (e.g. 95s → "1:35"). Rest is a duration — no kg/lb conversion.
    private static func formatRest(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - Delete (log-at-now + delete only; no edit/backdate this version)

    private func deleteEntries(at offsets: IndexSet) {
        let targets = offsets.map { entriesInRange[$0] }
        for entry in targets { modelContext.delete(entry) }
        try? modelContext.save()
    }

    // MARK: - Formatting

    private static func rowDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short   // time distinguishes two same-day weigh-ins
        return f.string(from: date)
    }
}
