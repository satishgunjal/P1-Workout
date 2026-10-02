import SwiftUI
import SwiftData

/// One resolved routine entry handed to the logger as start-order intent (Build 2).
/// TRANSIENT — built at start time from a routine's `RoutineExercise` rows, passed into
/// `ActiveWorkoutView`, and never persisted on `WorkoutSession` (sets already carry their own
/// `exerciseID`/`variationKey`; the queue only seeds order).
struct RoutineQueueEntry: Equatable {
    let exerciseID: String
    let variationKey: String
}

/// Routines management (schema v8, Phase 2b — Build 1: CRUD only).
///
/// Pushed from Settings' existing NavigationStack (no new tab). Create / rename / delete /
/// reorder routines; each routine has an ordered entry list you can add to / remove from /
/// reorder. Empty routines are valid. There is deliberately NO "Start" action here —
/// start-from-routine is Build 2.
struct RoutinesView: View {
    @Query(sort: \Routine.sortOrder) private var routines: [Routine]
    @Query private var allEntries: [RoutineExercise]
    @Environment(\.modelContext) private var modelContext

    @State private var showCreate = false
    @State private var routineToDelete: Routine?

    var body: some View {
        Group {
            if routines.isEmpty {
                ContentUnavailableView {
                    Label("No Routines", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Create a routine to save an ordered list of exercises you do together.")
                } actions: {
                    Button("New Routine") { showCreate = true }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    ForEach(routines) { routine in
                        NavigationLink {
                            RoutineDetailView(routine: routine)
                        } label: {
                            routineRow(routine)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { routineToDelete = routine } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                    .onMove(perform: moveRoutines)
                }
            }
        }
        .navigationTitle("Routines")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !routines.isEmpty { EditButton() }
                Button { showCreate = true } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New Routine")
            }
        }
        // Unique names (LOCKED #13): the sheet blocks a taken name inline before Create can be tapped.
        .sheet(isPresented: $showCreate) {
            RoutineNameSheet(title: "New Routine", initialName: "", confirmLabel: "Create", excludingID: nil) { name in
                createRoutine(name)
            }
        }
        .alert("Delete Routine?", isPresented: deleteAlertBinding) {
            Button("Delete", role: .destructive) {
                if let r = routineToDelete {
                    do {
                        try WriteCommandExecutor(context: modelContext).deleteRoutine(r, origin: .userUI)
                    } catch {
                        print("[FitLog] ⚠️ Failed to delete routine. Error: \(error)")
                        ErrorReporter.shared.report("Couldn't delete — please try again")
                    }
                }
                routineToDelete = nil
            }
            Button("Cancel", role: .cancel) { routineToDelete = nil }
        } message: {
            Text("This permanently deletes “\(routineToDelete?.name ?? "")” and its exercises. Your workout history is not affected.")
        }
    }

    private func routineRow(_ routine: Routine) -> some View {
        let count = allEntries.filter { $0.routineID == routine.id }.count
        return VStack(alignment: .leading, spacing: 2) {
            Text(routine.name)
                .font(.body)
                .foregroundStyle(.primary)
            Text(count == 1 ? "1 exercise" : "\(count) exercises")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(get: { routineToDelete != nil }, set: { if !$0 { routineToDelete = nil } })
    }

    /// `name` is already trimmed and checked by `RoutineNameRule` (the sheet only calls back for an available name).
    private func createRoutine(_ name: String) {
        do {
            try WriteCommandExecutor(context: modelContext).createRoutine(name: name, origin: .userUI)
        } catch {
            print("[FitLog] ⚠️ Failed to create routine. Error: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
    }

    private func moveRoutines(from source: IndexSet, to destination: Int) {
        var ordered = routines
        ordered.move(fromOffsets: source, toOffset: destination)
        do {
            try WriteCommandExecutor(context: modelContext).reorderRoutines(ordered, origin: .userUI)
        } catch {
            print("[FitLog] ⚠️ Failed to reorder routines. Error: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
    }
}

// MARK: - Routine detail (entry list + add/remove/reorder)

struct RoutineDetailView: View {
    let routine: Routine
    @Query private var entries: [RoutineExercise]
    @Environment(\.modelContext) private var modelContext

    @State private var showExercisePicker = false
    @State private var pendingExercise: ExerciseDefinition?
    @State private var showRename = false

    init(routine: Routine) {
        self.routine = routine
        let rid = routine.id
        _entries = Query(
            filter: #Predicate<RoutineExercise> { $0.routineID == rid },
            sort: [SortDescriptor(\.orderIndex)]
        )
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("No Exercises", systemImage: "dumbbell")
                } description: {
                    Text("Add your first exercise to this routine.")
                } actions: {
                    Button("Add Exercise") { showExercisePicker = true }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    ForEach(entries) { entry in
                        entryRow(entry)
                    }
                    .onDelete(perform: removeEntries)
                    .onMove(perform: moveEntries)
                }
            }
        }
        .navigationTitle(routine.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !entries.isEmpty { EditButton() }
                Button { showExercisePicker = true } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add Exercise")
                Menu {
                    Button { showRename = true } label: {
                        Label("Rename Routine", systemImage: "pencil")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("routineMoreMenu")   // test hook only — label / visible UI unchanged
            }
        }
        .confirmationDialog("Add Exercise", isPresented: $showExercisePicker, titleVisibility: .visible) {
            ForEach(ExerciseCatalog.all) { ex in
                Button(ex.name) { pickExercise(ex) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $pendingExercise) { ex in
            VariationPickerSheet(exercise: ex) { attributes in
                let vk = VariationKeyGenerator.key(exerciseID: ex.id, attributes: attributes)
                do {
                    try WriteCommandExecutor(context: modelContext).addEntry(to: routine, exerciseID: ex.id, variationKey: vk, origin: .userUI)
                } catch {
                    print("[FitLog] ⚠️ Failed to add routine exercise. Error: \(error)")
                    ErrorReporter.shared.report("Couldn't save — please try again")
                }
            }
        }
        // Unique names (LOCKED #13): another routine's name is blocked inline; this routine's own name in a different
        // letter case is allowed (excluded by id).
        .sheet(isPresented: $showRename) {
            RoutineNameSheet(title: "Rename Routine", initialName: routine.name, confirmLabel: "Save",
                             excludingID: routine.id) { name in
                renameRoutine(name)
            }
        }
    }

    private func entryRow(_ entry: RoutineExercise) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(VariationFormatting.exerciseName(entry.exerciseID))
                .font(.body)
                .foregroundStyle(.primary)
            let subtitle = VariationFormatting.entrySubtitle(
                exerciseID: entry.exerciseID, variationKey: entry.variationKey)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Zero-dimension exercise (dip) → add immediately with the bare key; otherwise pick a variation.
    private func pickExercise(_ ex: ExerciseDefinition) {
        if ex.dimensions.isEmpty {
            let vk = VariationKeyGenerator.key(exerciseID: ex.id, attributes: [:])
            do {
                try WriteCommandExecutor(context: modelContext).addEntry(to: routine, exerciseID: ex.id, variationKey: vk, origin: .userUI)
            } catch {
                print("[FitLog] ⚠️ Failed to add routine exercise. Error: \(error)")
                ErrorReporter.shared.report("Couldn't save — please try again")
            }
        } else {
            pendingExercise = ex
        }
    }

    /// `name` is already trimmed and checked by `RoutineNameRule` (the sheet only calls back for an available name).
    private func renameRoutine(_ name: String) {
        do {
            try WriteCommandExecutor(context: modelContext).renameRoutine(routine, to: name, origin: .userUI)
        } catch {
            print("[FitLog] ⚠️ Failed to rename routine. Error: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
    }

    private func removeEntries(at offsets: IndexSet) {
        // Per-item try so one failure doesn't skip the rest (preserves the original independent-
        // delete semantics); surface once if any failed.
        var failed = false
        for i in offsets {
            do {
                try WriteCommandExecutor(context: modelContext).removeEntry(entries[i], origin: .userUI)
            } catch {
                print("[FitLog] ⚠️ Failed to remove routine entry. Error: \(error)")
                failed = true
            }
        }
        if failed { ErrorReporter.shared.report("Couldn't delete — please try again") }
    }

    private func moveEntries(from source: IndexSet, to destination: Int) {
        var ordered = entries
        ordered.move(fromOffsets: source, toOffset: destination)
        do {
            try WriteCommandExecutor(context: modelContext).reorderEntries(ordered, origin: .userUI)
        } catch {
            print("[FitLog] ⚠️ Failed to reorder routine entries. Error: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
    }
}

// MARK: - Variation picker (reuses the catalog dimensions + VariationKeyGenerator)

/// A compact per-dimension picker for adding a routine entry. Independent of the logger —
/// it reuses the catalog's `Dimension` list + `VariationKeyGenerator`, not `ActiveWorkoutView`.
struct VariationPickerSheet: View {
    let exercise: ExerciseDefinition
    let onAdd: ([String: String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var attributes: [String: String]

    init(exercise: ExerciseDefinition, onAdd: @escaping ([String: String]) -> Void) {
        self.exercise = exercise
        self.onAdd = onAdd
        _attributes = State(initialValue: Dictionary(
            uniqueKeysWithValues: exercise.dimensions.map { ($0.key, $0.defaultValue) }))
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(exercise.dimensions, id: \.key) { dim in
                    Picker(dim.label, selection: binding(for: dim)) {
                        ForEach(dim.options, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            .navigationTitle(exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") { onAdd(attributes); dismiss() }
                }
            }
        }
    }

    private func binding(for dim: Dimension) -> Binding<String> {
        Binding(
            get: { attributes[dim.key] ?? dim.defaultValue },
            set: { attributes[dim.key] = $0 }
        )
    }
}
