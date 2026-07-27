import SwiftUI
import SwiftData

struct FinishWorkoutSheet: View {
    let session: WorkoutSession
    /// Explicit "workout ended" signal — invoked by BOTH save and discard so the host
    /// (`ActiveWorkoutView`) can dismiss itself without inspecting `session.status` on a
    /// possibly-deleted model. Fired BEFORE any delete.
    let onEnded: () -> Void

    @Query private var allSets: [WorkoutSet]
    @State private var note: String = ""
    @State private var showDiscardConfirm = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    init(session: WorkoutSession, onEnded: @escaping () -> Void) {
        self.session = session
        self.onEnded = onEnded
        let sid = session.id
        _allSets = Query(filter: #Predicate<WorkoutSet> { $0.sessionID == sid })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Duration
                    summaryHeader

                    // Exercise chips
                    exerciseChips

                    // Notes
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        TextField("How did it go?", text: $note, axis: .vertical)
                            .lineLimit(3...6)
                            .padding(10)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(10)
                    }
                    .padding(.horizontal)

                    // Actions
                    VStack(spacing: 12) {
                        Button(action: saveWorkout) {
                            Text("Save Workout")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.horizontal)

                        Button("Discard Workout", role: .destructive) {
                            showDiscardConfirm = true
                        }
                        .padding(.bottom)
                    }
                }
                .padding(.top)
            }
            .navigationTitle("Finish Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .confirmationDialog(
                "Discard this workout?",
                isPresented: $showDiscardConfirm,
                titleVisibility: .visible
            ) {
                Button("Discard Workout", role: .destructive) { discardWorkout() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your sets won't appear in history or progress.")
            }
            .onAppear { note = session.note ?? "" }
        }
    }

    // MARK: - Sub-views

    private var summaryHeader: some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                statBlock(title: "Duration", value: formattedDuration)
                statBlock(title: "Working Sets", value: "\(workingSetCount)")
                statBlock(title: "Warmup Sets", value: "\(warmupSetCount)")
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
        .padding(.horizontal)
    }

    private func statBlock(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2)
                .fontWeight(.semibold)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var exerciseChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Exercises")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(exerciseSummaries, id: \.id) { summary in
                        VStack(spacing: 2) {
                            Text(summary.name)
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("\(summary.setCount) sets")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(20)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: - Computed

    private var workingSetCount: Int { allSets.filter { $0.setKind == "working" }.count }
    private var warmupSetCount: Int { allSets.filter { $0.setKind == "warmup" }.count }

    private var formattedDuration: String {
        let seconds = Int(Date().timeIntervalSince(session.startedAt))
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    private struct ExerciseSummary {
        let id: String
        let name: String
        let setCount: Int
    }

    private var exerciseSummaries: [ExerciseSummary] {
        let grouped = Dictionary(grouping: allSets) { $0.exerciseID }
        return grouped.map { id, sets in
            ExerciseSummary(
                id: id,
                name: ExerciseCatalog.exercise(id: id)?.name ?? id,
                setCount: sets.filter { $0.setKind == "working" }.count
            )
        }
        .sorted { $0.name < $1.name }
    }

    // MARK: - Actions

    private func saveWorkout() {
        session.finishedAt = Date()
        session.status = "finished"
        session.note = note.isEmpty ? nil : note
        try? modelContext.save()
        NotificationService.cancelStaleWorkoutAlert()
        NotificationService.cancelRestDoneAlert()
        onEnded()
        dismiss()
    }

    private func discardWorkout() {
        // Signal end BEFORE deleting, so the host never reads a deleted model's status.
        onEnded()
        try? repo.deleteSession(session)
        NotificationService.cancelStaleWorkoutAlert()
        NotificationService.cancelRestDoneAlert()
        dismiss()
    }
}
