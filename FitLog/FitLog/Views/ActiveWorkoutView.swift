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

    // Per-exercise note
    @State private var noteText: String = ""
    @State private var noteEntity: ExerciseNote? = nil

    @State private var showFinishSheet = false
    @State private var showExercisePicker = false
    @State private var showVariationSheet = false
    @State private var setToDelete: WorkoutSet? = nil
    @State private var showDeleteConfirm = false
    @State private var headerExpanded = false
    @State private var variationSheetContentHeight: CGFloat = 320

    @FocusState private var isWeightFocused: Bool
    @FocusState private var isNoteFocused: Bool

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
                    if hasDimensions { variationChip }
                    targetLineView
                    if session.restEndsAt != nil && editingSet == nil { restCard }
                    inputCard
                    loggedSetsCard
                    sessionLineCard
                    noteCard
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(sessionElapsedString(at: context.date))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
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

    // MARK: - Session line (collapsible; metrics live here, lower in the screen)

    private var sessionLineCard: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { headerExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(sessionLineSummary)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: headerExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            if headerExpanded {
                HStack(spacing: 0) {
                    VStack(spacing: 2) {
                        Text("Session volume")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(sessionVolumeLabel)
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)

                    if !isBodyweight {
                        Divider()
                        VStack(spacing: 2) {
                            Text("Best e1RM")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(sessionE1RMLabel)
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var sessionLineSummary: String {
        var parts = ["\(sessionVolumeLabel) vol"]
        if !isBodyweight { parts.append("e1RM \(sessionE1RMLabel)") }
        return parts.joined(separator: "   ·   ")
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
                Text(loggedSetsCountLabel)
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
                ForEach(loggedVariationGroups, id: \.variationKey) { group in
                    if loggedVariationGroups.count > 1 {
                        let subtitle = group.sets.first.map { SetFormatting.variationSubtitle(for: $0) } ?? ""
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                    }
                    ForEach(group.sets) { set in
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

    private var loggedVariationGroups: [(variationKey: String, sets: [WorkoutSet])] {
        var seen = Set<String>()
        let orderedKeys = loggedSetsForExercise.map { $0.variationKey }.filter { seen.insert($0).inserted }
        return orderedKeys.map { key in
            (variationKey: key, sets: loggedSetsForExercise.filter { $0.variationKey == key })
        }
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
        for set in loggedSetsForExercise where set.setKind == "working" && set.variationKey == currentVariationKey {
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

    private var loggedSetsCountLabel: String {
        let count = loggedSetsForExercise.count
        return count == 1 ? "1 set" : "\(count) sets"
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
        if isNoteFocused { isNoteFocused = false }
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
        loadNote()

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

    // MARK: - Per-exercise note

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

    private func loadNote() {
        let sid = session.id
        let eid = selectedExerciseID
        let vk = currentVariationKey
        let descriptor = FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == sid && $0.exerciseID == eid && $0.variationKey == vk }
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
            let note = ExerciseNote(sessionID: session.id, exerciseID: selectedExerciseID, variationKey: currentVariationKey, text: trimmed)
            modelContext.insert(note)
            noteEntity = note
        }
        try? modelContext.save()
    }
}

// MARK: - Variation sheet height measurement

private struct SheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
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
