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
    @FocusState private var noteFocused: Bool
    @State private var showDiscardConfirm = false
    @State private var showEmptyFinishConfirm = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    // Session-level voice note (schema v7). Own instances of the SHARED engine classes
    // (VoiceNoteRecorder/VoiceNotePlayer) — the sheet's audio is isolated from the logger's,
    // so teardown here never touches a per-variation recording/playback.
    @State private var recorder = VoiceNoteRecorder()
    @State private var player = VoiceNotePlayer()
    // Audio held in local state (like `note`) and persisted to the session ON FINISH only.
    @State private var sessionAudioFilename: String? = nil
    @State private var sessionAudioDuration: Double? = nil
    @State private var pendingTranscript: String? = nil
    @State private var showReplaceConfirm = false
    @State private var showMicDeniedAlert = false

    /// The recorder/player identity for the session note (distinct from any variationKey).
    private var audioKey: String { session.id.uuidString }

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
                            .focused($noteFocused)
                            .padding(10)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(10)

                        // Session voice note: record / stop+timer / play-pause + duration / re-record
                        VoiceNoteControlRow(
                            audioKey: audioKey,
                            audioFilename: sessionAudioFilename,
                            audioDuration: sessionAudioDuration,
                            recorder: recorder,
                            player: player,
                            onStartRecord: { startSessionRecording() },
                            onStopRecord: { stopSessionRecording() }
                        )
                    }
                    .padding(.horizontal)

                    // Actions
                    VStack(spacing: 12) {
                        Button(action: saveTapped) {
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Finish Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                // Keyboard dismissal for the note field (the keyboard otherwise covers it,
                // with no escape). Resigns focus only — never touches dismiss()/workoutEnded/
                // .onDisappear, so the 2026-07-27 black-screen machinery is untouched.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { noteFocused = false }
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
            // SOFT empty-finish rule: an empty "Save" offers the CHOICE (finish anyway / discard) rather than
            // finishing an empty workout silently. A non-empty Save skips this and saves as before.
            .confirmationDialog(
                "This workout is empty",
                isPresented: $showEmptyFinishConfirm,
                titleVisibility: .visible
            ) {
                Button("Finish anyway") { saveWorkout() }
                Button("Discard", role: .destructive) { discardWorkout() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Nothing was logged. Finish it anyway, or discard it?")
            }
            .alert("Replace note text?", isPresented: $showReplaceConfirm, presenting: pendingTranscript) { t in
                Button("Replace", role: .destructive) { note = t; pendingTranscript = nil }
                Button("Keep current", role: .cancel) { pendingTranscript = nil }
            } message: { _ in
                Text("This workout already has a note. Replace it with the transcription?")
            }
            .alert("Microphone access needed", isPresented: $showMicDeniedAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Turn on Microphone for FitLog in Settings to record a voice note.")
            }
            .onAppear {
                note = session.note ?? ""
                sessionAudioFilename = session.audioPath
                sessionAudioDuration = session.durationSec
            }
            // Stop-on-leave: stop recording AND playback whenever the sheet dismisses
            // (finish, discard, OR cancel). Independent of `session.status` — does NOT
            // regress the 2026-07-27 black-screen dismissal machinery.
            .onDisappear { teardownAudio() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { teardownAudio() } }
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
                            Text(SetFormatting.setCountLabel(summary.setCount))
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

    /// One chip per exercise: its name and the variation parts all its sets share — the session title's rule (HI7,
    /// `VariationFormatting.sessionExerciseEntries`, over ALL the session's sets). Still sorted by the bare exercise
    /// name, and still counting working sets (both known issue (cc)).
    private var exerciseSummaries: [ExerciseSummary] {
        let grouped = Dictionary(grouping: allSets) { $0.exerciseID }
        let labels = Dictionary(
            VariationFormatting.sessionExerciseEntries(allSets).map { ($0.exerciseID, $0.label) },
            uniquingKeysWith: { first, _ in first })
        let bareName: (String) -> String = { ExerciseCatalog.exercise(id: $0)?.name ?? $0 }
        let sorted: [(key: String, value: [WorkoutSet])] = grouped.sorted { bareName($0.key) < bareName($1.key) }
        return sorted.map { id, sets in
            ExerciseSummary(
                id: id,
                name: labels[id] ?? bareName(id),
                setCount: sets.filter { $0.setKind == "working" }.count
            )
        }
    }

    // MARK: - Actions

    /// SOFT empty-finish gate for "Save": an EMPTY session opens the choice dialog instead of saving silently;
    /// a non-empty session saves as before. Uses the SHARED repository helper so the check never diverges from
    /// the Today and agent surfaces.
    private func saveTapped() {
        if WorkoutRepository(context: modelContext).isSessionEmpty(session) {
            showEmptyFinishConfirm = true
        } else {
            saveWorkout()
        }
    }

    private func saveWorkout() {
        // Persist the note text AND the session voice note together (on-finish only). Audio-aware
        // mirror of the ExerciseNote rule: the audio persists even when the text is empty (a
        // voice-only session note); an empty text with no audio simply stores nil note.
        do {
            try WriteCommandExecutor(context: modelContext).finishSession(
                session, note: note.isEmpty ? nil : note,
                audioPath: sessionAudioFilename, durationSec: sessionAudioDuration, origin: .userUI)
        } catch {
            print("[FitLog] ⚠️ Finish-workout save failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }
        // Both alerts are cancelled by the executor's finishSession after a successful save (follow-up aw).
        onEnded()
        dismiss()
    }

    private func discardWorkout() {
        // deleteSession deletes the session-note `.m4a` via the funnel (keyed by session id),
        // covering a recording that was made in this sheet then discarded — after its save succeeds.
        do {
            try WriteCommandExecutor(context: modelContext).deleteSession(session, origin: .userUI)
        } catch {
            // A failed discard changes nothing (the delete rolls back), so the workout goes on: no end
            // signal, and the sheet stays open with the failure message.
            print("[FitLog] ⚠️ Discard delete failed: \(error)")
            ErrorReporter.shared.report("Couldn't discard — please try again")
            return
        }
        // Signal end only once the discard is committed — still BEFORE dismiss(), so the host's
        // .onDisappear reads this flag and never a deleted model's status (LG18).
        onEnded()
        // Both alerts are cancelled by the executor's deleteSession after a successful save (follow-up aw).
        dismiss()
    }

    // MARK: - Session voice note (capture + playback)

    private func startSessionRecording() {
        Task {
            let ok = await recorder.startRecording(for: audioKey)
            if !ok { showMicDeniedAlert = true }
        }
    }

    private func stopSessionRecording() {
        guard recorder.activeKey == audioKey else { return }
        Task {
            guard let result = await recorder.stopRecording() else { return }
            attachSessionRecording(result)
        }
    }

    /// Move the recording into `VoiceNotes/<session.id>.m4a` (replacing any prior take in one step,
    /// never deleting it first), reflect it in local state, and apply the transcript to `note`. Persistence of
    /// `session.audioPath`/`durationSec` happens on Save (`saveWorkout`).
    private func attachSessionRecording(_ rec: VoiceNoteRecorder.Recording) {
        // The replace/move + `.complete` file protection are centralized in VoiceNoteStore.store(_:as:):
        // a re-record replaces the prior take in one step, so a failed write keeps it (VN4, (dc)).
        let filename = VoiceNoteStore.filename(for: session.id)
        do {
            try VoiceNoteStore.store(tempURL: rec.tempURL, as: filename)
            sessionAudioFilename = filename
            sessionAudioDuration = rec.duration
        } catch {
            // The temp file is placeRecording's to keep or remove (it keeps it if it may be the only copy) —
            // never deleted here. Nothing else changes: the prior take, filename and duration stay as they were.
            print("[FitLog] ⚠️ Session voice-note audio write failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")   // the recording is user data
            return
        }

        guard let transcript = rec.transcript?.trimmingCharacters(in: .whitespacesAndNewlines),
              !transcript.isEmpty else { return }
        if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            note = transcript
        } else {
            pendingTranscript = transcript
            showReplaceConfirm = true
        }
    }

    private func teardownAudio() {
        recorder.cancel()   // discard any in-flight session recording
        player.stop()
    }
}
