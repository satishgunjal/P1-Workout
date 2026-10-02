import SwiftUI
import SwiftData

/// The routines screen's name entry for CREATE and RENAME (2026-10-01 — replaces the two `.alert` text fields).
/// Routine names are unique (LOCKED, docs/features/routines.md #13): as the user types, the shared
/// `RoutineNameRule.decision` is re-evaluated against every routine, so a taken name shows an INLINE message and
/// disables the confirm button BEFORE the user taps — the user learns the name is taken instead of hitting an error
/// after. A sheet rather than an alert because an alert's message and button state do not reliably update while its
/// text field is being edited. Layout follows `CustomExerciseEditView` (Form + "Name" header + footer + Cancel/confirm toolbar).
struct RoutineNameSheet: View {
    let title: String
    let confirmLabel: String
    /// The routine being renamed (its own name in another letter case is not a conflict); nil for a create.
    let excludingID: UUID?
    let onSave: (String) -> Void

    @Query private var routines: [Routine]
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(title: String, initialName: String, confirmLabel: String, excludingID: UUID?,
         onSave: @escaping (String) -> Void) {
        self.title = title
        self.confirmLabel = confirmLabel
        self.excludingID = excludingID
        self.onSave = onSave
        _name = State(initialValue: initialName)
    }

    private var decision: RoutineNameRule.Decision {
        RoutineNameRule.decision(for: name, excludingID: excludingID, among: routines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("routineNameField")
                } header: {
                    // The same "Name" header as CustomExerciseEditView's Section("Name") — the explicit form, because
                    // the title-string initializer has no footer.
                    Text("Name")
                } footer: {
                    if case .taken(let existing) = decision {
                        Text(RoutineNameRule.takenMessage(existing: existing))
                            .accessibilityIdentifier("routineNameTakenMessage")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(confirmLabel) {
                        guard case .available(let trimmed) = decision else { return }
                        onSave(trimmed)
                        dismiss()
                    }
                    .disabled(!decision.canSave)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
