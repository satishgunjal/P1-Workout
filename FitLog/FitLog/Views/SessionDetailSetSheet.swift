import SwiftUI
import SwiftData

/// The set an Edit Set sheet is open for: the set, its 1-based position in its card (LG4), and the card's exercise
/// name and variation (`SetFormatting.variationSubtitle`), for the naming line.
struct SessionDetailSetEditTarget: Identifiable {
    let set: WorkoutSet
    let number: Int
    let exerciseName: String
    let variation: String
    var id: UUID { self.set.id }
}

/// The Edit Set sheet of a FINISHED workout's set (docs/features/history.md "Editing a finished workout"): the
/// naming line, Working / Warmup, the load by entry style (the logger's titles and captions, `LoadEntryText`), the
/// reps, the RIR chips, and Cancel / Update. Its values are a pure `FinishedWorkoutEditDraft`; an untouched load is
/// stored exactly as it was. Update writes through the logger's executor (`LoggerSetWriteExecutor.make(_:for:)` →
/// `WriteCommandExecutor.updateSet`, origin `.userUI`), which leaves a finished workout's times alone (HI9); a failed
/// save shows the toast and keeps the sheet open with the typed values. Cancel and swipe-down save nothing.
struct SessionDetailSetSheet: View {
    let target: SessionDetailSetEditTarget
    let session: WorkoutSession
    let displayUnit: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UserDefaultsKeys.barWeightKg) private var barWeightKg: Double = UserDefaultsKeys.defaultBarWeightKg

    @State private var draft: FinishedWorkoutEditDraft
    /// The weight and magnitude fields' texts; committed to the draft on losing focus and at Update.
    @State private var weightText: String
    @State private var magnitudeText: String
    @FocusState private var focusedField: Field?

    private enum Field { case weight, magnitude }

    init(target: SessionDetailSetEditTarget, session: WorkoutSession, displayUnit: String) {
        self.target = target
        self.session = session
        self.displayUnit = displayUnit
        // An exercise missing from the catalog reads as "external" — the barbell style, as the card does.
        let exercise = ExerciseCatalog.exercise(id: target.set.exerciseID)
        let draft = FinishedWorkoutEditDraft(set: target.set, displayUnit: displayUnit,
                                             loadKind: exercise?.loadKind ?? "external",
                                             loadType: exercise?.loadType ?? "")
        _draft = State(initialValue: draft)
        _weightText = State(initialValue: draft.weightText)
        _magnitudeText = State(initialValue: draft.magnitudeText)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(FinishedWorkoutEdit.namingLine(exerciseName: target.exerciseName, variation: target.variation,
                                                        setNumber: target.number))
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("editSetNamingLine")

                    Picker(selection: $draft.setKind) {
                        Text("Working").tag("working")
                        Text("Warmup").tag("warmup")
                    } label: { EmptyView() }
                    .pickerStyle(.segmented)

                    loadAndReps

                    if draft.style == .band && !bandQuickPicks.isEmpty { bandChips }

                    rirRow
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle("Edit Set")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: focusedField) { old, _ in
            if old == .weight { commitWeight() }
            if old == .magnitude { commitMagnitude() }
        }
    }

    // MARK: Load and reps

    /// Barbell, dumbbell, stack and band: the load and the reps side by side, as the logger. Bodyweight: the load full
    /// width (its mode picker and magnitude field need the room), the reps under it.
    @ViewBuilder private var loadAndReps: some View {
        if draft.style == .bodyweight {
            VStack(spacing: 12) {
                loadCard
                repsCard
            }
        } else {
            HStack(spacing: 12) {
                loadCard.frame(maxWidth: .infinity, maxHeight: .infinity)
                repsCard.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var loadCard: some View {
        VStack(spacing: 6) {
            Text(LoadEntryText.title(style: draft.style, displayUnit: displayUnit))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            switch draft.style {
            case .barbell, .dumbbell: weightControl
            case .bodyweight:         bodyweightControl
            case .stack:              stackControl
            case .band:               bandControl
            }

            if let caption = LoadEntryText.caption(style: draft.style, displayUnit: displayUnit,
                                                   barWeightKg: barWeightKg) {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .modifier(SetSheetCard())
    }

    private var weightControl: some View {
        HStack(spacing: 4) {
            stepper("minus.circle.fill", id: "editSetWeightMinus") { stepWeight(by: -draft.weightStep) }
            TextField("0", text: $weightText)
                .keyboardType(.decimalPad)
                .focused($focusedField, equals: .weight)
                .font(.title3).fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("editSetWeightField")   // UI tests only; never read aloud
            stepper("plus.circle.fill", id: "editSetWeightPlus") { stepWeight(by: draft.weightStep) }
        }
    }

    /// BW / Added / Assisted in the sheet itself — never a second sheet. The sign comes only from the mode (LG16);
    /// the field takes a positive magnitude.
    private var bodyweightControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(selection: Binding(get: { draft.bodyweightMode }, set: { setBodyweightMode($0) })) {
                Text("BW").tag(BodyweightLoadInput.Mode.bodyweight)
                Text("Added").tag(BodyweightLoadInput.Mode.added)
                Text("Assisted").tag(BodyweightLoadInput.Mode.assisted)
            } label: { EmptyView() }
            .pickerStyle(.segmented)

            if draft.bodyweightMode != .bodyweight {
                Text(draft.bodyweightMode == .added ? "Added (\(displayUnit))" : "Assisted (\(displayUnit))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("0", text: $magnitudeText)
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: .magnitude)
                    .font(.title3).fontWeight(.semibold)
                    .padding(10)
                    .background(Color(.tertiarySystemBackground))
                    .cornerRadius(10)
                    .accessibilityIdentifier("editSetMagnitudeField")   // UI tests only; never read aloud
            }
        }
    }

    private var stackControl: some View {
        HStack(spacing: 4) {
            stepper("minus.circle.fill", id: "editSetStackMinus") { draft.stepStack(by: -1) }
            Text("\(draft.stackPosition)")
                .font(.title3).fontWeight(.semibold)
                .frame(maxWidth: .infinity)
            stepper("plus.circle.fill", id: "editSetStackPlus") { draft.stepStack(by: 1) }
        }
    }

    private var bandControl: some View {
        TextField("e.g. Green", text: Binding(get: { draft.bandLabel }, set: { draft.setBandLabel($0) }))
            .font(.title3).fontWeight(.semibold)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    /// The exercise's earlier band labels (`WorkoutRepository.distinctBandLabels`), as the logger offers them.
    private var bandQuickPicks: [String] {
        (try? WorkoutRepository(context: modelContext).distinctBandLabels(exerciseID: target.set.exerciseID)) ?? []
    }

    private var bandChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(bandQuickPicks, id: \.self) { label in
                    Button { draft.setBandLabel(label) } label: {
                        Text(label)
                            .font(.caption)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Color(.tertiarySystemBackground))
                            .cornerRadius(14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var repsCard: some View {
        VStack(spacing: 6) {
            Text("Reps")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                stepper("minus.circle.fill", id: "editSetRepsMinus") { draft.stepReps(by: -1) }
                Text("\(draft.reps)")
                    .font(.title3).fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("editSetRepsValue")   // UI tests only; never read aloud
                stepper("plus.circle.fill", id: "editSetRepsPlus") { draft.stepReps(by: 1) }
            }
        }
        .modifier(SetSheetCard())
    }

    private func stepper(_ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title2) }
            .buttonStyle(.plain)
            .foregroundStyle(.blue)
            .accessibilityIdentifier(id)
    }

    // MARK: RIR

    /// The logger's chips: 0, 1, 2, 3, "4+"; tapping the selected chip clears it (LG8). The identifier names the
    /// selected chip for UI tests only — no trait or spoken word is added.
    private var rirRow: some View {
        HStack(spacing: 8) {
            Text("RIR")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(0..<5) { value in
                let selected = draft.rir == value
                Button { draft.toggleRIR(value) } label: {
                    Text(value == 4 ? "4+" : "\(value)")
                        .font(.subheadline)
                        .frame(width: 36, height: 32)
                        .background(selected ? Color.blue : Color(.tertiarySystemBackground))
                        .foregroundStyle(selected ? .white : .primary)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(selected ? "editSetRIR-\(value)-selected" : "editSetRIR-\(value)")
            }
            Spacer()
        }
        .modifier(SetSheetCard())
    }

    // MARK: Actions

    /// Cancel and Update, two equal-width buttons on one row, pinned above the keyboard. No Delete here.
    private var actions: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Text("Cancel").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            Button(action: update) {
                Text("Update").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .controlSize(.large)
            .disabled(!draft.canSave)
        }
        .padding()
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editSetActions")
    }

    private func stepWeight(by delta: Double) {
        commitWeight()
        draft.stepWeight(by: delta)
        weightText = draft.weightText
    }

    private func setBodyweightMode(_ mode: BodyweightLoadInput.Mode) {
        commitMagnitude()
        draft.setBodyweightMode(mode)
        magnitudeText = draft.magnitudeText
    }

    /// The logger's `commitWeightText`: a number ≥ 0 (comma as point) is taken, anything else keeps the value.
    private func commitWeight() {
        guard draft.style == .barbell || draft.style == .dumbbell else { return }
        draft.setWeightText(weightText)
        weightText = draft.weightText
    }

    private func commitMagnitude() {
        guard draft.style == .bodyweight else { return }
        draft.setMagnitudeText(magnitudeText)
        magnitudeText = draft.magnitudeText
    }

    /// Commit both fields, then store the draft through the logger's executor. Only a saved Update closes the sheet;
    /// a failed one keeps it open with the typed values (the executor put the set's stored values back, so its row
    /// behind the sheet shows them) and shows the toast (CLAUDE.md CRUD-failure surfacing).
    private func update() {
        commitWeight()
        commitMagnitude()
        guard draft.canSave else { return }
        let f = draft.storedFields()
        do {
            try LoggerSetWriteExecutor.make(modelContext, for: .update).updateSet(
                target.set, loadMode: f.loadMode, externalLoadKg: f.externalLoadKg, stackPosition: f.stackPosition,
                bandLabel: f.bandLabel, reps: f.reps, setKind: f.setKind, rir: f.rir, in: session, origin: .userUI)
            dismiss()
        } catch {
            print("[FitLog] ⚠️ Set save failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
    }
}

/// The sheet's card look — the logger's input cards.
private struct SetSheetCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
    }
}
