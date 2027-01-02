import SwiftUI
import SwiftData

/// Custom-exercise management (schema v10, Phase 4 Build 3c — CRUD UI only).
///
/// Pushed from Settings' existing NavigationStack (mirrors `RoutinesView`). Lists CUSTOM exercises
/// only (the bundled six are not editable and never appear). Create / rename / edit / delete-or-archive.
/// Logging a set against a stack/band exercise is Build 3d — this screen only creates them.
struct CustomExercisesView: View {
    @Query(sort: \CustomExercise.name) private var allCustom: [CustomExercise]
    @Query private var allSets: [WorkoutSet]
    @Environment(\.modelContext) private var modelContext

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    @State private var showAdd = false
    @State private var showArchived = false
    @State private var pendingDelete: CustomExercise?
    @State private var pendingArchive: CustomExercise?
    /// Set when an unarchive is refused because the exercise's name is now taken (`CustomExerciseNameRule`).
    @State private var unarchiveRefusal: String?

    private var active: [CustomExercise] {
        allCustom.filter { !$0.isArchived }.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
    private var archived: [CustomExercise] {
        allCustom.filter { $0.isArchived }.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private func refCount(_ ex: CustomExercise) -> Int {
        allSets.reduce(0) { $0 + ($1.exerciseID == ex.id ? 1 : 0) }
    }

    var body: some View {
        Group {
            if allCustom.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        ForEach(active) { activeRow($0) }
                    }
                    if !archived.isEmpty {
                        Section {
                            if showArchived { ForEach(archived) { archivedRow($0) } }
                        } header: {
                            Button { withAnimation { showArchived.toggle() } } label: {
                                HStack {
                                    Text("Archived (\(archived.count))")
                                    Spacer()
                                    Image(systemName: showArchived ? "chevron.down" : "chevron.right")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Archived exercises")
                        }
                    }
                }
            }
        }
        .navigationTitle("Exercises")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New Exercise")
            }
        }
        .sheet(isPresented: $showAdd) {
            NavigationStack { CustomExerciseEditView(exercise: nil) }
        }
        .confirmationDialog("Delete Exercise?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            presenting: pendingDelete) { ex in
            Button("Delete", role: .destructive) { delete(ex) }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { ex in
            Text("This permanently deletes “\(ex.name)”. No sets use it, so no history is affected.")
        }
        .confirmationDialog("Archive Exercise?",
                            isPresented: Binding(get: { pendingArchive != nil },
                                                 set: { if !$0 { pendingArchive = nil } }),
                            presenting: pendingArchive) { ex in
            Button("Archive") { archive(ex) }
            Button("Cancel", role: .cancel) { pendingArchive = nil }
        } message: { ex in
            Text("“\(ex.name)” is used in your history, so it can't be deleted. Archiving hides it from "
                + "the exercise picker; your logged sets are kept.")
        }
        .alert("Can't Unarchive",
               isPresented: Binding(get: { unarchiveRefusal != nil }, set: { if !$0 { unarchiveRefusal = nil } }),
               presenting: unarchiveRefusal) { _ in
            Button("OK", role: .cancel) { unarchiveRefusal = nil }
        } message: { message in
            Text(message)
        }
    }

    // MARK: Empty state (the normal case for a new user)

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Custom Exercises", systemImage: "dumbbell")
        } description: {
            Text("The built-in library covers the common exercises. Add your own here if something "
                + "you train is missing.")
        } actions: {
            Button("Add Exercise") { showAdd = true }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: Rows

    private func subtitle(_ ex: CustomExercise) -> String {
        let kind = LoadKindOption.from(loadKind: ex.loadKind)?.label ?? ex.loadKind
        let n = ex.dimensions.count
        let variations = n == 0 ? "no variations" : (n == 1 ? "1 variation" : "\(n) variations")
        var s = "\(kind) · \(variations)"
        if let usage = CustomExerciseInput.usageText(referenceCount: refCount(ex)) { s += " · \(usage)" }
        return s
    }

    private func activeRow(_ ex: CustomExercise) -> some View {
        let refs = refCount(ex)
        return NavigationLink {
            CustomExerciseEditView(exercise: ex)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(ex.name).font(.body).foregroundStyle(.primary)
                Text(subtitle(ex)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .swipeActions(edge: .trailing) {
            // Never present a delete that will fail: at 0 refs → Delete; otherwise → Archive.
            if refs == 0 {
                Button(role: .destructive) { pendingDelete = ex } label: { Label("Delete", systemImage: "trash") }
            } else {
                Button { pendingArchive = ex } label: { Label("Archive", systemImage: "archivebox") }
                    .tint(.orange)
            }
        }
    }

    private func archivedRow(_ ex: CustomExercise) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ex.name).font(.body).foregroundStyle(.secondary)
            Text(subtitle(ex)).font(.caption).foregroundStyle(.tertiary)
        }
        .swipeActions(edge: .trailing) {
            Button { unarchive(ex) } label: { Label("Unarchive", systemImage: "arrow.uturn.backward") }
                .tint(.blue)
        }
    }

    // MARK: Actions (USER-DATA → toast on failure, per the LOCKED CRUD convention)

    private func delete(_ ex: CustomExercise) {
        defer { pendingDelete = nil }
        do {
            try WriteCommandExecutor(context: modelContext).deleteCustomExercise(ex, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.exerciseDelete)
        } catch {
            print("[FitLog] ⚠️ Failed to delete custom exercise. Error: \(error)")
            ErrorReporter.shared.report(FailureText.exerciseDelete)
        }
    }
    private func archive(_ ex: CustomExercise) {
        defer { pendingArchive = nil }
        do {
            try WriteCommandExecutor(context: modelContext).archiveCustomExercise(ex, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.exerciseSave)
        } catch {
            print("[FitLog] ⚠️ Failed to archive custom exercise. Error: \(error)")
            ErrorReporter.shared.report(FailureText.exerciseSave)
        }
    }
    private func unarchive(_ ex: CustomExercise) {
        // Unique-name rule (2026-10-02): an archived exercise keeps its name, so unarchiving into a name that is now
        // taken is refused with a message saying what to rename first — a user-actionable refusal, so an alert.
        if let holder = CustomExerciseNameRule.unarchiveClash(for: ex, customs: allCustom) {
            unarchiveRefusal = CustomExerciseNameRule.unarchiveRefusedMessage(exerciseName: ex.name, holder: holder)
            return
        }
        do {
            try WriteCommandExecutor(context: modelContext).unarchiveCustomExercise(ex, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.exerciseSave)
        } catch {
            print("[FitLog] ⚠️ Failed to unarchive custom exercise. Error: \(error)")
            ErrorReporter.shared.report(FailureText.exerciseSave)
        }
    }
}

// MARK: - Add / Edit

/// Add (`exercise == nil`) or edit a custom exercise. Name is always editable; the load type + the
/// variations are shown DISABLED with the reason when the exercise is referenced by sets (frozen).
struct CustomExerciseEditView: View {
    let exercise: CustomExercise?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    @State private var name = ""
    @State private var loadKindOption: LoadKindOption = .external
    @State private var dim1Label = ""
    @State private var dim1Options = ""
    @State private var dim2Label = ""
    @State private var dim2Options = ""
    @State private var incrementKg = 2.5              // canonical kg (DEFAULT 2.5 kg — bundled-catalog default)
    @State private var incrementDisplay = 5.0         // shown/edited in the user's displayUnit (Architecture #4)
    @State private var restSeconds = 120              // DEFAULT: 120 s — matches the bundled catalog
    @State private var referenceCount = 0
    @State private var showDimensionError = false
    @State private var showSameNameError = false
    /// Every custom exercise (active + archived) — for the unique-name check.
    @Query private var allCustom: [CustomExercise]

    // Display→kg at the view layer only (Architecture #4). Step + range are unit-appropriate.
    private var incrementStep: Double { displayUnit == "lbs" ? 1.0 : 0.5 }
    private var incrementRange: ClosedRange<Double> { displayUnit == "lbs" ? 1...100 : 0.5...45 }

    private var isEditing: Bool { exercise != nil }

    /// The unique-name decision (`CustomExerciseNameRule`, 2026-10-02), re-evaluated as the user types: a name held by
    /// another custom exercise (active or archived) or a built-in shows an inline message and disables Save. EXCLUDES
    /// this exercise's own id — save() renames on EVERY save, even when the name is unchanged.
    private var nameDecision: CustomExerciseNameRule.Decision {
        CustomExerciseNameRule.decision(for: name, excludingID: exercise?.id, customs: allCustom)
    }
    private var frozen: Bool { CustomExerciseInput.isFrozen(referenceCount: referenceCount) }

    var body: some View {
        Form {
            Section {
                TextField("e.g. Cable Row", text: $name)
                    .accessibilityLabel("Exercise name")
                    .accessibilityIdentifier("customExerciseNameField")
            } header: {
                Text("Name")
            } footer: {
                if let message = nameDecision.message {
                    Text(message)
                        .accessibilityIdentifier("customExerciseNameTakenMessage")
                }
            }

            Section {
                if frozen {
                    // Show, don't hide: current load type as disabled text.
                    Text(loadKindOption.label).foregroundStyle(.secondary)
                } else {
                    ForEach(LoadKindOption.allCases) { opt in
                        Button { loadKindOption = opt } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(opt.label).foregroundStyle(.primary)
                                    Text(opt.explanation).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if loadKindOption == opt {
                                    Image(systemName: "checkmark").foregroundStyle(.blue)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("Load type")
            } footer: {
                if frozen { Text(CustomExerciseInput.frozenReason(referenceCount: referenceCount)) }
            }

            Section {
                if frozen {
                    if exercise?.dimensions.isEmpty ?? true {
                        Text("No variations").foregroundStyle(.secondary)
                    } else {
                        ForEach(exercise?.dimensions ?? [], id: \.key) { d in
                            Text("\(d.label): \(d.options.joined(separator: ", "))")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    dimensionEditor(label: $dim1Label, options: $dim1Options, index: 1)
                    dimensionEditor(label: $dim2Label, options: $dim2Options, index: 2)
                }
            } header: {
                Text("Variations (optional, up to 2)")
            } footer: {
                if !frozen {
                    Text("A variation is a choice like Stance or Grip. Enter its options separated by "
                        + "commas or new lines; the first is the default. Leave blank for none.")
                }
            }

            Section("Defaults") {
                Stepper(value: $incrementDisplay, in: incrementRange, step: incrementStep) {
                    Text("Weight increment: \(UnitConversion.formatValue(incrementDisplay)) \(displayUnit)")
                }
                Stepper(value: $restSeconds, in: 30...600, step: 15) {
                    Text("Rest timer: \(restSeconds) s")
                }
            }
        }
        .navigationTitle(isEditing ? "Edit Exercise" : "New Exercise")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isEditing {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") { save() }
                    .disabled(!nameDecision.canSave)
            }
        }
        .onAppear(perform: load)
        .alert("Add options", isPresented: $showDimensionError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("A variation with a name needs at least one option (or clear its name to remove it).")
        }
        .alert("Rename a variation", isPresented: $showSameNameError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Two variations can't have the same name. Give each one its own name.")
        }
    }

    private func dimensionEditor(label: Binding<String>, options: Binding<String>, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Variation \(index) name (e.g. Stance)", text: label)
                .accessibilityLabel("Variation \(index) name")
            TextField("Options (comma or new line)", text: options, axis: .vertical)
                .accessibilityLabel("Variation \(index) options")
                .lineLimit(1...3)
        }
    }

    // MARK: Load + Save

    private func load() {
        if let ex = exercise {
            name = ex.name
            loadKindOption = LoadKindOption.from(loadKind: ex.loadKind) ?? .external
            incrementKg = ex.defaultIncrementKg
            restSeconds = ex.defaultRestSeconds
            referenceCount = (try? repo.referenceCount(forExerciseID: ex.id)) ?? 0
            let dims = ex.dimensions
            if dims.indices.contains(0) { dim1Label = dims[0].label; dim1Options = dims[0].options.joined(separator: ", ") }
            if dims.indices.contains(1) { dim2Label = dims[1].label; dim2Options = dims[1].options.joined(separator: ", ") }
        }
        // Display→kg at the view layer only: seed the stepper's display value from the kg default/stored.
        incrementDisplay = UnitConversion.toDisplay(incrementKg, unit: displayUnit)
    }

    private func save() {
        guard case .available(let trimmed) = nameDecision else { return }   // empty or taken → Save is disabled anyway
        // Dimensions are only editable when not frozen; validate the input either way (a frozen edit
        // won't touch them, but a clean parse keeps the create path honest). A frozen exercise skips the same-name
        // check: its stored variations can't be changed, and it must still be renamed and have its defaults set.
        let dimsResult = CustomExerciseInput.resolveDimensions([(dim1Label, dim1Options), (dim2Label, dim2Options)],
                                                               refusingSameNames: !frozen)
        let dims: [Dimension]
        switch dimsResult {
        case .failure(.labelWithoutOptions): showDimensionError = true; return
        case .failure(.sameName): showSameNameError = true; return
        case .success(let d): dims = d
        }
        // Convert the display increment back to kg (Architecture #4 — kg is the internal unit).
        let incKg = UnitConversion.fromDisplay(incrementDisplay, unit: displayUnit)
        do {
            if let ex = exercise {
                try WriteCommandExecutor(context: modelContext).renameCustomExercise(ex, to: trimmed, origin: .userUI)
                if !frozen {
                    // load type (UI-derived) + loadKind + dimensions — all editable at zero refs.
                    // `loadType` sets through the chokepoint WITHOUT its own save (Slice 2); the loadKind save
                    // that follows persists both — identical to the original inline write.
                    try WriteCommandExecutor(context: modelContext).setCustomExerciseLoadType(ex, to: loadKindOption.loadType, origin: .userUI)
                    try WriteCommandExecutor(context: modelContext).setCustomExerciseLoadKind(ex, to: loadKindOption.loadKind, origin: .userUI)
                    try WriteCommandExecutor(context: modelContext).setCustomExerciseDimensions(ex, to: dims, origin: .userUI)
                }
                try WriteCommandExecutor(context: modelContext).setCustomExerciseDefaults(ex, incrementKg: incKg, restSeconds: restSeconds, origin: .userUI)
            } else {
                try WriteCommandExecutor(context: modelContext).createCustomExercise(
                    name: trimmed, dimensions: dims,
                    loadType: loadKindOption.loadType, loadKind: loadKindOption.loadKind,
                    defaultIncrementKg: incKg, defaultRestSeconds: restSeconds, origin: .userUI)
            }
            ErrorReporter.shared.succeeded(FailureText.exerciseSave)
            dismiss()
        } catch {
            print("[FitLog] ⚠️ Failed to save custom exercise. Error: \(error)")
            ErrorReporter.shared.report(FailureText.exerciseSave)
        }
    }
}
