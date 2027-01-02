import SwiftUI
import SwiftData
import Charts

// MARK: - Range control (scopes the whole screen)

enum ProgressRange: String, CaseIterable, Identifiable {
    case oneMonth = "1M"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"
    case all = "All"

    var id: String { rawValue }
    var label: String { rawValue }

    var eyebrow: String {
        switch self {
        case .oneMonth: return "LAST MONTH"
        case .threeMonths: return "LAST 3 MONTHS"
        case .sixMonths: return "LAST 6 MONTHS"
        case .oneYear: return "LAST YEAR"
        case .all: return "ALL TIME"
        }
    }

    /// Window ending now; nil for `.all` (no lower bound).
    func interval(now: Date = Date()) -> DateInterval? {
        let cal = Calendar.current
        let start: Date?
        switch self {
        case .oneMonth: start = cal.date(byAdding: .month, value: -1, to: now)
        case .threeMonths: start = cal.date(byAdding: .month, value: -3, to: now)
        case .sixMonths: start = cal.date(byAdding: .month, value: -6, to: now)
        case .oneYear: start = cal.date(byAdding: .year, value: -1, to: now)
        case .all: return nil
        }
        guard let start else { return nil }
        return DateInterval(start: start, end: now)
    }
}

// MARK: - Shared Progress helpers (generic — read exercise.dimensions, not the bridge)

enum ProgressUI {
    /// Is this a bodyweight-base (BW±) lift for DISPLAY purposes? Keys off `loadKind` (how load is
    /// EXPRESSED), NOT `loadType` (equipment) — Build 3e audit. The name states its basis so it is
    /// not confused for an equipment check. stack/band are excluded upstream (the `lifts` picker),
    /// so this only ever sees external/externalAdded, where loadKind mirrors the old loadType check.
    static func isBodyweightLoadKind(_ ex: ExerciseDefinition) -> Bool { ex.loadKind == "externalAdded" }

    /// Metric toggle options per lift. Bodyweight lifts never expose Est. 1RM.
    static func metricOptions(for ex: ExerciseDefinition) -> [ProgressMetric] {
        isBodyweightLoadKind(ex) ? [.addedLoad, .volume] : [.e1RM, .volume]
    }

    static func metricLabel(_ metric: ProgressMetric) -> String {
        switch metric {
        case .e1RM: return "Est. 1RM"
        case .volume: return "Volume"
        case .addedLoad: return "Added load"
        case .topReps: return "Reps"
        case .topSet: return "Top set"
        }
    }

    /// Default variationKey from the catalog's declared dimensions (generic).
    static func defaultVariationKey(_ ex: ExerciseDefinition) -> String {
        VariationKeyGenerator.key(exerciseID: ex.id, attributes: defaultAttributes(ex))
    }

    static func defaultAttributes(_ ex: ExerciseDefinition) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ex.dimensions.map { ($0.key, $0.defaultValue) })
    }

    /// THE overview row's variation (docs/features/progress.md PR1): among `ex`'s WORKING sets of FINISHED sessions
    /// logged inside `range` (nil = all time), the variationKey with the most sets. A tie goes to the catalog default
    /// when it is among the tied, otherwise to the tied key logged most recently. No such set → the catalog default,
    /// so the row still reads "No data in range". Worked out at read time (CLAUDE.md #5) — nothing is stored. An
    /// active session's sets and warm-ups never count. `range` is matched on each set's `loggedAt` (the charts take
    /// whole workouts by their day).
    static func chosenVariationKey(for ex: ExerciseDefinition, sets: [WorkoutSet],
                                   finishedSessionIDs: Set<UUID>, range: DateInterval?) -> String {
        let fallback = defaultVariationKey(ex)
        var counts: [String: Int] = [:]
        var latest: [String: Date] = [:]
        for set in sets where set.exerciseID == ex.id && set.setKind == "working"
            && finishedSessionIDs.contains(set.sessionID) && (range?.contains(set.loggedAt) ?? true) {
            counts[set.variationKey, default: 0] += 1
            latest[set.variationKey] = max(latest[set.variationKey] ?? .distantPast, set.loggedAt)
        }
        guard let most = counts.values.max() else { return fallback }
        let tied = counts.filter { $0.value == most }.map(\.key)
        if tied.contains(fallback) { return fallback }
        // The most recent of the tied; equal times fall to key order, so the answer never depends on hashing.
        return tied.max { a, b in
            let (da, db) = (latest[a] ?? .distantPast, latest[b] ?? .distantPast)
            return da == db ? a > b : da < db
        } ?? fallback
    }

    /// The attributes of a chosen `variationKey` — the row's subtitle and the detail's initial pickers — read from the
    /// key (`VariationFormatting.attributes`), with the catalog default filling any dimension the key lacks.
    static func chosenAttributes(for ex: ExerciseDefinition, variationKey: String) -> [String: String] {
        defaultAttributes(ex).merging(VariationFormatting.attributes(exerciseID: ex.id, variationKey: variationKey)) {
            _, chosen in chosen
        }
    }

    /// "Flat · Barbell" — ordered by catalog dimensions, middle-dot to match the logger.
    static func variationSubtitle(exercise: ExerciseDefinition, attributes: [String: String]) -> String {
        exercise.dimensions
            .map { attributes[$0.key] ?? $0.defaultValue }
            .joined(separator: " · ")
    }

    /// The deep view's big readout for `metric`'s current value. Added load (pull-up / dip) is a signed
    /// bodyweight load, so it reads in the LOCKED notation through `SetFormatting` — "BW" at 0, "+30 lbs",
    /// "−20 lbs" with the real minus (U+2212); every other metric is a weight ("120 lbs"). nil → "—".
    static func readoutText(_ value: Double?, metric: ProgressMetric, unit: String) -> String {
        guard let value else { return "—" }
        if metric == .addedLoad {
            let label = SetFormatting.loadLabel(kg: value, isBodyweight: true, displayUnit: unit)
            return SetFormatting.unitized(label, displayUnit: unit)
        }
        return UnitConversion.formatWeight(value, unit: unit)
    }

    /// The summary strip's Volume cell, from `WorkoutRepository.totalVolume(range:)`'s result: "—" when the read
    /// failed (nil), or when the volume is 0 and some working set of the range brought no kilograms (a stack/band set,
    /// `excludedNonKgSetCount > 0`, or an unweighable one, `usedRepsOnlyFallback`); otherwise the weight in
    /// `displayUnit` — so an empty range reads "0 lbs". The rule every session surface uses
    /// (`SetFormatting.sessionVolumeText`).
    static func volumeCellText(_ vol: (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int)?,
                               displayUnit: String) -> String {
        SetFormatting.sessionVolumeText(vol, displayUnit: displayUnit)
    }

    /// The current value of a series as `WorkoutRepository.progressSeries` returns it (in day order): its last point's
    /// value; nil for an empty series.
    static func currentValue(of series: [(dayKey: String, value: Double)]) -> Double? {
        series.last?.value
    }

    /// The change over a series as `WorkoutRepository.progressSeries` returns it (in day order): the last point's value
    /// minus the first's; nil under two points — no delta chip.
    static func delta(of series: [(dayKey: String, value: Double)]) -> Double? {
        guard series.count >= 2, let first = series.first, let last = series.last else { return nil }
        return last.value - first.value
    }

    /// Signed delta rendered for a chip: ("+19 lb", up) / ("−195 lb", down); nil when it
    /// rounds to zero at display precision (no "+0" chip).
    static func deltaText(_ kg: Double?, unit: String) -> (text: String, up: Bool)? {
        guard let kg else { return nil }
        let disp = UnitConversion.toDisplay(abs(kg), unit: unit)
        if disp == 0 { return nil }
        let sign = kg > 0 ? "+" : "−"
        return ("\(sign)\(UnitConversion.formatValue(disp)) \(unit)", kg > 0)
    }
}

// MARK: - Screen 1: Progress overview

struct ProgressChartView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @State private var range: ProgressRange = .threeMonths
    // What each row's variation is chosen from (PR1): the working sets and the finished sessions, read live.
    @Query(filter: #Predicate<WorkoutSet> { $0.setKind == "working" }) private var workingSets: [WorkoutSet]
    @Query(filter: #Predicate<WorkoutSession> { $0.status == "finished" }) private var finishedSessions: [WorkoutSession]

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }
    private var interval: DateInterval? { range.interval() }

    private var lifts: [ExerciseDefinition] {
        // Progress charts kg/reps progression; stack/band carry no kg and have no chartable series
        // (their PRs are position/reps only), so they are EXCLUDED here — a dedicated stack/band
        // progress view is future work. They remain fully visible in History (Build 3d).
        ExerciseCatalog.all
            .filter { $0.loadKind == "external" || $0.loadKind == "externalAdded" }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    rangeControl
                    summaryStrip
                    liftsList
                }
                .padding(.vertical)
            }
            .navigationTitle("Progress")
        }
    }

    // MARK: header + range

    private var header: some View {
        Text(range.eyebrow)
            .font(.caption).fontWeight(.semibold)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }

    private var rangeControl: some View {
        Picker("Range", selection: $range) {
            ForEach(ProgressRange.allCases) { r in Text(r.label).tag(r) }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }

    // MARK: summary strip (range-scoped)

    private var summaryStrip: some View {
        let vol = (try? repo.totalVolume(range: interval))
        let volText = ProgressUI.volumeCellText(vol, displayUnit: displayUnit)
        let workouts = (try? repo.finishedSessionCount(range: interval)) ?? 0
        let prs = (try? repo.newPRCount(range: interval)) ?? 0
        // The excluded-volume note (operator decision 2026-10-10: EVERY total that omits stack/band sets) — the
        // count comes from the SAME `totalVolume` pass as the figure, and the text and style match the session
        // screens (`SetFormatting.excludedVolumeNote`, `.caption2` / `.tertiary`).
        let note = SetFormatting.excludedVolumeNote(vol?.excludedNonKgSetCount ?? 0)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                summaryCell(value: volText, label: "Volume")
                summaryCell(value: "\(workouts)", label: workouts == 1 ? "Workout" : "Workouts")
                summaryCell(value: "\(prs)", label: prs == 1 ? "New PR" : "New PRs")
            }
            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .accessibilityIdentifier("progressExcludedVolumeNote")
            }
        }
        .padding(.horizontal)
    }

    private func summaryCell(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    // MARK: lifts list (fixed catalog order)

    private var liftsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Exercises")
                .font(.headline)
                .padding(.horizontal)

            let finishedIDs = Set(finishedSessions.map(\.id))
            ForEach(lifts) { lift in
                // ONE variation per row (PR1): the key, headline, sparkline, delta and subtitle all read it, and the
                // detail opens on it.
                let key = ProgressUI.chosenVariationKey(for: lift, sets: workingSets,
                                                        finishedSessionIDs: finishedIDs, range: interval)
                NavigationLink {
                    ProgressDeepView(exerciseID: lift.id, initialRange: range,
                                     initialAttributes: ProgressUI.chosenAttributes(for: lift, variationKey: key))
                } label: {
                    LiftOverviewRow(lift: lift, range: range, variationKey: key)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Overview row

private struct LiftOverviewRow: View {
    let lift: ExerciseDefinition
    let range: ProgressRange
    /// The row's ONE variation (`ProgressUI.chosenVariationKey`, PR1).
    let variationKey: String

    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }
    private var interval: DateInterval? { range.interval() }
    private var primaryMetric: ProgressMetric { ProgressUI.metricOptions(for: lift)[0] }
    private var subtitle: String {
        ProgressUI.variationSubtitle(exercise: lift,
                                     attributes: ProgressUI.chosenAttributes(for: lift, variationKey: variationKey))
    }

    /// Loaded: the current Est. 1RM of the row's `series`, formatted. Bodyweight: heaviest added-load set as "+45 × 6".
    private func makeHeadline(from series: [(dayKey: String, value: Double)]) -> (label: String, value: String)? {
        if ProgressUI.isBodyweightLoadKind(lift) {
            guard let set = try? repo.topAddedLoadSet(variationKey: variationKey, range: interval) else { return nil }
            return ("TOP ADDED", SetFormatting.notation(for: set, displayUnit: displayUnit))
        } else {
            guard let v = ProgressUI.currentValue(of: series) else { return nil }
            return ("EST. 1RM", UnitConversion.formatWeight(v, unit: displayUnit))
        }
    }

    var body: some View {
        // Read ONCE per draw, in kilograms: the headline, the sparkline and the delta chip all take it from here.
        let series = (try? repo.progressSeries(variationKey: variationKey, metric: primaryMetric, range: interval)) ?? []
        let headline = makeHeadline(from: series)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(lift.name).font(.headline)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                if let headline {
                    HStack(spacing: 4) {
                        Text(headline.label).font(.caption2).foregroundStyle(.tertiary)
                        Text(headline.value).font(.subheadline).fontWeight(.semibold)
                    }
                } else {
                    Text("No data in range").font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Sparkline(values: series.map { UnitConversion.toDisplay($0.value, unit: displayUnit) })
                if let d = ProgressUI.deltaText(ProgressUI.delta(of: series), unit: displayUnit) {
                    DeltaChip(text: d.text, up: d.up)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        .padding(.horizontal)
        .contentShape(Rectangle())
    }
}

// MARK: - Sparkline + delta chip

private struct Sparkline: View {
    let values: [Double]
    var body: some View {
        Group {
            if values.count >= 2 {
                Chart(Array(values.enumerated()), id: \.offset) { index, value in
                    LineMark(x: .value("i", index), y: .value("v", value))
                        .interpolationMethod(.linear)
                        .foregroundStyle(Color.accentColor)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
            } else {
                Color.clear
            }
        }
        .frame(width: 84, height: 34)
    }
}

private struct DeltaChip: View {
    let text: String
    let up: Bool
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                .font(.caption2)
            Text(text).font(.caption2).fontWeight(.semibold)
        }
        .foregroundStyle(up ? Color.green : Color.red)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((up ? Color.green : Color.red).opacity(0.15))
        .clipShape(Capsule())
    }
}

// MARK: - Screen 2: Deep view

struct ProgressDeepView: View {
    let exerciseID: String

    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    @State private var selectedAttributes: [String: String]
    @State private var metric: ProgressMetric = .e1RM
    @State private var range: ProgressRange

    /// Opens on the overview row's variation (`initialAttributes`, PR1). A picker change here stays here — it never
    /// flows back to the row.
    init(exerciseID: String, initialRange: ProgressRange, initialAttributes: [String: String]) {
        self.exerciseID = exerciseID
        _range = State(initialValue: initialRange)
        _selectedAttributes = State(initialValue: initialAttributes)
    }

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }
    private var interval: DateInterval? { range.interval() }
    private var exercise: ExerciseDefinition? { ExerciseCatalog.exercise(id: exerciseID) }
    private var isBodyweightLoadKind: Bool { exercise.map { ProgressUI.isBodyweightLoadKind($0) } ?? false }

    private var variationKey: String {
        VariationKeyGenerator.key(exerciseID: exerciseID, attributes: selectedAttributes)
    }

    var body: some View {
        // Read ONCE per draw, in kilograms: the readout, its delta chip and the chart all take it from here.
        let series = (try? repo.progressSeries(variationKey: variationKey, metric: metric, range: interval)) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                variationControl
                readout(of: series)
                rangeControl
                chartSection(of: series)
                prSection
                historySection
            }
            .padding(.vertical)
        }
        .navigationTitle(exercise?.name ?? "Progress")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selectedAttributes.isEmpty, let exercise {
                selectedAttributes = ProgressUI.defaultAttributes(exercise)
            }
            // Ensure metric is valid for this lift (never e1RM for bodyweight).
            if let exercise, !ProgressUI.metricOptions(for: exercise).contains(metric) {
                metric = ProgressUI.metricOptions(for: exercise)[0]
            }
        }
    }

    // MARK: variation control (generic, from dimensions)

    @ViewBuilder
    private var variationControl: some View {
        if let exercise {
            VStack(alignment: .leading, spacing: 10) {
                if !exercise.dimensions.isEmpty {
                    Text(ProgressUI.variationSubtitle(exercise: exercise, attributes: selectedAttributes))
                        .font(.subheadline).fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                }
                ForEach(exercise.dimensions) { dim in
                    if dim.options.count > 1 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(dim.label).font(.caption).foregroundStyle(.secondary)
                            Picker(dim.label, selection: attributeBinding(dim.key, default: dim.defaultValue)) {
                                ForEach(dim.options, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func attributeBinding(_ key: String, default def: String) -> Binding<String> {
        Binding(
            get: { selectedAttributes[key] ?? def },
            set: { selectedAttributes[key] = $0 }
        )
    }

    // MARK: big readout + delta

    private func readout(of series: [(dayKey: String, value: Double)]) -> some View {
        let current = ProgressUI.currentValue(of: series)
        let delta = ProgressUI.delta(of: series)
        return VStack(alignment: .leading, spacing: 6) {
            Text(ProgressUI.metricLabel(metric).uppercased())
                .font(.caption).fontWeight(.semibold).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(ProgressUI.readoutText(current, metric: metric, unit: displayUnit))
                    .font(.largeTitle).fontWeight(.bold)
                    .accessibilityIdentifier("progressReadout")
                if let d = ProgressUI.deltaText(delta, unit: displayUnit) {
                    DeltaChip(text: d.text, up: d.up)
                }
            }
        }
        .padding(.horizontal)
    }

    private var rangeControl: some View {
        Picker("Range", selection: $range) {
            ForEach(ProgressRange.allCases) { r in Text(r.label).tag(r) }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }

    // MARK: chart (from progressSeries)

    private struct PlotPoint: Identifiable { let id = UUID(); let date: Date; let value: Double }

    private func plotPoints(of series: [(dayKey: String, value: Double)]) -> [PlotPoint] {
        series.compactMap { point in
            guard let date = Self.parseDayKey(point.dayKey) else { return nil }
            return PlotPoint(date: date, value: UnitConversion.toDisplay(point.value, unit: displayUnit))
        }
    }

    @ViewBuilder
    private func chartSection(of series: [(dayKey: String, value: Double)]) -> some View {
        let points = plotPoints(of: series)
        VStack(alignment: .leading, spacing: 8) {
            // Metric toggle (2 options; never Est. 1RM for bodyweight)
            if let exercise {
                Picker("Metric", selection: $metric) {
                    ForEach(ProgressUI.metricOptions(for: exercise), id: \.self) { m in
                        Text(ProgressUI.metricLabel(m)).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }

            if points.count >= 2 {
                Chart(points) { p in
                    LineMark(x: .value("Date", p.date), y: .value(ProgressUI.metricLabel(metric), p.value))
                        .foregroundStyle(Color.accentColor)
                        .interpolationMethod(.linear)
                    PointMark(x: .value("Date", p.date), y: .value(ProgressUI.metricLabel(metric), p.value))
                        .foregroundStyle(Color.accentColor)
                        .symbolSize(60)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel(displayUnit)
                .frame(height: 240)
                .padding(.horizontal)
            } else {
                Text("Not enough data in this range to chart.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .padding(.horizontal)
            }
        }
    }

    // MARK: personal records (live, all-time)

    @ViewBuilder
    private var prSection: some View {
        let prs = (try? repo.personalRecords(variationKey: variationKey)) ?? PRSummary(bestE1RM: nil, heaviest: nil, bestVolume: nil, mostReps: nil)
        VStack(alignment: .leading, spacing: 10) {
            Text("Personal Records")
                .font(.headline)
                .padding(.horizontal)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(tiles(from: prs), id: \.label) { tile in
                    PRTile(label: tile.label, value: tile.value, date: tile.date)
                }
            }
            .padding(.horizontal)
        }
    }

    private struct TileData { let label: String; let value: String; let date: String? }

    private func tiles(from prs: PRSummary) -> [TileData] {
        func dateStr(_ r: PRRecord?) -> String? { r.map { formatDayKey($0.dayKey) } }
        if isBodyweightLoadKind {
            // e1RM N/A → replaced by the added-load PR (heaviest signed load, shown as notation).
            return [
                TileData(label: "Best Added Load",
                         value: prs.heaviest.map { SetFormatting.notation(for: $0.set, displayUnit: displayUnit) } ?? "—",
                         date: dateStr(prs.heaviest)),
                TileData(label: "Best Volume",
                         value: prs.bestVolume.map { UnitConversion.formatWeight($0.value, unit: displayUnit) } ?? "—",
                         date: dateStr(prs.bestVolume)),
                TileData(label: "Most Reps",
                         value: prs.mostReps.map { "\(Int($0.value))" } ?? "—",
                         date: dateStr(prs.mostReps))
            ]
        } else {
            return [
                TileData(label: "Best Est. 1RM",
                         value: prs.bestE1RM.map { UnitConversion.formatWeight($0.value, unit: displayUnit) } ?? "—",
                         date: dateStr(prs.bestE1RM)),
                TileData(label: "Heaviest",
                         value: prs.heaviest.map { SetFormatting.notation(for: $0.set, displayUnit: displayUnit) } ?? "—",
                         date: dateStr(prs.heaviest)),
                TileData(label: "Best Volume",
                         value: prs.bestVolume.map { UnitConversion.formatWeight($0.value, unit: displayUnit) } ?? "—",
                         date: dateStr(prs.bestVolume)),
                TileData(label: "Most Reps",
                         value: prs.mostReps.map { "\(Int($0.value))" } ?? "—",
                         date: dateStr(prs.mostReps))
            ]
        }
    }

    // MARK: per-session history (selected variation, range-scoped)

    @ViewBuilder
    private var historySection: some View {
        let groups = historyGroups
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("History")
                    .font(.headline)
                    .padding(.horizontal)
                ForEach(groups, id: \.dayKey) { group in
                    HStack(alignment: .top, spacing: 10) {
                        Text(formatDayKey(group.dayKey))
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(width: 92, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(SetFormatting.recap(group.sets, displayUnit: displayUnit))
                                .font(.subheadline)
                            Text(group.metricLine).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private struct HistoryGroup { let dayKey: String; let sets: [WorkoutSet]; let metricLine: String }

    private var historyGroups: [HistoryGroup] {
        let raw = (try? repo.progressSets(variationKey: variationKey)) ?? []
        // Whole workouts by their day — the period rule the chart above reads (`finishedSessions(range:)`).
        let inPeriod = Set(((try? repo.finishedSessions(range: interval)) ?? []).map(\.id))
        return raw.reversed().compactMap { group -> HistoryGroup? in
            let inRange = group.sets.filter { inPeriod.contains($0.sessionID) }
            guard !inRange.isEmpty else { return nil }
            let line: String
            if isBodyweightLoadKind {
                if let top = inRange.max(by: { ($0.externalLoadKg ?? 0) < ($1.externalLoadKg ?? 0) }) {
                    line = "top \(SetFormatting.notation(for: top, displayUnit: displayUnit))"
                } else { line = "" }
            } else if let bestE = inRange.compactMap({ repo.e1RM(for: $0) }).max() {
                line = "e1RM \(UnitConversion.formatWeight(bestE, unit: displayUnit))"
            } else {
                line = ""
            }
            return HistoryGroup(dayKey: group.dayKey, sets: inRange, metricLine: line)
        }
    }

    // MARK: date helpers

    private func formatDayKey(_ dayKey: String) -> String {
        guard let date = Self.parseDayKey(dayKey) else { return dayKey }
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none
        return f.string(from: date)
    }

    static func parseDayKey(_ dayKey: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: dayKey)
    }
}

// MARK: - PR tile

private struct PRTile: View {
    let label: String
    let value: String
    let date: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption2).fontWeight(.semibold).foregroundStyle(.tertiary)
            Text(value).font(.title3).fontWeight(.bold)
            Text(date ?? " ").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }
}
