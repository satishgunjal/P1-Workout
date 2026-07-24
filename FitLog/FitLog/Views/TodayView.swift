import SwiftUI
import SwiftData
import Combine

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

    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    @State private var showActiveWorkout = false
    @State private var showSettings = false
    @State private var showDiscardAlert = false
    @State private var showHealthComingSoon = false
    @State private var elapsedSeconds: Int = 0

    @Environment(\.modelContext) private var modelContext
    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    dateEyebrow

                    if let active = activeSessions.first {
                        if repo.isSessionStale(active) {
                            staleSessionCard(session: active)
                        } else {
                            activeSessionCard(session: active)
                        }
                    }

                    streakCard
                    connectHealthCard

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
            .navigationTitle("FitLog")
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
                    ActiveWorkoutView(session: session)
                }
            }
            .alert("Discard Workout?", isPresented: $showDiscardAlert) {
                Button("Discard", role: .destructive) { discardSession() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete this workout session and cannot be undone.")
            }
            .alert("Coming Soon", isPresented: $showHealthComingSoon) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Apple Health integration is coming in a future update.")
            }
            .onReceive(ticker) { _ in
                if let session = activeSessions.first {
                    elapsedSeconds = Int(Date().timeIntervalSince(session.startedAt))
                }
            }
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

    private func activeSessionCard(session: WorkoutSession) -> some View {
        Button { showActiveWorkout = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Workout in Progress")
                        .font(.headline)
                    Spacer()
                    Text("\(activeSetCount(session: session)) sets")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                let names = activeExerciseNames(session: session)
                if !names.isEmpty {
                    Text(names)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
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
        .accessibilityLabel("Resume workout")
        .accessibilityHint("Opens the active workout")
    }

    // MARK: - Stale session card

    private func staleSessionCard(session: WorkoutSession) -> some View {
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
            let names = activeExerciseNames(session: session)
            if !names.isEmpty {
                Text(names)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            HStack(spacing: 10) {
                Button("Resume") { showActiveWorkout = true }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .accessibilityLabel("Resume Workout")
                Button("Finish") { finishSession() }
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
                Text("\(sets) working \(sets == 1 ? "set" : "sets") · \(workouts) \(workouts == 1 ? "workout" : "workouts") this week")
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

    // MARK: - Connect Apple Health placeholder

    private var connectHealthCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .font(.title2)
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect Apple Health")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("See sleep, heart, steps, and activity before training.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Connect") { showHealthComingSoon = true }
                .font(.subheadline)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Connect Apple Health")
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(14)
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
            }
        }
    }

    private func lastWorkoutCard(session: WorkoutSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(relativeDate(session.startedAt))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            let names = (try? repo.exerciseNames(sessionID: session.id)) ?? []
            if !names.isEmpty {
                Text(names.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Text(lastWorkoutStatLine(session: session))
                .font(.caption)
                .foregroundStyle(.secondary)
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
                Button(action: startSession) {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .frame(width: 56, height: 56)
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(Circle())
                        .shadow(radius: 4, y: 2)
                }
                .accessibilityLabel("Start Workout")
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
        let cal = Calendar.current
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())),
              let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return 0 }
        return finishedSessions.filter { $0.startedAt >= weekStart && $0.startedAt < weekEnd }.count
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

    private func activeExerciseNames(session: WorkoutSession) -> String {
        var seen = Set<String>()
        return allWorkingSets
            .filter { $0.sessionID == session.id }
            .sorted { $0.orderIndex < $1.orderIndex }
            .compactMap { set -> String? in
                guard seen.insert(set.exerciseID).inserted else { return nil }
                return ExerciseCatalog.exercise(id: set.exerciseID)?.name
            }
            .joined(separator: ", ")
    }

    private func activeSetCount(session: WorkoutSession) -> Int {
        allWorkingSets.filter { $0.sessionID == session.id }.count
    }

    private func relativeDate(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none
        return f.string(from: date)
    }

    private func lastWorkoutStatLine(session: WorkoutSession) -> String {
        let count = allWorkingSets.filter { $0.sessionID == session.id }.count
        var parts = ["\(count) \(count == 1 ? "set" : "sets")"]
        if let minutes = repo.durationMinutes(for: session) { parts.append("\(minutes) min") }
        if let top = topLoadedSet(sessionID: session.id) {
            let load = UnitConversion.formatWeight(top.externalLoadKg ?? 0, unit: displayUnit)
            parts.append("Top: \(load) × \(top.reps)")
        }
        return parts.joined(separator: " · ")
    }

    private func topLoadedSet(sessionID: UUID) -> WorkoutSet? {
        allWorkingSets
            .filter { $0.sessionID == sessionID && ($0.externalLoadKg ?? 0) > 0 }
            .max { ($0.externalLoadKg ?? 0) < ($1.externalLoadKg ?? 0) }
    }

    // MARK: - Actions

    private func startSession() {
        guard activeSessions.isEmpty else { return }
        let session = WorkoutSession(
            dayKey: DateFormatter.localDayKey(from: Date()),
            bodyweightKg: mostRecentBodyweightKg()
        )
        modelContext.insert(session)
        try? modelContext.save()
        NotificationService.scheduleStaleWorkoutAlert()
        showActiveWorkout = true
    }

    /// Snapshot weight for a new session's lift math: the most recent logged
    /// `BodyweightEntry` by `loggedAt`. nil if none exists (same empty-field
    /// behavior as before). Replaces the retired `defaultBodyweightKg` key.
    private func mostRecentBodyweightKg() -> Double? {
        var descriptor = FetchDescriptor<BodyweightEntry>(
            sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first?.weightKg
    }

    private func finishSession() {
        guard let session = activeSessions.first else { return }
        session.status = "finished"
        session.finishedAt = Date()
        try? modelContext.save()
        NotificationService.cancelStaleWorkoutAlert()
    }

    private func discardSession() {
        guard let session = activeSessions.first else { return }
        try? repo.deleteSession(session)
        NotificationService.cancelStaleWorkoutAlert()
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
