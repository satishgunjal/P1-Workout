import SwiftUI
import SwiftData

struct ActiveWorkoutView: View {
    let session: WorkoutSession

    @Query private var allSessionSets: [WorkoutSet]

    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @AppStorage(UserDefaultsKeys.lastSelectedExerciseID) private var lastExerciseID: String = "bench_press"

    @State private var selectedExerciseID: String = "bench_press"
    @State private var selectedAttributes: [String: String] = [:]
    @State private var inputWeightDisplay: Double = 0.0
    @State private var weightText: String = "0"
    @State private var inputReps: Int = 5
    @State private var inputSetKind: String = "working"
    @State private var contextSets: [WorkoutSet] = []
    @State private var editingSet: WorkoutSet? = nil
    @State private var showFinishSheet = false
    @State private var showExercisePicker = false
    @State private var setToDelete: WorkoutSet? = nil
    @State private var showDeleteConfirm = false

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
            ScrollView {
                VStack(spacing: 14) {
                    exercisePickerRow
                    if hasMultiOptionAttributes { attributeControls }
                    contextCard
                    inputCard
                    loggedSetsCard
                }
                .padding()
            }
            .navigationTitle(currentExercise?.name ?? "Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish") { showFinishSheet = true }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog("Select Exercise", isPresented: $showExercisePicker, titleVisibility: .visible) {
                ForEach(ExerciseCatalog.all.sorted { $0.sortOrder < $1.sortOrder }) { exercise in
                    Button(exercise.name) { selectExercise(exercise) }
                }
                Button("Cancel", role: .cancel) {}
            }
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
            .onAppear {
                let id = lastExerciseID.isEmpty ? "bench_press" : lastExerciseID
                if let exercise = ExerciseCatalog.exercise(id: id) {
                    selectExercise(exercise)
                } else if let first = ExerciseCatalog.all.min(by: { $0.sortOrder < $1.sortOrder }) {
                    selectExercise(first)
                }
            }
        }
    }

    // MARK: - Sub-views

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

    private var attributeControls: some View {
        VStack(spacing: 10) {
            ForEach(sortedAttributes, id: \.key) { key, def in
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
                }
            }
        }
    }

    private var contextCard: some View {
        HStack(alignment: .top, spacing: 0) {
            // Last set this session
            VStack(alignment: .leading, spacing: 4) {
                Text("Last (this session)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(lastSetThisSession)
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            // Previous workout
            VStack(alignment: .trailing, spacing: 4) {
                Text("Previous workout")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(previousWorkoutSummary)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .multilineTextAlignment(.trailing)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var inputCard: some View {
        VStack(spacing: 14) {
            // Set kind toggle
            Picker("Set Kind", selection: $inputSetKind) {
                Text("Working").tag("working")
                Text("Warmup").tag("warmup")
            }
            .pickerStyle(.segmented)

            // Weight row
            HStack(spacing: 12) {
                Text("Weight (\(displayUnit))")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { adjustWeight(by: -weightStep) }
                    label: { Image(systemName: "minus.circle.fill").font(.title2) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)

                TextField("0", text: $weightText)
                    .keyboardType(.decimalPad)
                    .focused($isWeightFocused)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.center)
                    .frame(width: 80)
                    .onSubmit { commitWeightText() }

                Button { adjustWeight(by: weightStep) }
                    label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
            }
            .onChange(of: inputWeightDisplay) {
                if !isWeightFocused {
                    weightText = UnitConversion.formatValue(inputWeightDisplay)
                }
            }
            .onChange(of: isWeightFocused) { _, focused in
                if !focused { commitWeightText() }
            }

            // Reps row
            HStack(spacing: 12) {
                Text("Reps")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { inputReps = max(1, inputReps - 1) }
                    label: { Image(systemName: "minus.circle.fill").font(.title2) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)

                Text("\(inputReps)")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .frame(width: 80, alignment: .center)

                Button { inputReps += 1 }
                    label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
            }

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
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var loggedSetsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Logged Sets")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Text("\(loggedSetsForExercise.count) sets")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if loggedSetsForExercise.isEmpty {
                Text("No sets logged yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ForEach(loggedSetsForExercise) { set in
                    LoggedSetRow(
                        set: set,
                        displayUnit: displayUnit,
                        isEditing: editingSet?.id == set.id
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { beginEditing(set) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Delete", role: .destructive) {
                            setToDelete = set
                            showDeleteConfirm = true
                        }
                    }
                }
                Text("Tap a set to edit it")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - Computed

    private var currentExercise: ExerciseDefinition? {
        ExerciseCatalog.exercise(id: selectedExerciseID)
    }

    private var currentVariationKey: String {
        VariationKeyGenerator.key(exerciseID: selectedExerciseID, attributes: selectedAttributes)
    }

    private var loggedSetsForExercise: [WorkoutSet] {
        allSessionSets.filter { $0.exerciseID == selectedExerciseID }
    }

    private var nextOrderIndex: Int {
        (allSessionSets.map { $0.orderIndex }.max() ?? 0) + 1
    }

    private var sortedAttributes: [(key: String, value: AttributeDefinition)] {
        (currentExercise?.attributes ?? [:])
            .sorted { $0.key < $1.key }
            .map { (key: $0.key, value: $0.value) }
    }

    private var hasMultiOptionAttributes: Bool {
        sortedAttributes.contains { $0.value.options.count > 1 }
    }

    private var weightStep: Double {
        displayUnit == "lbs" ? 0.5 : 0.25
    }

    private var lastSetThisSession: String {
        guard let set = loggedSetsForExercise.last, let load = set.externalLoadKg else {
            return "None yet"
        }
        return "\(formatDisplayWeight(UnitConversion.toDisplay(load, unit: displayUnit))) × \(set.reps)"
    }

    private var previousWorkoutSummary: String {
        guard !contextSets.isEmpty else { return "First time" }
        let parts = contextSets.compactMap { set -> String? in
            guard let load = set.externalLoadKg else { return nil }
            let display = UnitConversion.toDisplay(load, unit: displayUnit)
            return "\(UnitConversion.formatValue(display))×\(set.reps)"
        }
        guard !parts.isEmpty else { return "First time" }
        return parts.joined(separator: ", ") + " \(displayUnit)"
    }

    private func formatDisplayWeight(_ display: Double) -> String {
        "\(UnitConversion.formatValue(display)) \(displayUnit)"
    }

    private func adjustWeight(by delta: Double) {
        inputWeightDisplay = max(0, inputWeightDisplay + delta)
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

    private func selectExercise(_ exercise: ExerciseDefinition) {
        selectedExerciseID = exercise.id
        lastExerciseID = exercise.id
        selectedAttributes = exercise.attributes.mapValues { $0.defaultValue }
    }

    private func attributeBinding(for key: String, default defaultValue: String) -> Binding<String> {
        Binding(
            get: { selectedAttributes[key] ?? defaultValue },
            set: { selectedAttributes[key] = $0 }
        )
    }

    private func refreshDefaults() async {
        guard editingSet == nil else { return }
        let repo = WorkoutRepository(context: modelContext)
        let vk = currentVariationKey
        let dayKey = session.dayKey

        contextSets = (try? repo.previousWorkoutSets(variationKey: vk, beforeDayKey: dayKey)) ?? []

        if let def = try? repo.smartDefault(variationKey: vk, currentSessionID: session.id) {
            inputWeightDisplay = UnitConversion.toDisplay(def.externalLoadKg, unit: displayUnit)
            inputReps = def.reps
            weightText = UnitConversion.formatValue(inputWeightDisplay)
        }
    }

    private func logSet() {
        commitWeightText()
        let kg = UnitConversion.fromDisplay(inputWeightDisplay, unit: displayUnit)

        if let existing = editingSet {
            // Update existing set in place
            existing.externalLoadKg = kg
            existing.reps = inputReps
            existing.setKind = inputSetKind
            existing.loggedAt = Date()
            session.lastInteractionAt = Date()
            try? modelContext.save()
            NotificationService.scheduleStaleWorkoutAlert()
            cancelEditing()
        } else {
            // Log a new set
            let set = WorkoutSet(
                sessionID: session.id,
                exerciseID: selectedExerciseID,
                variationKey: currentVariationKey,
                angle: selectedAttributes["angle"],
                equipment: selectedAttributes["equipment"],
                variation: selectedAttributes["variation"],
                grip: selectedAttributes["grip"],
                position: selectedAttributes["position"],
                externalLoadKg: kg,
                reps: inputReps,
                orderIndex: nextOrderIndex,
                setKind: inputSetKind
            )
            modelContext.insert(set)
            session.lastInteractionAt = Date()
            try? modelContext.save()
            NotificationService.scheduleStaleWorkoutAlert()
        }
    }

    private func beginEditing(_ set: WorkoutSet) {
        editingSet = set
        if let load = set.externalLoadKg {
            inputWeightDisplay = UnitConversion.toDisplay(load, unit: displayUnit)
            weightText = UnitConversion.formatValue(inputWeightDisplay)
        }
        inputReps = set.reps
        inputSetKind = set.setKind
    }

    private func cancelEditing() {
        editingSet = nil
        inputSetKind = "working"
    }

    private func deleteSet(_ set: WorkoutSet) {
        if editingSet?.id == set.id { cancelEditing() }
        modelContext.delete(set)
        try? modelContext.save()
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
                    if let load = set.externalLoadKg {
                        Text(formatWeight(load))
                            .fontWeight(.medium)
                    }
                    Text("× \(set.reps) reps")
                        .foregroundStyle(.secondary)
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

    private func formatWeight(_ kg: Double) -> String {
        UnitConversion.formatWeight(kg, unit: displayUnit)
    }

    private var variationShorthand: String {
        guard let exercise = ExerciseCatalog.exercise(id: set.exerciseID) else { return "" }
        let hasMultiOption = exercise.attributes.values.contains { $0.options.count > 1 }

        if hasMultiOption {
            // Show only the attributes that have multiple options (the distinguishing ones)
            var parts: [String] = []
            if let angle = set.angle, (exercise.attributes["angle"]?.options.count ?? 0) > 1 {
                parts.append(angle == "Incline" ? "Inc" : angle == "Decline" ? "Dec" : angle)
            }
            if let equip = set.equipment, (exercise.attributes["equipment"]?.options.count ?? 0) > 1 {
                parts.append(equip == "Barbell" ? "BB" : "DB")
            }
            if let variation = set.variation, (exercise.attributes["variation"]?.options.count ?? 0) > 1 {
                parts.append(variation)
            }
            if let grip = set.grip, (exercise.attributes["grip"]?.options.count ?? 0) > 1 {
                parts.append(grip)
            }
            if let position = set.position, (exercise.attributes["position"]?.options.count ?? 0) > 1 {
                parts.append(position)
            }
            return parts.joined(separator: "/")
        } else {
            // Single-variation exercise: show the most meaningful single label
            if let equip = set.equipment { return equip == "Barbell" ? "BB" : "DB" }
            if let grip = set.grip { return grip }
            if let variation = set.variation {
                switch variation {
                case "Parallel Bar": return "Parallel"
                case "Conventional": return "Conv"
                case "Back Squat": return "Back"
                default: return variation
                }
            }
            if let position = set.position { return position }
            return ""
        }
    }
}
