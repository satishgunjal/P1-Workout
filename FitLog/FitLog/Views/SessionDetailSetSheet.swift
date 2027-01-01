import SwiftUI
import SwiftData

/// What the set sheet is open for: editing one set (its 1-based position in its card, LG4), or adding a set to a
/// card.
enum SessionDetailSetSheetMode {
    case edit(number: Int)
    case add
}

/// The set a set sheet is open for: in `.edit` the set being edited, in `.add` the card's LAST set
/// (`FinishedWorkoutEdit.lastSet`), which fills the sheet; and the card's exercise name and variation
/// (`SetFormatting.variationSubtitle`), for the naming line.
struct SessionDetailSetEditTarget: Identifiable {
    let set: WorkoutSet
    let mode: SessionDetailSetSheetMode
    let exerciseName: String
    let variation: String
    var id: UUID { self.set.id }

    /// The naming line's set number: the set's position when editing, none when adding.
    var setNumber: Int? {
        if case .edit(let number) = mode { return number }
        return nil
    }
}

/// The set sheet of a FINISHED workout (docs/features/history.md "Editing a finished workout"), in two modes. EDIT
/// ("Edit Set"): the naming line, Working / Warmup, the load by entry style (the logger's titles and captions,
/// `LoadEntryText`), the reps, the RIR chips, and Cancel / Update. Its values are a pure `FinishedWorkoutEditDraft`; an
/// untouched load is stored exactly as it was. Update writes through the logger's executor
/// (`LoggerSetWriteExecutor.make(_:for:)` → `WriteCommandExecutor.updateSet`, origin `.userUI`), which leaves a
/// finished workout's times alone (HI9); a failed save shows the toast and keeps the sheet open with the typed values.
/// ADD ("Add Set"): the same controls filled from the card's last set with no RIR, the naming line without a number,
/// and Cancel / Add; Add logs a new set built by `FinishedWorkoutEdit.addedSet` through `WriteCommandExecutor.logSet`
/// (last in its card, the session's times untouched, HI9). Cancel and swipe-down save nothing in either mode.
struct SessionDetailSetSheet: View {
    let target: SessionDetailSetEditTarget
    let session: WorkoutSession
    let displayUnit: String
    /// The workout's sets (the screen's live query), for numbering and dating an added set.
    let sessionSets: [WorkoutSet]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UserDefaultsKeys.barWeightKg) private var barWeightKg: Double = UserDefaultsKeys.defaultBarWeightKg

    @State private var draft: FinishedWorkoutEditDraft
    /// The weight and magnitude fields' texts; committed to the draft on losing focus and at Update.
    @State private var weightText: String
    @State private var magnitudeText: String
    @FocusState private var focusedField: Field?

    private enum Field { case weight, magnitude }

    init(target: SessionDetailSetEditTarget, session: WorkoutSession, displayUnit: String,
         sessionSets: [WorkoutSet]) {
        self.target = target
        self.session = session
        self.displayUnit = displayUnit
        self.sessionSets = sessionSets
        // An exercise missing from the catalog reads as "external" — the barbell style, as the card does.
        let exercise = ExerciseCatalog.exercise(id: target.set.exerciseID)
        let loadKind = exercise?.loadKind ?? "external"
        let loadType = exercise?.loadType ?? ""
        let draft: FinishedWorkoutEditDraft
        switch target.mode {
        case .edit:
            draft = FinishedWorkoutEditDraft(set: target.set, displayUnit: displayUnit,
                                             loadKind: loadKind, loadType: loadType)
        case .add:
            draft = FinishedWorkoutEditDraft(addingAfter: target.set, displayUnit: displayUnit,
                                             loadKind: loadKind, loadType: loadType)
        }
        _draft = State(initialValue: draft)
        _weightText = State(initialValue: draft.weightText)
        _magnitudeText = State(initialValue: draft.magnitudeText)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(FinishedWorkoutEdit.namingLine(exerciseName: target.exerciseName, variation: target.variation,
                                                        setNumber: target.setNumber))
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
            .navigationTitle(isAdding ? "Add Set" : "Edit Set")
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
            .accessibilityIdentifier("editSetBandField")   // UI tests only; never read aloud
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

    /// The sheet is adding a set (not editing one).
    private var isAdding: Bool {
        if case .add = target.mode { return true }
        return false
    }

    /// Why Update (Add when adding) is disabled — a band set with no label; nil otherwise (`LoadEntryText`).
    private var bandLabelReason: String? {
        LoadEntryText.bandLabelReason(isAdding ? .add : .update, style: draft.style, label: draft.bandLabel)
    }

    /// Cancel and Update (Add when adding), two equal-width buttons on one row, pinned above the keyboard; under the
    /// row, only while a band set has no label, the line that says so. No Delete here.
    private var actions: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button(action: isAdding ? add : update) {
                    Text(isAdding ? "Add" : "Update").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .controlSize(.large)
                .disabled(!draft.canSave)
                .bandLabelReasonHint(bandLabelReason)
            }
            BandLabelReasonLine(reason: bandLabelReason)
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
            ErrorReporter.shared.succeeded(FailureText.setSave)
            dismiss()
        } catch {
            print("[FitLog] ⚠️ Set save failed: \(error)")
            ErrorReporter.shared.report(FailureText.setSave)
        }
    }

    /// Commit both fields, then log a NEW set to this card's variation through the logger's executor
    /// (`LoggerSetWriteExecutor.make(_:for: .log)` → `WriteCommandExecutor.logSet`, origin `.userUI`). The set is built
    /// afresh on every tap by `FinishedWorkoutEdit.addedSet` — identity and `loggedAt` from the variation's last set,
    /// `orderIndex` the session's highest + 1 (HI9) — and never kept: after a failed save the executor has discarded
    /// that unsaved model. Only a saved Add closes the sheet; a failed one stores nothing, keeps the sheet open with its
    /// values and shows the toast (CLAUDE.md CRUD-failure surfacing). No rest timer, no notification; `logSet` leaves a
    /// finished session's times alone.
    private func add() {
        commitWeight()
        commitMagnitude()
        guard draft.canSave else { return }
        let f = draft.storedFields()
        guard let new = FinishedWorkoutEdit.addedSet(
            variationKey: target.set.variationKey, in: sessionSets, loadMode: f.loadMode,
            externalLoadKg: f.externalLoadKg, stackPosition: f.stackPosition, bandLabel: f.bandLabel,
            reps: f.reps, setKind: f.setKind, rir: f.rir) else {
            print("[FitLog] ⚠️ Set save failed: no set of \(target.set.variationKey) in this workout")
            ErrorReporter.shared.report(FailureText.setSave)
            return
        }
        do {
            try LoggerSetWriteExecutor.make(modelContext, for: .log).logSet(new, in: session, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.setSave)
            dismiss()
        } catch {
            print("[FitLog] ⚠️ Set save failed: \(error)")
            ErrorReporter.shared.report(FailureText.setSave)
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
