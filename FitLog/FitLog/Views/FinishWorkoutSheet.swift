import SwiftUI
import SwiftData

struct FinishWorkoutSheet: View {
    let session: WorkoutSession
    /// Explicit "workout ended" signal — invoked by BOTH save and discard so the host
    /// (`ActiveWorkoutView`) can dismiss itself without inspecting `session.status` on a
    /// possibly-deleted model. Fired only AFTER the write succeeded, before `dismiss()`; a failed save or
    /// discard never fires it (LG18).
    let onEnded: () -> Void

    @Query private var allSets: [WorkoutSet]
    @State private var note: String = ""
    @FocusState private var noteFocused: Bool
    @State private var showDiscardConfirm = false
    @State private var showEmptyFinishConfirm = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    // Session-level voice note (schema v7). Own instances of the SHARED engine classes (the capture's
    // VoiceNoteRecorder, VoiceNotePlayer) — the sheet's audio is isolated from the logger's, so teardown here never
    // touches a per-variation recording/playback. The capture holds the stored recording's name and duration, like
    // `note` persisted to the session ON FINISH only (VN17).
    @State private var voiceNote = VoiceNoteSessionCapture()
    @State private var player = VoiceNotePlayer()
    @State private var pendingTranscript: String? = nil
    @State private var showReplaceConfirm = false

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
                            .accessibilityIdentifier("finishNoteField")
                            .padding(10)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(10)

                        // Session voice note: record / stop+timer / play-pause + duration / re-record
                        VoiceNoteControlRow(
                            audioKey: session.id.uuidString,
                            audioFilename: voiceNote.sessionAudioFilename,
                            audioDuration: voiceNote.sessionAudioDuration,
                            recorder: voiceNote.recorder,
                            player: player,
                            onStartRecord: { startSessionRecording() },
                            onStopRecord: { voiceNote.stopRecording() }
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
                    Button("Cancel") { player.stop(); voiceNote.wentAway(); dismiss() }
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
            .alert("Microphone access needed", isPresented: $voiceNote.microphoneNeeded) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(SettingsDirectionsCopy.microphoneOff)
            }
            .onAppear {
                note = session.note ?? ""
                voiceNote.opened(session, in: modelContext, screen: VoiceNoteSessionCapture.Screen(
                    noteText: { note },
                    showText: { note = $0 },
                    askToReplace: { pendingTranscript = $0; showReplaceConfirm = true }))
            }
            // Stop-on-leave (VN19): no playback and no recorder outlives the sheet (finish, discard, OR cancel); a
            // recording still running is dropped here — Save Workout has kept its own before. Independent of
            // `session.status` — does NOT regress the 2026-07-27 black-screen dismissal machinery.
            .onDisappear { player.stop(); voiceNote.wentAway() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { player.stop() }
                voiceNote.appMoved(to: phase)   // only the background stops a recording, and keeps it
            }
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

            // One chip per exercise, named as the session title names it (HI7), each counting its OWN exercise's
            // working and warm-up sets (`FinishWorkoutChips`, `SetFormatting.setCountText`). Left to right in the
            // order each exercise was first logged, warm-ups counted.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FinishWorkoutChips.chips(for: allSets)) { chip in
                        VStack(spacing: 2) {
                            Text(chip.name)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .accessibilityIdentifier("finishChipName-\(chip.id)")
                            Text(chip.countText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("finishChipCount-\(chip.id)")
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
        let recording = voiceNote.recordingToSave()   // first: one still running is stopped and stored (VN19)
        do {
            try WorkoutSessionWriteExecutor.make(modelContext, for: .finish).finishSession(
                session, note: note.isEmpty ? nil : note,
                audioPath: recording.filename, durationSec: recording.durationSec, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.workoutSave)
        } catch {
            // A failed save changes nothing (the executor puts the workout's fields back), so the workout goes on: no
            // end signal, and the sheet stays open with the typed note, the recording and the failure message, so a
            // second tap on Save Workout saves them.
            print("[FitLog] ⚠️ Finish-workout save failed: \(error)")
            ErrorReporter.shared.report(FailureText.workoutSave)
            return
        }
        voiceNote.saved()   // a transcript still on its way goes into the workout's note, if that is empty (VN17)
        // Signal end only once the finish is saved — still BEFORE dismiss() (LG18).
        // Both alerts are cancelled by the executor's finishSession after a successful save (follow-up aw).
        onEnded()
        dismiss()
    }

    private func discardWorkout() {
        // deleteSession deletes the session-note `.m4a` via the funnel (keyed by session id),
        // covering a recording that was made in this sheet then discarded — after its save succeeds.
        do {
            try WriteCommandExecutor(context: modelContext).deleteSession(session, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.workoutDiscard)
        } catch {
            // A failed discard changes nothing (the delete rolls back), so the workout goes on: no end
            // signal, and the sheet stays open with the failure message.
            print("[FitLog] ⚠️ Discard delete failed: \(error)")
            ErrorReporter.shared.report(FailureText.workoutDiscard)
            return
        }
        voiceNote.wentAway()
        // Signal end only once the discard is committed — still BEFORE dismiss(), so the host's
        // .onDisappear reads this flag and never a deleted model's status (LG18).
        onEnded()
        // Both alerts are cancelled by the executor's deleteSession after a successful save (follow-up aw).
        dismiss()
    }

    // MARK: - Session voice note (capture + playback)

    private func startSessionRecording() {
        Task { await voiceNote.startRecording() }
    }
}
