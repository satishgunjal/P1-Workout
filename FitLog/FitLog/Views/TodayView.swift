import SwiftUI
import SwiftData
import Combine
import UIKit

struct TodayView: View {
    @Query(filter: #Predicate<WorkoutSession> { $0.status == "active" })
    private var activeSessions: [WorkoutSession]

    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "finished" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    )
    private var finishedSessions: [WorkoutSession]

    @Query(filter: #Predicate<WorkoutSet> { $0.setKind == "working" })
    private var allWorkingSets: [WorkoutSet]

    // Routines (v8) for the start-from-routine entry. Only routines with ≥1 entry are startable.
    @Query(sort: \Routine.sortOrder) private var routines: [Routine]
    @Query private var routineEntries: [RoutineExercise]

    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    @State private var showActiveWorkout = false
    /// Transient start-order intent for the next session (Build 2). Empty = normal empty start.
    /// Consumed by ActiveWorkoutView.onAppear; never persisted on WorkoutSession.
    @State private var pendingRoutineQueue: [RoutineQueueEntry] = []
    @State private var showSettings = false
    @State private var showDiscardAlert = false
    @State private var showEmptyFinishDialog = false
    @State private var showHealthPrimer = false
    @State private var showReadinessDetail = false
    @State private var elapsedSeconds: Int = 0
    /// Training load from FitLog's own finished sets, for the readiness verdict's training context (Phase 5.4 slice
    /// 2b). Recomputed on every readiness request and when a workout finishes — never per render, as the 1-second ticker
    /// re-renders this view. It never changes the verdict (HK15).
    @State private var trainingLoad: TrainingLoadSummary?
    /// The DUE routine among today's (routines.md RT15) — recomputed on appearing, on returning to the foreground and
    /// when the sessions or routines change (`refreshDueRoutine`), never per render: the 1-second ticker re-renders.
    @State private var dueRoutineID: UUID?

    @Environment(\.modelContext) private var modelContext
    /// Readiness re-reads Health when the app returns to the foreground ((bz)), unless a reading less than five minutes
    /// old serves it (`ReadinessFreshness`): an app left in memory overnight would otherwise keep showing yesterday's
    /// figures.
    @Environment(\.scenePhase) private var scenePhase
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Shared readiness source (Stage 2/3). Reads Health only; the card's daily summary is recorded by
    /// `refreshReadiness` (the daily readiness history, `ReadinessRefresh`), never a raw reading.
    private let health = HealthKitManager.shared
    /// Bridge for notification-tap routing (Notifications Stage 2).
    private let router = AppRouter.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Today's title, drawn in the page (TodayTitle); the bar shows none of its own.
                    VStack(alignment: .leading, spacing: 4) {
                        TodayTitle()
                        dateEyebrow
                    }

                    if let active = activeSessions.first {
                        if repo.isSessionStale(active) {
                            staleSessionCard(session: active)
                        } else {
                            activeSessionCard(session: active)
                        }
                    }

                    streakCard
                    ReadinessCardView(health: health, trainingLoad: trainingLoad, onTap: handleReadinessTap)
                    todaysRoutineRows

                    if finishedSessions.isEmpty && activeSessions.isEmpty {
                        emptyState
                    } else if !finishedSessions.isEmpty {
                        lastWorkoutSection
                        if finishedSessions.count > 1 { earlierSection }
                    }
                }
                .padding()
                .padding(.bottom, 72)
            }
            // Pull to refresh: a refresh the user starts — it writes the day's record (F3).
            .refreshable { await refreshReadiness(.pullToRefresh) }
            // The title stays for iOS's own use (the back button's menu on a pushed screen); the bar shows none of it,
            // at rest or scrolled — the page draws Today's title (TodayTitle).
            .navigationTitle(AppName.full)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                fabButton.padding([.bottom, .trailing], 24)
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showActiveWorkout) {
                if let session = activeSessions.first {
                    ActiveWorkoutView(session: session, routineQueue: pendingRoutineQueue)
                }
            }
            .alert("Discard Workout?", isPresented: $showDiscardAlert) {
                Button("Discard", role: .destructive) { discardSession() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete this workout session and cannot be undone.")
            }
            // SOFT empty-finish rule: an empty "Finish" tap offers the CHOICE (finish anyway / discard), never
            // finishing silently. A non-empty finish skips this and finishes as before.
            .confirmationDialog("This workout is empty", isPresented: $showEmptyFinishDialog, titleVisibility: .visible) {
                Button("Finish anyway") { finishSession() }
                Button("Discard", role: .destructive) { discardSession() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Nothing was logged. Finish it anyway, or discard it?")
            }
            .sheet(isPresented: $showHealthPrimer) { HealthPrimerView() }
            .navigationDestination(isPresented: $showReadinessDetail) {
                ReadinessDetailView(health: health, trainingLoad: trainingLoad)
            }
            .task { await refreshReadiness(.todayAppears) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshDueRoutine(); Task { await refreshReadiness(.todayForeground) } }
            }
            .onChange(of: finishedSessions.count) { _, _ in refreshTrainingLoad() }
            .onChange(of: dueRoutineInputs) { _, _ in refreshDueRoutine() }
            .onChange(of: showHealthPrimer) { _, isPresented in
                guard !isPresented else { return }
                // The primer closed by ANY route (Continue, Not Now, Cancel, a swipe): stop asking for heart rate for
                // the rest of this session (F3), so the card reaches the detail screen again — before the refresh.
                health.heartRatePrimerDismissed()
                // The user may have just granted access in the primer → refresh.
                Task { await refreshReadiness(.primerClosed) }
            }
            .onReceive(ticker) { _ in
                if let session = activeSessions.first {
                    elapsedSeconds = Int(Date().timeIntervalSince(session.startedAt))
                }
            }
            .onChange(of: activeSessions.isEmpty) { _, isEmpty in
                // Safety reset: never leave the fullScreenCover stranded presenting a nil
                // session (e.g. after discard deletes the active session). Guards every
                // session-ending path, present and future.
                if isEmpty { showActiveWorkout = false }
            }
            .onChange(of: router.openActiveWorkoutToken) { _, _ in
                // A notification tap (rest-done or stale) asked to open the active workout while
                // this view was mounted — reconcile it now.
                reconcileOpenRoute()
            }
            .onAppear {
                // Compare-and-consume: a tap that bumped the token while this view was UNMOUNTED
                // (e.g. under a lock gate that unmounts the tab tree) is applied on return; an
                // already-consumed token is not re-applied. See AppRouter.consumeOpenRoute.
                reconcileOpenRoute()
                refreshDueRoutine()
            }
        }
    }

    // MARK: - Notification route

    /// Reconcile a pending notification-tap route (compare-and-consume). Opens the active-workout
    /// cover only if the token is NEW and a session is active — preserving the existing guard and
    /// never double-firing a token already consumed. Called on both token change and appear.
    private func reconcileOpenRoute() {
        if router.consumeOpenRoute(hasActiveSession: activeSessions.first != nil) {
            showActiveWorkout = true
        }
    }

    // MARK: - Date eyebrow

    private var dateEyebrow: some View {
        HStack {
            Text(dateEyebrowText)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer()
        }
    }

    private var dateEyebrowText: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: Date())
    }

    // MARK: - Active session card (normal)

    /// The count and the exercise line come from ALL the workout's sets — warm-ups too — read through a live query
    /// (`TodayActiveSessionSets`), so the card is up to date when the logger closes (`TodayActiveCard`).
    private func activeSessionCard(session: WorkoutSession) -> some View {
        TodayActiveSessionSets(sessionID: session.id) { sets in
            activeSessionCardBody(countText: TodayActiveCard.countText(for: sets),
                                  entries: TodayActiveCard.entries(for: sets))
        }
    }

    private func activeSessionCardBody(countText: String, entries: [String]) -> some View {
        Button { showActiveWorkout = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Workout in Progress")
                        .font(.headline)
                    Spacer()
                    Text(countText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !entries.isEmpty {
                    SessionTitleLine(entries: entries)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
                Text(formattedElapsed + " elapsed")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.blue.opacity(0.08))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.blue.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("todayActiveCard")
        .accessibilityLabel("Resume workout")
        .accessibilityValue(countText)
        .accessibilityHint("Opens the active workout")
    }

    // MARK: - Stale session card

    /// The exercise line comes from ALL the workout's sets, through the same live query and function as the in-progress
    /// card (`TodayActiveCard.entries`). This card shows no set count.
    private func staleSessionCard(session: WorkoutSession) -> some View {
        TodayActiveSessionSets(sessionID: session.id) { sets in
            staleSessionCardBody(session: session, entries: TodayActiveCard.entries(for: sets))
        }
    }

    private func staleSessionCardBody(session: WorkoutSession, entries: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Workout Still Active")
                    .font(.headline)
                Text("Stale")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.18))
                    .foregroundStyle(.orange)
                    .clipShape(Capsule())
                Spacer()
            }
            Text("Started \(startedAgoText(session: session))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !entries.isEmpty {
                SessionTitleLine(entries: entries)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }
            HStack(spacing: 10) {
                Button("Resume") { showActiveWorkout = true }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .accessibilityLabel("Resume Workout")
                Button("Finish") { finishTapped() }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .accessibilityLabel("Finish Workout")
                Button("Discard") { showDiscardAlert = true }
                    .foregroundStyle(.red)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .accessibilityLabel("Discard Workout")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.06))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.orange.opacity(0.4), lineWidth: 1))
    }

    // MARK: - Streak card

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(currentStreak)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                Text("day streak")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)
            }

            weekDotsRow

            let sets = setsThisWeek
            let workouts = workoutsThisWeek
            let noData = finishedSessions.isEmpty && activeSessions.isEmpty

            if noData {
                Text("Start your first streak")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(SetFormatting.setCountLabel(sets, working: true)) · \(workouts) \(workouts == 1 ? "workout" : "workouts") this week")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(14)
    }

    // MARK: - Week dots

    private var weekDayItems: [(label: String, dayKey: String)] {
        let cal = Calendar.current
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date()))
        else { return [] }
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEEE"
        return (0..<7).compactMap { offset -> (label: String, dayKey: String)? in
            guard let date = cal.date(byAdding: .day, value: offset, to: weekStart) else { return nil }
            return (fmt.string(from: date), DateFormatter.localDayKey(from: date))
        }
    }

    private var weekDotsRow: some View {
        let trained = trainedDaysThisWeek
        let todayKey = DateFormatter.localDayKey(from: Date())
        return HStack(spacing: 0) {
            ForEach(weekDayItems, id: \.dayKey) { item in
                WeekDotCell(
                    label: item.label,
                    isTrained: trained.contains(item.dayKey),
                    isToday: item.dayKey == todayKey
                )
            }
        }
    }

    // MARK: - Readiness refresh + routing

    /// Recompute readiness signals if the user has connected Health, then record what the card shows as the current
    /// sleep day's record in the daily readiness history — through the shared step (`ReadinessRefresh.run`) and the
    /// ONE writer (`ReadinessHistoryStore`; never the fetch layer, HK10). Every one of Today's refreshes writes; the
    /// store writes only while connected and before 6 PM on the waking day; a failed write is logged only. On appearing
    /// and on returning to the foreground, a fresh reading or a read still running serves Today (`ReadinessFreshness`):
    /// then nothing is read or recorded, and only the training load is.
    private func refreshReadiness(_ trigger: ReadinessRefreshTrigger) async {
        refreshTrainingLoad()
        await ReadinessRefresh.run(trigger, health: health, container: modelContext.container,
                                   trainingLoad: trainingLoad)
    }

    /// The training load as of now (`TrainingLoadLogic.summary` over `WorkoutRepository.loadSetRows`, the 35 days it
    /// reads). A read; on a failure it is logged and the training context is simply left out.
    private func refreshTrainingLoad() {
        let now = Date()
        let calendar = Calendar.current
        let days = TrainingLoadLogic.acuteDays * (TrainingLoadLogic.chronicWeeks + 1)
        guard let since = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) else {
            trainingLoad = nil
            return
        }
        do {
            let rows = try repo.loadSetRows(since: since, calendar: calendar)
            trainingLoad = TrainingLoadLogic.summary(rows: rows, asOf: now, calendar: calendar)
        } catch {
            print("[FitLog] ⚠️ training load read failed: \(error)")
            trainingLoad = nil
        }
    }

    /// Route a readiness-card tap by its resolved intent. The primer opens on a first connect (`.connect`) and once
    /// more for a user connected before heart rate was asked (F3, the card's "Allow heart rate…" line); otherwise the
    /// connected card opens the detail screen.
    private func handleReadinessTap(_ intent: ReadinessCardTapIntent) {
        switch intent {
        case .connect:      showHealthPrimer = true
        case .openDetail:   showReadinessDetail = true
        case .openSettings: openHealthSettings()
        case .none:         break
        }
    }

    /// Deep-link to FitLog's page in iOS Settings (the closest public entry point to
    /// its Health privacy toggles). Chosen over doing nothing so the access-off card
    /// tap is useful; iOS provides no direct Settings > Privacy > Health > FitLog URL.
    private func openHealthSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Last workout

    private var lastWorkoutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Last Workout")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if let last = finishedSessions.first {
                NavigationLink(destination: SessionDetailView(session: last)) {
                    lastWorkoutCard(session: last)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("todayLastWorkoutCard")
            }
        }
    }

    private func lastWorkoutCard(session: WorkoutSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Self.lastWorkoutDateText(for: session))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            let entries = (try? repo.exerciseNames(sessionID: session.id)) ?? []
            if !entries.isEmpty {
                SessionTitleLine(entries: entries)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }
            Text(lastWorkoutStatLine(session: session))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = lastWorkoutExcludedNote(session: session) {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - Earlier sessions

    private var earlierSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Earlier")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            ForEach(finishedSessions.dropFirst().prefix(4)) { session in
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    SessionRow(session: session)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - FAB

    private var fabButton: some View {
        Group {
            if activeSessions.isEmpty {
                if startableRoutines.isEmpty {
                    // No usable routines → plain start (don't clutter the FAB for non-routine users).
                    Button(action: { startSession() }) { fabCircle }
                        .accessibilityLabel("Start Workout")
                } else {
                    // Startable routines exist → menu: empty start OR start from a routine.
                    Menu {
                        Button { startSession() } label: {
                            Label("Empty Workout", systemImage: "plus")
                        }
                        Section("Start from Routine") {
                            // The due routine first, subtitled "Due today" (RT15); iOS shows this list bottom-up.
                            let dueID = todaysRoutineOffer?.routine.id
                            ForEach(RoutineDue.menuOrder(startableRoutines, dueID: dueID)) { routine in
                                let subtitle = RoutineDue.menuSubtitle(routine, dueID: dueID)
                                Button { startFromRoutine(routine) } label: {
                                    Text(routine.name)
                                    if let subtitle { Text(subtitle) }
                                }
                            }
                        }
                    } label: {
                        fabCircle
                    }
                    .accessibilityLabel("Start Workout")
                }
            } else {
                Button { showActiveWorkout = true } label: {
                    Label("Resume", systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .shadow(radius: 4, y: 2)
                }
                .accessibilityLabel("Resume Workout")
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No workouts yet")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Start your first workout…")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    // MARK: - Computed

    private var currentStreak: Int {
        _ = finishedSessions
        return (try? repo.currentStreak()) ?? 0
    }

    private var setsThisWeek: Int {
        _ = finishedSessions
        return (try? repo.workingSetsThisWeek()) ?? 0
    }

    private var workoutsThisWeek: Int {
        Self.workoutsThisWeekCount(finishedSessions)
    }

    /// The "N workouts this week" count: the FINISHED workouts whose day (`WorkoutDay`: the stored day, or for an
    /// unreadable one the moment's day in the calendar's zone) is in the phone's week (`WorkoutDay.weekPlace`) — never
    /// read from `startedAt`. The clock and calendar default to the device's; only a test passes others
    /// (docs/features/history.md "The weeks").
    static func workoutsThisWeekCount(_ sessions: [WorkoutSession], now: Date = Date(),
                                      calendar: Calendar = .current) -> Int {
        sessions.filter {
            $0.status == "finished"
                && WorkoutDay($0, timeZone: calendar.timeZone).weekPlace(now: now, calendar: calendar) == .thisWeek
        }.count
    }

    private var trainedDaysThisWeek: Set<String> {
        _ = finishedSessions
        return (try? repo.trainedDaysThisWeek()) ?? []
    }

    private var formattedElapsed: String {
        let h = elapsedSeconds / 3600
        let m = (elapsedSeconds % 3600) / 60
        let s = elapsedSeconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    private func startedAgoText(session: WorkoutSession) -> String {
        let secs = Int(Date().timeIntervalSince(session.startedAt))
        let h = secs / 3600; let m = (secs % 3600) / 60
        if h > 0 { return "\(h)h \(m)m ago" }
        return "\(m) min ago"
    }

    private func lastWorkoutStatLine(session: WorkoutSession) -> String {
        Self.lastWorkoutStatLineText(
            workingSetCount: allWorkingSets.filter { $0.sessionID == session.id }.count,
            volume: try? repo.sessionVolume(sessionID: session.id),
            minutes: repo.durationMinutes(for: session),
            topNotation: topLoadedSet(sessionID: session.id).map { SetFormatting.notation(for: $0, displayUnit: displayUnit) },
            displayUnit: displayUnit)
    }

    /// The Last Workout card's date — HI7's date line, made from the workout's day (`WorkoutDay`: its stored day, or
    /// for an unreadable one the moment's day in the phone's zone) through `SessionFormatting.dateLabel(for:)`, as on
    /// SessionRow. The clock, time zone and locale default to the device's; only a test passes others.
    static func lastWorkoutDateText(for session: WorkoutSession, now: Date = Date(),
                                    timeZone: TimeZone = .autoupdatingCurrent,
                                    locale: Locale = .autoupdatingCurrent) -> String {
        let day = WorkoutDay(session, timeZone: timeZone)
        return SessionFormatting.dateLabel(for: day, now: now, timeZone: timeZone, locale: locale)
    }

    /// The Last Workout card's stat line — count · volume · minutes · "Top: …" — the same volume source and
    /// rule as SessionRow (`SetFormatting.sessionVolumeText`).
    static func lastWorkoutStatLineText(workingSetCount: Int,
                                        volume: (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int)?,
                                        minutes: Int?, topNotation: String?, displayUnit: String) -> String {
        var parts = [SetFormatting.setCountLabel(workingSetCount),
                     SetFormatting.sessionVolumeText(volume, displayUnit: displayUnit)]
        if let minutes { parts.append("\(minutes) min") }
        if let topNotation { parts.append("Top: \(topNotation)") }
        return parts.joined(separator: " · ")
    }

    /// Excluded-volume note for the hero card — mirrors `SessionRow.excludedNote` (nil when nothing excluded).
    private func lastWorkoutExcludedNote(session: WorkoutSession) -> String? {
        let vol = try? repo.sessionVolume(sessionID: session.id)
        return SetFormatting.excludedVolumeNote(vol?.excludedNonKgSetCount ?? 0)
    }

    private func topLoadedSet(sessionID: UUID) -> WorkoutSet? {
        allWorkingSets
            .filter { $0.sessionID == sessionID && ($0.externalLoadKg ?? 0) > 0 }
            .max { ($0.externalLoadKg ?? 0) < ($1.externalLoadKg ?? 0) }
    }

    // MARK: - Actions

    /// Routines that have at least one entry — only these can seed a start order.
    private var startableRoutines: [Routine] {
        routines.filter { r in routineEntries.contains { $0.routineID == r.id } }
    }

    /// Today's ONE routine (routines.md RT14, RT15): the due routine `refreshDueRoutine` chose, while it still exists
    /// with exercises and no workout is active.
    private var todaysRoutineOffer: RoutineWeekdays.TodayOffer? {
        guard activeSessions.isEmpty, let id = dueRoutineID,
              let routine = routines.first(where: { $0.id == id }) else { return nil }
        let count = routineEntries.filter { $0.routineID == id }.count
        return count > 0 ? RoutineWeekdays.TodayOffer(routine: routine, exerciseCount: count) : nil
    }

    /// What the due routine depends on — a change recomputes it.
    private var dueRoutineInputs: [Int] {
        [activeSessions.count, finishedSessions.count, allWorkingSets.count, routineEntries.count]
            + routines.flatMap { [$0.id.hashValue, $0.weekdayMask ?? 0, $0.sortOrder] }
    }

    /// Chooses the due routine through the one pure `RoutineDue.todaysOffer`.
    private func refreshDueRoutine() {
        let setsBySession = Dictionary(grouping: allWorkingSets, by: \.sessionID)
        let finished = finishedSessions.compactMap { session in
            session.finishedAt.map { RoutineDue.FinishedWorkout(sessionID: session.id, finishedAt: $0) }
        }
        dueRoutineID = RoutineDue.todaysOffer(routines: routines, entries: routineEntries,
                                              hasActiveWorkout: !activeSessions.isEmpty, finished: finished,
                                              sessionPairs: { RoutineDue.workingPairs(setsBySession[$0] ?? []) },
                                              now: Date(), calendar: .current)?.routine.id
    }

    /// The due routine's row, just below the Readiness card: "Today · <name>", its exercise count, and a Start button
    /// that calls `startFromRoutine` — the same start as the + menu's routine item.
    @ViewBuilder private var todaysRoutineRows: some View {
        if let offer = todaysRoutineOffer {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today · \(offer.routine.name)")
                        .font(.headline)
                    Text(offer.exerciseCount == 1 ? "1 exercise" : "\(offer.exerciseCount) exercises")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Start") { startFromRoutine(offer.routine) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Start the \(offer.routine.name) routine")
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
        }
    }

    /// Shared circular "+" FAB label (used by both the plain button and the routine menu).
    private var fabCircle: some View {
        Image(systemName: "plus")
            .font(.title2.weight(.semibold))
            .frame(width: 56, height: 56)
            .background(Color.accentColor)
            .foregroundStyle(.white)
            .clipShape(Circle())
            .shadow(radius: 4, y: 2)
    }

    /// Start a workout seeded with a routine's ordered entries (transient queue). Reuses
    /// `startSession` for creation; empty routines are not startable so this is always non-empty.
    private func startFromRoutine(_ routine: Routine) {
        let entries = (try? repo.entries(for: routine)) ?? []
        let queue = entries.map { RoutineQueueEntry(exerciseID: $0.exerciseID, variationKey: $0.variationKey) }
        guard !queue.isEmpty else { return }
        startSession(routineQueue: queue)
    }


    private func startSession(routineQueue: [RoutineQueueEntry] = []) {
        guard activeSessions.isEmpty else { return }
        pendingRoutineQueue = routineQueue   // transient start-order intent; [] for a normal start
        // Shared factory (Family 2, Build 2a) — the SAME construction the agent's start_session tool uses.
        let session = SessionFactory.newSession(in: modelContext)
        do {
            try WorkoutSessionWriteExecutor.make(modelContext, for: .start).startSession(session, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.workoutStart)
        } catch {
            // The executor took the new workout back out: nothing was started, so no logger opens and the start order
            // is dropped. A second tap on Start tries again.
            print("[FitLog] ⚠️ Start-session save failed: \(error)")
            ErrorReporter.shared.report(FailureText.workoutStart)
            pendingRoutineQueue = []
            return
        }
        // Notification permission (at WORKOUT START) and the stale-workout alert are now side effects of the
        // executor's startSession, run only after a successful save — the same for Today and Coach (follow-up aw).
        showActiveWorkout = true
    }

    // (bodyweight snapshot moved to SessionFactory.mostRecentBodyweightKg — shared by UI + agent, Build 2a)

    /// SOFT empty-finish gate for the one-tap Finish: an EMPTY session opens the choice dialog instead of
    /// finishing silently; a non-empty session finishes as before. The empty check is the SHARED repository helper.
    private func finishTapped() {
        guard let session = activeSessions.first else { return }
        if WorkoutRepository(context: modelContext).isSessionEmpty(session) {
            showEmptyFinishDialog = true
        } else {
            finishSession()
        }
    }

    private func finishSession() {
        guard let session = activeSessions.first else { return }
        do {
            try WorkoutSessionWriteExecutor.make(modelContext, for: .finish).finishSession(session, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.workoutSave)
        } catch {
            print("[FitLog] ⚠️ Finish-session save failed: \(error)")
            ErrorReporter.shared.report(FailureText.workoutSave)
        }
        // Both alerts are cancelled by the executor's finishSession after a successful save (follow-up aw).
    }

    private func discardSession() {
        guard let session = activeSessions.first else { return }
        do {
            try WriteCommandExecutor(context: modelContext).deleteSession(session, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.workoutDiscard)
        } catch {
            print("[FitLog] ⚠️ Discard delete failed: \(error)")
            ErrorReporter.shared.report(FailureText.workoutDiscard)
        }
        // Both alerts are cancelled by the executor's deleteSession after a successful save (follow-up aw).
    }
}

// MARK: - WeekDotCell

private struct WeekDotCell: View {
    let label: String
    let isTrained: Bool
    let isToday: Bool

    var body: some View {
        VStack(spacing: 4) {
            Circle()
                .fill(isTrained ? Color.accentColor : Color.clear)
                .frame(width: 28, height: 28)
                .overlay(
                    Circle().strokeBorder(
                        isToday ? Color.accentColor : (isTrained ? Color.clear : Color(.tertiaryLabel)),
                        lineWidth: isToday && !isTrained ? 1.5 : (isTrained ? 0 : 1)
                    )
                )
            Text(label)
                .font(.caption2)
                .foregroundStyle(isToday ? .primary : .secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
