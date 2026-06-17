import SwiftUI
import SwiftData
import Combine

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
    @State private var contextSets: [WorkoutSet] = []
    @State private var editingSet: WorkoutSet? = nil

    @State private var targetLoadKg: Double? = nil
    @State private var targetReps: Int? = nil

    // Rest timer + RIR capture for the just-logged set
    @State private var restRemaining: Int? = nil
    @State private var restTotal: Int = 0
    @State private var restSet: WorkoutSet? = nil

    // Per-exercise note
    @State private var noteText: String = ""
    @State private var noteEntity: ExerciseNote? = nil

    @State private var showFinishSheet = false
    @State private var showExercisePicker = false
    @State private var showVariationSheet = false
    @State private var setToDelete: WorkoutSet? = nil
    @State private var showDeleteConfirm = false

    @FocusState private var isWeightFocused: Bool
    @FocusState private var isNoteFocused: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private let restTicker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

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
                    if hasDimensions { variationChip }
                    targetBanner
                    recapCard
                    sessionCard
                    if restRemaining != nil { restCard }
                    inputCard
                    noteCard
                    loggedSetsCard
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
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
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isWeightFocused = false
                        isNoteFocused = false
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
            .onReceive(restTicker) { _ in
                if let r = restRemaining, r > 0 { restRemaining = r - 1 }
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
            Form {
                ForEach(dimensions) { dim in
                    Section(dim.label) {
                        Picker(dim.label, selection: attributeBinding(for: dim.key, default: dim.defaultValue)) {
                            ForEach(dim.options, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .navigationTitle("Change Variation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showVariationSheet = false }.fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Target banner

    private var targetBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "target")
                .foregroundStyle(.blue)
            if let reps = targetReps {
                Text("Target")
                    .foregroundStyle(.secondary)
                Text("\(targetLabel(loadKg: targetLoadKg ?? 0, reps: reps))")
                    .fontWeight(.semibold)
            } else {
                Text("First time — set your baseline")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.blue.opacity(0.08))
        .cornerRadius(10)
    }

    // MARK: - Recap card (last time + this session)

    private var recapCard: some View {
        HStack(alignment: .top, spacing: 0) {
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

            VStack(alignment: .trailing, spacing: 4) {
                Text("Last time")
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

    // MARK: - Session card (volume + e1RM)

    private var sessionCard: some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("Session volume")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(sessionVolumeLabel)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)

            if !isBodyweight {
                Divider()
                VStack(spacing: 4) {
                    Text("Best e1RM")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(sessionE1RMLabel)
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - Rest timer + RIR

    private var restCard: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "timer")
                Text("Rest")
                    .fontWeight(.semibold)
                Spacer()
                Text(timeLabel(restRemaining ?? 0))
                    .font(.title2.monospacedDigit())
                    .fontWeight(.bold)
                    .foregroundStyle((restRemaining ?? 0) == 0 ? .green : .primary)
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

            if let restSet {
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
                                .background(restSet.rir == value ? Color.blue : Color(.tertiarySystemBackground))
                                .foregroundStyle(restSet.rir == value ? .white : .primary)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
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
        VStack(spacing: 14) {
            Picker("Set Kind", selection: $inputSetKind) {
                Text("Working").tag("working")
                Text("Warmup").tag("warmup")
            }
            .pickerStyle(.segmented)

            loadCard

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

    // Load card driven by loadType / resolved equipment
    @ViewBuilder
    private var loadCard: some View {
        switch loadMode {
        case .bodyweight:
            VStack(spacing: 8) {
                HStack {
                    Text("Load")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { adjustWeight(by: -weightStep) }
                        label: { Image(systemName: "minus.circle.fill").font(.title2) }
                        .buttonStyle(.plain).foregroundStyle(.blue)

                    Text(bodyweightInputLabel)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .frame(width: 110, alignment: .center)

                    Button { adjustWeight(by: weightStep) }
                        label: { Image(systemName: "plus.circle.fill").font(.title2) }
                        .buttonStyle(.plain).foregroundStyle(.blue)
                }
                Text("BW = bodyweight · + added · − assisted")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .barbell, .dumbbell:
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Text(loadMode == .dumbbell ? "Per hand (\(displayUnit))" : "Weight (\(displayUnit))")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { adjustWeight(by: -weightStep) }
                        label: { Image(systemName: "minus.circle.fill").font(.title2) }
                        .buttonStyle(.plain).foregroundStyle(.blue)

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
                        .buttonStyle(.plain).foregroundStyle(.blue)
                }
                .onChange(of: inputWeightDisplay) {
                    if !isWeightFocused {
                        weightText = UnitConversion.formatValue(inputWeightDisplay)
                    }
                }
                .onChange(of: isWeightFocused) { _, focused in
                    if !focused { commitWeightText() }
                }

                if loadMode == .dumbbell {
                    Text("Counts both dumbbells in volume")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let hint = plateHintText {
                    Text(hint)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Per-exercise note

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Note")
                .font(.subheadline)
                .fontWeight(.semibold)
            TextField("Add a note for \(currentExercise?.name ?? "this exercise")…", text: $noteText, axis: .vertical)
                .lineLimit(1...4)
                .focused($isNoteFocused)
                .onChange(of: isNoteFocused) { _, focused in
                    if !focused { saveNote() }
                }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - Logged sets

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

    private var nextOrderIndex: Int {
        (allSessionSets.map { $0.orderIndex }.max() ?? 0) + 1
    }

    private var weightStep: Double {
        displayUnit == "lbs" ? 0.5 : 0.25
    }

    private var sessionVolume: (kg: Double, fallback: Bool) {
        var volume = 0.0
        var fallback = false
        for set in allSessionSets where set.setKind == "working" {
            if let moved = repo.movedLoadKg(for: set, bodyweightKg: session.bodyweightKg) {
                volume += moved * Double(set.reps)
            } else {
                fallback = true
            }
        }
        return (volume, fallback)
    }

    private var sessionVolumeLabel: String {
        let v = sessionVolume
        if v.kg == 0 && v.fallback { return "—" }
        let value = UnitConversion.formatValue(UnitConversion.toDisplay(v.kg, unit: displayUnit))
        return "\(value) \(displayUnit)\(v.fallback ? "*" : "")"
    }

    private var sessionBestE1RM: Double? {
        loggedSetsForExercise
            .filter { $0.variationKey == currentVariationKey && $0.setKind == "working" }
            .compactMap { repo.e1RM(for: $0) }
            .max()
    }

    private var sessionE1RMLabel: String {
        guard let e = sessionBestE1RM else { return "—" }
        return "\(UnitConversion.formatValue(UnitConversion.toDisplay(e, unit: displayUnit))) \(displayUnit)"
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

    private var plateHintText: String? {
        guard loadMode == .barbell else { return nil }
        let totalKg = UnitConversion.fromDisplay(inputWeightDisplay, unit: displayUnit)
        guard totalKg > barWeightKg else { return nil }
        let perSide = UnitConversion.formatValue(UnitConversion.toDisplay((totalKg - barWeightKg) / 2, unit: displayUnit))
        let bar = UnitConversion.formatValue(UnitConversion.toDisplay(barWeightKg, unit: displayUnit))
        return "\(perSide) \(displayUnit)/side + \(bar) \(displayUnit) bar"
    }

    private func targetLabel(loadKg: Double, reps: Int) -> String {
        let label = SetFormatting.loadLabel(kg: loadKg, isBodyweight: isBodyweight, displayUnit: displayUnit)
        let suffix = isBodyweight ? "" : " \(displayUnit)"
        return "\(label)\(suffix) × \(reps)"
    }

    // MARK: - Formatting helpers

    private func timeLabel(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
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

    private func selectExercise(_ exercise: ExerciseDefinition) {
        if isNoteFocused { isNoteFocused = false }
        selectedExerciseID = exercise.id
        lastExerciseID = exercise.id
        selectedAttributes = Dictionary(uniqueKeysWithValues: exercise.dimensions.map { ($0.key, $0.defaultValue) })
        endRest()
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
        loadNote()

        guard editingSet == nil else { return }

        if let def = try? repo.smartDefault(variationKey: vk, currentSessionID: session.id) {
            inputWeightDisplay = UnitConversion.toDisplay(def.externalLoadKg, unit: displayUnit)
            inputReps = def.reps
            weightText = UnitConversion.formatValue(inputWeightDisplay)
            targetLoadKg = def.externalLoadKg
            targetReps = def.reps
        } else {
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
            startRest(for: set)
        }
    }

    private func beginEditing(_ set: WorkoutSet) {
        editingSet = set
        inputWeightDisplay = UnitConversion.toDisplay(set.externalLoadKg ?? 0, unit: displayUnit)
        weightText = UnitConversion.formatValue(inputWeightDisplay)
        inputReps = set.reps
        inputSetKind = set.setKind
    }

    private func cancelEditing() {
        editingSet = nil
        inputSetKind = "working"
    }

    private func deleteSet(_ set: WorkoutSet) {
        if editingSet?.id == set.id { cancelEditing() }
        if restSet?.id == set.id { endRest() }
        modelContext.delete(set)
        try? modelContext.save()
    }

    // MARK: - Rest timer

    private func startRest(for set: WorkoutSet) {
        guard set.setKind == "working" else { return }
        restSet = set
        restTotal = currentExercise?.defaultRestSeconds ?? 120
        restRemaining = restTotal
    }

    private func adjustRest(by delta: Int) {
        guard let r = restRemaining else { return }
        restRemaining = max(0, r + delta)
    }

    private func endRest() {
        restRemaining = nil
        restSet = nil
    }

    private func setRIR(_ value: Int) {
        restSet?.rir = value
        try? modelContext.save()
    }

    // MARK: - Per-exercise note

    private func loadNote() {
        let sid = session.id
        let eid = selectedExerciseID
        let descriptor = FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == sid && $0.exerciseID == eid }
        )
        noteEntity = try? modelContext.fetch(descriptor).first
        noteText = noteEntity?.text ?? ""
    }

    private func saveNote() {
        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if let existing = noteEntity {
                modelContext.delete(existing)
                noteEntity = nil
            }
        } else if let existing = noteEntity {
            existing.text = trimmed
        } else {
            let note = ExerciseNote(sessionID: session.id, exerciseID: selectedExerciseID, text: trimmed)
            modelContext.insert(note)
            noteEntity = note
        }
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
