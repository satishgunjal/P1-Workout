import SwiftUI
import SwiftData
import UIKit

/// Which exercise the logger seeds on when it opens/resumes. The STORE is the source of truth on open: an
/// active session with logged sets (from the logger OR the agent) seeds on its MOST-RECENT set's exercise, so
/// a set the agent logged to another exercise is visible on Resume. A session with no sets falls back to the
/// last-selected / default. One-shot per presentation (`alreadySeeded`), so a mid-session tap is never
/// overridden on a later re-appear. Pure + testable — the view holds the lifecycle, this holds the decision.
enum LoggerResumeSeed {
    static func exerciseIDToSeed(alreadySeeded: Bool, mostRecentSetExerciseID: String?,
                                 lastExerciseID: String) -> String? {
        guard !alreadySeeded else { return nil }   // already seeded this presentation → do not re-seed
        if let recent = mostRecentSetExerciseID, !recent.isEmpty { return recent }
        return lastExerciseID.isEmpty ? ExerciseCatalog.defaultExerciseID : lastExerciseID
    }

    /// The current-VARIATION attributes to seed for the just-seeded exercise (Issue 3): the seeded exercise's
    /// MOST-RECENT logged set, mapped `variationKey` → display attributes via `VariationFormatting.attributes`
    /// (the catalog-driven inverse of `VariationKeyGenerator`). Derived from the variationKey — NOT the set's
    /// `attributes` dict — so it is robust for OLD agent sets that stored empty attributes. `nil` = keep the
    /// exercise defaults (no logged set for that exercise, or a zero-dimension exercise like dip). `sessionSets`
    /// is orderIndex-ascending, so `.last(where:)` is the most recent.
    static func variationAttributesToSeed(seedExerciseID: String, sessionSets: [WorkoutSet]) -> [String: String]? {
        guard let recent = sessionSets.last(where: { $0.exerciseID == seedExerciseID }) else { return nil }
        let attrs = VariationFormatting.attributes(exerciseID: seedExerciseID, variationKey: recent.variationKey)
        return attrs.isEmpty ? nil : attrs
    }
}

/// The logger's ONE representation of the current variation (2026-10-01). Before this, the logger kept two: what
/// it DISPLAYED (`selectedAttributes[key] ?? default`) and what it WROTE (the raw dictionary). A seed parsed by the
/// lenient `VariationFormatting.attributes` DROPS a missing dimension, so a stored `pull_up|grip_width=wide`
/// seeded `{grip_width: Wide}` — the pickers showed "Wide · Neutral" while the key `pull_up|grip_width=wide` was
/// saved into a separate history bucket. Now every assignment of the logger's choices goes through `completed`, so
/// the dictionary ALWAYS holds exactly the exercise's dimensions, each a real option: a missing one gets its
/// default. The logger is a SCREEN that shows the choice, so filling a default is allowed (the amended LOCKED rule,
/// docs/features/exercise-catalog.md) — the user sees it on the pickers before logging. Pure + testable
/// (`LoggerVariationChoicesTests`); the view cannot be unit-tested.
enum LoggerVariationChoices {

    /// `choices` completed against `exercise`'s dimensions: each dimension keeps its supplied value when that value
    /// is one of its options (compared in the generator's normalized form, stored as the option's display form),
    /// else takes its `defaultValue`. Keys that are not this exercise's dimensions are dropped. A zero-dimension
    /// exercise (dip) → `[:]` (its key is the bare id).
    static func completed(_ choices: [String: String], for exercise: ExerciseDefinition) -> [String: String] {
        var result: [String: String] = [:]
        for dim in exercise.dimensions {
            let supplied = choices[dim.key].map(VariationKeyGenerator.normalizeValue)
            result[dim.key] = dim.options.first { VariationKeyGenerator.normalizeValue($0) == supplied } ?? dim.defaultValue
        }
        return result
    }

    /// Look the exercise up (bundled + custom, incl. archived). An unknown id → `[:]`.
    static func completed(_ choices: [String: String], exerciseID: String) -> [String: String] {
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else { return [:] }
        return completed(choices, for: exercise)
    }

    /// The values the logger DISPLAYS for `choices`, in catalog dimension order — the chip ("WIDE OVERHAND") and
    /// the summary ("Wide · Overhand") read this. Over a completed dictionary the default fallback never fires.
    static func displayed(_ choices: [String: String], for exercise: ExerciseDefinition) -> [String] {
        exercise.dimensions.map { choices[$0.key] ?? $0.defaultValue }
    }
}

struct ActiveWorkoutView: View {
    let session: WorkoutSession
    /// TRANSIENT start-order intent (Build 2). Empty for a normal start. Seeds the FIRST exercise
    /// on appear and drives the optional "next in routine" cue — it seeds ORDER, never restricts:
    /// the picker still jumps anywhere, and advancing goes through the `selectExercise` choke point.
    /// Not persisted (sets carry their own exerciseID/variationKey).
    let routineQueue: [RoutineQueueEntry]

    @Query private var allSessionSets: [WorkoutSet]

    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @AppStorage(UserDefaultsKeys.lastSelectedExerciseID) private var lastExerciseID: String = ExerciseCatalog.defaultExerciseID
    @AppStorage(UserDefaultsKeys.barWeightKg) private var barWeightKg: Double = UserDefaultsKeys.defaultBarWeightKg

    @State private var selectedExerciseID: String = ExerciseCatalog.defaultExerciseID
    /// The logger's ONE representation of the current variation — ALWAYS complete for the selected exercise (every
    /// dimension present, each a real option). Assigned ONLY through `setChoices(_:)` (a plain function, not a
    /// `didSet` — SwiftUI `@State` does not reliably fire one), so a partial dictionary is unrepresentable here.
    /// Starts COMPLETE for the default exercise (not `[:]`), so even the first render, before `.onAppear` seeds,
    /// never shows one variation while keying another. See `LoggerVariationChoices` + docs/features/logger.md.
    @State private var selectedAttributes: [String: String] =
        LoggerVariationChoices.completed([:], exerciseID: ExerciseCatalog.defaultExerciseID)
    @State private var inputWeightDisplay: Double = 0.0
    @State private var weightText: String = "0"
    @State private var inputStackPosition: Int = 1     // v10/Build 3d: .stack entry (ordinal, min 1)
    @State private var inputBandLabel: String = ""     // v10/Build 3d: .band entry (free text)
    @State private var inputReps: Int = 5
    @State private var inputSetKind: String = "working"
    @State private var inputRIR: Int? = nil           // edit-only; nil = "not recorded" (≠ 0)
    @State private var contextSets: [WorkoutSet] = []
    @State private var contextDate: Date? = nil       // date of the last-time session (variation recap)
    @State private var contextStartedAt: Date? = nil  // its START — the "Last time" block's heading
    @State private var contextNote: String? = nil     // its per-exercise text note, if any
    @State private var editingSet: WorkoutSet? = nil

    // Per-variation note dictionaries (keyed by variationKey)
    @State private var noteTexts: [String: String] = [:]
    @State private var noteEntities: [String: ExerciseNote] = [:]
    @FocusState private var focusedNoteKey: String?
    @State private var showFinishSheet = false
    /// Set by the finish sheet (save OR discard) so we dismiss on an explicit end intent,
    /// never by reading `session.status` off a possibly-deleted model.
    @State private var workoutEnded = false
    @State private var showExercisePicker = false
    @State private var showVariationSheet = false
    @State private var setToDelete: WorkoutSet? = nil
    @State private var showDeleteConfirm = false
    @State private var variationSheetContentHeight: CGFloat = 320
    // Issue 2: direct-edit the SIGNED load on bodyweight lifts (mode selector + positive magnitude).
    @State private var showLoadEditor = false
    @State private var editorMode: BodyweightLoadInput.Mode = .bodyweight
    @State private var editorMagnitudeText = ""
    /// Foreground rest-end cue (Notifications Stage 2): fire the haptic + card pulse exactly
    /// once per rest period. `restCueFiredFor` holds the `restEndsAt` we already fired for;
    /// `restPulse` drives the one-shot scale animation.
    @State private var restCueFiredFor: Date? = nil
    /// Position within `routineQueue` for the optional "next in routine" cue. Transient; seeded
    /// entry is index 0. `didSeedFromRoutine` guards the one-shot initial seed within an instance.
    @State private var queueIndex: Int = 0
    @State private var didSeedFromRoutine = false
    /// One-shot guard for the resume/open exercise seed — so the store-derived seed runs ONCE per
    /// presentation and a mid-session tap to another exercise is never overridden on a later re-appear.
    @State private var didSeedInitialExercise = false

    // Voice notes (schema v6). Capture: one recording at a time. Playback: one shared player.
    @State private var recorder = VoiceNoteRecorder()
    @State private var player = VoiceNotePlayer()
    @State private var pendingTranscript: (vk: String, text: String)? = nil
    @State private var showReplaceConfirm = false
    @State private var showMicDeniedAlert = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var restPulse = false

    @FocusState private var isWeightFocused: Bool
    @FocusState private var isLoadMagnitudeFocused: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    init(session: WorkoutSession, routineQueue: [RoutineQueueEntry] = []) {
        self.session = session
        self.routineQueue = routineQueue
        let sid = session.id
        _allSessionSets = Query(
            filter: #Predicate<WorkoutSet> { $0.sessionID == sid },
            sort: [SortDescriptor(\.orderIndex)]
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if session.restEndsAt != nil && editingSet == nil {
                    restCard
                        .padding([.horizontal, .top])
                }
                ScrollView {
                    VStack(spacing: 14) {
                        exercisePickerRow
                        routineNextCue
                        if hasDimensions { variationChip }
                        lastTimeBlock
                        inputCard
                        if !loggedVariationGroups.isEmpty { exerciseTotalsStrip }
                        ForEach(loggedVariationGroups, id: \.variationKey) { group in
                            LoggerVariationCard(
                                variationKey: group.variationKey,
                                sets: group.sets,
                                bodyweightKg: session.bodyweightKg,
                                displayUnit: displayUnit,
                                editingSetID: editingSet?.id,
                                noteText: noteBinding(for: group.variationKey),
                                focusedNoteKey: $focusedNoteKey,
                                audioFilename: noteEntities[group.variationKey]?.audioPath,
                                audioDuration: noteEntities[group.variationKey]?.durationSec,
                                recorder: recorder,
                                player: player,
                                onStartRecord: { startVoiceRecording(for: group.variationKey) },
                                onStopRecord: { stopVoiceRecording() },
                                onTapSet: beginEditing,
                                // Issue 3: the per-row trash control deletes IMMEDIATELY (no confirm —
                                // a logged set is quick to re-add). Routes to the same `deleteSet`
                                // (rest-teardown + CRUD toast) as the edit-mode Delete, just without the
                                // confirmationDialog. The edit-mode Delete button KEEPS its confirm.
                                onDeleteSet: { s in deleteSet(s) }
                            )
                            .id(group.variationKey)
                        }
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { player.stop(); flushAllNotes(); dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(sessionElapsedString(at: context.date))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish") { player.stop(); flushAllNotes(); showFinishSheet = true }
                        .fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isWeightFocused = false
                        focusedNoteKey = nil
                    }
                }
            }
            .confirmationDialog("Select Exercise", isPresented: $showExercisePicker, titleVisibility: .visible) {
                ForEach(ExerciseCatalog.all.sorted { $0.sortOrder < $1.sortOrder }) { exercise in
                    Button(exercise.name) { selectExercise(exercise) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showVariationSheet) { variationSheet }
            .sheet(isPresented: $showLoadEditor) { loadEditorSheet }
            .sheet(isPresented: $showFinishSheet) {
                FinishWorkoutSheet(session: session, onEnded: { workoutEnded = true })
                    .onDisappear {
                        // Finish AND discard both flip `workoutEnded` before the sheet dismisses
                        // (discard only once its delete is committed) — so we never read a
                        // (possibly-deleted) model's status.
                        if workoutEnded { dismiss() }
                    }
            }
            .confirmationDialog(
                "Delete this set?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let set = setToDelete { deleteSet(set) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Replace note text?", isPresented: $showReplaceConfirm, presenting: pendingTranscript) { pending in
                Button("Replace", role: .destructive) {
                    noteTexts[pending.vk] = pending.text
                    noteEntities[pending.vk]?.text = pending.text
                    do {
                        try modelContext.save()
                    } catch {
                        print("[FitLog] ⚠️ Note replace save failed: \(error)")
                        ErrorReporter.shared.report("Couldn't save — please try again")
                    }
                    pendingTranscript = nil
                }
                Button("Keep current", role: .cancel) { pendingTranscript = nil }
            } message: { _ in
                Text("This set already has a note. Replace it with the transcription?")
            }
            .alert("Microphone access needed", isPresented: $showMicDeniedAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Turn on Microphone for FitLog in Settings to record a voice note.")
            }
            .task(id: currentVariationKey) {
                await refreshDefaults()
            }
            .task(id: selectedExerciseID) {
                loadAllNotes()
            }
            .onChange(of: focusedNoteKey) { oldKey, _ in
                if let old = oldKey { saveNote(for: old) }
            }
            .onAppear {
                // Seed from the routine's first entry ONLY on a fresh (no sets logged) start —
                // so a resume after logging falls back to the normal lastExerciseID seed and never
                // re-jumps to the routine's first exercise. Advancing/selecting always goes through
                // the existing selectExercise choke point (audio-stop hook etc. fire unchanged).
                if !routineQueue.isEmpty, allSessionSets.isEmpty, !didSeedFromRoutine {
                    didSeedFromRoutine = true
                    didSeedInitialExercise = true
                    queueIndex = 0
                    selectQueueEntry(routineQueue[0], clearRest: false)
                    return
                }
                // Resume/open seed (one-shot per presentation): prefer the session's MOST-RECENT logged set's
                // exercise (the store is the source of truth on open — so a set logged via the agent shows),
                // falling back to lastExerciseID / default for a session with no sets yet. A later re-appear
                // does NOT re-seed, so a mid-session tap to another exercise is preserved.
                guard let seedID = LoggerResumeSeed.exerciseIDToSeed(
                    alreadySeeded: didSeedInitialExercise,
                    mostRecentSetExerciseID: allSessionSets.last?.exerciseID,
                    lastExerciseID: lastExerciseID) else { return }
                didSeedInitialExercise = true
                if let exercise = ExerciseCatalog.exercise(id: seedID) {
                    selectExercise(exercise, clearRest: false)
                    // Issue 3: also seed the current VARIATION from the seeded exercise's MOST-RECENT logged set,
                    // so an agent-logged variation shows in the selector (selectExercise reset attributes to the
                    // exercise defaults). Derived from the set's variationKey (robust for OLD agent sets whose
                    // attributes are empty); nil = keep the defaults. One-shot with the exercise seed — a later
                    // mid-session variation switch is preserved (not re-seeded).
                    if let attrs = LoggerResumeSeed.variationAttributesToSeed(
                        seedExerciseID: seedID, sessionSets: allSessionSets) {
                        setChoices(attrs)   // completed — a partial seed can no longer split display from write
                    }
                } else if let first = ExerciseCatalog.all.min(by: { $0.sortOrder < $1.sortOrder }) {
                    selectExercise(first, clearRest: false)
                }
            }
            // Stop-on-leave: playback must never outlive the screen that owns it.
            .onChange(of: currentVariationKey) { _, _ in player.stop() }   // variation/exercise switch
            .onChange(of: scenePhase) { _, phase in if phase != .active { player.stop() } }  // backgrounding
            .onDisappear { player.stop() }   // view teardown
        }
    }

    // MARK: - Exercise picker

    private var exercisePickerRow: some View {
        Button { showExercisePicker = true } label: {
            HStack {
                Text(currentExercise?.name ?? "Select Exercise")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Variation chip + sheet

    private var variationChip: some View {
        Button { showVariationSheet = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline)
                Text(variationSummary)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Text("Change")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private var variationSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(dimensions) { dim in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(dim.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(dim.label, selection: attributeBinding(for: dim.key, default: dim.defaultValue)) {
                            ForEach(dim.options, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Divider()

                variationRecap

                Button { showVariationSheet = false } label: {
                    Text("Done").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding()
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: SheetHeightKey.self, value: proxy.size.height)
                }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text("Change Variation")
                            .font(.headline)
                        Text(variationSheetSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onPreferenceChange(SheetHeightKey.self) { variationSheetContentHeight = $0 }
        // Fitted height: content + nav bar, so Done sits just below the recap.
        .presentationDetents([.height(variationSheetContentHeight + 56)])
        .presentationDragIndicator(.visible)
    }

    private var variationSheetSubtitle: String {
        let name = currentExercise?.name ?? "Exercise"
        let dims = dimensions.map { $0.label.lowercased() }.joined(separator: " and ")
        return dims.isEmpty ? name : "\(name) · pick \(dims)"
    }

    // Last-time recap for the currently selected variation (refreshed with currentVariationKey).
    private var variationRecap: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LAST TIME · \(variationComboUppercased)")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            if contextSets.isEmpty {
                Text("No history for this variation yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6]))
                            .foregroundStyle(.tertiary)
                    )
            } else {
                if let date = contextDate {
                    Text(recapDateLabel(date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(SetFormatting.recap(contextSets, displayUnit: displayUnit))
                    .font(.subheadline)
                    .fontWeight(.medium)
                if let note = contextNote, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .italic()
                }
            }
        }
    }

    private var variationComboUppercased: String {
        displayedChoices.joined(separator: " · ").uppercased()
    }

    /// The displayed variation values, in dimension order — the SAME complete `selectedAttributes` the key and the
    /// write read (`LoggerVariationChoices.displayed`), so the chip/summary can never describe a different variation.
    private var displayedChoices: [String] {
        guard let exercise = currentExercise else { return [] }
        return LoggerVariationChoices.displayed(selectedAttributes, for: exercise)
    }

    // MARK: - "Last time" block (docs/features/logger.md, "The Last time block")

    /// The block's content: last time's working sets of this exact variation (`contextSets`, from
    /// `previousWorkoutSets`), marked against today's working sets of it — live from the session's set query, so the
    /// highlight moves on every log, edit and delete. nil → this variation's first time.
    private var lastTimeRecap: LastTimeRecap.Recap? {
        LastTimeRecap.recap(lastSets: contextSets, startedAt: contextStartedAt,
                            done: workingSetsThisVariation.count,
                            displayUnit: displayUnit)
    }

    private var lastTimeBlock: some View {
        let recap = lastTimeRecap
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.caption)
                .foregroundStyle(.blue)
            if let recap {
                VStack(alignment: .leading, spacing: 6) {
                    Text(recap.heading)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    LastTimeWrapLayout(maxPerLine: 4, spacing: 4, lineSpacing: 6) {
                        ForEach(Array(recap.items.enumerated()), id: \.offset) { index, item in
                            lastTimeItem(item, isLast: index == recap.items.count - 1)
                        }
                    }
                }
            } else {
                Text(LastTimeRecap.firstTimeLine)
                    .font(.subheadline)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.blue.opacity(0.08))
        .cornerRadius(10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(recap?.accessibilityLabel ?? LastTimeRecap.firstTimeLine)
        .accessibilityIdentifier("lastTimeBlock")
    }

    /// One of last time's sets, with the " · " that follows it: done → dimmed; next → a tinted capsule AND semibold;
    /// ahead → normal. Every item keeps the capsule's padding, so the highlight moving never reflows the lines.
    private func lastTimeItem(_ item: LastTimeRecap.Item, isLast: Bool) -> some View {
        HStack(spacing: 4) {
            Text(item.text)
                .font(.subheadline)
                .fontWeight(item.mark == .next ? .semibold : .regular)
                .foregroundStyle(item.mark == .done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(item.mark == .next ? Color.blue.opacity(0.25) : Color.clear))
            if !isLast {
                Text("·")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Exercise totals strip

    private var exerciseTotalsStrip: some View {
        let t = exerciseTotals
        let setLabel = SetFormatting.setCountLabel(t.setCount, working: true)
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(currentExercise?.name ?? "Exercise") · \(setLabel) · \(t.volumeLabel)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let note = SetFormatting.excludedVolumeNote(t.excludedCount) {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    // MARK: - Rest timer

    private var restCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = session.restEndsAt.map { max(0, Int($0.timeIntervalSince(context.date))) } ?? 0
            restCardContent(remaining: remaining)
                // Detect the zero-crossing (e.g. 1 → 0). onChange fires only on a real change,
                // so a card that re-appears already at 0 (e.g. resume from background) does NOT
                // re-fire — the OS notification covered that case. The fired-flag guard below
                // makes it idempotent even so.
                .onChange(of: remaining) { _, newRemaining in
                    handleRestTick(remaining: newRemaining)
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.blue.opacity(0.08))
        .cornerRadius(12)
        .scaleEffect(restPulse ? 1.05 : 1.0)   // one-shot pulse at zero (see fireRestCue)
    }

    private func restCardContent(remaining: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .foregroundStyle(.blue)
            Text("Rest")
                .fontWeight(.semibold)
            Spacer()
            Text(timeLabel(remaining))
                .font(.body.monospacedDigit())
                .fontWeight(.bold)
                .foregroundStyle(remaining == 0 ? .green : .primary)
            Button("−15s") { adjustRest(by: -15) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("+15s") { adjustRest(by: 15) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("Skip") { endRest() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.secondary)
        }
    }

    // MARK: - Foreground rest-end cue (haptic + one-shot pulse)

    /// Called each countdown tick; fires the cue exactly once per rest period at zero.
    private func handleRestTick(remaining: Int) {
        guard RestCue.shouldFire(remaining: remaining,
                                 restEndsAt: session.restEndsAt,
                                 firedFor: restCueFiredFor) else { return }
        restCueFiredFor = session.restEndsAt   // arm the guard for THIS rest period
        fireRestCue()
    }

    /// The device-only side effects: a single success haptic + one brief card pulse.
    private func fireRestCue() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeOut(duration: 0.18)) { restPulse = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
            withAnimation(.easeIn(duration: 0.30)) { restPulse = false }
        }
    }

    // MARK: - Input card

    private var inputCard: some View {
        VStack(spacing: 12) {
            Picker("Set Kind", selection: $inputSetKind) {
                Text("Working").tag("working")
                Text("Warmup").tag("warmup")
            }
            .pickerStyle(.segmented)

            // Load + Reps sit side by side as two equal-height half-width cards.
            HStack(spacing: 12) {
                loadCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                repsCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)

            // Band quick-pick chips (full width) — reuse a prior label so casing doesn't fragment.
            if loadEntryStyle == .band && !bandQuickPicks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(bandQuickPicks, id: \.self) { label in
                            Button { inputBandLabel = label } label: {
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

            // RIR + action buttons wrapped in a card — shown in BOTH modes.
            VStack(spacing: 12) {
                rirRow
                if let editing = editingSet {
                    HStack(spacing: 12) {
                        // The full-width frame sits INSIDE each label, so the three buttons are equal (LG13).
                        Button { endEditingAndReseed() } label: {
                            Text("Cancel")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        Button {
                            setToDelete = editing
                            showDeleteConfirm = true
                        } label: {
                            Text("Delete")
                                .frame(maxWidth: .infinity)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        Button(action: logSet) {
                            Text("Update")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(.blue)
                        .disabled(!canLog)
                    }
                } else {
                    Button(action: logSet) {
                        Text("Log Set")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!canLog)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
    }

    // RIR chips — shown in both normal logging and edit mode.
    // nil = nothing selected; tapping the active chip clears to nil (toggle).
    private var rirRow: some View {
        HStack(spacing: 8) {
            Text("RIR")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(0..<5) { value in
                Button {
                    inputRIR = (inputRIR == value) ? nil : value
                } label: {
                    Text(value == 4 ? "4+" : "\(value)")
                        .font(.subheadline)
                        .frame(width: 36, height: 32)
                        .background(inputRIR == value ? Color.blue : Color(.tertiarySystemBackground))
                        .foregroundStyle(inputRIR == value ? .white : .primary)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    // Half-width load card driven by loadType / resolved equipment.
    private var loadCard: some View {
        VStack(spacing: 6) {
            Text(loadTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if loadEntryStyle == .stack {
                // Machine-stack position: ordinal Int stepper, min 1, NO upper cap (machines vary).
                HStack(spacing: 4) {
                    Button { adjustStack(by: -1) }
                        label: { Image(systemName: "minus.circle.fill").font(.title2) }
                        .buttonStyle(.plain).foregroundStyle(.blue)
                    Text("\(inputStackPosition)")
                        .font(.title3).fontWeight(.semibold).frame(maxWidth: .infinity)
                        .accessibilityLabel("Stack position \(inputStackPosition)")
                    Button { adjustStack(by: 1) }
                        label: { Image(systemName: "plus.circle.fill").font(.title2) }
                        .buttonStyle(.plain).foregroundStyle(.blue)
                }
            } else if loadEntryStyle == .band {
                // Band label: free text (quick-pick chips render in a separate full-width row below).
                TextField("e.g. Green", text: $inputBandLabel)
                    .font(.title3).fontWeight(.semibold)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Band label")
            } else {
            HStack(spacing: 4) {
                Button { adjustWeight(by: -weightStep) }
                    label: { Image(systemName: "minus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)

                if loadEntryStyle == .bodyweight {
                    // Issue 2: tap the BW/+N/−N display to direct-edit via mode + magnitude (the
                    // steppers on either side still nudge). Display formatting is unchanged.
                    Text(bodyweightInputLabel)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { openLoadEditor() }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Edit load")
                        .accessibilityHint("Choose bodyweight, added, or assisted, then a weight")
                } else {
                    TextField("0", text: $weightText)
                        .keyboardType(.decimalPad)
                        .focused($isWeightFocused)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .onSubmit { commitWeightText() }
                        .accessibilityIdentifier("weightValue")   // UI tests only; never read aloud
                }

                Button { adjustWeight(by: weightStep) }
                    label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)
            }
            }   // end else (kg-entry styles)

            if let caption = loadCaption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: inputWeightDisplay) {
            if !isWeightFocused { weightText = UnitConversion.formatValue(inputWeightDisplay) }
        }
        .onChange(of: isWeightFocused) { _, focused in
            if !focused { commitWeightText() }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var repsCard: some View {
        VStack(spacing: 6) {
            Text("Reps")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Button { inputReps = max(1, inputReps - 1) }
                    label: { Image(systemName: "minus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)

                Text("\(inputReps)")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("repsValue")   // UI tests only; never read aloud

                Button { inputReps += 1 }
                    label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.blue)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var loadTitle: String {
        switch loadEntryStyle {
        case .bodyweight: return "Load"
        case .dumbbell:   return "Per hand (\(displayUnit))"
        case .barbell:    return "Weight (\(displayUnit))"
        case .stack:      return "Stack position"
        case .band:       return "Band"
        }
    }

    private var loadCaption: String? {
        switch loadEntryStyle {
        case .bodyweight: return "BW = bodyweight · + added · − assisted"
        case .dumbbell:   return "Per hand · both arms count toward volume"
        case .barbell:    return plateHintText
        case .stack:      return "Machine pin/plate position (not counted in volume)"
        case .band:       return "Name or colour (not counted in volume)"
        }
    }

    private func adjustStack(by delta: Int) {
        inputStackPosition = max(1, inputStackPosition + delta)
    }

    /// Log/Update is blocked only when band mode has no label (empty/whitespace). kg + stack always OK.
    private var canLog: Bool {
        loadEntryStyle != .band || trimmedBandLabel != nil
    }

    /// Band label trimmed; nil/empty means "not ready to log".
    private var trimmedBandLabel: String? {
        let t = inputBandLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// Quick-pick chips: distinct band labels previously used for THIS exercise (case-insensitive
    /// dedup, most-recent first). Empty for non-band or first-time.
    private var bandQuickPicks: [String] {
        guard loadEntryStyle == .band else { return [] }
        return (try? repo.distinctBandLabels(exerciseID: selectedExerciseID)) ?? []
    }

    // MARK: - Computed: catalog / variation

    private var currentExercise: ExerciseDefinition? {
        ExerciseCatalog.exercise(id: selectedExerciseID)
    }

    private var dimensions: [Dimension] {
        currentExercise?.dimensions ?? []
    }

    private var hasDimensions: Bool { !dimensions.isEmpty }

    private var currentVariationKey: String {
        VariationKeyGenerator.key(exerciseID: selectedExerciseID, attributes: selectedAttributes)
    }

    private var variationSummary: String {
        displayedChoices.joined(separator: " · ")
    }

    /// Entry style for the current exercise — keyed off `loadKind` (Build 3d; the shared
    /// `LoadEntryStyle` lives in LoadMode.swift). Distinct from the persisted `LoadMode`. loadType is
    /// only consulted for the external kg → barbell/dumbbell split (equipment), never for stack/band.
    private var loadEntryStyle: LoadEntryStyle {
        guard let ex = currentExercise else { return .barbell }
        return LoadEntryStyle.resolve(
            loadKind: ex.loadKind, loadType: ex.loadType,
            isDumbbellSelected: selectedAttributes["equipment"] == "Dumbbell")
    }

    // MARK: - Computed: sets / metrics

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    private var loggedSetsForExercise: [WorkoutSet] {
        allSessionSets.filter { $0.exerciseID == selectedExerciseID }
    }

    // Card order: recency-first by max(orderIndex) over ALL set kinds (working + warmup).
    private var loggedVariationGroups: [(variationKey: String, sets: [WorkoutSet])] {
        var seen = Set<String>()
        let allKeys = loggedSetsForExercise.map { $0.variationKey }.filter { seen.insert($0).inserted }
        let groups = allKeys.map { key in
            (variationKey: key, sets: loggedSetsForExercise.filter { $0.variationKey == key })
        }
        return groups.sorted { a, b in
            let aMax = a.sets.map(\.orderIndex).max() ?? 0
            let bMax = b.sets.map(\.orderIndex).max() ?? 0
            return aMax > bMax
        }
    }

    private var nextOrderIndex: Int {
        (allSessionSets.map { $0.orderIndex }.max() ?? 0) + 1
    }

    private var weightStep: Double {
        displayUnit == "lbs" ? 0.5 : 0.25
    }

    // Exercise-level totals (all variations, working sets only) for the totals strip.
    private var exerciseTotals: (setCount: Int, volumeLabel: String, excludedCount: Int) {
        let working = loggedSetsForExercise.filter { $0.setKind == "working" }
        var volumeKg = 0.0
        var hadUnweighted = false   // ANY set that contributed no kg (stack/band OR reps-only) — drives "—"
        for set in working {
            if let moved = repo.movedLoadKg(for: set, bodyweightKg: session.bodyweightKg) {
                volumeKg += moved * Double(set.reps)
            } else {
                hadUnweighted = true
            }
        }
        // Note count is STACK/BAND ONLY (the reps-only case is NOT "(stack/band)" — it stays the "—" below).
        let excluded = repo.excludedWorkingSetCount(loggedSetsForExercise)
        let label: String
        if working.isEmpty {
            label = "—"
        } else if volumeKg == 0 && hadUnweighted {
            label = "—"
        } else {
            let v = UnitConversion.formatValue(UnitConversion.toDisplay(volumeKg, unit: displayUnit))
            label = "\(v) \(displayUnit)"
        }
        return (working.count, label, excluded)
    }

    private var bodyweightInputLabel: String {
        // Route the BW / +N / −N notation through the single shared SetFormatting path
        // (same as every set display) instead of hand-rolling the sign logic. This echo
        // is the pre-log input, so there is no WorkoutSet yet — use the kg entry point.
        // "BW" stands alone; a signed magnitude keeps its unit suffix for the input echo.
        let kg = UnitConversion.fromDisplay(inputWeightDisplay, unit: displayUnit)
        let label = SetFormatting.loadLabel(kg: kg, isBodyweight: true, displayUnit: displayUnit)
        return label == "BW" ? label : "\(label) \(displayUnit)"
    }

    // MARK: - Bodyweight load direct-editor (Issue 2)

    /// Direct-entry for a bodyweight lift's SIGNED load: a mode selector (BW / Added / Assisted) +
    /// a POSITIVE magnitude. The sign comes from the mode (never typed), so it can't be forgotten.
    /// Writes the resolved signed value into `inputWeightDisplay` (display units) — the SAME field the
    /// steppers write — so the existing log/save path (`logSet` → `externalLoadKg`, CRUD toast) is
    /// reused with no new storage. Barbell lifts never open this (their card is the plain field).
    private var loadEditorSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Load type", selection: $editorMode) {
                    Text("BW").tag(BodyweightLoadInput.Mode.bodyweight)
                    Text("Added").tag(BodyweightLoadInput.Mode.added)
                    Text("Assisted").tag(BodyweightLoadInput.Mode.assisted)
                }
                .pickerStyle(.segmented)

                if editorMode == .bodyweight {
                    Text("Bodyweight only — no added or assisted load.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(editorMode == .added ? "Added (\(displayUnit))" : "Assisted (\(displayUnit))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("0", text: $editorMagnitudeText)
                            .keyboardType(.decimalPad)
                            .focused($isLoadMagnitudeFocused)
                            .font(.title2)
                            .fontWeight(.semibold)
                            .padding(12)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(12)
                        Text(editorMode == .added
                             ? "Extra weight on top of bodyweight."
                             : "Assistance that reduces the load. Enter a positive number — the sign is set by the mode.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Load")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showLoadEditor = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { commitLoadEditor() }.fontWeight(.semibold)
                }
            }
            .onAppear { isLoadMagnitudeFocused = editorMode != .bodyweight }
            .onChange(of: editorMode) { _, mode in
                isLoadMagnitudeFocused = mode != .bodyweight
            }
        }
        .presentationDetents([.height(260)])
    }

    /// Pre-select the mode + positive magnitude from the current signed input value, then present.
    private func openLoadEditor() {
        let (mode, magnitude) = BodyweightLoadInput.decompose(signedValue: inputWeightDisplay)
        editorMode = mode
        editorMagnitudeText = magnitude == 0 ? "" : UnitConversion.formatValue(magnitude)
        showLoadEditor = true
    }

    /// Resolve (mode, positive magnitude) → signed display value into `inputWeightDisplay`; dismiss.
    private func commitLoadEditor() {
        let typed = Double(editorMagnitudeText.replacingOccurrences(of: ",", with: ".")) ?? 0
        let magnitude = editorMode == .bodyweight ? 0 : typed   // signedValue applies abs()
        inputWeightDisplay = BodyweightLoadInput.signedValue(mode: editorMode, magnitude: magnitude)
        weightText = UnitConversion.formatValue(inputWeightDisplay)
        showLoadEditor = false
    }

    // LOCKED (docs/features/logger.md): a STATIC reminder to enter the TOTAL weight
    // including the bar. barWeightKg is the displayed bar figure only — there is no
    // per-side calculation (that requirement was reverted, see docs/decisions.md).
    private var plateHintText: String? {
        guard loadEntryStyle == .barbell else { return nil }
        let bar = UnitConversion.formatValue(UnitConversion.toDisplay(barWeightKg, unit: displayUnit))
        return "Enter total incl. \(bar) \(displayUnit) bar"
    }

    /// Today's working sets of the current variation — N for the "Last time" block's highlight.
    private var workingSetsThisVariation: [WorkoutSet] {
        LastTimeRecap.todaysWorkingSets(loggedSetsForExercise, variationKey: currentVariationKey)
    }

    // MARK: - Formatting helpers

    private func timeLabel(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func sessionElapsedString(at date: Date) -> String {
        let total = Int(max(0, date.timeIntervalSince(session.startedAt)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    private func recapDateLabel(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let relative = formatter.localizedString(for: date, relativeTo: Date()).capitalized
        let absolute = date.formatted(.dateTime.month(.abbreviated).day())
        return "\(relative) · \(absolute)"
    }

    private func adjustWeight(by delta: Double) {
        let newValue = inputWeightDisplay + delta
        inputWeightDisplay = (loadEntryStyle == .bodyweight) ? newValue : max(0, newValue)
        weightText = UnitConversion.formatValue(inputWeightDisplay)
    }

    private func commitWeightText() {
        let cleaned = weightText.replacingOccurrences(of: ",", with: ".")
        if let val = Double(cleaned), val >= 0 {
            inputWeightDisplay = val
        }
        weightText = UnitConversion.formatValue(inputWeightDisplay)
    }

    // MARK: - Actions

    // clearRest: false on initial onAppear load so persisted restEndsAt survives Close/Resume.
    // true (default) for user-initiated exercise switches, which should dismiss an active rest.
    // MARK: - Routine start-order queue (Build 2 — seeds order, never restricts)

    /// The next queued entry after the current position, if any.
    private var routineNextEntry: RoutineQueueEntry? {
        let next = queueIndex + 1
        return routineQueue.indices.contains(next) ? routineQueue[next] : nil
    }

    /// A subtle, optional cue to jump to the next exercise in the routine. It never blocks the
    /// picker and imposes no progression — tapping just advances through the `selectExercise`
    /// choke point. Hidden once the queue is exhausted (or for a non-routine start).
    @ViewBuilder private var routineNextCue: some View {
        if let next = routineNextEntry {
            Button {
                queueIndex += 1
                selectQueueEntry(next, clearRest: true)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption)
                    Text("Next in routine: \(VariationFormatting.entryLabel(exerciseID: next.exerciseID, variationKey: next.variationKey))")
                        .font(.subheadline)
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
        }
    }

    /// Select a queued entry via the SAME `selectExercise` choke point, then apply the entry's
    /// resolved variation (recovered from its variationKey). A dip entry has no attributes → bare
    /// `dip`. All existing selectExercise side effects (audio stop, note flush, rest) fire unchanged.
    private func selectQueueEntry(_ entry: RoutineQueueEntry, clearRest: Bool) {
        guard let exercise = ExerciseCatalog.exercise(id: entry.exerciseID) else { return }
        selectExercise(exercise, clearRest: clearRest)
        let attrs = VariationFormatting.attributes(
            exerciseID: entry.exerciseID, variationKey: entry.variationKey)
        setChoices(attrs)   // completed against the exercise's CURRENT dimensions (a routine entry may predate one)
    }

    private func selectExercise(_ exercise: ExerciseDefinition, clearRest: Bool = true) {
        flushAllNotes()
        focusedNoteKey = nil
        selectedExerciseID = exercise.id
        lastExerciseID = exercise.id
        setChoices([:])   // the exercise defaults (selectedExerciseID is already the new exercise)
        if clearRest { endRest() }
        cancelEditing()
        inputWeightDisplay = 0
        weightText = "0"
        inputReps = 5
        // Re-seed from history AFTER the reset: `.task(id: currentVariationKey)` re-runs `refreshDefaults` only when
        // the key changes, so opening on the initial exercise and variation would otherwise keep the reset 0 —
        // the smart default lost (CLAUDE.md #5). A key change re-seeds again there, to the same values.
        seedInputsFromHistory()
    }

    private func attributeBinding(for key: String, default defaultValue: String) -> Binding<String> {
        Binding(
            get: { selectedAttributes[key] ?? defaultValue },
            set: { setChoices(selectedAttributes.merging([key: $0]) { _, new in new }) }
        )
    }

    /// THE ONLY assignment of `selectedAttributes`: completes `choices` against the SELECTED exercise's dimensions
    /// (`LoggerVariationChoices.completed`), so the dictionary the pickers display, the key `currentVariationKey`
    /// builds, the attributes `logSet` writes, and every lookup keyed by that key are one complete set of choices.
    /// Call it AFTER `selectedExerciseID` is set. Do NOT assign `selectedAttributes` directly anywhere else.
    private func setChoices(_ choices: [String: String]) {
        selectedAttributes = LoggerVariationChoices.completed(choices, exerciseID: selectedExerciseID)
    }

    private func refreshDefaults() async {
        let vk = currentVariationKey
        let dayKey = session.dayKey

        contextSets = (try? repo.previousWorkoutSets(variationKey: vk, beforeDayKey: dayKey)) ?? []
        loadContextRecap()
        seedInputsFromHistory()
    }

    /// The smart default (CLAUDE.md #5): the input card takes last time's matching set of the CURRENT variation — the
    /// set the "Last time" block highlights — and past its count, or with no last time, the last performed working set
    /// (`WorkoutRepository.inputSeedSet`); a fresh state with no history. RIR is never seeded (LG7). Never while a set
    /// is being edited. Called by `refreshDefaults`, `selectExercise` after its reset, a successful working-set log,
    /// and the end of an edit (Update or Cancel) — never by a delete or the Working / Warmup toggle.
    private func seedInputsFromHistory() {
        let vk = currentVariationKey
        guard editingSet == nil else { return }

        // Reset carry-forward inputs so a variation/equipment/exercise switch never bleeds the prior
        // exercise's values into a nonsensical field (Build 3d: also the stack/band inputs).
        inputStackPosition = 1
        inputBandLabel = ""

        if let last = try? repo.inputSeedSet(variationKey: vk, currentSessionID: session.id, dayKey: session.dayKey) {
            inputReps = last.reps
            switch last.resolvedLoadMode {
            case .stack:
                inputStackPosition = last.stackPosition ?? 1
            case .band:
                inputBandLabel = last.bandLabel ?? ""
            case .external, .bodyweight, .added, .assisted:
                let load = last.externalLoadKg ?? 0
                inputWeightDisplay = UnitConversion.toDisplay(load, unit: displayUnit)
                weightText = UnitConversion.formatValue(inputWeightDisplay)
            }
        } else {
            // No history for this variation — reset to a fresh state.
            inputWeightDisplay = 0
            weightText = "0"
            inputReps = 5
        }
    }

    private func logSet() {
        // Cancel any pending rest-done FIRST — covers "next set logged before rest ends".
        // The new-set working path below reschedules a fresh one via startRest.
        NotificationService.cancelRestDoneAlert()
        commitWeightText()
        guard canLog else { return }   // band with no label
        let kg = UnitConversion.fromDisplay(inputWeightDisplay, unit: displayUnit)

        if let existing = editingSet {
            // Recompute the load fields from THIS exercise's loadKind + the current inputs, via the
            // shared write-path normalizer — handles editing a kg, stack, OR band set (Build 3d).
            let editKind = ExerciseCatalog.exercise(id: existing.exerciseID)?.loadKind ?? "external"
            let mode = resolveLoadMode(loadKind: editKind, externalLoadKg: kg)
            let fields = mode.normalizedLoadFields(
                externalLoadKg: kg, stackPosition: inputStackPosition, bandLabel: trimmedBandLabel)
            var saved = false
            do {
                try WriteCommandExecutor(context: modelContext).updateSet(
                    existing, loadMode: mode.rawValue, externalLoadKg: fields.externalLoadKg,
                    stackPosition: fields.stackPosition, bandLabel: fields.bandLabel,
                    reps: inputReps, setKind: inputSetKind, rir: inputRIR, in: session, origin: .userUI)
                saved = true
            } catch {
                print("[FitLog] ⚠️ Set save failed: \(error)")
                ErrorReporter.shared.report("Couldn't save — please try again")
            }
            // The stale-workout alert is rescheduled by the executor's updateSet after a successful save (aw).
            cancelEditing()
            // The edit ended: the inputs follow the highlight again (an edit to warm-up moves it back). Not after a
            // failed save, as for a new set.
            if saved { seedInputsFromHistory() }
        } else {
            // Write-path normalizer keeps only the field for this mode (kg → position/label nil;
            // stack → stackPosition; band → bandLabel). See docs/features/load-model.md.
            let loadKind = ExerciseCatalog.exercise(id: selectedExerciseID)?.loadKind ?? "external"
            let mode = resolveLoadMode(loadKind: loadKind, externalLoadKg: kg)
            let fields = mode.normalizedLoadFields(
                externalLoadKg: kg, stackPosition: inputStackPosition, bandLabel: trimmedBandLabel)
            let set = WorkoutSet(
                sessionID: session.id,
                exerciseID: selectedExerciseID,
                variationKey: currentVariationKey,
                attributes: selectedAttributes,
                externalLoadKg: fields.externalLoadKg,
                reps: inputReps,
                rir: inputRIR,
                orderIndex: nextOrderIndex,
                setKind: inputSetKind,
                loadMode: mode.rawValue,
                stackPosition: fields.stackPosition,
                bandLabel: fields.bandLabel
            )
            var saved = false
            do {
                try WriteCommandExecutor(context: modelContext).logSet(set, in: session, origin: .userUI)
                saved = true
            } catch {
                print("[FitLog] ⚠️ Set save failed: \(error)")
                ErrorReporter.shared.report("Couldn't save — please try again")
            }
            // The stale-workout alert is rescheduled by the executor's logSet after a successful save (aw).
            inputRIR = nil
            startRest(for: set)
            // The next working set pre-fills last time's matching set (CLAUDE.md #5) — only after a SAVED working
            // set: a failed save, or a warm-up, leaves the inputs as they are.
            if saved && set.setKind == "working" { seedInputsFromHistory() }
        }
    }

    private func beginEditing(_ set: WorkoutSet) {
        editingSet = set
        inputWeightDisplay = UnitConversion.toDisplay(set.externalLoadKg ?? 0, unit: displayUnit)
        weightText = UnitConversion.formatValue(inputWeightDisplay)
        inputStackPosition = set.stackPosition ?? 1     // Build 3d: seed stack/band when editing one
        inputBandLabel = set.bandLabel ?? ""
        inputReps = set.reps
        inputSetKind = set.setKind
        inputRIR = set.rir
    }

    private func cancelEditing() {
        editingSet = nil
        inputSetKind = "working"
        inputRIR = nil
    }

    /// The edit card's Cancel: the edit ends and the inputs follow the "Last time" highlight again. A delete ends an
    /// edit through `cancelEditing` alone — no re-seed.
    private func endEditingAndReseed() {
        cancelEditing()
        seedInputsFromHistory()
    }

    private func deleteSet(_ set: WorkoutSet) {
        if editingSet?.id == set.id { cancelEditing() }
        // End rest if the deleted set is the last working set (the one we're resting on).
        if session.restEndsAt != nil && set.setKind == "working" &&
           allSessionSets.filter({ $0.setKind == "working" }).last?.id == set.id {
            endRest()
        }
        do {
            try WriteCommandExecutor(context: modelContext).deleteSet(set, origin: .userUI)
        } catch {
            print("[FitLog] ⚠️ Set delete failed: \(error)")
            ErrorReporter.shared.report("Couldn't delete — please try again")
        }
    }

    // MARK: - Rest timer

    private func startRest(for set: WorkoutSet) {
        guard set.setKind == "working" else { return }
        let seconds = currentExercise?.defaultRestSeconds ?? 120
        let endsAt = Date().addingTimeInterval(Double(seconds))
        session.restEndsAt = endsAt
        // TRANSIENT (rest timer): quiet log-only — no toast. restEndsAt recomputes; a failed
        // persist is not lost user data.
        do { try modelContext.save() } catch { print("[FitLog] ⚠️ Rest-timer persist failed: \(error)") }
        restCueFiredFor = nil   // re-arm the foreground cue for the new rest period
        NotificationService.scheduleRestDoneAlert(at: endsAt)
    }

    private func adjustRest(by delta: Int) {
        guard let end = session.restEndsAt else { return }
        let endsAt = end.addingTimeInterval(Double(delta))
        session.restEndsAt = endsAt
        // TRANSIENT (rest timer): quiet log-only — no toast.
        do { try modelContext.save() } catch { print("[FitLog] ⚠️ Rest-timer persist failed: \(error)") }
        // The new restEndsAt already re-arms the cue (guard is keyed to restEndsAt); reset
        // explicitly too so an adjust-past-zero fires once at the new zero.
        restCueFiredFor = nil
        // Reschedule for the new end time (cancel + schedule inside scheduleRestDoneAlert).
        NotificationService.scheduleRestDoneAlert(at: endsAt)
    }

    private func endRest() {
        session.restEndsAt = nil
        // TRANSIENT (rest timer): quiet log-only — no toast.
        do { try modelContext.save() } catch { print("[FitLog] ⚠️ Rest-timer persist failed: \(error)") }
        restCueFiredFor = nil
        NotificationService.cancelRestDoneAlert()
    }

    // MARK: - Notes

    /// Date + text note of the session behind the variation recap (`contextSets`).
    private func loadContextRecap() {
        guard let first = contextSets.first else {
            contextDate = nil
            contextStartedAt = nil
            contextNote = nil
            return
        }
        let psid = first.sessionID
        let eid = selectedExerciseID
        let session = try? modelContext.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == psid })
        ).first
        contextDate = session?.finishedAt ?? session?.startedAt
        contextStartedAt = session?.startedAt
        let note = try? modelContext.fetch(
            FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.sessionID == psid && $0.exerciseID == eid })
        ).first
        contextNote = note?.text
    }

    /// Load all ExerciseNotes for (session, exercise) into the per-variation dictionaries.
    /// Called when exercise changes; overwrites dicts from disk.
    private func loadAllNotes() {
        let sid = session.id
        let eid = selectedExerciseID
        let descriptor = FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == sid && $0.exerciseID == eid }
        )
        let fetched = (try? modelContext.fetch(descriptor)) ?? []
        var texts: [String: String] = [:]
        var entities: [String: ExerciseNote] = [:]
        for note in fetched {
            texts[note.variationKey] = note.text
            entities[note.variationKey] = note
        }
        noteTexts = texts
        noteEntities = entities
    }

    /// Save (or delete) the note for a specific variationKey.
    /// Always takes the card's own fixed vk — never reads currentVariationKey.
    private func saveNote(for vk: String) {
        let trimmed = (noteTexts[vk] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            // The LOCKED audio-aware clear rule (text empty AND audioPath == nil → delete; a voice-only
            // note is KEPT) now lives in the executor (WriteCommandExecutor.applyNoteText), so both this
            // view and the agent's Family-3 note write inherit it. The view keeps only its own concerns:
            // the audio funnel (a no-op when the row was deleted, since deletion implies no audio) and the
            // noteEntities bookkeeping, done on a successful delete.
            if let existing = noteEntities[vk] {
                do {
                    let deleted = try WriteCommandExecutor(context: modelContext).applyNoteText(existing, to: "", origin: .userUI)
                    if deleted {
                        VoiceNoteStore.deleteAudio(forId: existing.id)   // funnel (no-op; deletion implies no audio)
                        noteEntities[vk] = nil
                    }
                } catch {
                    print("[FitLog] ⚠️ Note save failed: \(error)")
                    ErrorReporter.shared.report("Couldn't save — please try again")
                }
            }
        } else if let existing = noteEntities[vk] {
            do {
                try WriteCommandExecutor(context: modelContext).updateNoteText(existing, to: trimmed, origin: .userUI)
            } catch {
                print("[FitLog] ⚠️ Note save failed: \(error)")
                ErrorReporter.shared.report("Couldn't save — please try again")
            }
        } else {
            let note = ExerciseNote(
                sessionID: session.id,
                exerciseID: selectedExerciseID,
                variationKey: vk,
                text: trimmed
            )
            noteEntities[vk] = note                               // view state set BEFORE the save, as before
            do {
                try WriteCommandExecutor(context: modelContext).insertNote(note, origin: .userUI)
            } catch {
                print("[FitLog] ⚠️ Note save failed: \(error)")
                ErrorReporter.shared.report("Couldn't save — please try again")
            }
        }
    }

    /// Flush all unsaved notes before switching exercise, finishing, or closing.
    private func flushAllNotes() {
        for vk in noteTexts.keys { saveNote(for: vk) }
    }

    private func noteBinding(for vk: String) -> Binding<String> {
        Binding(
            get: { noteTexts[vk] ?? "" },
            set: { noteTexts[vk] = $0 }
        )
    }

    // MARK: - Voice notes (capture only — Build 1)

    /// Start (or re-record) a voice note for `vk`. Mic denied → mic-needed alert.
    private func startVoiceRecording(for vk: String) {
        Task {
            let ok = await recorder.startRecording(for: vk)
            if !ok { showMicDeniedAlert = true }
        }
    }

    /// Stop the active recording and attach the result to its variation's note.
    private func stopVoiceRecording() {
        guard let vk = recorder.activeKey else { return }
        Task {
            guard let result = await recorder.stopRecording() else { return }
            attachRecording(result, to: vk)
        }
    }

    /// Move the recorded file into `VoiceNoteStore` — replacing any prior take in one step, never
    /// deleting it first — attach it to the (created-if-needed) note, and apply the transcript to `text`.
    private func attachRecording(_ rec: VoiceNoteRecorder.Recording, to vk: String) {
        // The note entity (voice-only notes have empty text). A NEW one is inserted only once its
        // recording is in place, so a failed write leaves no empty note behind.
        let existing = noteEntities[vk]
        let note = existing ?? ExerciseNote(sessionID: session.id, exerciseID: selectedExerciseID,
                                            variationKey: vk, text: "")

        // Re-record: the new take REPLACES the previous one in one step, only once it is in place — the
        // prior take is never deleted first, so a failed write keeps it (VN4, (dc)). The replace/move +
        // `.complete` file protection are centralized in VoiceNoteStore.store(_:as:).
        let filename = VoiceNoteStore.filename(for: note.id)
        do {
            try VoiceNoteStore.store(tempURL: rec.tempURL, as: filename)
        } catch {
            // Nothing about the note changes: no audioPath/duration, no save, no transcript, no "Replace
            // note text?" — the note keeps playing its OLD take under its OLD text. The temp file is the
            // helper's to keep or remove (it keeps it if it may be the only copy), never deleted here.
            print("[FitLog] ⚠️ Voice-note audio write failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")   // the recording is user data
            return
        }
        if existing == nil {
            modelContext.insert(note)
            noteEntities[vk] = note
        }
        note.audioPath = filename
        note.durationSec = rec.duration
        do {
            try modelContext.save()
        } catch {
            print("[FitLog] ⚠️ Voice-note attach save failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
        }

        // Transcript → text. Confirm before overwriting a non-empty note; keep audio either way.
        guard let transcript = rec.transcript?.trimmingCharacters(in: .whitespacesAndNewlines),
              !transcript.isEmpty else { return }
        let current = (noteTexts[vk] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty {
            noteTexts[vk] = transcript
            note.text = transcript
            do {
                try modelContext.save()
            } catch {
                print("[FitLog] ⚠️ Transcript save failed: \(error)")
                ErrorReporter.shared.report("Couldn't save — please try again")
            }
        } else {
            pendingTranscript = (vk, transcript)
            showReplaceConfirm = true
        }
    }
}

// MARK: - Variation sheet height measurement

private struct SheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - LoggerVariationCard

private struct LoggerVariationCard: View {
    let variationKey: String
    let sets: [WorkoutSet]        // all kinds, orderIndex-ascending
    let bodyweightKg: Double?
    let displayUnit: String
    let editingSetID: UUID?
    @Binding var noteText: String
    @FocusState.Binding var focusedNoteKey: String?
    let audioFilename: String?
    let audioDuration: Double?
    let recorder: VoiceNoteRecorder
    let player: VoiceNotePlayer
    let onStartRecord: () -> Void
    let onStopRecord: () -> Void
    let onTapSet: (WorkoutSet) -> Void
    let onDeleteSet: (WorkoutSet) -> Void

    @State private var expandedRIRSetID: UUID?

    @Environment(\.modelContext) private var modelContext
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    private var exerciseID: String { sets.first?.exerciseID ?? "" }

    /// e1RM applies ONLY to externally-loaded kg lifts. Hidden for bodyweight (BW±), stack, and band
    /// — all decided by `loadKind`, never `loadType` (Build 3e audit). No-op for the bundled six
    /// (external shows, pull-up/dip hide); keeps stack/band's e1RM tile hidden exactly as before,
    /// where the old `loadType == "bodyweight"` check happened to suppress it.
    private var showsE1RM: Bool {
        ExerciseCatalog.exercise(id: exerciseID)?.loadKind == "external"
    }

    private var subtitle: String {
        sets.first.map { SetFormatting.variationSubtitle(for: $0) } ?? ""
    }

    private var workingSets: [WorkoutSet] { sets.filter { $0.setKind == "working" } }

    /// STACK/BAND working sets omitted from this exercise's kg volume — same definition as the session-level
    /// excludedNonKgSetCount (via the repo), scoped per-exercise. Feeds the note; NOT the reps-only case.
    private var excludedWorkingSetCount: Int {
        repo.excludedWorkingSetCount(sets)
    }

    /// The worded excluded-volume note (nil when no stack/band set) — a separate line, matching SessionRow /
    /// the session surfaces, instead of the old inline "*" suffix.
    private var excludedVolumeNote: String? {
        SetFormatting.excludedVolumeNote(excludedWorkingSetCount)
    }

    private var volumeLabel: String {
        var kg = 0.0
        var hadUnweighted = false   // ANY set contributing no kg (stack/band OR reps-only) — drives "—"
        for s in workingSets {
            if let m = repo.movedLoadKg(for: s, bodyweightKg: bodyweightKg) { kg += m * Double(s.reps) }
            else { hadUnweighted = true }
        }
        if workingSets.isEmpty { return "—" }
        if kg == 0 && hadUnweighted { return "—" }
        let v = UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: displayUnit))
        return "\(v) \(displayUnit)"
    }

    private var e1RMLabel: String? {
        guard showsE1RM else { return nil }
        guard let best = workingSets.compactMap({ repo.e1RM(for: $0) }).max() else { return "—" }
        return "\(UnitConversion.formatValue(UnitConversion.toDisplay(best, unit: displayUnit))) \(displayUnit)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
            }

            // Metrics row (working sets only)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Volume")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(volumeLabel)
                        .font(.subheadline).fontWeight(.semibold)
                    if let note = excludedVolumeNote {
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                if let e1rm = e1RMLabel {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Best e1RM")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(e1rm)
                            .font(.subheadline).fontWeight(.semibold)
                    }
                }
                Spacer()
            }

            Divider()

            // Set list (all kinds, oldest-first)
            if sets.isEmpty {
                Text("No sets yet")
                    .font(.subheadline).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                    LoggedSetRow(
                        set: set,
                        displayUnit: displayUnit,
                        position: index + 1,
                        isEditing: editingSetID == set.id,
                        isExpanded: expandedRIRSetID == set.id,
                        onToggleRIR: {
                            expandedRIRSetID = expandedRIRSetID == set.id ? nil : set.id
                        },
                        // Issue 3: visible trailing trash control (matches History's variation-delete
                        // affordance), immediate delete. Additive — tap-to-edit still works. (A prior
                        // `.swipeActions` here was inert: these rows are a VStack ForEach, not a List.)
                        onDelete: { onDeleteSet(set) }
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { onTapSet(set) }
                }
                Text("Tap a set to edit it")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Divider()

            // Inline editable note — bound to this card's own variationKey
            TextField("Add a note for this variation…", text: $noteText, axis: .vertical)
                .lineLimit(1...4)
                .font(.subheadline)
                .focused($focusedNoteKey, equals: variationKey)

            // Voice note control row: capture (record/stop) + inline playback (play/pause + duration)
            VoiceNoteControlRow(
                audioKey: variationKey,
                audioFilename: audioFilename,
                audioDuration: audioDuration,
                recorder: recorder,
                player: player,
                onStartRecord: onStartRecord,
                onStopRecord: onStopRecord
            )
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }
}

// MARK: - VoiceNoteControlRow (capture + inline playback; no scrubber/waveform)
// Shared by the logger (per-variation notes, keyed by variationKey) AND FinishWorkoutSheet
// (session note, keyed by the session id). `audioKey` is just the recorder/player identity.

struct VoiceNoteControlRow: View {
    let audioKey: String
    let audioFilename: String?
    let audioDuration: Double?
    let recorder: VoiceNoteRecorder
    let player: VoiceNotePlayer
    let onStartRecord: () -> Void
    let onStopRecord: () -> Void

    private var isRecordingThis: Bool {
        recorder.activeKey == audioKey && recorder.phase == .recording
    }
    private var isTranscribingThis: Bool {
        recorder.activeKey == audioKey && recorder.phase == .transcribing
    }
    /// Another owner is mid-capture — disable this row's record button.
    private var otherBusy: Bool {
        recorder.phase != .idle && recorder.activeKey != audioKey
    }
    private var audioURL: URL? {
        audioFilename.map { VoiceNoteStore.url(forFilename: $0) }
    }
    /// audioPath set AND the file actually exists on disk (honest degradation if missing).
    private var audioAvailable: Bool {
        guard let url = audioURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }
    private var isThisPlaying: Bool {
        player.activeKey == audioKey && player.isPlaying
    }

    var body: some View {
        HStack(spacing: 10) {
            if isRecordingThis {
                Button(role: .destructive, action: onStopRecord) {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.bordered)
                Text(timeString(recorder.elapsed))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Circle().fill(.red).frame(width: 8, height: 8)
                    .accessibilityLabel("Recording")
            } else if isTranscribingThis {
                ProgressView().controlSize(.small)
                Text("Transcribing…").foregroundStyle(.secondary)
                Spacer()
            } else if let url = audioURL, audioAvailable {
                Button {
                    player.toggle(key: audioKey, url: url)
                } label: {
                    Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                        .accessibilityLabel(isThisPlaying ? "Pause" : "Play")
                }
                .buttonStyle(.bordered)
                .disabled(recorder.phase != .idle)   // never play mid-capture
                if let d = audioDuration {
                    Text(timeString(d))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                reRecordButton
            } else if audioFilename != nil {
                // audioPath set but the file is gone — honest disabled state, no dead button.
                Image(systemName: "waveform.slash").foregroundStyle(.tertiary)
                Text("Audio unavailable").foregroundStyle(.tertiary)
                Spacer()
                reRecordButton
            } else {
                Button(action: onStartRecord) {
                    Label("Record", systemImage: "mic.fill")
                }
                .buttonStyle(.bordered)
                .disabled(otherBusy)
                Spacer()
            }
        }
        .font(.subheadline)
    }

    private var reRecordButton: some View {
        Button(action: onStartRecord) {
            Label("Re-record", systemImage: "arrow.clockwise")
        }
        .buttonStyle(.bordered)
        .disabled(otherBusy)
    }

    private func timeString(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - LoggedSetRow

private struct LoggedSetRow: View {
    let set: WorkoutSet
    let displayUnit: String
    let position: Int
    var isEditing: Bool = false
    let isExpanded: Bool
    let onToggleRIR: () -> Void
    let onDelete: () -> Void

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(position)")
                    .font(.caption)
                    .foregroundStyle(isEditing ? .orange : .secondary)
                    .frame(width: 24, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(SetFormatting.notation(for: set, displayUnit: displayUnit))
                        .fontWeight(.medium)
                        // The row's identifier, for UI tests only (never read aloud): the "Last time" block shows the
                        // same notation, so a test taps the row by this, never by its text. Tapping it edits the set.
                        .accessibilityIdentifier("loggedSetRow-\(set.variationKey)-\(position)")
                    if set.setKind == "warmup" {
                        Text("Warmup")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }

                Spacer()

                Button { onToggleRIR() } label: { rirTagView }
                    .buttonStyle(.plain)

                // Visible per-set delete (Issue 3) — same trash affordance History uses for a
                // variation, here scoped to ONE set + immediate. Sits after the RIR pill on the
                // trailing edge; its own tap doesn't trigger the row's tap-to-edit.
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete set \(position)")
            }

            if isExpanded {
                HStack(spacing: 8) {
                    ForEach(0..<5) { value in
                        Button {
                            do {
                                try WriteCommandExecutor(context: modelContext).updateSetRIR(set, to: (set.rir == value) ? nil : value, origin: .userUI)
                            } catch {
                                print("[FitLog] ⚠️ RIR save failed: \(error)")
                                ErrorReporter.shared.report("Couldn't save — please try again")
                            }
                            onToggleRIR()
                        } label: {
                            Text(value == 4 ? "4+" : "\(value)")
                                .font(.subheadline)
                                .frame(width: 36, height: 32)
                                .background(set.rir == value ? Color.blue : Color(.tertiarySystemBackground))
                                .foregroundStyle(set.rir == value ? .white : .primary)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.top, 8)
                .padding(.leading, 30)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(isEditing ? Color.orange.opacity(0.08) : Color.clear)
        .cornerRadius(8)
    }

    @ViewBuilder
    private var rirTagView: some View {
        if let rir = set.rir {
            let nearMax = rir <= 1
            Text("RIR \(rir)")
                .font(.caption2).fontWeight(.medium)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background((nearMax ? Color.orange : Color.gray).opacity(0.18))
                .foregroundStyle(nearMax ? Color.orange : Color.secondary)
                .clipShape(Capsule())
        } else {
            Text("+ RIR")
                .font(.caption2)
                .foregroundStyle(Color.secondary.opacity(0.5))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3]))
                    .foregroundStyle(Color.secondary.opacity(0.3)))
        }
    }
}
