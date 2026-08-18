import SwiftUI
import SwiftData
import Charts

/// Analytics tab. Metrics: bodyweight over time, per-exercise rest time, and
/// per-session workout duration & density. All share the `ProgressRange` control.
/// Charts are linear + dots with gaps for missing points — never plotted at 0.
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
                durationSection
                densitySection
                rirSection
                noteSection
                agentNoteAnalysisSection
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

    // MARK: - Workout duration & density (per finished session, at startedAt)

    private var durationPoints: [SessionMetricPoint] {
        (try? WorkoutRepository(context: modelContext).sessionDurationSeries(range: interval)) ?? []
    }
    private var densityPoints: [SessionMetricPoint] {
        (try? WorkoutRepository(context: modelContext).sessionDensitySeries(range: interval)) ?? []
    }

    @ViewBuilder
    private var durationSection: some View {
        // Duration is minutes — NEVER unit-converted. Y-axis label "min".
        sessionChartSection(
            title: "Workout duration",
            emptyText: "No workout data yet.",
            points: durationPoints,
            display: { $0 },
            yLabel: "min"
        )
    }

    @ViewBuilder
    private var densitySection: some View {
        // Density is weight/min — convert ONLY the weight part (kg/min → display/min).
        sessionChartSection(
            title: "Workout density",
            emptyText: "Not enough workout data yet.",
            points: densityPoints,
            display: { UnitConversion.toDisplay($0, unit: displayUnit) },
            yLabel: "\(displayUnit)/min"
        )
    }

    // MARK: - RIR trend (session-average; a COUNT, not a weight — never converted)

    private var rirPoints: [SessionMetricPoint] {
        (try? WorkoutRepository(context: modelContext).sessionAverageRIRSeries(range: interval)) ?? []
    }

    @ViewBuilder
    private var rirSection: some View {
        // RIR is reps-in-reserve (a count) — no unit conversion. LOWER = closer to
        // failure (inverted vs. the other charts): plot RIR as-is with an honest
        // caption, never invert/transform the axis.
        sessionChartSection(
            title: "RIR trend",
            emptyText: "No RIR data yet. Log RIR on your sets.",
            points: rirPoints,
            display: { $0 },
            yLabel: "RIR",
            caption: "Lower = closer to failure"
        )
    }

    /// One per-session line chart (linear, dots, gaps where no point exists — never 0).
    @ViewBuilder
    private func sessionChartSection(
        title: String, emptyText: String, points: [SessionMetricPoint],
        display: @escaping (Double) -> Double, yLabel: String, caption: String? = nil
    ) -> some View {
        Section {
            if points.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(emptyText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .listRowSeparator(.hidden)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Chart(points) { p in
                        LineMark(x: .value("Date", p.date), y: .value(title, display(p.value)))
                            .foregroundStyle(Color.accentColor)
                            .interpolationMethod(.linear)
                        PointMark(x: .value("Date", p.date), y: .value(title, display(p.value)))
                            .foregroundStyle(Color.accentColor)
                            .symbolSize(50)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxisLabel(yLabel)
                    .frame(height: 240)
                    if let caption {
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowSeparator(.hidden)
            }
        } header: {
            Text("\(title) · \(range.eyebrow)")
        }
    }

    // MARK: - Note ↔ performance (simple pairing — no sentiment; see Phase 5)

    /// Finished, noted sessions in range, most-recent-first, paired with volume.
    private var notedSessions: [NotedSession] {
        (try? WorkoutRepository(context: modelContext).notedSessionsWithVolume(range: interval)) ?? []
    }

    @ViewBuilder
    private var noteSection: some View {
        Section {
            if notedSessions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "note.text")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No session notes yet. Add a note when you finish a workout.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 120)
                .listRowSeparator(.hidden)
            } else {
                ForEach(notedSessions) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(SessionFormatting.dateLabel(s.date))
                                .fontWeight(.medium)
                            Spacer()
                            Text(Self.noteVolumeText(s, unit: displayUnit))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // Full note wrapped (no truncation) — the entire note is always
                        // visible, so nothing is hidden. This is a plain pairing: no
                        // sentiment/theme judgment (that's the Phase 5 LLM version).
                        Text(s.note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let note = SetFormatting.excludedVolumeNote(s.excludedNonKgSetCount) {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text("Session notes · \(range.eyebrow)")
        }
    }

    // MARK: - AI note analysis (Phase 5 agent layer) — ON-DEMAND, directly below metric #5

    /// The agent-layer note-analysis card. Sits at the very bottom, BELOW the simple note↔performance
    /// pairing (metric #5), which is unchanged (LOCKED #3): the LLM analysis is added ALONGSIDE it, not
    /// in place of it. On-demand only — it never runs on appearance.
    @ViewBuilder
    private var agentNoteAnalysisSection: some View {
        Section {
            NoteAnalysisCard(context: modelContext)
                .listRowSeparator(.hidden)
        } header: {
            Text("AI note analysis")
        } footer: {
            Text("On-demand. Sends workout data to the OpenAI API only when you run it.")
        }
    }

    /// Volume for a noted-session row: "—" only when the whole session's volume is 0
    /// under the reps-only fallback (consistent with History/Home); else the weight.
    private static func noteVolumeText(_ s: NotedSession, unit: String) -> String {
        if s.usedRepsOnlyFallback && s.volumeKg == 0 { return "—" }
        return UnitConversion.formatWeight(s.volumeKg, unit: unit)
    }

    // MARK: - Delete (log-at-now + delete only; no edit/backdate this version)

    private func deleteEntries(at offsets: IndexSet) {
        let targets = offsets.map { entriesInRange[$0] }
        for entry in targets { modelContext.delete(entry) }
        do {
            try modelContext.save()
        } catch {
            print("[FitLog] ⚠️ Weigh-in delete failed: \(error)")
            ErrorReporter.shared.report("Couldn't delete — please try again")
        }
    }

    // MARK: - Formatting

    private static func rowDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short   // time distinguishes two same-day weigh-ins
        return f.string(from: date)
    }
}
