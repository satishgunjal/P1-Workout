import SwiftUI
import SwiftData

/// The Settings "Coach Memory" list (agent-layer #17, Phase 5.2 Build 9a).
///
/// Every durable fact Coach knows, visible and individually editable and deletable — because a stored
/// fact reaches every prompt, and a wrong one has no other escape (#17). Pushed from Settings' existing
/// NavigationStack, mirroring `CustomExercisesView` / `RoutinesView`.
///
/// It holds an `AgentMemoryListModel` rather than a `@Query`: the model updates the visible list ONLY
/// after a store write succeeds (the rating-control discipline), so a failed save never shows a fact
/// that vanishes on reopen. `@State` here is fine — unlike Coach's model (L17), this screen owns no
/// in-flight work that must survive its own dismissal.
///
/// **PROVENANCE IS NOT SHOWN in 9a — a deliberate choice.** Every entry a user can create here is
/// `.userStated`, so a "you said this" label would be identical on every row and carry no information.
/// The distinction only becomes meaningful when the agent can propose a memory (`.confirmedProposal`,
/// Build 9b's card); the row gains a provenance marker THEN, when there is a difference to show.
struct AgentMemoryView: View {
    @State private var model: AgentMemoryListModel

    @State private var showAdd = false
    @State private var draft = ""
    @State private var editing: AgentMemoryListModel.Item?

    /// Built with the parent's `modelContext`. `State(initialValue:)` runs its closure once, so the
    /// model is created a single time for the pushed screen, not on every re-render.
    init(context: ModelContext) {
        _model = State(initialValue: AgentMemoryListModel(context: context))
    }

    var body: some View {
        Group {
            if model.items.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        ForEach(model.items) { row($0) }
                            .onDelete { model.delete(atOffsets: $0) }
                    } footer: {
                        Text("Coach uses these on every question. Swipe to delete, or tap to edit.")
                    }
                }
            }
        }
        .navigationTitle("Coach Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { draft = ""; showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add Memory")
            }
        }
        .sheet(isPresented: $showAdd) {
            editSheet(title: "Add Memory", text: $draft) {
                model.add(draft)
                showAdd = false
            }
        }
        .sheet(item: $editing) { item in
            // Seed the editor from the tapped row; `editing` is the sheet's identity, so a fresh buffer
            // rides in with it.
            EditMemorySheet(initialText: item.text) { newText in
                model.rename(item.id, to: newText)
                editing = nil
            } onCancel: { editing = nil }
        }
    }

    // MARK: Empty state (the normal case — most users store nothing)

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Memory Yet", systemImage: "brain")
        } description: {
            Text("Tell Coach something to remember on every question — a training style, an old injury, "
                + "or a standing “never suggest” — and it will use it in every answer.")
        } actions: {
            Button("Add Memory") { draft = ""; showAdd = true }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: Row

    private func row(_ item: AgentMemoryListModel.Item) -> some View {
        Button { editing = item } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.text)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text("Added \(item.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("agentMemoryRow")
    }

    // MARK: Add editor (a lightweight inline sheet)

    private func editSheet(title: String, text: Binding<String>,
                           onSave: @escaping () -> Void) -> some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Something for Coach to remember", text: text, axis: .vertical)
                        .lineLimit(2...5)
                        .accessibilityIdentifier("agentMemoryField")
                } footer: {
                    Text("A fact you state here is stored as your own words and sent to Coach on every "
                        + "question.")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { showAdd = false } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save", action: onSave)
                        .disabled(text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// The edit sheet — its own view so it carries a fresh `@State` buffer seeded from the tapped row. A
/// shared draft on the parent would leak the last add's text into an edit.
private struct EditMemorySheet: View {
    @State private var text: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    init(initialText: String, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        _text = State(initialValue: initialText)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Something for Coach to remember", text: $text, axis: .vertical)
                        .lineLimit(2...5)
                        .accessibilityIdentifier("agentMemoryField")
                }
            }
            .navigationTitle("Edit Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel", action: onCancel) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { onSave(text) }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
