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

    @State private var showActiveWorkout = false
    @State private var showSettings = false
    @State private var elapsedSeconds: Int = 0

    @Environment(\.modelContext) private var modelContext

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    metricsRow

                    if let active = activeSessions.first {
                        activeSessionBanner(session: active)
                    } else {
                        startButton
                    }

                    recentSessionsList
                }
                .padding()
            }
            .navigationTitle("FitLog")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showActiveWorkout) {
                if let session = activeSessions.first {
                    ActiveWorkoutView(session: session)
                }
            }
            .onReceive(ticker) { _ in
                if let session = activeSessions.first {
                    elapsedSeconds = Int(Date().timeIntervalSince(session.startedAt))
                }
            }
        }
    }

    // MARK: - Sub-views

    private var metricsRow: some View {
        HStack(spacing: 12) {
            MetricCard(title: "Streak", value: "\(currentStreak)", unit: "days")
            MetricCard(title: "This Week", value: "\(weekWorkouts)", unit: "workouts")
            MetricCard(title: "Last Workout", value: lastWorkoutText, unit: "")
        }
    }

    private var startButton: some View {
        Button(action: startSession) {
            Label("Start Workout", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func activeSessionBanner(session: WorkoutSession) -> some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Workout in Progress")
                        .font(.headline)
                    Text(formattedElapsed)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(activeSetCount(session: session)) sets")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Button(action: { showActiveWorkout = true }) {
                Text("Resume Workout")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
        .background(Color.blue.opacity(0.1))
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.blue.opacity(0.3), lineWidth: 1)
        )
    }

    private var recentSessionsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !finishedSessions.isEmpty {
                Text("Recent Workouts")
                    .font(.headline)
                    .padding(.bottom, 2)

                ForEach(finishedSessions.prefix(5)) { session in
                    let exerciseNames = exerciseNames(for: session)
                    SessionSummaryRow(session: session, exerciseNames: exerciseNames)
                }
            } else if activeSessions.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text("Start your first workout")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            }
        }
    }

    // MARK: - Computed

    private var currentStreak: Int {
        let dayKeys = Set(finishedSessions.map { $0.dayKey })
        var streak = 0
        var date = Date()
        let todayKey = DateFormatter.localDayKey(from: date)

        if !dayKeys.contains(todayKey) {
            guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: date) else {
                return 0
            }
            date = yesterday
        }

        while true {
            let key = DateFormatter.localDayKey(from: date)
            if dayKeys.contains(key) {
                streak += 1
                guard let prev = Calendar.current.date(byAdding: .day, value: -1, to: date) else { break }
                date = prev
            } else {
                break
            }
        }
        return streak
    }

    private var weekWorkouts: Int {
        let calendar = Calendar.current
        let now = Date()
        guard let weekStart = calendar.date(
            from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        ) else { return 0 }
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? now
        return finishedSessions.filter { $0.startedAt >= weekStart && $0.startedAt < weekEnd }.count
    }

    private var lastWorkoutText: String {
        guard let date = finishedSessions.first?.startedAt else { return "None yet" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var formattedElapsed: String {
        let h = elapsedSeconds / 3600
        let m = (elapsedSeconds % 3600) / 60
        let s = elapsedSeconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    private func exerciseNames(for session: WorkoutSession) -> String {
        let ids = allWorkingSets
            .filter { $0.sessionID == session.id }
            .map { $0.exerciseID }
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        return unique.compactMap { ExerciseCatalog.exercise(id: $0)?.name }.joined(separator: ", ")
    }

    private func activeSetCount(session: WorkoutSession) -> Int {
        allWorkingSets.filter { $0.sessionID == session.id }.count
    }

    // MARK: - Actions

    private func startSession() {
        guard activeSessions.isEmpty else { return }
        let session = WorkoutSession(
            dayKey: DateFormatter.localDayKey(from: Date()),
            bodyweightKg: UserDefaults.standard.object(forKey: UserDefaultsKeys.defaultBodyweightKg) as? Double
        )
        modelContext.insert(session)
        try? modelContext.save()
        NotificationService.scheduleStaleWorkoutAlert()
        showActiveWorkout = true
    }
}

// MARK: - MetricCard

private struct MetricCard: View {
    let title: String
    let value: String
    let unit: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3)
                .fontWeight(.bold)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if !unit.isEmpty {
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }
}

// MARK: - SessionSummaryRow

private struct SessionSummaryRow: View {
    let session: WorkoutSession
    let exerciseNames: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formattedDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(exerciseNames.isEmpty ? "—" : exerciseNames)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 6) {
                if let note = session.note, !note.isEmpty {
                    Image(systemName: "note.text")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(formattedDuration)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(10)
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: session.startedAt)
    }

    private var formattedDuration: String {
        guard let end = session.finishedAt else { return "In progress" }
        let seconds = Int(end.timeIntervalSince(session.startedAt))
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
