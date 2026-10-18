import SwiftUI
import SwiftData

// MARK: - History overview (Screen 1)

struct HistoryView: View {
    /// All finished sessions, newest first. The list below the calendar is driven by
    /// this and is independent of the calendar's viewed month.
    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "finished" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    )
    private var sessions: [WorkoutSession]

    @Environment(\.modelContext) private var modelContext

    /// First-of-month for the calendar's currently-viewed month. Paged independently
    /// with the chevrons; paging does NOT re-scope the session list.
    @State private var viewedMonth: Date = HistoryView.startOfMonth(Date())

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            MonthCalendarView(
                                viewedMonth: $viewedMonth,
                                trainedDays: trainedDays,
                                workoutCount: monthWorkoutCount
                            )
                            .padding(.horizontal)

                            sessionList
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("History")
        }
    }

    // MARK: Calendar data (via repository derivations, scoped to the viewed month)

    private var viewedComps: DateComponents {
        Calendar.current.dateComponents([.year, .month], from: viewedMonth)
    }

    private var trainedDays: Set<Int> {
        guard let y = viewedComps.year, let m = viewedComps.month else { return [] }
        return (try? repo.trainedDays(year: y, month: m)) ?? []
    }

    private var monthWorkoutCount: Int {
        guard let y = viewedComps.year, let m = viewedComps.month else { return 0 }
        return (try? repo.finishedSessions(year: y, month: m).count) ?? 0
    }

    // MARK: Session list, grouped by week

    private var sessionList: some View {
        LazyVStack(alignment: .leading, spacing: 16, pinnedViews: []) {
            ForEach(groupedSessions, id: \.title) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.title)
                        .font(.subheadline).fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)

                    ForEach(group.sessions) { session in
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            SessionRow(session: session)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }
                }
            }
        }
    }

    private var groupedSessions: [(title: String, sessions: [WorkoutSession])] {
        var order: [String] = []
        var map: [String: [WorkoutSession]] = [:]
        for session in sessions {
            let title = Self.weekBucketTitle(for: session.startedAt)
            if map[title] == nil { order.append(title); map[title] = [] }
            map[title]?.append(session)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No Workouts Yet")
                .font(.title3).fontWeight(.semibold)
            Text("Finished workouts will appear here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Date helpers

    static func startOfMonth(_ date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    /// "This Week" / "Last Week" for recent sessions; "LLLL yyyy" (e.g. "June 2026")
    /// for older ones. Recent + readable, and preserves most-recent-first ordering.
    static func weekBucketTitle(for date: Date) -> String {
        let cal = Calendar.current
        let now = Date()
        let (w, y) = (cal.component(.weekOfYear, from: date), cal.component(.yearForWeekOfYear, from: date))
        let (nowW, nowY) = (cal.component(.weekOfYear, from: now), cal.component(.yearForWeekOfYear, from: now))
        if w == nowW && y == nowY { return "This Week" }
        if let lastWeek = cal.date(byAdding: .weekOfYear, value: -1, to: now),
           cal.component(.weekOfYear, from: lastWeek) == w,
           cal.component(.yearForWeekOfYear, from: lastWeek) == y {
            return "Last Week"
        }
        let f = DateFormatter()
        f.dateFormat = "LLLL yyyy"
        return f.string(from: date)
    }
}

// MARK: - Month calendar

private struct MonthCalendarView: View {
    @Binding var viewedMonth: Date
    let trainedDays: Set<Int>
    let workoutCount: Int

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible()), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            eyebrow
            weekdayHeader
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    dayCell(day)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    private var header: some View {
        HStack {
            Text(monthTitle)
                .font(.headline)
            Spacer()
            Button { page(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous month")
            Button { page(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next month")
                .padding(.leading, 12)
        }
    }

    private var eyebrow: some View {
        Text("\(workoutCount) \(workoutCount == 1 ? "workout" : "workouts") in \(monthNameOnly)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var weekdayHeader: some View {
        HStack {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2).fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Int?) -> some View {
        if let day {
            let trained = trainedDays.contains(day)
            let today = isToday(day)
            Text("\(day)")
                .font(.callout)
                .fontWeight(trained ? .semibold : .regular)
                .foregroundStyle(trained ? Color.white : Color.primary)
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(trained ? Color.accentColor : Color.clear)
                )
                .overlay(
                    Circle().strokeBorder(Color.accentColor, lineWidth: today ? 1.5 : 0)
                )
                .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(height: 34).frame(maxWidth: .infinity)
        }
    }

    // MARK: derivations

    /// Weekday symbols rotated to the locale's first weekday.
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Leading nil padding + day numbers for the viewed month.
    private var cells: [Int?] {
        guard let range = calendar.range(of: .day, in: .month, for: viewedMonth),
              let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: viewedMonth))
        else { return [] }
        let leading = (calendar.component(.weekday, from: firstOfMonth) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + range.map { Optional($0) }
    }

    private func isToday(_ day: Int) -> Bool {
        let now = Date()
        let comps = calendar.dateComponents([.year, .month], from: viewedMonth)
        let nowComps = calendar.dateComponents([.year, .month, .day], from: now)
        return comps.year == nowComps.year && comps.month == nowComps.month && nowComps.day == day
    }

    private func page(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: viewedMonth) {
            viewedMonth = next
        }
    }

    private var monthTitle: String {
        let f = DateFormatter(); f.dateFormat = "LLLL yyyy"
        return f.string(from: viewedMonth)
    }

    private var monthNameOnly: String {
        let f = DateFormatter(); f.dateFormat = "LLLL"
        return f.string(from: viewedMonth)
    }
}

// MARK: - Session detail (Screen 2)

struct SessionDetailView: View {
    let session: WorkoutSession

    @Query private var sets: [WorkoutSet]
    @Query private var notes: [ExerciseNote]
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    @State private var variationToDelete: VariationGroup? = nil
    @State private var isLastVariationDelete = false
    /// Shared read-only playback engine for this screen — one note plays at a time (v6 + v7).
    @State private var player = VoiceNotePlayer()

    init(session: WorkoutSession) {
        self.session = session
        let sid = session.id
        _sets = Query(
            filter: #Predicate<WorkoutSet> { $0.sessionID == sid },
            sort: [SortDescriptor(\.orderIndex)]
        )
        _notes = Query(filter: #Predicate<ExerciseNote> { $0.sessionID == sid })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                ForEach(variationGroups, id: \.variationKey) { group in
                    VariationCard(
                        group: group,
                        bodyweightKg: session.bodyweightKg,
                        e1RMKg: (try? repo.bestE1RM(variationKey: group.variationKey, sessionID: session.id)) ?? nil,
                        volume: (try? repo.variationVolume(variationKey: group.variationKey, sessionID: session.id)),
                        note: noteEntity(for: group),
                        player: player,
                        displayUnit: displayUnit,
                        onDelete: {
                            isLastVariationDelete = variationGroups.count == 1
                            variationToDelete = group
                        }
                    )
                }
            }
            .padding()
        }
        .navigationTitle(Self.dateLine(for: session.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        // Playback must not outlive the screen (LOCKED stop-on-leave, mirrors the logger).
        .onDisappear { player.stop() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { player.stop() } }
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
                    } catch {
                        // A failed delete changes nothing (it rolls back), so the workout is still here:
                        // the screen stays open with the failure message.
                        print("[FitLog] ⚠️ Session delete failed: \(error)")
                        ErrorReporter.shared.report("Couldn't delete — please try again")
                        variationToDelete = nil
                        return
                    }
                    variationToDelete = nil
                    dismiss()
                }
            } else {
                Button("Delete", role: .destructive) {
                    if let group = variationToDelete {
                        var gone = false
                        do {
                            gone = try WriteCommandExecutor(context: modelContext).deleteVariation(variationKey: group.variationKey, from: session, origin: .userUI)
                        } catch {
                            print("[FitLog] ⚠️ Variation delete failed: \(error)")
                            ErrorReporter.shared.report("Couldn't delete — please try again")
                        }
                        variationToDelete = nil
                        if gone { dismiss() }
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

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SessionFormatting.exerciseTitle(exerciseNames))
                .font(.caption).fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(Self.dateLine(for: session.startedAt))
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

    /// The session's date on its title and header — HI7's date line, the same `SessionFormatting.dateLabel`
    /// form as Today and the History list ("Tue · Aug 18"; with the year only outside the current year). The
    /// clock, time zone and locale default to the device's; only a test passes others.
    static func dateLine(for date: Date, now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent,
                         locale: Locale = .autoupdatingCurrent) -> String {
        SessionFormatting.dateLabel(date, timeZone: timeZone, locale: locale, now: now)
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
    let onDelete: () -> Void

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
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }

            metricsRow

            Divider()

            // Set list — rendered via SetFormatting (no hand-rolled load rendering)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(group.sets.enumerated()), id: \.element.id) { index, set in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(width: 30, alignment: .leading)
                        Text(SetFormatting.notation(for: set, displayUnit: displayUnit))
                            .font(.body).fontWeight(.medium)
                        if set.setKind == "warmup" { warmupTag }
                        Spacer()
                        if let rir = set.rir { rirTag(rir) }
                    }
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

    private var warmupTag: some View {
        Text("W")
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.orange.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    /// RIR 0 or 1 → amber (near-max effort); 2+ → neutral; nil → no tag (handled by caller).
    private func rirTag(_ rir: Int) -> some View {
        let nearMax = rir <= 1
        return Text("RIR \(rir)")
            .font(.caption2).fontWeight(.medium)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background((nearMax ? Color.orange : Color.gray).opacity(0.18))
            .foregroundStyle(nearMax ? Color.orange : Color.secondary)
            .clipShape(Capsule())
    }
}
