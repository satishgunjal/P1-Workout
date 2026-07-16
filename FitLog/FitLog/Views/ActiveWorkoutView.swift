import SwiftUI
import SwiftData

struct ActiveWorkoutView: View {
    let session: WorkoutSession

    @Query private var allSessionSets: [WorkoutSet]

    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @AppStorage(UserDefaultsKeys.lastSelectedExerciseID) private var lastExerciseID: String = "bench_press"
    @AppStorage(UserDefaultsKeys.barWeightKg) private var barWeightKg: Double = UserDefaultsKeys.defaultBarWeightKg

    @State private var selectedExerciseID: String = "bench_press"
    @State private var selectedAttributes: [String: String] = [:]
    @State private var inputWeightDisplay: Double = 0.0
    @State private var weightText: String = "0"
    @State private var inputReps: Int = 5
    @State private var inputSetKind: String = "working"
    @State private var inputRIR: Int? = nil           // edit-only; nil = "not recorded" (≠ 0)
    @State private var contextSets: [WorkoutSet] = []
    @State private var contextDate: Date? = nil       // date of the last-time session (variation recap)
    @State private var contextNote: String? = nil     // its per-exercise text note, if any
    @State private var editingSet: WorkoutSet? = nil

    @State private var targetLoadKg: Double? = nil
    @State private var targetReps: Int? = nil

    // Rest timer — persisted on the session so Close/Resume preserves it.
    // currentRestSet is derived: last working set in this session while restEndsAt != nil.

    private var currentRestSet: WorkoutSet? {
        guard session.restEndsAt != nil else { return nil }
        return allSessionSets.filter { $0.setKind == "working" }.last
    }

    // Per-variation note dictionaries (keyed by variationKey)
    @State private var noteTexts: [String: String] = [:]
    @State private var noteEntities: [String: ExerciseNote] = [:]
    @FocusState private var focusedNoteKey: String?
    @State private var lastLoggedVariationKey: String? = nil

    @State private var showFinishSheet = false
    @State private var showExercisePicker = false
    @State private var showVariationSheet = false
    @State private var setToDelete: WorkoutSet? = nil
    @State private var showDeleteConfirm = false
    @State private var variationSheetContentHeight: CGFloat = 320

    @FocusState private var isWeightFocused: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    init(session: WorkoutSession) {
        self.session = session
        let sid = session.id
        _allSessionSets = Query(
            filter: #Predicate<WorkoutSet> { $0.sessionID == sid },
            sort: [SortDescriptor(\.orderIndex)]
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if session.restEndsAt != nil && editingSet == nil {
                    restCard
                        .padding([.horizontal, .top])
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 14) {
                            exercisePickerRow
                            if hasDimensions { variationChip }
                            targetLineView
                            inputCard
                            if !loggedVariationGroups.isEmpty { exerciseTotalsStrip }
                            ForEach(loggedVariationGroups, id: \.variationKey) { group in
                                LoggerVariationCard(
                                    variationKey: group.variationKey,
                                    sets: group.sets,
                                    bodyweightKg: session.bodyweightKg,
                                    displayUnit: displayUnit,
                                    editingSetID: editingSet?.id,
                                    noteText: noteBinding(for: group.variationKey),
                                    focusedNoteKey: $focusedNoteKey,
                                    onTapSet: beginEditing,
                                    onDeleteSet: { s in setToDelete = s; showDeleteConfirm = true }
                                )
                                .id(group.variationKey)
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: lastLoggedVariationKey) { _, vk in
                        guard let vk else { return }
                        withAnimation { proxy.scrollTo(vk, anchor: .top) }
                        lastLoggedVariationKey = nil
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { flushAllNotes(); dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(sessionElapsedString(at: context.date))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish") { flushAllNotes(); showFinishSheet = true }
                        .fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isWeightFocused = false
                        focusedNoteKey = nil
                    }
                }
            }
            .confirmationDialog("Select Exercise", isPresented: $showExercisePicker, titleVisibility: .visible) {
                ForEach(ExerciseCatalog.all.sorted { $0.sortOrder < $1.sortOrder }) { exercise in
                    Button(exercise.name) { selectExercise(exercise) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showVariationSheet) { variationSheet }
            .sheet(isPresented: $showFinishSheet) {
                FinishWorkoutSheet(session: session)
                    .onDisappear {
                        if session.status != "active" { dismiss() }
                    }
            }
            .confirmationDialog(
                "Delete this set?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let set = setToDelete { deleteSet(set) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .task(id: currentVariationKey) {
                await refreshDefaults()
            }
            .task(id: selectedExerciseID) {
                loadAllNotes()
            }
            .onChange(of: focusedNoteKey) { oldKey, _ in
                if let old = oldKey { saveNote(for: old) }
            }
            .onAppear {
                let id = lastExerciseID.isEmpty ? "bench_press" : lastExerciseID
                if let exercise = ExerciseCatalog.exercise(id: id) {
                    selectExercise(exercise, clearRest: false)
                } else if let first = ExerciseCatalog.all.min(by: { $0.sortOrder < $1.sortOrder }) {
                    selectExercise(first, clearRest: false)
                }
            }
        }
    }

    // MARK: - Exercise picker

    private var exercisePickerRow: some View {
        Button { showExercisePicker = true } label: {
            HStack {
                Text(currentExercise?.name ?? "Select Exercise")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Variation chip + sheet

    private var variationChip: some View {
        Button { showVariationSheet = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline)
                Text(variationSummary)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Text("Change")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private var variationSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(dimensions) { dim in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(dim.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(dim.label, selection: attributeBinding(for: dim.key, default: dim.defaultValue)) {
                            ForEach(dim.options, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Divider()

                variationRecap

                Button { showVariationSheet = false } label: {
                    Text("Done").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding()
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: SheetHeightKey.self, value: proxy.size.height)
                }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text("Change Variation")
                            .font(.headline)
                        Text(variationSheetSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onPreferenceChange(SheetHeightKey.self) { variationSheetContentHeight = $0 }
        // Fitted height: content + nav bar, so Done sits just below the recap.
        .presentationDetents([.height(variationSheetContentHeight + 56)])
        .presentationDragIndicator(.visible)
    }

    private var variationSheetSubtitle: String {
        let name = currentExercise?.name ?? "Exercise"
        let dims = dimensions.map { $0.label.lowercased() }.joined(separator: " and ")
        return dims.isEmpty ? name : "\(name) · pick \(dims)"
    }

    // Last-time recap for the currently selected variation (refreshed with currentVariationKey).
    private var variationRecap: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LAST TIME · \(variationComboUppercased)")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            if contextSets.isEmpty {
                Text("No history for this variation yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6]))
                            .foregroundStyle(.tertiary)
                    )
            } else {
                if let date = contextDate {
                    Text(recapDateLabel(date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(SetFormatting.recap(contextSets, displayUnit: displayUnit))
                    .font(.subheadline)
                    .fontWeight(.medium)
                if let note = contextNote, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .italic()
                }
            }
        }
    }

    private var variationComboUppercased: String {
        dimensions
            .map { (selectedAttributes[$0.key] ?? $0.defaultValue) }
            .joined(separator: " ")
            .uppercased()
    }

    // MARK: - Target line (slim, one line, no metrics)

    private var targetLineView: some View {
        HStack(spacing: 6) {
            Image(systemName: "target")
                .font(.caption)
                .foregroundStyle(.blue)
            Text(targetSummary)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.blue.opacity(0.08))
        .cornerRadius(10)
    }

    private var targetSummary: String {
        guard let reps = targetReps, let loadKg = targetLoadKg else {
            return "First time — set your baseline"
        }
        let setN = workingSetsThisVariation.count + 1
        let target = compactSet(loadKg: loadKg, reps: reps + 1)
        let last = compactSet(loadKg: loadKg, reps: reps)
        return "Set \(setN) target · \(target) · beat \(last) last set"
    }

    // MARK: - Exercise totals strip

    private var exerciseTotalsStrip: some View {
        let t = exerciseTotals
        let setLabel = t.setCount == 1 ? "1 set" : "\(t.setCount) sets"
        return Text("\(currentExercise?.name ?? "Exercise")  ·  \(setLabel)  ·  \(t.volumeLabel)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    // MARK: - Rest timer + RIR

    private var restCard: some View {
        // TimelineView drives the countdown independently of view re-renders —
        // the tick is scheduled by SwiftUI's rendering system, not a Combine publisher.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = session.restEndsAt.map { max(0, Int($0.timeIntervalSince(context.date))) } ?? 0
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "timer")
                    Text("Rest")
                        .fontWeight(.semibold)
                    Spacer()
                    Text(timeLabel(remaining))
                        .font(.title2.monospacedDigit())
                        .fontWeight(.bold)
                        .foregroundStyle(remaining == 0 ? .green : .primary)
                }

                HStack(spacing: 10) {
                    Button("−15s") { adjustRest(by: -15) }
                        .buttonStyle(.bordered)
                    Button("+15s") { adjustRest(by: 15) }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Skip") { endRest() }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                }

                if let set = currentRestSet {
                    HStack(spacing: 8) {
                        Text("RIR")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(0..<5) { value in
                            Button {
                                setRIR(value)
                            } label: {
                                Text(value == 4 ? "4+" : "\(value)")
                                    .font(.subheadline)
                                    .frame(width: 36, height: 32)
                                    .background(set.rir == value ? Color.blue : Color(.tertiarySystemBackground))
                                    .foregroundStyle(set.rir == value ? .white : .primary)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color.blue.opacity(0.08))
        .cornerRadius(12)
    }

    // MARK: - Input card

    private var inputCard: some View {
        VStack(spacing: 12) {
            Picker("Set Kind", selection: $inputSetKind) {
                Text("Working").tag("working")
                Text("Warmup").tag("warmup")
            }
            .pickerStyle(.segmented)

            // Load + Reps sit side by side as two equal-height half-width cards.
            HStack(spacing: 12) {
                loadCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                repsCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)

            if editingSet != nil { editRIRRow }

            logButtons
        }
    }

    // RIR correction in the edit flow. Mirrors the rest-box chips but adds nil handling:
    // nil shows nothing selected, and tapping the selected chip clears it back to nil.
    private var editRIRRow: some View {
        HStack(spacing: 8) {
            Text("RIR")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(0..<5) { value in
                Button {
                    inputRIR = (inputRIR == value) ? nil : value
                } label: {
                    Text(value == 4 ? "4+" : "\(value)")
                        .font(.subheadline)
                        .frame(width: 36, height: 32)
                        .background(inputRIR == value ? Color.blue : Color(.tertiarySystemBackground))
                        .foregroundStyle(inputRIR == value ? .white : .primary)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var logButtons: some View {
        if let editing = editingSet {
            HStack(spacing: 12) {
                Button("Cancel") { cancelEditing() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)

                Button(action: logSet) {
                    Text("Update Set #\(editing.orderIndex)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.orange)
            }

            Button(role: .destructive) {
                setToDelete = editing
                showDeleteConfirm = true
            } label: {
                Label("Delete Set #\(editing.orderIndex)", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(.red)
        } else {
            Button(action: logSet) {
                Text("Log Set")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    // Half-width load card driven by loadType / resolved equipment.
    private var loadCard: some View {
        VStack(spacing: 6) {
            Text(loadTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Button { adjustWeight(by: -weightStep) }
                    label: { Image(systemName: "minus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)

                if loadMode == .bodyweight {
                    Text(bodyweightInputLabel)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                } else {
                    TextField("0", text: $weightText)
                        .keyboardType(.decimalPad)
                        .focused($isWeightFocused)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .onSubmit { commitWeightText() }
                }

                Button { adjustWeight(by: weightStep) }
                    label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)
            }

            if let caption = loadCaption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: inputWeightDisplay) {
            if !isWeightFocused { weightText = UnitConversion.formatValue(inputWeightDisplay) }
        }
        .onChange(of: isWeightFocused) { _, focused in
            if !focused { commitWeightText() }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var repsCard: some View {
        VStack(spacing: 6) {
            Text("Reps")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Button { inputReps = max(1, inputReps - 1) }
                    label: { Image(systemName: "minus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)

                Text("\(inputReps)")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)

                Button { inputReps += 1 }
                    label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var loadTitle: String {
        switch loadMode {
        case .bodyweight: return "Load"
        case .dumbbell:   return "Per hand (\(displayUnit))"
        case .barbell:    return "Weight (\(displayUnit))"
        }
    }

    private var loadCaption: String? {
        switch loadMode {
        case .bodyweight: return "BW = bodyweight · + added · − assisted"
        case .dumbbell:   return "Per hand · both arms count toward volume"
        case .barbell:    return plateHintText
        }
    }

    // MARK: - Computed: catalog / variation

    private var currentExercise: ExerciseDefinition? {
        ExerciseCatalog.exercise(id: selectedExerciseID)
    }

    private var dimensions: [Dimension] {
        currentExercise?.dimensions ?? []
    }

    private var hasDimensions: Bool { !dimensions.isEmpty }

    private var currentVariationKey: String {
        VariationKeyGenerator.key(exerciseID: selectedExerciseID, attributes: selectedAttributes)
    }

    private var variationSummary: String {
        dimensions
            .map { selectedAttributes[$0.key] ?? $0.defaultValue }
            .joined(separator: " · ")
    }

    private var isBodyweight: Bool {
        currentExercise?.loadType == "bodyweight"
    }

    private enum LoadMode { case barbell, dumbbell, bodyweight }

    private var loadMode: LoadMode {
        guard let ex = currentExercise else { return .barbell }
        if ex.loadType == "bodyweight" { return .bodyweight }
        if ex.loadType == "dumbbell-capable" && selectedAttributes["equipment"] == "Dumbbell" { return .dumbbell }
        return .barbell
    }

    // MARK: - Computed: sets / metrics

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    private var loggedSetsForExercise: [WorkoutSet] {
        allSessionSets.filter { $0.exerciseID == selectedExerciseID }
    }

    // Card order: recency-first by max(orderIndex) over ALL set kinds (working + warmup).
    private var loggedVariationGroups: [(variationKey: String, sets: [WorkoutSet])] {
        var seen = Set<String>()
        let allKeys = loggedSetsForExercise.map { $0.variationKey }.filter { seen.insert($0).inserted }
        let groups = allKeys.map { key in
            (variationKey: key, sets: loggedSetsForExercise.filter { $0.variationKey == key })
        }
        return groups.sorted { a, b in
            let aMax = a.sets.map(\.orderIndex).max() ?? 0
            let bMax = b.sets.map(\.orderIndex).max() ?? 0
            return aMax > bMax
        }
    }

    private var nextOrderIndex: Int {
        (allSessionSets.map { $0.orderIndex }.max() ?? 0) + 1
    }

    private var weightStep: Double {
        displayUnit == "lbs" ? 0.5 : 0.25
    }

    // Exercise-level totals (all variations, working sets only) for the totals strip.
    private var exerciseTotals: (setCount: Int, volumeLabel: String) {
        let working = loggedSetsForExercise.filter { $0.setKind == "working" }
        var volumeKg = 0.0
        var fallback = false
        for set in working {
            if let moved = repo.movedLoadKg(for: set, bodyweightKg: session.bodyweightKg) {
                volumeKg += moved * Double(set.reps)
            } else {
                fallback = true
            }
        }
        let label: String
        if working.isEmpty {
            label = "—"
        } else if volumeKg == 0 && fallback {
            label = "—"
        } else {
            let v = UnitConversion.formatValue(UnitConversion.toDisplay(volumeKg, unit: displayUnit))
            label = "\(v) \(displayUnit)\(fallback ? "*" : "")"
        }
        return (working.count, label)
    }

    private var lastSetThisSession: String {
        guard let set = loggedSetsForExercise.last else { return "None yet" }
        return SetFormatting.notation(for: set, displayUnit: displayUnit)
    }

    private var previousWorkoutSummary: String {
        guard !contextSets.isEmpty else { return "First time" }
        return SetFormatting.recap(contextSets, displayUnit: displayUnit)
    }

    private var bodyweightInputLabel: String {
        if inputWeightDisplay == 0 { return "BW" }
        let magnitude = UnitConversion.formatValue(abs(inputWeightDisplay))
        return inputWeightDisplay > 0 ? "+\(magnitude) \(displayUnit)" : "−\(magnitude) \(displayUnit)"
    }

    // Plate count varies, so the design shows just the bar weight (not a per-side breakdown).
    private var plateHintText: String? {
        guard loadMode == .barbell else { return nil }
        let bar = UnitConversion.formatValue(UnitConversion.toDisplay(barWeightKg, unit: displayUnit))
        return "\(bar) \(displayUnit) bar"
    }

    /// Compact "load × reps" with no trailing unit (e.g. "185 × 8", "BW × 8") for the target line.
    private func compactSet(loadKg: Double, reps: Int) -> String {
        let load = SetFormatting.loadLabel(kg: loadKg, isBodyweight: isBodyweight, displayUnit: displayUnit)
        return "\(load) × \(reps)"
    }

    private var workingSetsThisVariation: [WorkoutSet] {
        loggedSetsForExercise.filter { $0.variationKey == currentVariationKey && $0.setKind == "working" }
    }

    // MARK: - Formatting helpers

    private func timeLabel(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func sessionElapsedString(at date: Date) -> String {
        let total = Int(max(0, date.timeIntervalSince(session.startedAt)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    private func recapDateLabel(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let relative = formatter.localizedString(for: date, relativeTo: Date()).capitalized
        let absolute = date.formatted(.dateTime.month(.abbreviated).day())
        return "\(relative) · \(absolute)"
    }

    private func adjustWeight(by delta: Double) {
        let newValue = inputWeightDisplay + delta
        inputWeightDisplay = (loadMode == .bodyweight) ? newValue : max(0, newValue)
        weightText = UnitConversion.formatValue(inputWeightDisplay)
    }

    private func commitWeightText() {
        let cleaned = weightText.replacingOccurrences(of: ",", with: ".")
        if let val = Double(cleaned), val >= 0 {
            inputWeightDisplay = val
        }
        weightText = UnitConversion.formatValue(inputWeightDisplay)
    }

    // MARK: - Actions

    // clearRest: false on initial onAppear load so persisted restEndsAt survives Close/Resume.
    // true (default) for user-initiated exercise switches, which should dismiss an active rest.
    private func selectExercise(_ exercise: ExerciseDefinition, clearRest: Bool = true) {
        flushAllNotes()
        focusedNoteKey = nil
        selectedExerciseID = exercise.id
        lastExerciseID = exercise.id
        selectedAttributes = Dictionary(uniqueKeysWithValues: exercise.dimensions.map { ($0.key, $0.defaultValue) })
        if clearRest { endRest() }
        cancelEditing()
        inputWeightDisplay = 0
        weightText = "0"
        inputReps = 5
    }

    private func attributeBinding(for key: String, default defaultValue: String) -> Binding<String> {
        Binding(
            get: { selectedAttributes[key] ?? defaultValue },
            set: { selectedAttributes[key] = $0 }
        )
    }

    private func refreshDefaults() async {
        let vk = currentVariationKey
        let dayKey = session.dayKey

        contextSets = (try? repo.previousWorkoutSets(variationKey: vk, beforeDayKey: dayKey)) ?? []
        loadContextRecap()

        guard editingSet == nil else { return }

        if let def = try? repo.smartDefault(variationKey: vk, currentSessionID: session.id) {
            inputWeightDisplay = UnitConversion.toDisplay(def.externalLoadKg, unit: displayUnit)
            inputReps = def.reps
            weightText = UnitConversion.formatValue(inputWeightDisplay)
            targetLoadKg = def.externalLoadKg
            targetReps = def.reps
        } else {
            // No history for this variation — reset to a fresh state so a variation/equipment
            // switch never carries the prior variation's weight into a nonsensical field
            // (e.g. 135 barbell → 135 per-hand dumbbell). Same as landing on it fresh.
            inputWeightDisplay = 0
            weightText = "0"
            inputReps = 5
            targetLoadKg = nil
            targetReps = nil
        }
    }

    private func logSet() {
        commitWeightText()
        let kg = UnitConversion.fromDisplay(inputWeightDisplay, unit: displayUnit)

        if let existing = editingSet {
            existing.externalLoadKg = kg
            existing.reps = inputReps
            existing.setKind = inputSetKind
            existing.rir = inputRIR
            existing.loggedAt = Date()
            session.lastInteractionAt = Date()
            try? modelContext.save()
            NotificationService.scheduleStaleWorkoutAlert()
            cancelEditing()
        } else {
            let set = WorkoutSet(
                sessionID: session.id,
                exerciseID: selectedExerciseID,
                variationKey: currentVariationKey,
                attributes: selectedAttributes,
                externalLoadKg: kg,
                reps: inputReps,
                orderIndex: nextOrderIndex,
                setKind: inputSetKind
            )
            modelContext.insert(set)
            session.lastInteractionAt = Date()
            try? modelContext.save()
            NotificationService.scheduleStaleWorkoutAlert()
            lastLoggedVariationKey = currentVariationKey
            startRest(for: set)
        }
    }

    private func beginEditing(_ set: WorkoutSet) {
        editingSet = set
        inputWeightDisplay = UnitConversion.toDisplay(set.externalLoadKg ?? 0, unit: displayUnit)
        weightText = UnitConversion.formatValue(inputWeightDisplay)
        inputReps = set.reps
        inputSetKind = set.setKind
        inputRIR = set.rir
    }

    private func cancelEditing() {
        editingSet = nil
        inputSetKind = "working"
        inputRIR = nil
    }

    private func deleteSet(_ set: WorkoutSet) {
        if editingSet?.id == set.id { cancelEditing() }
        if currentRestSet?.id == set.id { endRest() }
        modelContext.delete(set)
        try? modelContext.save()
    }

    // MARK: - Rest timer

    private func startRest(for set: WorkoutSet) {
        guard set.setKind == "working" else { return }
        let seconds = currentExercise?.defaultRestSeconds ?? 120
        session.restEndsAt = Date().addingTimeInterval(Double(seconds))
        try? modelContext.save()
    }

    private func adjustRest(by delta: Int) {
        guard let end = session.restEndsAt else { return }
        session.restEndsAt = end.addingTimeInterval(Double(delta))
        try? modelContext.save()
    }

    private func endRest() {
        session.restEndsAt = nil
        try? modelContext.save()
    }

    private func setRIR(_ value: Int) {
        currentRestSet?.rir = value
        try? modelContext.save()
    }

    // MARK: - Notes

    /// Date + text note of the session behind the variation recap (`contextSets`).
    private func loadContextRecap() {
        guard let first = contextSets.first else {
            contextDate = nil
            contextNote = nil
            return
        }
        let psid = first.sessionID
        let eid = selectedExerciseID
        let session = try? modelContext.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == psid })
        ).first
        contextDate = session?.finishedAt ?? session?.startedAt
        let note = try? modelContext.fetch(
            FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.sessionID == psid && $0.exerciseID == eid })
        ).first
        contextNote = note?.text
    }

    /// Load all ExerciseNotes for (session, exercise) into the per-variation dictionaries.
    /// Called when exercise changes; overwrites dicts from disk.
    private func loadAllNotes() {
        let sid = session.id
        let eid = selectedExerciseID
        let descriptor = FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == sid && $0.exerciseID == eid }
        )
        let fetched = (try? modelContext.fetch(descriptor)) ?? []
        var texts: [String: String] = [:]
        var entities: [String: ExerciseNote] = [:]
        for note in fetched {
            texts[note.variationKey] = note.text
            entities[note.variationKey] = note
        }
        noteTexts = texts
        noteEntities = entities
    }

    /// Save (or delete) the note for a specific variationKey.
    /// Always takes the card's own fixed vk — never reads currentVariationKey.
    private func saveNote(for vk: String) {
        let trimmed = (noteTexts[vk] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if let existing = noteEntities[vk] {
                modelContext.delete(existing)
                noteEntities[vk] = nil
                try? modelContext.save()
            }
        } else if let existing = noteEntities[vk] {
            existing.text = trimmed
            try? modelContext.save()
        } else {
            let note = ExerciseNote(
                sessionID: session.id,
                exerciseID: selectedExerciseID,
                variationKey: vk,
                text: trimmed
            )
            modelContext.insert(note)
            noteEntities[vk] = note
            try? modelContext.save()
        }
    }

    /// Flush all unsaved notes before switching exercise, finishing, or closing.
    private func flushAllNotes() {
        for vk in noteTexts.keys { saveNote(for: vk) }
    }

    private func noteBinding(for vk: String) -> Binding<String> {
        Binding(
            get: { noteTexts[vk] ?? "" },
            set: { noteTexts[vk] = $0 }
        )
    }
}

// MARK: - Variation sheet height measurement

private struct SheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - LoggerVariationCard

private struct LoggerVariationCard: View {
    let variationKey: String
    let sets: [WorkoutSet]        // all kinds, orderIndex-ascending
    let bodyweightKg: Double?
    let displayUnit: String
    let editingSetID: UUID?
    @Binding var noteText: String
    @FocusState.Binding var focusedNoteKey: String?
    let onTapSet: (WorkoutSet) -> Void
    let onDeleteSet: (WorkoutSet) -> Void

    @Environment(\.modelContext) private var modelContext
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    private var exerciseID: String { sets.first?.exerciseID ?? "" }

    private var isBodyweight: Bool {
        ExerciseCatalog.exercise(id: exerciseID)?.loadType == "bodyweight"
    }

    private var subtitle: String {
        sets.first.map { SetFormatting.variationSubtitle(for: $0) } ?? ""
    }

    private var workingSets: [WorkoutSet] { sets.filter { $0.setKind == "working" } }

    private var volumeLabel: String {
        var kg = 0.0; var fallback = false
        for s in workingSets {
            if let m = repo.movedLoadKg(for: s, bodyweightKg: bodyweightKg) { kg += m * Double(s.reps) }
            else { fallback = true }
        }
        if workingSets.isEmpty { return "—" }
        if kg == 0 && fallback { return "—" }
        let v = UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: displayUnit))
        return "\(v) \(displayUnit)\(fallback ? "*" : "")"
    }

    private var e1RMLabel: String? {
        guard !isBodyweight else { return nil }
        guard let best = workingSets.compactMap({ repo.e1RM(for: $0) }).max() else { return "—" }
        return "\(UnitConversion.formatValue(UnitConversion.toDisplay(best, unit: displayUnit))) \(displayUnit)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
            }

            // Metrics row (working sets only)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Volume")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(volumeLabel)
                        .font(.subheadline).fontWeight(.semibold)
                }
                if let e1rm = e1RMLabel {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Best e1RM")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(e1rm)
                            .font(.subheadline).fontWeight(.semibold)
                    }
                }
                Spacer()
            }

            Divider()

            // Set list (all kinds, oldest-first)
            if sets.isEmpty {
                Text("No sets yet")
                    .font(.subheadline).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                ForEach(sets) { set in
                    LoggedSetRow(
                        set: set,
                        displayUnit: displayUnit,
                        isEditing: editingSetID == set.id
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { onTapSet(set) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Delete", role: .destructive) { onDeleteSet(set) }
                    }
                }
                Text("Tap a set to edit it")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Divider()

            // Inline editable note — bound to this card's own variationKey
            TextField("Add a note for this variation…", text: $noteText, axis: .vertical)
                .lineLimit(1...4)
                .font(.subheadline)
                .focused($focusedNoteKey, equals: variationKey)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }
}

// MARK: - LoggedSetRow

private struct LoggedSetRow: View {
    let set: WorkoutSet
    let displayUnit: String
    var isEditing: Bool = false

    var body: some View {
        HStack {
            Text("\(set.orderIndex)")
                .font(.caption)
                .foregroundStyle(isEditing ? .orange : .secondary)
                .frame(width: 24, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(SetFormatting.notation(for: set, displayUnit: displayUnit))
                        .fontWeight(.medium)
                    if let rir = set.rir {
                        Text("RIR \(rir)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                if set.setKind == "warmup" {
                    Text("Warmup")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }

            Spacer()

            Text(variationShorthand)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(isEditing ? Color.orange.opacity(0.08) : Color.clear)
        .cornerRadius(8)
    }

    /// Distinguishing dimension values (those with more than one option), read straight
    /// from `set.attributes` + the catalog — no schema bridge.
    private var variationShorthand: String {
        guard let exercise = ExerciseCatalog.exercise(id: set.exerciseID) else { return "" }
        return exercise.dimensions
            .filter { $0.options.count > 1 }
            .compactMap { set.attributes[$0.key] }
            .joined(separator: " · ")
    }
}
