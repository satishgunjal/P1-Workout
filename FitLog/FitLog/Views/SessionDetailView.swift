import SwiftUI
import SwiftData

// MARK: - Session detail (Screen 2)

/// One finished workout: its header, totals strip and one `VariationCard` per variation (HI1). Opened from a History
/// row and from Today's "Last Workout" and "Earlier" rows. The plain view changes nothing; "Edit" in the navigation
/// bar enters edit mode ("Done" leaves it), where each card shows its trash button (HI3, HI4), each set row opens
/// the Edit Set sheet (`SessionDetailSetSheet`), each card's "Add Set" row (`SessionDetailAddSetRow`) opens the same
/// sheet as Add Set, filled from the card's last set, and each set's trash asks the question
/// `FinishedWorkoutEdit.deleteQuestion` picks — "Delete Set?" (`SessionDetailSetDeleteDialog`), or for the last set of
/// an exercise or of the workout this screen's own "Delete Exercise?" / "Delete Workout?". Edit mode is view state
/// only — never stored — and ends when the screen is left (`docs/features/history.md` "Session detail", "Editing a
/// finished workout", "Deleting"). The screen closes itself, once and with no word, as soon as its workout is no longer
/// stored — e.g. Coach's workout delete card was confirmed while it was open — and stays while the workout is stored.
struct SessionDetailView: View {
    let session: WorkoutSession

    @Query private var sets: [WorkoutSet]
    @Query private var notes: [ExerciseNote]
    /// The workout passed in, read live by its id: empty once it is no longer stored. Only for `closeIfGone()`.
    @Query private var storedSession: [WorkoutSession]
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    @State private var variationToDelete: VariationGroup? = nil
    @State private var isLastVariationDelete = false
    /// Shared read-only playback engine for this screen — one note plays at a time (v6 + v7).
    @State private var player = VoiceNotePlayer()
    /// Edit mode: entered with "Edit", left with "Done". View state only, never stored; it ends when the screen
    /// is left (`.onDisappear`).
    @State private var isEditing = false
    /// The set whose Edit Set sheet is open (edit mode only). The sheet never changes `isEditing`.
    @State private var setBeingEdited: SessionDetailSetEditTarget? = nil
    /// The set whose "Delete Set?" dialog is shown (edit mode only). The dialog never changes `isEditing`.
    @State private var setToDelete: SessionDetailSetDeleteTarget? = nil
    /// Set once this screen asked to leave its stack (own delete or workout gone): it dismisses at most ONCE.
    @State private var hasClosed = false
    /// On screen (between `.onAppear` and `.onDisappear`); a workout gone while hidden closes it when it shows again.
    @State private var isShown = false
    /// The workout this screen was OPENED for. `@State` keeps it when a rebuilt link hands the open screen another
    /// session (Today's "Last Workout" card names the previous workout once its own is deleted); the screen then closes.
    @State private var openedForID: UUID

    init(session: WorkoutSession) {
        self.session = session
        let sid = session.id
        _openedForID = State(initialValue: sid)
        _sets = Query(
            filter: #Predicate<WorkoutSet> { $0.sessionID == sid },
            sort: [SortDescriptor(\.orderIndex)]
        )
        _notes = Query(filter: #Predicate<ExerciseNote> { $0.sessionID == sid })
        _storedSession = Query(filter: #Predicate<WorkoutSession> { $0.id == sid })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // A rebuilt link's other workout is never drawn: the screen shows nothing while it closes.
                if !isHandedAnotherWorkout {
                    header
                    variationCards
                }
            }
            .padding()
            // On this inner container, not beside the screen's other dialog on the outer chain, so each of the two
            // confirmation dialogs has a view of its own to present from.
            .sessionDetailSetDeleteDialog(target: $setToDelete)
        }
        .navigationTitle(isHandedAnotherWorkout ? "" : Self.dateLine(for: session))
        .navigationBarTitleDisplayMode(.inline)
        // Trailing, so the Back button stays the bar's first (leading) button and stays available in edit mode.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? "Done" : "Edit") { isEditing.toggle() }
            }
        }
        // Playback must not outlive the screen (LOCKED stop-on-leave, mirrors the logger); edit mode ends with it.
        .onDisappear {
            player.stop()
            isEditing = false
            isShown = false
        }
        // The workout it was opened for is no longer stored (e.g. Coach deleted it while its cover was over this screen),
        // or a rebuilt link hands it another workout: leave the stack once, with no message — at once when the screen is
        // shown, else as soon as it shows again.
        .onChange(of: storedSession.isEmpty) { _, _ in closeIfGone() }
        .onChange(of: session.id) { _, _ in closeIfGone() }
        .onAppear {
            isShown = true
            closeIfGone()
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { player.stop() } }
        // Edit or add a set (docs/features/history.md "Editing a finished workout"): Update / Add saves and closes it;
        // Cancel and swipe-down save nothing; a failed save keeps it open. The screen stays in edit mode either way.
        .sheet(item: $setBeingEdited) { target in
            SessionDetailSetSheet(target: target, session: session, displayUnit: displayUnit, sessionSets: sets)
        }
        .confirmationDialog(
            isLastVariationDelete ? "Delete Workout?" : "Delete Exercise?",
            isPresented: Binding(
                get: { variationToDelete != nil },
                set: { if !$0 { variationToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if isLastVariationDelete {
                Button("Delete Workout", role: .destructive) {
                    do {
                        try WriteCommandExecutor(context: modelContext).deleteSession(session, origin: .userUI)
                        ErrorReporter.shared.succeeded(FailureText.workoutDelete)
                    } catch {
                        // A failed delete changes nothing (it rolls back), so the workout is still here:
                        // the screen stays open with the failure message.
                        print("[FitLog] ⚠️ Session delete failed: \(error)")
                        ErrorReporter.shared.report(FailureText.workoutDelete)
                        variationToDelete = nil
                        return
                    }
                    variationToDelete = nil
                    closeOnce()
                }
            } else {
                Button("Delete", role: .destructive) {
                    if let group = variationToDelete {
                        var gone = false
                        do {
                            gone = try WriteCommandExecutor(context: modelContext).deleteVariation(variationKey: group.variationKey, from: session, origin: .userUI)
                            ErrorReporter.shared.succeeded(FailureText.exerciseDelete)
                        } catch {
                            print("[FitLog] ⚠️ Variation delete failed: \(error)")
                            ErrorReporter.shared.report(FailureText.exerciseDelete)
                        }
                        variationToDelete = nil
                        if gone { closeOnce() }
                    }
                }
            }
            Button("Cancel", role: .cancel) { variationToDelete = nil }
        } message: {
            if let group = variationToDelete {
                if isLastVariationDelete {
                    Text("This is the only exercise in this workout — deleting it removes the entire workout.")
                } else {
                    let label = group.sets.first.map { SetFormatting.variationSubtitle(for: $0) } ?? ""
                    Text(label.isEmpty
                         ? "This removes \(SetFormatting.setCountLabel(group.sets.count))."
                         : "Delete \(label)? This removes its \(SetFormatting.setCountLabel(group.sets.count)).")
                }
            }
        }
    }

    // MARK: Cards

    /// One `VariationCard` per variation, in first-appearance order (HI1).
    private var variationCards: some View {
        ForEach(variationGroups, id: \.variationKey) { group in
            VariationCard(
                group: group,
                bodyweightKg: session.bodyweightKg,
                e1RMKg: (try? repo.bestE1RM(variationKey: group.variationKey, sessionID: session.id)) ?? nil,
                volume: (try? repo.variationVolume(variationKey: group.variationKey, sessionID: session.id)),
                note: noteEntity(for: group),
                player: player,
                displayUnit: displayUnit,
                isEditing: isEditing,
                onDelete: {
                    isLastVariationDelete = variationGroups.count == 1
                    variationToDelete = group
                },
                onEditSet: { set, number in openSetSheet(for: set, mode: .edit(number: number), in: group) },
                onDeleteSet: { set, number in requestDelete(of: set, number: number, in: group) },
                onAddSet: {
                    // Filled from the card's LAST set (highest orderIndex), never another card's.
                    guard let last = FinishedWorkoutEdit.lastSet(variationKey: group.variationKey, in: sets)
                    else { return }
                    openSetSheet(for: last, mode: .add, in: group)
                }
            )
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SessionFormatting.exerciseTitle(exerciseNames))
                .font(.caption).fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(Self.dateLine(for: session))
                .font(.title2).fontWeight(.bold)
            totalsStrip
            Text("Volume = load moved × reps, one convention across all exercises — bodyweight counted for pull-up & dip")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            // Whole-session note (written at finish time). Read-only; shown when it has TEXT or AUDIO
            // (a voice-only session note has audio + empty text). Listen-only playback (v7).
            if (session.note?.isEmpty == false) || session.audioPath != nil {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.caption).foregroundStyle(.secondary)
                    if let note = session.note, !note.isEmpty {
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    NotePlaybackControl(audioKey: session.id.uuidString,
                                        audioFilename: session.audioPath,
                                        durationSec: session.durationSec,
                                        player: player)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var totalsStrip: some View {
        let vol = (try? repo.sessionVolume(sessionID: session.id))
        let line = Self.totalsLineText(volume: vol,
                                       workingSetCount: sets.filter { $0.setKind == "working" }.count,
                                       exerciseCount: Set(sets.map { $0.exerciseID }).count,
                                       minutes: repo.durationMinutes(for: session), displayUnit: displayUnit)
        let note = SetFormatting.excludedVolumeNote(vol?.excludedNonKgSetCount ?? 0)
        return VStack(alignment: .leading, spacing: 2) {
            Text(line)
                .font(.subheadline)
                .foregroundStyle(.primary)
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Grouping (per variation, first-appearance order)

    struct VariationGroup {
        let variationKey: String
        let exerciseID: String
        let sets: [WorkoutSet]
    }

    private var variationGroups: [VariationGroup] {
        var seen = Set<String>()
        let orderedKeys = sets.map { $0.variationKey }.filter { seen.insert($0).inserted }
        return orderedKeys.map { key in
            let groupSets = sets.filter { $0.variationKey == key }
            return VariationGroup(
                variationKey: key,
                exerciseID: groupSets.first?.exerciseID ?? "",
                sets: groupSets
            )
        }
    }

    /// Each variation card shows its own note, looked up by (exerciseID, variationKey). The full
    /// entity is passed so the card can render both its text AND (v6) its voice-note playback.
    private func noteEntity(for group: VariationGroup) -> ExerciseNote? {
        notes.first { $0.exerciseID == group.exerciseID && $0.variationKey == group.variationKey }
    }

    private var exerciseNames: [String] {
        (try? repo.exerciseNames(sessionID: session.id)) ?? []
    }

    // MARK: Editing and adding a set

    /// Opens the set sheet for `set` — the set to edit, or for `.add` the card's last set — named by the card's
    /// exercise and variation.
    private func openSetSheet(for set: WorkoutSet, mode: SessionDetailSetSheetMode, in group: VariationGroup) {
        setBeingEdited = SessionDetailSetEditTarget(
            set: set, mode: mode,
            exerciseName: ExerciseCatalog.exercise(id: group.exerciseID)?.name ?? group.exerciseID,
            variation: group.sets.first.map { SetFormatting.variationSubtitle(for: $0) } ?? "")
    }

    // MARK: Deleting a set

    /// A set's trash in edit mode: the question `FinishedWorkoutEdit.deleteQuestion` picks over the session's sets.
    /// `.set` → "Delete Set?" for this set, its position and its row's notation; `.exercise` and `.workout` → exactly
    /// the card trash's "Delete Exercise?" (HI4) and "Delete Workout?" (HI3), so a delete never leaves a card or a
    /// workout with no set.
    private func requestDelete(of set: WorkoutSet, number: Int, in group: VariationGroup) {
        switch FinishedWorkoutEdit.deleteQuestion(for: set, in: sets) {
        case .set:
            setToDelete = SessionDetailSetDeleteTarget(
                set: set, number: number, notation: SetFormatting.notation(for: set, displayUnit: displayUnit))
        case .exercise:
            isLastVariationDelete = false
            variationToDelete = group
        case .workout:
            isLastVariationDelete = true
            variationToDelete = group
        }
    }

    // MARK: Closing

    /// Leaves the navigation stack this screen was pushed on — at most once, so this screen's own delete and its
    /// workout's disappearance never dismiss twice (a second dismiss could pop the list it was opened from).
    private func closeOnce() {
        guard !hasClosed else { return }
        hasClosed = true
        dismiss()
    }

    /// Whether the session passed in is not the workout this screen was opened for — a rebuilt link handed it another.
    private var isHandedAnotherWorkout: Bool { session.id != openedForID }

    /// Closes the screen when the workout it was opened for is no longer stored, or a rebuilt link hands it another
    /// (`docs/features/history.md` "Session detail"); a change that leaves the workout stored never closes it. Only
    /// while shown — `.onAppear` calls it again. `storedSession` judges the opened-for workout while the two ids agree.
    private func closeIfGone() {
        guard isShown, isHandedAnotherWorkout || storedSession.isEmpty else { return }
        closeOnce()
    }

    /// The totals strip's line — volume · set count · "N exercises" · minutes — the volume through
    /// `SetFormatting.sessionVolumeText`, the same rule as SessionRow and Today.
    static func totalsLineText(volume: (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int)?,
                               workingSetCount: Int, exerciseCount: Int, minutes: Int?, displayUnit: String) -> String {
        var parts = [SetFormatting.sessionVolumeText(volume, displayUnit: displayUnit),
                     SetFormatting.setCountLabel(workingSetCount),
                     "\(exerciseCount) \(exerciseCount == 1 ? "exercise" : "exercises")"]
        if let minutes { parts.append("\(minutes) min") }
        return parts.joined(separator: " · ")
    }

    /// The workout's date on its title and header — HI7's date line, made from the workout's day (`WorkoutDay`: its
    /// stored day, or for an unreadable one the moment's day in the phone's zone) through
    /// `SessionFormatting.dateLabel(for:)`, as on Today and the History list ("Tue · Aug 18"; with the year only when
    /// the day's year is not the phone's year of now). The clock, time zone and locale default to the device's; only a
    /// test passes others.
    static func dateLine(for session: WorkoutSession, now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent,
                         locale: Locale = .autoupdatingCurrent) -> String {
        let day = WorkoutDay(session, timeZone: timeZone)
        return SessionFormatting.dateLabel(for: day, now: now, timeZone: timeZone, locale: locale)
    }
}

// MARK: - Variation card

private struct VariationCard: View {
    let group: SessionDetailView.VariationGroup
    let bodyweightKg: Double?
    let e1RMKg: Double?
    let volume: (volumeKg: Double, usedRepsOnlyFallback: Bool)?
    let note: ExerciseNote?
    let player: VoiceNotePlayer
    let displayUnit: String
    /// The screen is in edit mode: the head shows the trash button and each set row is the "Edit set n" button with
    /// its "Delete set n" trash. The plain view has no changing control.
    let isEditing: Bool
    let onDelete: () -> Void
    /// A set row tapped in edit mode: the set and its 1-based position in this card (LG4).
    let onEditSet: (WorkoutSet, Int) -> Void
    /// A set's trash tapped in edit mode: the set and its 1-based position in this card (LG4).
    let onDeleteSet: (WorkoutSet, Int) -> Void
    /// The card's "Add Set" tapped in edit mode.
    let onAddSet: () -> Void

    /// The note's text, or nil when empty (a voice-only note has audio + empty text).
    private var noteText: String? {
        guard let t = note?.text, !t.isEmpty else { return nil }
        return t
    }

    private var loadKind: String {
        ExerciseCatalog.exercise(id: group.exerciseID)?.loadKind ?? "external"
    }
    /// BW± display applies ONLY to bodyweight-plus (externalAdded) — NOT stack/band, which also have a
    /// derived loadType of "bodyweight" but carry no kg (Build 3d fix — was keyed off loadType). Named
    /// for its basis (loadKind, not loadType) per the Build 3e audit.
    private var isBodyweightLoadKind: Bool { loadKind == "externalAdded" }
    /// Stack/band exercises carry no kg → no volume / e1RM / BW metric applies.
    private var isNonKg: Bool { loadKind == "stack" || loadKind == "band" }

    private var exerciseName: String {
        ExerciseCatalog.exercise(id: group.exerciseID)?.name ?? group.exerciseID
    }

    private var subtitle: String {
        group.sets.first.map { SetFormatting.variationSubtitle(for: $0) } ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Head
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exerciseName)
                        .font(.headline)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isEditing {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sessionDetailCardTrash")
                }
            }

            metricsRow

            Divider()

            // Set list — rendered via SetFormatting (no hand-rolled load rendering); in edit mode each row is the
            // "Edit set n" button with the "Delete set n" trash beside it (`SessionDetailSetRow`).
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(group.sets.enumerated()), id: \.element.id) { index, set in
                    SessionDetailSetRow(set: set, number: index + 1, displayUnit: displayUnit,
                                        isEditing: isEditing, onEdit: { onEditSet(set, index + 1) },
                                        onDelete: { onDeleteSet(set, index + 1) })
                }
                // Edit mode only: under the last set row, above the note.
                if isEditing {
                    SessionDetailAddSetRow(variationKey: group.variationKey, onAdd: onAddSet)
                }
            }

            // The note row shows when it has TEXT or AUDIO (a voice-only note has audio + empty
            // text). Listen-only playback (v6) sits on the right; text stays visible.
            if let note, (noteText != nil || note.audioPath != nil) {
                Divider()
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.caption).foregroundStyle(.secondary)
                    if let noteText {
                        Text(noteText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    NotePlaybackControl(audioKey: note.id.uuidString,
                                        audioFilename: note.audioPath,
                                        durationSec: note.durationSec,
                                        player: player)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    // MARK: metrics

    @ViewBuilder
    private var metricsRow: some View {
        HStack(spacing: 20) {
            if isNonKg {
                // stack/band: no kg metric (volume excluded, no e1RM). The set list shows the
                // position/label via SetFormatting; nothing kg-based to show here.
                EmptyView()
            } else if isBodyweightLoadKind {
                metric(label: "BW", value: bodyweightKg.map { UnitConversion.formatWeight($0, unit: displayUnit) } ?? "—")
                if bodyweightKg != nil, let volume, !(volume.usedRepsOnlyFallback && volume.volumeKg == 0) {
                    metric(label: "Volume", value: UnitConversion.formatWeight(volume.volumeKg, unit: displayUnit))
                }
            } else {
                if let volume {
                    metric(label: "Volume", value: UnitConversion.formatWeight(volume.volumeKg, unit: displayUnit))
                }
                if let e1RMKg {
                    metric(label: "e1RM", value: UnitConversion.formatWeight(e1RMKg, unit: displayUnit))
                }
            }
        }
    }

    private func metric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.caption2).fontWeight(.semibold)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.subheadline).fontWeight(.semibold)
        }
    }

}
