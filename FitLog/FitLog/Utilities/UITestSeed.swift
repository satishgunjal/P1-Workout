#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only deterministic data seeding for UI-test screenshot runs.
/// Triggered by launch argument `-uitestSeedBench`. Never compiled into release.
enum UITestSeed {
    static func seedIfRequested(into container: ModelContainer) {
        if ProcessInfo.processInfo.arguments.contains("-uitestSeedHistory") {
            seedHistory(into: container)
            return
        }
        guard ProcessInfo.processInfo.arguments.contains("-uitestSeedBench") else { return }
        let context = ModelContext(container)

        // Start from a clean slate so the seed is deterministic across reruns.
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        // A finished bench session 5 days ago: Flat · Barbell, 135 × 8 · 135 × 7 · 145 × 5.
        let fiveDaysAgo = Calendar.current.date(byAdding: .day, value: -5, to: Date()) ?? Date()
        let session = WorkoutSession(
            startedAt: fiveDaysAgo.addingTimeInterval(-3600),
            finishedAt: fiveDaysAgo,
            dayKey: DateFormatter.localDayKey(from: fiveDaysAgo),
            status: "finished",
            lastInteractionAt: fiveDaysAgo,
            bodyweightKg: 80
        )
        context.insert(session)

        let flatBarbell = "bench_press|angle=flat|equipment=barbell"
        let attrs = ["angle": "Flat", "equipment": "Barbell"]
        let lbsToKg = { (lb: Double) in lb / 2.20462 }
        let sets: [(Double, Int)] = [(135, 8), (135, 7), (145, 5)]
        for (index, entry) in sets.enumerated() {
            context.insert(WorkoutSet(
                sessionID: session.id,
                exerciseID: "bench_press",
                variationKey: flatBarbell,
                attributes: attrs,
                externalLoadKg: lbsToKg(entry.0),
                reps: entry.1,
                orderIndex: index + 1,
                setKind: "working",
                loggedAt: fiveDaysAgo
            ))
        }
        context.insert(ExerciseNote(
            sessionID: session.id,
            exerciseID: "bench_press",
            text: "Paused reps — felt strong, add weight next time.",
            createdAt: fiveDaysAgo
        ))

        try? context.save()

        // New active sessions auto-populate bodyweight from Settings; set it so the
        // bodyweight lifts (pull-up/dip) compute volume in the captures.
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
        UserDefaults.standard.set("bench_press", forKey: UserDefaultsKeys.lastSelectedExerciseID)
    }

    // MARK: - History seed (`-uitestSeedHistory`)

    /// A spread of finished sessions covering every History verification case:
    /// two variations of one exercise + a note, squat/deadlift/pull-up subtitles,
    /// a bodyweight lift with a set bodyweight, a bodyweight lift with nil bodyweight,
    /// and a session in the previous month (for calendar paging). Dates are relative to
    /// `now` so "This Week"/"Last Week"/today-outline stay meaningful on any run.
    static func seedHistory(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        let lb = { (x: Double) in x / 2.20462 }

        // S1 — bench with TWO variations (Flat + Incline) + a per-exercise bench note
        // AND a whole-session finish-time note (distinct things). (2 days ago)
        let s1 = makeSession(context, daysAgo: 2, durationMin: 62, bodyweightKg: 80)
        s1.note = "Great energy today — slept well, warmup felt smooth."
        addSets(context, session: s1, exerciseID: "bench_press",
                variationKey: "bench_press|angle=flat|equipment=barbell",
                attributes: ["angle": "Flat", "equipment": "Barbell"],
                entries: [(lb(135), 8, 2), (lb(145), 6, 1)], startOrder: 1)
        addSets(context, session: s1, exerciseID: "bench_press",
                variationKey: "bench_press|angle=incline|equipment=barbell",
                attributes: ["angle": "Incline", "equipment": "Barbell"],
                entries: [(lb(95), 10, 3), (lb(105), 8, 2)], startOrder: 3)
        context.insert(ExerciseNote(sessionID: s1.id, exerciseID: "bench_press",
                                    text: "Paused reps — felt strong, add weight next time.",
                                    createdAt: s1.startedAt))

        // S2 — squat + deadlift (subtitle rendering for 1-dimension lifts). (4 days ago)
        let s2 = makeSession(context, daysAgo: 4, durationMin: 75, bodyweightKg: 80)
        addSets(context, session: s2, exerciseID: "squat",
                variationKey: "squat|bar_position=low_bar",
                attributes: ["bar_position": "Low bar"],
                entries: [(lb(225), 5, 2), (lb(245), 3, 1)], startOrder: 1)
        addSets(context, session: s2, exerciseID: "deadlift",
                variationKey: "deadlift|bar_type=standard",
                attributes: ["bar_type": "Standard"],
                entries: [(lb(315), 3, 1)], startOrder: 3)

        // S3 — pull-up (bodyweight, BW / +added / −assisted), bodyweight set. (9 days ago)
        let s3 = makeSession(context, daysAgo: 9, durationMin: 40, bodyweightKg: 80)
        addSets(context, session: s3, exerciseID: "pull_up",
                variationKey: "pull_up|grip_direction=neutral|grip_width=standard",
                attributes: ["grip_width": "Standard", "grip_direction": "Neutral"],
                entries: [(0, 8, 1), (lb(25), 5, 0), (lb(-20), 6, 2)], startOrder: 1)

        // S4 — dip with NIL bodyweight (should render "BW —", no volume). (12 days ago)
        let s4 = makeSession(context, daysAgo: 12, durationMin: 35, bodyweightKg: nil)
        addSets(context, session: s4, exerciseID: "dip",
                variationKey: "dip", attributes: [:],
                entries: [(0, 10, 2), (lb(45), 6, 1)], startOrder: 1)

        // S5 — a session in the PREVIOUS month (for calendar paging dots). (~40 days ago)
        let s5 = makeSession(context, daysAgo: 40, durationMin: 55, bodyweightKg: 79)
        addSets(context, session: s5, exerciseID: "bench_press",
                variationKey: "bench_press|angle=flat|equipment=barbell",
                attributes: ["angle": "Flat", "equipment": "Barbell"],
                entries: [(lb(125), 8, 2)], startOrder: 1)

        try? context.save()
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }

    private static func makeSession(
        _ context: ModelContext, daysAgo: Int, durationMin: Int, bodyweightKg: Double?
    ) -> WorkoutSession {
        let finishedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let startedAt = finishedAt.addingTimeInterval(-Double(durationMin) * 60)
        let session = WorkoutSession(
            startedAt: startedAt, finishedAt: finishedAt,
            dayKey: DateFormatter.localDayKey(from: finishedAt),
            status: "finished", lastInteractionAt: finishedAt, bodyweightKg: bodyweightKg
        )
        context.insert(session)
        return session
    }

    /// entries: (externalLoadKg, reps, rir)
    private static func addSets(
        _ context: ModelContext, session: WorkoutSession, exerciseID: String,
        variationKey: String, attributes: [String: String],
        entries: [(Double, Int, Int)], startOrder: Int
    ) {
        for (offset, entry) in entries.enumerated() {
            context.insert(WorkoutSet(
                sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
                attributes: attributes, externalLoadKg: entry.0, reps: entry.1, rir: entry.2,
                orderIndex: startOrder + offset, setKind: "working", loggedAt: session.finishedAt ?? session.startedAt
            ))
        }
    }
}
#endif
