import SwiftUI
import SwiftData
import Charts

struct ProgressChartView: View {
    @State private var selectedExerciseID: String = "bench_press"
    @State private var selectedAttributes: [String: String] = [:]
    @State private var chartData: [(dayKey: String, sets: [WorkoutSet])] = []

    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Exercise picker
                    Picker("Exercise", selection: $selectedExerciseID) {
                        ForEach(ExerciseCatalog.all.sorted { $0.sortOrder < $1.sortOrder }) { ex in
                            Text(ex.name).tag(ex.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .onChange(of: selectedExerciseID) { resetAttributes() }

                    // Variation pickers (only for multi-option attributes)
                    if let exercise = currentExercise {
                        ForEach(exercise.attributes.sorted { $0.key < $1.key }, id: \.key) { key, def in
                            if def.options.count > 1 {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(def.label)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Picker(def.label, selection: attributeBinding(for: key, default: def.defaultValue)) {
                                        ForEach(def.options, id: \.self) { Text($0).tag($0) }
                                    }
                                    .pickerStyle(.segmented)
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    // Chart or empty state
                    if chartData.isEmpty {
                        emptyState
                    } else {
                        chartSection
                    }
                }
                .padding(.top)
            }
            .navigationTitle("Progress")
            .task(id: currentVariationKey) {
                await loadChartData()
            }
            .onAppear { resetAttributes() }
        }
    }

    // MARK: - Sub-views

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(currentExercise?.name ?? "")
                .font(.headline)
                .padding(.horizontal)

            Chart {
                // Individual set dots
                ForEach(chartData, id: \.dayKey) { group in
                    ForEach(group.sets) { set in
                        if let load = set.externalLoadKg {
                            let displayLoad = UnitConversion.toDisplay(load, unit: displayUnit)
                            PointMark(
                                x: .value("Date", group.dayKey),
                                y: .value("Weight", displayLoad)
                            )
                            .foregroundStyle(set.setKind == "working" ? Color.blue.opacity(0.7) : Color.orange.opacity(0.7))
                            .symbolSize(60)
                        }
                    }
                }
                // Trend line: max weight per session
                ForEach(maxPerSession, id: \.dayKey) { point in
                    LineMark(
                        x: .value("Date", point.dayKey),
                        y: .value("Top Weight", point.maxLoad)
                    )
                    .foregroundStyle(Color.blue)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("Date", point.dayKey),
                        y: .value("Top Weight", point.maxLoad)
                    )
                    .foregroundStyle(Color.blue)
                    .symbolSize(100)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(displayUnit)
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .font(.caption2)
                }
            }
            .frame(height: 260)
            .padding(.horizontal)

            // Top sets per session
            VStack(alignment: .leading, spacing: 8) {
                Text("Session History")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .padding(.horizontal)

                ForEach(chartData.reversed(), id: \.dayKey) { group in
                    sessionHistoryRow(dayKey: group.dayKey, sets: group.sets)
                }
            }
            .padding(.bottom)
        }
    }

    private func sessionHistoryRow(dayKey: String, sets: [WorkoutSet]) -> some View {
        HStack(alignment: .top) {
            Text(formattedDayKey(dayKey))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)

            Text(compactSets(sets))
                .font(.subheadline)

            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 3)
    }

    private func formattedDayKey(_ dayKey: String) -> String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: dayKey) else { return dayKey }
        let display = DateFormatter()
        display.dateStyle = .medium
        display.timeStyle = .none
        return display.string(from: date)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No Data Yet")
                .font(.title3)
                .fontWeight(.semibold)
            Text("Log some sets to see your progress here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 60)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Computed

    private struct MaxPoint { let dayKey: String; let maxLoad: Double }

    private var maxPerSession: [MaxPoint] {
        chartData.compactMap { group in
            guard let maxKg = group.sets.compactMap({ $0.externalLoadKg }).max() else { return nil }
            return MaxPoint(dayKey: group.dayKey, maxLoad: UnitConversion.toDisplay(maxKg, unit: displayUnit))
        }
    }

    private var currentExercise: ExerciseDefinition? {
        ExerciseCatalog.exercise(id: selectedExerciseID)
    }

    private var currentVariationKey: String {
        VariationKeyGenerator.key(exerciseID: selectedExerciseID, attributes: selectedAttributes)
    }

    private func attributeBinding(for key: String, default defaultValue: String) -> Binding<String> {
        Binding(
            get: { selectedAttributes[key] ?? defaultValue },
            set: { selectedAttributes[key] = $0 }
        )
    }

    private func compactSets(_ sets: [WorkoutSet]) -> String {
        sets.compactMap { set -> String? in
            guard let load = set.externalLoadKg else { return nil }
            let display = UnitConversion.toDisplay(load, unit: displayUnit)
            let weight = display == display.rounded() ? "\(Int(display))" : "\(display)"
            return "\(weight)×\(set.reps)"
        }
        .joined(separator: ", ")
    }

    // MARK: - Actions

    private func resetAttributes() {
        guard let exercise = currentExercise else { return }
        selectedAttributes = exercise.attributes.mapValues { $0.defaultValue }
    }

    private func loadChartData() async {
        let repo = WorkoutRepository(context: modelContext)
        chartData = (try? repo.progressSets(variationKey: currentVariationKey)) ?? []
    }
}
