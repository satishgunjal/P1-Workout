import SwiftUI
import SwiftData

struct HistoryView: View {
    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "finished" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    )
    private var sessions: [WorkoutSession]

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    emptyState
                } else {
                    List(sessions) { session in
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            HistorySessionRow(session: session)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("History")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No Workouts Yet")
                .font(.title3)
                .fontWeight(.semibold)
            Text("Finished workouts will appear here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - HistorySessionRow

private struct HistorySessionRow: View {
    let session: WorkoutSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(formattedDate)
                .font(.subheadline)
                .fontWeight(.semibold)
            HStack(spacing: 12) {
                Text(formattedDuration)
                if let note = session.note, !note.isEmpty {
                    Text("·")
                    Text(note)
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .none
        return formatter.string(from: session.startedAt)
    }

    private var formattedDuration: String {
        guard let end = session.finishedAt else { return "" }
        let s = Int(end.timeIntervalSince(session.startedAt))
        let h = s / 3600
        let m = (s % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}

// MARK: - SessionDetailView

struct SessionDetailView: View {
    let session: WorkoutSession

    @Query private var sets: [WorkoutSet]
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @State private var isEditingNote = false
    @State private var noteText = ""

    @Environment(\.modelContext) private var modelContext

    init(session: WorkoutSession) {
        self.session = session
        let sid = session.id
        _sets = Query(
            filter: #Predicate<WorkoutSet> { $0.sessionID == sid },
            sort: [SortDescriptor(\.orderIndex)]
        )
    }

    var body: some View {
        List {
            Section("Summary") {
                LabeledContent("Date", value: formattedDate)
                LabeledContent("Duration", value: formattedDuration)
                LabeledContent("Working Sets", value: "\(sets.filter { $0.setKind == "working" }.count)")
                noteRow
            }

            ForEach(groupedByVariation, id: \.variationKey) { group in
                Section(group.sectionTitle) {
                    ForEach(group.sets) { set in
                        HStack {
                            Text("#\(set.orderIndex)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .leading)

                            if let load = set.externalLoadKg {
                                Text(formatWeight(load))
                                    .fontWeight(.medium)
                            }
                            Text("× \(set.reps) reps")
                                .foregroundStyle(.secondary)

                            Spacer()

                            if set.setKind == "warmup" {
                                Text("W")
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.2))
                                    .cornerRadius(4)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(formattedDate)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isEditingNote {
                    Button("Save") { saveNote() }
                        .fontWeight(.semibold)
                } else {
                    Button("Edit Note") { beginEditingNote() }
                }
            }
        }
        .sheet(isPresented: $isEditingNote) {
            NavigationStack {
                Form {
                    Section("Workout Note") {
                        TextField("Add a note…", text: $noteText, axis: .vertical)
                            .lineLimit(4...8)
                    }
                }
                .navigationTitle("Edit Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { isEditingNote = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Save") { saveNote() }
                            .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var noteRow: some View {
        HStack {
            Text("Notes")
                .foregroundStyle(.primary)
            Spacer()
            if let note = session.note, !note.isEmpty {
                Text(note)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            } else {
                Text("Add a note")
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { beginEditingNote() }
    }

    private func beginEditingNote() {
        noteText = session.note ?? ""
        isEditingNote = true
    }

    private func saveNote() {
        session.note = noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : noteText
        try? modelContext.save()
        isEditingNote = false
    }

    // MARK: - Computed

    private struct VariationGroup {
        let variationKey: String
        let sectionTitle: String
        let sets: [WorkoutSet]
    }

    private var groupedByVariation: [VariationGroup] {
        // Preserve the order variations first appeared (by lowest orderIndex)
        var seen = Set<String>()
        let uniqueKeys = sets
            .map { $0.variationKey }
            .filter { seen.insert($0).inserted }

        return uniqueKeys.map { vk in
            let groupSets = sets.filter { $0.variationKey == vk }
            let first = groupSets.first
            let exerciseName = ExerciseCatalog.exercise(id: first?.exerciseID ?? "")?.name ?? (first?.exerciseID ?? vk)
            let subtitle = variationSubtitle(for: first)
            let title = subtitle.isEmpty ? exerciseName : "\(exerciseName) — \(subtitle)"
            return VariationGroup(variationKey: vk, sectionTitle: title, sets: groupSets)
        }
    }

    private func variationSubtitle(for set: WorkoutSet?) -> String {
        guard let set else { return "" }
        var parts: [String] = []
        if let angle = set.angle { parts.append(angle) }
        if let variation = set.variation { parts.append(variation) }
        if let position = set.position { parts.append(position) }
        if let grip = set.grip { parts.append(grip) }
        if let equipment = set.equipment { parts.append(equipment) }
        return parts.joined(separator: " / ")
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter.string(from: session.startedAt)
    }

    private var formattedDuration: String {
        guard let end = session.finishedAt else { return "—" }
        let s = Int(end.timeIntervalSince(session.startedAt))
        let h = s / 3600
        let m = (s % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }

    private func formatWeight(_ kg: Double) -> String {
        UnitConversion.formatWeight(kg, unit: displayUnit)
    }
}
