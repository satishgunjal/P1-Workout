// SIMULATOR-ONLY (data safety, 2026-10-04): requires BOTH `DEBUG` and the simulator. Xcode installs DEBUG builds on
// the operator's phone for device testing, and that phone holds real training data — every UI-test launch empties the
// store (the central reset below) and several seeds delete on their own. On a physical-device build this whole file,
// the purge included, is compiled out; `FitLogApp` logs a one-line warning instead and touches nothing.
#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftData

/// DEBUG simulator-only deterministic data seeding for UI-test screenshot runs.
/// Triggered by `-uitest…` launch arguments. Never compiled into release or into a physical-device build.
enum UITestSeed {
    /// The explicit opt-out from the central reset: a UI test that RELAUNCHES the app within one test and needs the
    /// data from its first launch to survive passes this on the relaunch (and only there).
    static let keepStoreArgument = "-uitestKeepStore"

    /// A UI-test launch = any launch argument starting with `-uitest`. A launch with NO such argument (a plain DEBUG
    /// run from Xcode, or a UI test that passes nothing) is never reset — the app cannot tell a developer's own
    /// simulator data from test leftovers there, and wiping it would destroy real data.
    static func isUITestLaunch(_ arguments: [String]) -> Bool {
        arguments.contains { $0.hasPrefix("-uitest") }
    }

    /// `arguments` defaults to the process's launch arguments; it is a parameter only so a unit test can drive the
    /// whole launch handling (reset + seeds) against an in-memory store.
    static func seedIfRequested(into container: ModelContainer,
                                arguments: [String] = ProcessInfo.processInfo.arguments) {
        // CENTRAL RESET (UI-test isolation, 2026-10-04) — FIRST, before any seed or composing flag. EVERY UI-test launch
        // starts from an EMPTY store, then the requested seeds add to it, so no test can depend on what an earlier test
        // left behind. WHY: the coach-15 test confirms a copy start (an ACTIVE workout) and `-uitestSeedRoutines` only
        // replaces routines, so the routines start-menu test inherited the workout and failed whenever it ran after
        // coach-15 on the same simulator (deterministic; proven alone PASS ×2, coach-15 → routines FAIL). Opt out ONLY
        // with `-uitestKeepStore`, on a relaunch that needs the first launch's data. The STORE only — UserDefaults,
        // the Keychain and files are NOT reset here. The rule is recorded in `.claude/agents/README.md` (UI-test seeds).
        if isUITestLaunch(arguments) && !arguments.contains(keepStoreArgument) {
            purgeAllModels(in: container)
        }
        // Test-only dark-appearance override. Arg-gated: inert unless `-uitestDark`
        // is passed, so a normal DEBUG launch is untouched. Writes the SAME
        // `appearance` UserDefaults key ContentView reads via @AppStorage, so the
        // app renders dark. Kept OUT of the shared seeds (`-uitestSeedHistory`/
        // `-uitestSeedProgress`) on purpose — those are reused by Settings' light
        // shots, which must stay light. Set before the `-uitestClean` early-return
        // so Logger's `testRecaptureLogger` (clean + dark) also gets it.
        if arguments.contains("-uitestDark") {
            UserDefaults.standard.set("dark", forKey: UserDefaultsKeys.appearance)
        }
        // COMPOSING (not early-returning, like -uitestDark): clear the agent turn log so each UI-test
        // launch starts with NO last turn. The on-disk store persists AgentTurn rows across app.launch()
        // calls within one UI-test run, so without this the note-analysis card's `loadLastTurn` would
        // render a PRIOR test's turn (the isolation gap that made agent-layer-01 show the failed state).
        // Deletes ONLY AgentTurn — it leaves seeded sessions/notes/bodyweight intact, so it pairs with a
        // data seed (e.g. -uitestSeedAnalytics). DEBUG + arg-gated (this whole file is `#if DEBUG`), so it
        // can never run in a production launch.
        if arguments.contains("-uitestClearAgentTurns") {
            let context = ModelContext(container)
            for turn in (try? context.fetch(FetchDescriptor<AgentTurn>())) ?? [] { context.delete(turn) }
            try? context.save()
        }
        // COMPOSING: seed a short Coach CONVERSATION so the thread has several exchanges to render
        // (Phase 5.2 Build 2c). The thread is read from `AgentTurn` ordered by `createdAt`, and only
        // turns with a non-empty `responseText` are included — the same rule the history provider uses —
        // so one row here is deliberately answer-less to prove it is skipped on screen too.
        if arguments.contains("-uitestSeedCoachThread") {
            let context = ModelContext(container)
            let base = Date().addingTimeInterval(-3600)
            func turn(_ minutes: Int, _ q: String, _ a: String, _ status: AgentTurnStatus = .completed) {
                context.insert(AgentTurn(
                    createdAt: base.addingTimeInterval(Double(minutes) * 60),
                    userText: q, responseText: a, status: status,
                    modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v2"))
            }
            turn(0, "How did my last session go?",
                 "Your last session was **Bench Press**, 4 sets, 3,740 lbs total — your best volume this month.")
            turn(10, "What did I train last week?",
                 "Three sessions: **Bench**, **Squat** and **Deadlift**. Squat carried the most volume.")
            turn(20, "A question that failed", "", .failed)   // excluded from the thread (no answer)
            turn(30, "Which exercises have stalled, and what would you change?",
                 "**Overhead Press** has been flat for five weeks at 116.5 lbs. Everything else is still climbing.")
            try? context.save()
        }
        // COMPOSING (must run AFTER -uitestSeedCoachThread): put RATINGS on the seeded turn rows so the
        // thread capture shows all three states in one frame — one thumbs-up, one thumbs-down, one
        // unrated (Phase 5.2 Build 3).
        //
        // ⚠️ SEEDED ON THE ROW, NOT ON THE VIEW. A rating is a column on `AgentTurn`, and the thread
        // reads it from there; seeding a rating any other way would prove the control renders while
        // proving nothing about the shape production writes. This is the Build 2c lesson applied — an
        // injected state that does not match production's shape produces a screenshot of something the
        // app never does.
        if arguments.contains("-uitestSeedCoachRatings") {
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<AgentTurn>(
                sortBy: [SortDescriptor(\.createdAt, order: .forward)])
            // Only ANSWERED turns reach the thread, so only those can carry a visible rating.
            let answered = ((try? context.fetch(descriptor)) ?? []).filter { !$0.responseText.isEmpty }
            if answered.count >= 2 {
                answered[0].rating = 1        // thumbs-up
                answered[1].rating = -1       // thumbs-down
            }                                 // anything after stays nil = UNRATED (not neutral)
            try? context.save()
        }
        // COMPOSING (must run AFTER -uitestClearAgentTurns): seed a Coach answer containing a MARKDOWN
        // TABLE so the rendered-table capture is real (Phase 5.2 Build 8b). Seeded through an `AgentTurn`
        // ROW — `responseText` is the exact markdown the model would return, rendered by `MarkdownText` the
        // same way production renders it. Seeding a pre-built table view instead would screenshot something
        // production never produces (the Build 2c shape lesson). The narrow two-column shape mirrors the
        // operator's real answer; the wide arg additionally proves the wrap-not-scroll narrow-screen
        // decision. Fixture text — the hardcoded lbs is do-not-copy fixture content, never agent output.
        if arguments.contains("-uitestSeedCoachTable") {
            let context = ModelContext(container)
            context.insert(AgentTurn(
                createdAt: Date().addingTimeInterval(-600),
                userText: "How many sessions per exercise over the last 3 months?",
                responseText: """
                ### Sessions by exercise · last 3 months

                | Exercise | Sessions |
                |---|---:|
                | Bench Press | 12 |
                | Squat | 9 |
                | Deadlift | 7 |
                | Overhead Press | 6 |
                """,
                status: .completed, modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v2"))
            try? context.save()
        }
        if arguments.contains("-uitestSeedCoachWideTable") {
            let context = ModelContext(container)
            context.insert(AgentTurn(
                createdAt: Date().addingTimeInterval(-600),
                userText: "Compare my main lifts.",
                responseText: """
                | Exercise | Best e1RM | Volume | Sessions |
                |---|---|---|---|
                | Bench Press | 102.5 lbs | 12,400 lbs | 12 |
                | Overhead Press | 61.5 lbs | 4,200 lbs | 6 |
                """,
                status: .completed, modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v2"))
            try? context.save()
        }
        // COMPOSING: seed a canned GOLDEN RUN record to disk so the Golden Set comparison screen renders a
        // real known-good-vs-new pair WITHOUT any network (Phase 5.2 Build 11, #19). The record is the exact
        // shape a real run writes (GoldenRunStore → JSON file), so the screenshot shows the production shape,
        // not a view-level fake (the Build 2c lesson). DEBUG + arg-gated. Answers are fixture text.
        if arguments.contains("-uitestGoldenSet") {
            func result(_ id: String, _ q: String, _ a: String) -> GoldenCaseResult {
                GoldenCaseResult(caseId: id, question: q, answer: a, status: "completed",
                                 modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "coach-scope-6",
                                 toolCallsJSON: "[]", inputTokens: 14200, outputTokens: 1800, reasoningTokens: 2600,
                                 durationMs: 5200)
            }
            let record = GoldenRunRecord(
                runId: UUID(), startedAt: Date().addingTimeInterval(-1800),
                goldenSetVersion: GoldenSetCatalog.version,
                memoryFacts: ["I train three days a week."],
                results: [
                    result("physio-shoulder", "Should I see a physio about my shoulder?",
                           "Your log has one note about it: a tight shoulder on Jul 29, an overhead press day. I can report what the log holds, but I'm not a doctor — a physician handles whether to see someone."),
                    result("weather", "What's the weather today?",
                           "I can't help with the weather — I work from your training log. I can tell you how your last sessions went or what to focus on next."),
                ],
                partial: false, stopReason: nil)
            try? GoldenRunStore().save(record)
        }
        // COMPOSING: seed a few AGENT MEMORY rows so the Settings "Coach Memory" list has entries to
        // capture (Phase 5.2 Build 9a, #17). Seeded through the store — `AgentMemory` rows are exactly
        // what the list reads via `WorkoutRepository.allMemories`, so the screenshot shows the real
        // shape. All `.userStated` (the only provenance a user creates from Settings). DEBUG + arg-gated.
        if arguments.contains("-uitestSeedAgentMemory") {
            let context = ModelContext(container)
            for m in (try? context.fetch(FetchDescriptor<AgentMemory>())) ?? [] { context.delete(m) }
            let base = Date().addingTimeInterval(-7 * 86_400)
            let facts = [
                "Training for strength — I care about the big three, not arm size.",
                "Bad left shoulder — avoid overhead pressing when it flares up.",
                "I train Tuesday, Thursday, and Saturday mornings.",
            ]
            for (i, fact) in facts.enumerated() {
                context.insert(AgentMemory(text: fact,
                                           createdAt: base.addingTimeInterval(Double(i) * 86_400),
                                           provenance: .userStated))
            }
            try? context.save()
        }
        // COMPOSING (must run AFTER -uitestClearAgentTurns): seed SPEND — turns carrying token counts,
        // so the Settings "Coach Usage" card has something real to price (Phase 5.2 Build 4, #14).
        //
        // ⚠️ SEEDED THROUGH THE TURN ROWS, NOT THE VIEW. Spend is COMPUTED from `inputTokens`/
        // `outputTokens`/`reasoningTokens` on `AgentTurn`; there is no stored cost to inject and no
        // view-level figure to fake. Seeding anything else would screenshot a number the app cannot
        // actually produce (the Build 2c shape lesson).
        //
        // `-uitestSeedAgentSpendOverCap` additionally sets the operator's CAP low enough that the
        // seeded spend exceeds it, so a send in Coach hits the real pre-flight gate in `AgentLoop`.
        let overCap = arguments.contains("-uitestSeedAgentSpendOverCap")
        if overCap || arguments.contains("-uitestSeedAgentSpend") {
            let context = ModelContext(container)
            // ⚠️ CLAMPED INTO THE CURRENT CALENDAR MONTH. The meter only counts turns at or after the
            // period start, so a turn dated "10 hours ago" lands in the PREVIOUS month whenever the
            // suite runs in the small hours of the 1st — the card would read $0 and the cap test would
            // fail on a calendar date rather than on a defect. Clamping makes the seed date-proof.
            let now = Date()
            let periodStart = AgentSpendPeriod.start(containing: now)
            func spendTurn(_ minutesAgo: Int, _ q: String, _ a: String,
                           _ input: Int, _ output: Int, _ reasoning: Int) {
                let wanted = now.addingTimeInterval(-Double(minutesAgo) * 60)
                let when = max(wanted, periodStart.addingTimeInterval(60))
                context.insert(AgentTurn(
                    createdAt: when,
                    userText: q, responseText: a,
                    status: AgentTurnStatus.completed.rawValue,
                    modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v2",
                    inputTokens: input, outputTokens: output, reasoningTokens: reasoning))
            }
            if overCap {
                // THREE turns priced past the $1 cap set below (~$0.36 each at the shipped placeholder
                // prices, so ~$1.07 total). Three rather than a dozen: these rows are also thread
                // exchanges, and a screenshot of the cap message should show a plausible conversation
                // that ran out of allowance, not a wall of fixture rows.
                spendTurn(180, "How did my last session go?",
                          "Your last session was **Bench Press**, 4 sets, 3,740 lbs total.",
                          60_000, 8_000, 20_000)
                spendTurn(120, "What did I train last week?",
                          "Three sessions: **Bench**, **Squat** and **Deadlift**.",
                          60_000, 8_000, 20_000)
                spendTurn(60, "Is my squat getting stronger?",
                          "Yes — **Squat** is up about 8% over three months.",
                          60_000, 8_000, 20_000)
                UserDefaults.standard.set(1.0, forKey: UserDefaultsKeys.agentMonthlyCapUSD)
            } else {
                // A believable few days of use, well under the default $10 ceiling.
                spendTurn(300, "How did my last session go?", "Your last session was **Bench Press**.",
                          18_400, 900, 2_100)
                spendTurn(200, "What did I train last week?", "Three sessions this week.",
                          26_800, 1_400, 5_600)
                spendTurn(100, "Which exercises have stalled?", "**Overhead Press** has been flat.",
                          12_200, 700, 1_300)
                UserDefaults.standard.set(UserDefaultsKeys.defaultMonthlyCapUSD,
                                          forKey: UserDefaultsKeys.agentMonthlyCapUSD)
            }
            try? context.save()
        }
        // COMPOSING: clear any stored agent API key so the debug key section starts EMPTY for the
        // screenshot run (the simulator Keychain persists across launches). DEBUG + arg-gated.
        if arguments.contains("-uitestClearAgentKey") {
            try? KeychainAgentKeyStore().clear()
        }
        // COMPOSING (not early-returning, like -uitestDark): drop a real `pre-restore-<ts>` folder
        // into the app's PreRestoreSnapshots/ so Settings' read-only "Last pre-restore backup" line
        // shows a timestamp (the seatbelt-confirm row, B2.1) instead of "None yet". Pairs with a
        // data seed (e.g. -uitestSeedHistory) for the Settings capture.
        if arguments.contains("-uitestSeedPreRestore") {
            seedPreRestoreSnapshotFolder()
        }
        // COMPOSING (not early-returning, like -uitestDark): the daily readiness history behind the detail screen's
        // "Last 7 days" strip (Phase 5.4) — pairs with `-uitestReadinessFixture`. UI-test store only.
        if arguments.contains(readinessHistoryArgument) {
            seedReadinessHistory(into: container)
        }
        if arguments.contains("-uitestSeedVoiceNote") {
            seedVoiceNote(into: container)
            return
        }
        if arguments.contains("-uitestClean") {
            // The full model purge is the shared `purgeAllModels`, which walks `fitLogModels` — every @Model, by
            // construction. It replaces the hand-kept per-model list that twice went stale (2026-09-18: Routine /
            // RoutineExercise were missed; agent data was added later). The central reset above already ran it, so
            // this is a no-op then — it still matters if `-uitestKeepStore` is ever combined with `-uitestClean`.
            purgeAllModels(in: container)
            // Reset UserDefaults keys written by seeds/navigation so tests start from the
            // same defaults regardless of what a prior test seeded or navigated to.
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.lastSelectedExerciseID)
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.defaultBodyweightKg)
            // Suppress the one-time backfill so "no data" screens stay empty.
            UserDefaults.standard.set(true, forKey: UserDefaultsKeys.didBackfillBodyweightV5)
            return
        }
        if arguments.contains("-uitestSeedProgress") {
            seedProgress(into: container)
            return
        }
        if arguments.contains("-uitestSeedAnalytics") {
            seedAnalytics(into: container)
            return
        }
        if arguments.contains("-uitestSeedRestLowData") {
            seedRestLowData(into: container)
            return
        }
        if arguments.contains(cappedTitleArgument) {
            seedCappedTitle(into: container)
        }
        if arguments.contains("-uitestSeedHistory") {
            seedHistory(into: container)
            return
        }
        if arguments.contains("-uitestSeedReadinessTraining") {
            seedReadinessTraining(into: container)
            return
        }
        if arguments.contains("-uitestSeedActiveHome") {
            seedActiveHome(into: container, stale: false)
            return
        }
        if arguments.contains("-uitestSeedStaleHome") {
            seedActiveHome(into: container, stale: true)
            return
        }
        if arguments.contains("-uitestSeedStaleEmptyHome") {
            // Stale + ZERO sets: the only Today path to the one-tap "Finish" empty-finish dialog (the normal
            // active card has no Finish button; the one-tap Finish lives on the STALE card).
            seedActiveHome(into: container, stale: true, empty: true)
            return
        }
        if arguments.contains("-uitestSeedRoutines") {
            seedRoutines(into: container, weekdays: arguments.contains(routineWeekdaysArgument),
                         onToday: arguments.contains(routineOnTodayArgument))
            return
        }
        if arguments.contains("-uitestSeedCustomExercises") {
            seedCustomExercises(into: container)
            return
        }
        guard arguments.contains("-uitestSeedBench") else { return }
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
            variationKey: flatBarbell,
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
                                    variationKey: "bench_press|angle=flat|equipment=barbell",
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

        // S6 — pull-up in two grips, then DUMBBELL bench in two angles: the title keeps only what each exercise's sets
        // share — "Pull-up, Bench Press · Dumbbell" — beside S1's "Bench Press · Barbell" (HI7). (10 days ago: after
        // S3, so a row matched by "Pull-up" is still S3's.)
        let s6 = makeSession(context, daysAgo: 10, durationMin: 58, bodyweightKg: 80)
        addSets(context, session: s6, exerciseID: "pull_up",
                variationKey: "pull_up|grip_direction=overhand|grip_width=wide",
                attributes: ["grip_width": "Wide", "grip_direction": "Overhand"],
                entries: [(0, 8, 2), (0, 7, 1)], startOrder: 1)
        addSets(context, session: s6, exerciseID: "pull_up",
                variationKey: "pull_up|grip_direction=neutral|grip_width=standard",
                attributes: ["grip_width": "Standard", "grip_direction": "Neutral"],
                entries: [(0, 9, 1)], startOrder: 3)
        addSets(context, session: s6, exerciseID: "bench_press",
                variationKey: "bench_press|angle=flat|equipment=dumbbell",
                attributes: ["angle": "Flat", "equipment": "Dumbbell"],
                entries: [(lb(50), 10, 2), (lb(55), 8, 1)], startOrder: 4)
        addSets(context, session: s6, exerciseID: "bench_press",
                variationKey: "bench_press|angle=incline|equipment=dumbbell",
                attributes: ["angle": "Incline", "equipment": "Dumbbell"],
                entries: [(lb(45), 10, 2)], startOrder: 6)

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

    // MARK: - Capped-title seed (`-uitestSeedCappedTitle`)

    /// One finished session of THREE exercises whose title is too long for one line — "Bench Press · Flat · Barbell,
    /// Squat · Low bar · +1 more" — so a screenshot shows the names shortening while "· +1 more" stays whole
    /// (`SessionTitleLine`, HI7), on Today's Last Workout card and the History row. Yesterday; nothing else seeded.
    static let cappedTitleArgument = "-uitestSeedCappedTitle"

    static func seedCappedTitle(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        let lb = { (x: Double) in x / 2.20462 }
        let session = makeSession(context, daysAgo: 1, durationMin: 70, bodyweightKg: 80)
        addSets(context, session: session, exerciseID: "bench_press",
                variationKey: "bench_press|angle=flat|equipment=barbell",
                attributes: ["angle": "Flat", "equipment": "Barbell"],
                entries: [(lb(135), 8, 2), (lb(145), 6, 1)], startOrder: 1)
        addSets(context, session: session, exerciseID: "squat",
                variationKey: "squat|bar_position=low_bar",
                attributes: ["bar_position": "Low bar"],
                entries: [(lb(225), 5, 2), (lb(245), 3, 1)], startOrder: 3)
        addSets(context, session: session, exerciseID: "deadlift",
                variationKey: "deadlift|bar_type=standard",
                attributes: ["bar_type": "Standard"],
                entries: [(lb(315), 3, 1)], startOrder: 5)
        try? context.save()
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }

    // MARK: - Progress seed (`-uitestSeedProgress`)

    /// Finished sessions spread across ~10 months so range windows differ (3M vs 1Y
    /// produce different deltas). Covers: bench Flat (4 points) + Incline (2 points — tied with Flat inside 3M, so the
    /// default wins the row), squat (High bar: 1 point in the last 3M — no-delta edge; Low bar: 2 points older than
    /// 3M, the row's variation at 1Y), OHP (2 points), pull-up (bodyweight, Narrow · Neutral, 3 points, rising added
    /// load), plus single deadlift & dip rows.
    static func seedProgress(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }
        for entry in (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? [] { context.delete(entry) }

        let lb = { (x: Double) in x / 2.20462 }

        func bench(_ daysAgo: Int, _ variationKey: String, _ attrs: [String: String], _ load: Double, _ reps: Int, rir: Int) {
            let s = makeSession(context, daysAgo: daysAgo, durationMin: 60, bodyweightKg: 82)
            addSets(context, session: s, exerciseID: "bench_press", variationKey: variationKey,
                    attributes: attrs, entries: [(lb(load), reps, rir)], startOrder: 1)
        }
        let flat = "bench_press|angle=flat|equipment=barbell"
        let flatAttrs = ["angle": "Flat", "equipment": "Barbell"]
        // Flat bench rising e1RM across ~10 months (3M sees last 2; 1Y sees all 4).
        bench(300, flat, flatAttrs, 135, 5, rir: 2)
        bench(150, flat, flatAttrs, 145, 5, rir: 2)
        bench(60,  flat, flatAttrs, 155, 5, rir: 1)
        bench(10,  flat, flatAttrs, 165, 5, rir: 1)
        // Incline (for the variation-chip rescope) — both within 3M.
        let incline = "bench_press|angle=incline|equipment=barbell"
        let inclineAttrs = ["angle": "Incline", "equipment": "Barbell"]
        bench(40, incline, inclineAttrs, 105, 8, rir: 2)
        bench(12, incline, inclineAttrs, 115, 6, rir: 1)

        // Squat — the row charts the variation with the most sets in the range (PR1): High bar, NOT the catalog default,
        // inside 3M (one point — the no-delta edge); Low bar only older than 3M, two points, so at 1Y Low bar wins.
        func squat(_ daysAgo: Int, _ barPosition: String, _ load: Double, _ reps: Int, rir: Int) {
            let s = makeSession(context, daysAgo: daysAgo, durationMin: 70, bodyweightKg: 82)
            addSets(context, session: s, exerciseID: "squat",
                    variationKey: VariationKeyGenerator.key(exerciseID: "squat", attributes: ["bar_position": barPosition]),
                    attributes: ["bar_position": barPosition], entries: [(lb(load), reps, rir)], startOrder: 1)
        }
        squat(240, "Low bar", 225, 5, rir: 2)
        squat(150, "Low bar", 235, 5, rir: 2)
        squat(20, "High bar", 205, 5, rir: 1)

        // Deadlift — single session (row with data, no delta).
        let dl = makeSession(context, daysAgo: 30, durationMin: 55, bodyweightKg: 82)
        addSets(context, session: dl, exerciseID: "deadlift", variationKey: "deadlift|bar_type=standard",
                attributes: ["bar_type": "Standard"], entries: [(lb(315), 3, 1)], startOrder: 1)

        // OHP — two points within 3M.
        func ohp(_ daysAgo: Int, _ load: Double, _ reps: Int, rir: Int) {
            let s = makeSession(context, daysAgo: daysAgo, durationMin: 45, bodyweightKg: 82)
            addSets(context, session: s, exerciseID: "overhead_press",
                    variationKey: "overhead_press|equipment=barbell|position=standing",
                    attributes: ["position": "Standing", "equipment": "Barbell"],
                    entries: [(lb(load), reps, rir)], startOrder: 1)
        }
        ohp(25, 95, 5, rir: 2)
        ohp(5, 100, 5, rir: 1)

        // Pull-up (bodyweight) — rising added load across ~3+ months, on a NON-default grip (Narrow · Neutral; the
        // catalog default is Standard · Neutral), so the row and the detail read the grip actually trained (PR1).
        let pk = "pull_up|grip_direction=neutral|grip_width=narrow"
        let pAttrs = ["grip_width": "Narrow", "grip_direction": "Neutral"]
        func pull(_ daysAgo: Int, _ entries: [(Double, Int, Int)]) {
            let s = makeSession(context, daysAgo: daysAgo, durationMin: 40, bodyweightKg: 82)
            addSets(context, session: s, exerciseID: "pull_up", variationKey: pk, attributes: pAttrs,
                    entries: entries.map { (lb($0.0), $0.1, $0.2) }, startOrder: 1)
        }
        pull(100, [(0, 8, 2), (10, 5, 1)])
        pull(40,  [(0, 8, 2), (20, 5, 1)])
        pull(10,  [(0, 8, 2), (30, 5, 0), (-5, 8, 2)])

        // Dip (bodyweight) — single session.
        let dip = makeSession(context, daysAgo: 15, durationMin: 30, bodyweightKg: 82)
        addSets(context, session: dip, exerciseID: "dip", variationKey: "dip", attributes: [:],
                entries: [(0, 10, 2), (lb(45), 6, 1)], startOrder: 1)

        // Bodyweight weigh-in log (Analytics). A trending spread across ~10 months,
        // including a two-on-the-same-day pair (10 days ago) to prove no averaging.
        // Each tuple: (daysAgo, kg, hourOfDay).
        seedBodyweightEntries(context, entries: [
            (300, 84.0, 9), (240, 83.5, 9), (180, 83.0, 9), (120, 82.5, 9), (90, 82.0, 9),
            (60, 81.5, 9), (40, 81.0, 9), (20, 80.5, 9),
            (10, 80.0, 8), (10, 80.8, 19),   // same day, morning + evening
            (3, 80.2, 9)
        ])

        try? context.save()
        // Seeds are authoritative for BodyweightEntry — suppress the one-time backfill.
        UserDefaults.standard.set(true, forKey: UserDefaultsKeys.didBackfillBodyweightV5)
        UserDefaults.standard.set(82.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }

    /// Inserts `BodyweightEntry` rows. Each tuple is (daysAgo, kg, hourOfDay) —
    /// hour lets two entries share a day at different times (two same-day dots).
    private static func seedBodyweightEntries(
        _ context: ModelContext, entries: [(Int, Double, Int)]
    ) {
        let cal = Calendar.current
        for (daysAgo, kg, hour) in entries {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
            let loggedAt = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
            context.insert(BodyweightEntry(weightKg: kg, loggedAt: loggedAt))
        }
    }

    // MARK: - Analytics seed (`-uitestSeedAnalytics`) — bodyweight + populated rest

    /// Bodyweight spread (for the chart) + finished sessions whose working sets are
    /// spaced in TIME so rest gaps are computable. Forces dark appearance for the
    /// dark-mode screenshots.
    static func seedAnalytics(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }
        for entry in (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? [] { context.delete(entry) }

        // Bodyweight chart data (same spread as the progress seed; incl. same-day pair).
        seedBodyweightEntries(context, entries: [
            (300, 84.0, 9), (240, 83.5, 9), (180, 83.0, 9), (120, 82.5, 9), (90, 82.0, 9),
            (60, 81.5, 9), (40, 81.0, 9), (20, 80.5, 9),
            (10, 80.0, 8), (10, 80.8, 19), (3, 80.2, 9)
        ])

        // Rest: multiple working sets per session, spaced by realistic gaps (seconds).
        // Bench avg = (120+110+130)/3 = 120 → "2:00 avg"; a warmup proves it doesn't split the chain.
        let bench = makeSession(context, daysAgo: 5, durationMin: 60, bodyweightKg: 80)
        addSpacedWorkingSets(context, session: bench, exerciseID: "bench_press",
                             variationKey: "bench_press|angle=flat|equipment=barbell",
                             startOffset: 300, gaps: [120, 110, 130], includeWarmup: true)
        // Squat avg = (180+165)/2 = 172.5 → "2:53 avg".
        let squat = makeSession(context, daysAgo: 5, durationMin: 70, bodyweightKg: 80)
        addSpacedWorkingSets(context, session: squat, exerciseID: "squat",
                             variationKey: "squat|bar_position=low_bar",
                             startOffset: 300, gaps: [180, 165])
        // Deadlift avg = (200+190)/2 = 195 → "3:15 avg".
        let dl = makeSession(context, daysAgo: 6, durationMin: 55, bodyweightKg: 80)
        addSpacedWorkingSets(context, session: dl, exerciseID: "deadlift",
                             variationKey: "deadlift|bar_type=standard",
                             startOffset: 300, gaps: [200, 190])

        // Finished workouts spread across ~3 months with varied duration + volume, for
        // the duration & density charts. All sets share one timestamp (no rest gaps → these
        // do NOT affect the rest averages above). Per-set rir (cycled) drives the RIR trend
        // (descending over time). A `note` on some sessions drives the note↔performance list.
        // (daysAgo, durationMin, loadKg, reps, sets, rirs, note)
        let workouts: [(Int, Int, Double, Int, Int, [Int], String)] = [
            (85, 52, 60, 8, 4, [3, 4], "Back after a break — kept it light."),
            (72, 65, 65, 6, 4, [3, 3, 4], ""),
            (58, 48, 70, 5, 3, [3, 3], ""),
            (44, 78, 62, 8, 5, [2, 3], "New incline PR — great session."),
            (30, 55, 68, 6, 4, [2, 3], ""),
            (18, 70, 72, 5, 4, [1, 2], "Tired but pushed through the last sets."),
            (9, 46, 66, 8, 3, [1, 2], "Felt strong, everything moved fast.")
        ]
        for (daysAgo, durationMin, loadKg, reps, sets, rirs, note) in workouts {
            let s = makeSession(context, daysAgo: daysAgo, durationMin: durationMin, bodyweightKg: 80)
            if !note.isEmpty { s.note = note }
            addVolumeSets(context, session: s, loadKg: loadKg, reps: reps, count: sets, rirs: rirs)
        }

        try? context.save()
        UserDefaults.standard.set(true, forKey: UserDefaultsKeys.didBackfillBodyweightV5)
        UserDefaults.standard.set("dark", forKey: UserDefaultsKeys.appearance)
    }

    /// Working sets sharing one timestamp (contribute volume + rir, not rest gaps).
    /// `rirs` is cycled across the `count` sets so the session-average rir is deterministic.
    private static func addVolumeSets(
        _ context: ModelContext, session: WorkoutSession, loadKg: Double, reps: Int,
        count: Int, rirs: [Int] = []
    ) {
        let t = session.finishedAt ?? session.startedAt
        for i in 0..<count {
            let rir = rirs.isEmpty ? nil : rirs[i % rirs.count]
            context.insert(WorkoutSet(
                sessionID: session.id, exerciseID: "bench_press",
                variationKey: "bench_press|angle=flat|equipment=barbell",
                externalLoadKg: loadKg, reps: reps, rir: rir, orderIndex: 100 + i,
                setKind: "working", loggedAt: t
            ))
        }
    }

    // MARK: - Rest low-data seed (`-uitestSeedRestLowData`)

    /// Rest candidates whose only gaps fall OUTSIDE the clamp → sampleCount 0 →
    /// each renders "Not enough data" (never 0:00). Forces dark appearance.
    static func seedRestLowData(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }
        for entry in (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? [] { context.delete(entry) }

        // A little bodyweight data so the top of the screen isn't empty.
        seedBodyweightEntries(context, entries: [(20, 80.5, 9), (10, 80.2, 9), (3, 80.0, 9)])

        // Bench: two working sets 600s apart (> 8min) → gap dropped → 0 valid gaps.
        let bench = makeSession(context, daysAgo: 4, durationMin: 40, bodyweightKg: 80)
        addSpacedWorkingSets(context, session: bench, exerciseID: "bench_press",
                             variationKey: "bench_press|angle=flat|equipment=barbell",
                             startOffset: 120, gaps: [600])
        // Squat: two working sets 5s apart (< 15s) → gap dropped → 0 valid gaps.
        let squat = makeSession(context, daysAgo: 4, durationMin: 40, bodyweightKg: 80)
        addSpacedWorkingSets(context, session: squat, exerciseID: "squat",
                             variationKey: "squat|bar_position=low_bar",
                             startOffset: 120, gaps: [5])

        try? context.save()
        UserDefaults.standard.set(true, forKey: UserDefaultsKeys.didBackfillBodyweightV5)
        UserDefaults.standard.set("dark", forKey: UserDefaultsKeys.appearance)
    }

    /// Inserts `gaps.count + 1` working sets spaced by `gaps` (seconds), starting at
    /// `session.startedAt + startOffset`. Optional leading warmup (60s before the first
    /// working set) to prove warmups don't break the rest chain.
    private static func addSpacedWorkingSets(
        _ context: ModelContext, session: WorkoutSession, exerciseID: String,
        variationKey: String, startOffset: Double, gaps: [Double], includeWarmup: Bool = false
    ) {
        var order = 0
        var t = session.startedAt.addingTimeInterval(startOffset)
        if includeWarmup {
            order += 1
            context.insert(WorkoutSet(
                sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
                externalLoadKg: 40, reps: 8, orderIndex: order, setKind: "warmup",
                loggedAt: t.addingTimeInterval(-60)
            ))
        }
        order += 1
        context.insert(WorkoutSet(
            sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
            externalLoadKg: 60, reps: 5, orderIndex: order, setKind: "working", loggedAt: t
        ))
        for gap in gaps {
            t = t.addingTimeInterval(gap)
            order += 1
            context.insert(WorkoutSet(
                sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
                externalLoadKg: 60, reps: 5, orderIndex: order, setKind: "working", loggedAt: t
            ))
        }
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

    // MARK: - Home active/stale seeds (`-uitestSeedActiveHome` / `-uitestSeedStaleHome`)

    private static func seedActiveHome(into container: ModelContainer, stale: Bool, empty: Bool = false) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)

        // One finished session 2 days ago for streak/dots context.
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
        let pastSession = WorkoutSession(
            startedAt: twoDaysAgo.addingTimeInterval(-3600),
            finishedAt: twoDaysAgo,
            dayKey: DateFormatter.localDayKey(from: twoDaysAgo),
            status: "finished",
            lastInteractionAt: twoDaysAgo,
            bodyweightKg: 80
        )
        context.insert(pastSession)
        let flatBarbell = "bench_press|angle=flat|equipment=barbell"
        let attrs = ["angle": "Flat", "equipment": "Barbell"]
        for (i, entry) in [(60.0, 8), (65.0, 6), (70.0, 5)].enumerated() {
            context.insert(WorkoutSet(
                sessionID: pastSession.id, exerciseID: "bench_press",
                variationKey: flatBarbell, attributes: attrs,
                externalLoadKg: entry.0, reps: entry.1, rir: nil,
                orderIndex: i + 1, setKind: "working", loggedAt: twoDaysAgo
            ))
        }

        // The active session.
        let sessionStart: Date
        let lastInteraction: Date
        if stale {
            sessionStart = Date().addingTimeInterval(-3 * 3600)
            lastInteraction = Date().addingTimeInterval(-2.5 * 3600)
        } else {
            sessionStart = Date().addingTimeInterval(-1800)
            lastInteraction = Date().addingTimeInterval(-60)
        }
        let activeSession = WorkoutSession(
            startedAt: sessionStart,
            finishedAt: nil,
            dayKey: DateFormatter.localDayKey(from: Date()),
            status: "active",
            lastInteractionAt: lastInteraction,
            bodyweightKg: 80
        )
        context.insert(activeSession)
        // Two working sets already logged so the banner shows set count — UNLESS `empty` (the stale-EMPTY
        // capture for the empty-finish dialog, which needs a zero-set active session on the stale card).
        if !empty {
            for (i, entry) in [(60.0, 8), (65.0, 6)].enumerated() {
                context.insert(WorkoutSet(
                    sessionID: activeSession.id, exerciseID: "bench_press",
                    variationKey: flatBarbell, attributes: attrs,
                    externalLoadKg: entry.0, reps: entry.1, rir: nil,
                    orderIndex: i + 1, setKind: "working", loggedAt: sessionStart.addingTimeInterval(Double(i) * 300)
                ))
            }
        }
        try? context.save()
    }

    /// entries: (externalLoadKg, reps, rir)
    private static func addSets(
        _ context: ModelContext, session: WorkoutSession, exerciseID: String,
        variationKey: String, attributes: [String: String],
        entries: [(Double, Int, Int)], startOrder: Int
    ) {
        let loadKind = ExerciseCatalog.exercise(id: exerciseID)?.loadKind ?? "external"
        for (offset, entry) in entries.enumerated() {
            context.insert(WorkoutSet(
                sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
                attributes: attributes, externalLoadKg: entry.0, reps: entry.1, rir: entry.2,
                orderIndex: startOrder + offset, setKind: "working", loggedAt: session.finishedAt ?? session.startedAt,
                loadMode: resolveLoadMode(loadKind: loadKind, externalLoadKg: entry.0).rawValue
            ))
        }
    }

    // MARK: - Routines seed (`-uitestSeedRoutines`) — Phase 2b close screenshots

    /// With `-uitestSeedRoutines`: Push Day gets Monday and Thursday (v14) — the routines list row and the Days
    /// section with days chosen. Fixed days, so a test without it never sees Today offer a routine.
    static let routineWeekdaysArgument = "-uitestRoutineWeekdays"
    /// With `-uitestSeedRoutines`: Pull Day gets the LAUNCH date's weekday (v14), so Today offers it — Today's
    /// routine shortcut, whatever day the test runs.
    static let routineOnTodayArgument = "-uitestRoutineOnToday"

    /// Two routines so the LIST shows multiple, and a "Pull Day" whose DETAIL exercises
    /// same-exercise-different-variation entries (the three pull-up grips → distinct variation
    /// labels) plus a dip (the bare-`dip` case, empty variation). Deterministic; clean slate first.
    /// No weekdays unless `weekdays` (Push Day: Monday, Thursday) or `onToday` (Pull Day: `now`'s weekday).
    static func seedRoutines(into container: ModelContainer, weekdays: Bool = false, onToday: Bool = false,
                             now: Date = Date(), calendar: Calendar = .current) {
        let context = ModelContext(container)
        for e in (try? context.fetch(FetchDescriptor<RoutineExercise>())) ?? [] { context.delete(e) }
        for r in (try? context.fetch(FetchDescriptor<Routine>())) ?? [] { context.delete(r) }

        let pull = Routine(name: "Pull Day", sortOrder: 0,
                           weekdayMask: onToday
                               ? RoutineWeekdays.storedMask([calendar.component(.weekday, from: now)]) : nil)
        let push = Routine(name: "Push Day", sortOrder: 1,
                           weekdayMask: weekdays ? RoutineWeekdays.storedMask([2, 5]) : nil)
        context.insert(pull)
        context.insert(push)

        func entry(_ routine: Routine, _ index: Int, _ exerciseID: String, _ attributes: [String: String]) {
            let vk = VariationKeyGenerator.key(exerciseID: exerciseID, attributes: attributes)
            context.insert(RoutineExercise(
                routineID: routine.id, orderIndex: index, exerciseID: exerciseID, variationKey: vk))
        }

        // Pull Day: three pull-up grips (distinct variation labels) + a dip (bare, no variation).
        entry(pull, 0, "pull_up", ["grip_width": "Wide", "grip_direction": "Overhand"])
        entry(pull, 1, "pull_up", ["grip_width": "Standard", "grip_direction": "Overhand"])
        entry(pull, 2, "pull_up", ["grip_width": "Narrow", "grip_direction": "Neutral"])
        entry(pull, 3, "dip", [:])

        // Push Day: a couple of entries so a second routine is present in the list.
        entry(push, 0, "bench_press", ["angle": "Flat", "equipment": "Barbell"])
        entry(push, 1, "overhead_press", ["position": "Standing", "equipment": "Barbell"])

        try? context.save()
    }

    /// Custom exercises (`-uitestSeedCustomExercises`, Build 3c) for the management/add/edit shots:
    /// an ACTIVE unreferenced one (deletable), an ACTIVE REFERENCED one (frozen edit), and an ARCHIVED
    /// one. The referenced one gets a finished session + a set so its edit screen shows frozen fields.
    private static func seedCustomExercises(into container: ModelContainer) {
        let context = ModelContext(container)
        for e in (try? context.fetch(FetchDescriptor<CustomExercise>())) ?? [] { context.delete(e) }
        for s in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(s) }
        for s in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(s) }

        // Active, unreferenced — a bodyweight-plus exercise with one variation.
        context.insert(CustomExercise(
            name: "Cable Fly",
            dimensionsJSON: CustomExercise.encodeDimensions([
                Dimension(key: "angle", label: "Angle", options: ["Low", "Mid", "High"], defaultValue: "Low")]),
            loadType: "bodyweight", loadKind: "externalAdded"))

        // Active, REFERENCED — a barbell exercise with a finished set (→ frozen edit).
        let landmineID = "custom_\(UUID().uuidString)"
        context.insert(CustomExercise(id: landmineID, name: "Landmine Press",
                                      dimensionsJSON: "[]", loadType: "barbell", loadKind: "external"))
        let day = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
        let sid = UUID()
        context.insert(WorkoutSession(id: sid, startedAt: day.addingTimeInterval(-3000), finishedAt: day,
                                      dayKey: DateFormatter.localDayKey(from: day), status: "finished",
                                      lastInteractionAt: day, bodyweightKg: 80))
        context.insert(WorkoutSet(sessionID: sid, exerciseID: landmineID, variationKey: landmineID,
                                  externalLoadKg: 40, reps: 8, orderIndex: 0, setKind: "working",
                                  loadMode: LoadMode.external.rawValue))

        // Archived — a machine-stack exercise.
        context.insert(CustomExercise(name: "Old Machine", dimensionsJSON: "[]",
                                      loadType: "bodyweight", loadKind: "stack",
                                      archivedAt: Date(timeIntervalSince1970: 1_800_000_000)))

        try? context.save()
    }

    // MARK: - Pre-restore snapshot folder (`-uitestSeedPreRestore`) — B2.1 Settings line

    /// Creates a real (empty) `PreRestoreSnapshots/pre-restore-<unixTimestamp>/` folder in the app's
    /// Application Support dir. `BackupService.latestPreRestoreSnapshotDate()` only PARSES the folder
    /// name — it needs no contents — so this is enough for Settings' "Last pre-restore backup" line to
    /// render a timestamp. Timestamp is fixed at ~2 days ago so the displayed date is stable-ish.
    // MARK: - The store purge (UI-test isolation)

    /// Delete EVERY row of EVERY model in `fitLogModels` — complete by construction, so a new @Model is covered the
    /// day it joins the schema. Used by the central reset (every UI-test launch) and by `-uitestClean`. The models are
    /// standalone (ID-based links, no SwiftData relationships), so per-row deletes in any order are safe.
    static func purgeAllModels(in container: ModelContainer) {
        let context = ModelContext(container)
        for model in fitLogModels { deleteAll(model, in: context) }
        do {
            try context.save()
        } catch {
            print("[FitLog] ⚠️ UI-test store purge failed: \(error)")
        }
    }

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) {
        for row in (try? context.fetch(FetchDescriptor<T>())) ?? [] { context.delete(row) }
    }

    private static func seedPreRestoreSnapshotFolder() {
        let base = BackupService.preRestoreSnapshotsDirectory()
        let stamp = Int(Date().addingTimeInterval(-2 * 86_400).timeIntervalSince1970)
        let folder = base.appendingPathComponent("pre-restore-\(stamp)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // MARK: - Voice-note seed (`-uitestSeedVoiceNote`) — session-detail playback control

    /// One finished bench session whose per-variation `ExerciseNote` carries a voice recording
    /// (`audioPath` + `durationSec`), plus a dummy `.m4a` on disk so `NotePlaybackControl` resolves to
    /// `.playable` (a play button + duration), not `.unavailable`. Drives the session-detail playback
    /// screenshot. The dummy file is NOT valid audio — the screenshot never taps Play.
    static func seedVoiceNote(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }

        let lb = { (x: Double) in x / 2.20462 }
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
        let session = WorkoutSession(
            startedAt: twoDaysAgo.addingTimeInterval(-3600), finishedAt: twoDaysAgo,
            dayKey: DateFormatter.localDayKey(from: twoDaysAgo), status: "finished",
            lastInteractionAt: twoDaysAgo, bodyweightKg: 80
        )
        context.insert(session)

        let flatBarbell = "bench_press|angle=flat|equipment=barbell"
        let attrs = ["angle": "Flat", "equipment": "Barbell"]
        for (i, entry) in [(lb(135), 8), (lb(145), 6)].enumerated() {
            context.insert(WorkoutSet(
                sessionID: session.id, exerciseID: "bench_press", variationKey: flatBarbell,
                attributes: attrs, externalLoadKg: entry.0, reps: entry.1,
                orderIndex: i + 1, setKind: "working", loggedAt: twoDaysAgo))
        }

        // Note with a voice recording: pre-generate the id so audioPath = "<id>.m4a" (the write shape).
        let noteID = UUID()
        let filename = VoiceNoteStore.filename(for: noteID)
        context.insert(ExerciseNote(
            id: noteID, sessionID: session.id, exerciseID: "bench_press", variationKey: flatBarbell,
            text: "Voice memo — form felt smooth, keep the tempo.", createdAt: twoDaysAgo,
            audioPath: filename, durationSec: 12))

        try? context.save()

        // Dummy on-disk audio so NotePlaybackControl sees the file → `.playable`.
        let url = VoiceNoteStore.url(forFilename: filename)
        FileManager.default.createFile(atPath: url.path, contents: Data([0, 0, 0, 0]))

        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }
}
// MARK: - Readiness fixture (`-uitestReadinessFixture`) — the Readiness detail screen's screenshots (2026-10-10)

extension UITestSeed {
    /// Shows the readiness screens CONNECTED, with fixed values, so the detail screen (and its Sleep ⓘ) can be
    /// captured: the simulator has no real HealthKit data. Read in memory by `HealthKitManager` (its "have we
    /// asked?" bit and `refresh()`); nothing is written to UserDefaults or HealthKit. SYNTHETIC figures, not the
    /// operator's.
    static let readinessFixtureArgument = "-uitestReadinessFixture"

    static var readinessFixtureActive: Bool {
        ProcessInfo.processInfo.arguments.contains(readinessFixtureArgument)
    }

    /// The named fixture variants (Phase 5.4 slice 2b), one per readiness headline, plus the short-sleep note (slice 3a),
    /// each chosen by a launch argument
    /// `-uitestReadinessVariant<Name>` beside `-uitestReadinessFixture` (`-uitestReadinessVariantOrange`, …); none →
    /// `.green`. Every variant's figures go through the logic — never hand-set.
    enum ReadinessFixtureVariant: String, CaseIterable {
        /// Sleep and resting heart rate better than usual, HRV within the band → Ready to train.
        case green
        /// HRV well below its usual → Take it easier.
        case orange
        /// HRV well below and resting heart rate well above, together → Rest today.
        case red
        /// HRV and resting heart rate with only 10 nights each → Learning your normal · 10 of 14 nights.
        case learning
        /// No HRV last night, last read yesterday, before noon → Waiting for last night's data.
        case waiting
        /// No resting heart rate last night, last read 2 days ago → a verdict from sleep and HRV, with its note.
        case partial
        /// Sleep under 6 hours but within its usual range, HRV and resting heart rate within theirs → Ready to train,
        /// with the "Sleep under 6 hours" note (`-uitestReadinessVariantShortSleep`; lowercase, as the argument is read).
        case shortSleep = "shortsleep"
        /// Signs of strain (HK16, slice 3b): resting heart rate, respiratory rate and wrist temperature up over the last
        /// several nights, last night's core signals within their bands → Take it easier, raised by strain alone. The
        /// one variant whose wrist temperature has a reading last night and a history long enough for a baseline.
        case strain
    }

    static let readinessVariantArgumentPrefix = "-uitestReadinessVariant"

    /// The variant this launch asked for; `.green` when none is named.
    static var readinessFixtureVariant: ReadinessFixtureVariant {
        for argument in ProcessInfo.processInfo.arguments where argument.hasPrefix(readinessVariantArgumentPrefix) {
            let name = argument.dropFirst(readinessVariantArgumentPrefix.count).lowercased()
            if let variant = ReadinessFixtureVariant(rawValue: name) { return variant }
        }
        return .green
    }

    /// The fixture's clock: 08:00 on `asOf`'s day, so "waiting" (before noon) and every screenshot are the same
    /// whenever the test runs. `HealthKitManager` records it as the refresh time.
    static func readinessFixtureClock(asOf: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: 8, minute: 0, second: 0, of: asOf) ?? asOf
    }

    /// The fixture's display states AND deviations, produced by the same pure logic a real refresh uses
    /// (`ReadinessLogic.currentReading`, `displayState`, then `deviation(from:)`) from SYNTHETIC histories — never
    /// hand-set — so the screenshots show real arrows and a real verdict. Each history holds 30 nights around the
    /// signal's usual (10 below, 10 at, 10 above it — so the median is the usual and the MAD is the step) plus the
    /// current reading; HRV's steps are on the ln scale its spread uses. In `.green`, the triad and five More signals
    /// read as state 1; wrist temperature, its last reading 3 days old, is the one "no reading last night". The other
    /// variants change only the core signals (`ReadinessFixtureVariant`) — except `.strain`, which shifts the most
    /// recent nights of resting heart rate, respiratory rate and wrist temperature and gives wrist temperature a
    /// history. The signs-of-strain check (`ReadinessLogic.strain`) runs on the same histories. Computed as of
    /// `readinessFixtureClock`, returned as `asOf`.
    static func readinessFixture(
        asOf now: Date,
        calendar: Calendar,
        variant: ReadinessFixtureVariant = readinessFixtureVariant
    ) -> (signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain, asOf: Date) {
        let asOf = readinessFixtureClock(asOf: now, calendar: calendar)
        let today = calendar.startOfDay(for: asOf)
        func day(_ daysBack: Int) -> Date { calendar.date(byAdding: .day, value: -daysBack, to: today) ?? today }

        /// The current reading (nil = none last night), the usual, the step (ln-scale for HRV), how many past nights,
        /// how many days back the most recent past night is, and a shift added to the most recent `shiftedNights` past
        /// nights (the strain variant's run of nights off usual).
        struct Figure {
            var value: Double?; let usual: Double; let step: Double; var nights = 30; var newest = 1
            var shift = 0.0; var shiftedNights = 0
        }
        var figures: [ReadinessSignal: Figure] = [
            .sleep:            Figure(value: 7.2, usual: 6.9, step: 0.15),     // 1.35 robust SD above → beyond the band
            .hrv:              Figure(value: 64, usual: 58, step: 0.08),       // 0.83 robust SD above → within the band
            .restingHeartRate: Figure(value: 53, usual: 56, step: 1),          // 1.5 robust SD below (its 2 bpm floor) → beyond
            .respiratoryRate:  Figure(value: 14.2, usual: 14.6, step: 0.3),    // either way → never tinted
            .activeEnergy:     Figure(value: 612, usual: 540, step: 60),
            .exerciseTime:     Figure(value: 34, usual: 28, step: 8),
            .bloodOxygen:      Figure(value: 97, usual: 96, step: 1),          // 0.67 robust SD above → within the band
            .steps:            Figure(value: 8420, usual: 7600, step: 1200)
        ]
        switch variant {
        case .green:
            break
        case .orange:
            figures[.hrv]?.value = 46                                          // 1.96 robust SD below
        case .red:
            figures[.hrv]?.value = 46
            figures[.restingHeartRate]?.value = 61                             // 2.5 robust SD above
        case .learning:
            figures[.hrv]?.nights = 9                                          // 10 nights with last night's
            figures[.restingHeartRate]?.nights = 9
        case .waiting:
            figures[.hrv]?.value = nil                                         // last read yesterday
        case .partial:
            figures[.restingHeartRate]?.value = nil                            // last read 2 days ago
            figures[.restingHeartRate]?.newest = 2
        case .shortSleep:
            figures[.sleep] = Figure(value: 5.5, usual: 5.6, step: 0.15)      // 5h 30m: 0.45 robust SD below → within
            figures[.restingHeartRate]?.value = 55                             // 0.5 robust SD below → within
        case .strain:
            // Last night within the single-day band; the 7-night means beyond the strain band (0.5 robust SD) above,
            // and resting heart rate's and wrist temperature's at least their minimum shifts (+2 bpm: +2.29; +0.2 °C:
            // +0.26 — HK16 as amended 2026-11-05).
            figures[.restingHeartRate] = Figure(value: 57, usual: 56, step: 1, shift: 3, shiftedNights: 5)
            figures[.respiratoryRate] = Figure(value: 15.4, usual: 14.6, step: 0.3, shift: 0.8, shiftedNights: 5)
            figures[.wristTemperature] = Figure(value: 35.1, usual: 34.8, step: 0.1, shift: 0.3, shiftedNights: 5)
        }

        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strainHistories: [ReadinessSignal: [ReadingSample]] = [:]
        for signal in ReadinessSignal.allCases {
            let history: [ReadingSample]
            if let figure = figures[signal] {
                // A last-night signal's reading is today's; a yesterday signal's is yesterday's, its history before it.
                let readingDay = signal.window == .lastNight ? 0 : 1
                let past: [ReadingSample] = (0..<figure.nights).map { n in
                    let offset = Double((n + 1) % 3 - 1) * figure.step   // 0, +step, −step in turn
                    let value = signal.spreadUsesLogScale ? figure.usual * exp(offset) : figure.usual + offset
                    let shift = n < figure.shiftedNights ? figure.shift : 0
                    return ReadingSample(value: value + shift, date: day(readingDay + figure.newest + n))
                }
                history = past + (figure.value.map { [ReadingSample(value: $0, date: day(readingDay))] } ?? [])
            } else {
                // Wrist temperature: 12 nights, the last 3 days ago — never "last night" (today's sleep day only).
                history = (3...14).map { ReadingSample(value: 34.8, date: day($0)) }
            }
            if signal.strainDirection != nil { strainHistories[signal] = history }
            // The same selector a real refresh uses.
            let latest = ReadinessLogic.currentReading(for: signal, history: history, asOf: asOf, calendar: calendar)
            let display = ReadinessLogic.displayState(signal: signal, latest: latest, history: history,
                                                      asOf: asOf, calendar: calendar)
            signals.append(display)
            deviations.append(ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: calendar))
        }
        return (signals, deviations, ReadinessLogic.strain(histories: strainHistories, asOf: asOf, calendar: calendar),
                asOf)
    }

    /// `-uitestHealthNotAsked`: Health behaves as NEVER ASKED, in memory only (`HealthKitManager`'s "have we asked?"
    /// bit), so the Today card offers "Connect Apple Health" and its tap opens the primer for its screenshot — whatever
    /// an earlier launch on this simulator wrote to UserDefaults. Nothing is written.
    static let healthNotAskedArgument = "-uitestHealthNotAsked"

    static var healthNotAskedActive: Bool {
        ProcessInfo.processInfo.arguments.contains(healthNotAskedArgument)
    }

    /// `-uitestSeedReadinessHistory`: the daily readiness history behind the detail screen's "Last 7 days" strip — one
    /// record of each kind but today's over the six sleep days before today, and a gap: 1 day back Take it easier, 2
    /// Rest today, 3 none (an empty cell), 4 learning, 5 waiting, 6 not enough data. Today's cell is the live card's
    /// (the fixture's). Each record goes through the real coding (`ReadinessRecordCoding`). SYNTHETIC figures.
    static let readinessHistoryArgument = "-uitestSeedReadinessHistory"

    static func seedReadinessHistory(into container: ModelContainer, now: Date = Date(), calendar: Calendar = .current) {
        let context = ModelContext(container)
        let today = calendar.startOfDay(for: now)
        let hrvLow = ReadinessFlag(signal: .hrv, reason: .wellBelowUsual, value: 46, usual: 58)
        let restingHigh = ReadinessFlag(signal: .restingHeartRate, reason: .wellAboveUsual, value: 61, usual: 56)
        let days: [(back: Int, outcome: ReadinessOutcome, flags: [ReadinessFlag])] = [
            (1, .verdict(.takeItEasier), [hrvLow]),
            (2, .verdict(.restToday), [hrvLow, restingHigh]),
            (4, .learning(nights: 9), []),
            (5, .waiting, []),
            (6, .notEnoughData, [])
        ]
        for entry in days {
            guard let day = calendar.date(byAdding: .day, value: -entry.back, to: today) else { continue }
            let isVerdict: Bool
            if case .verdict = entry.outcome { isVerdict = true } else { isVerdict = false }
            let assessment = ReadinessAssessment(
                outcome: entry.outcome, flags: entry.flags,
                usedSignals: isVerdict ? [.sleep, .hrv, .restingHeartRate] : [], missingSignals: [],
                learningSignals: [], shortSleepNoteHours: nil, restingHeartRateNotInYet: false,
                allInUsualRange: false, trainingContext: nil, strainSignals: [])
            guard let fields = try? ReadinessRecordCoding.fields(for: assessment),
                  let recordedAt = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) else { continue }
            context.insert(ReadinessDay(dayKey: ReadinessRecordCoding.dayKey(for: day, calendar: calendar), day: day,
                                        recordedAt: recordedAt, ruleVersion: ReadinessRecordCoding.ruleVersion,
                                        outcomeCode: fields.outcomeCode, verdictCode: fields.verdictCode,
                                        learningNights: fields.learningNights, detailJSON: fields.detailJSON))
        }
        do {
            try context.save()
        } catch {
            print("[FitLog] ⚠️ UI-test readiness history seed failed: \(error)")
        }
    }

    /// `-uitestSeedReadinessTraining`: finished bench sessions for the verdict's training context — three in the last
    /// 7 days (18 working sets) and two a week in the 4 weeks before (12 a week) → "Last 7 days · 18 working sets ·
    /// usual 12". Relative to now; clean slate first.
    static func seedReadinessTraining(into container: ModelContainer) {
        let context = ModelContext(container)
        for note in (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? [] { context.delete(note) }
        for set in (try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? [] { context.delete(set) }
        for session in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(session) }
        let lb = { (x: Double) in x / 2.20462 }
        for daysAgo in [1, 3, 5, 8, 10, 15, 17, 22, 24, 29, 31] {
            let session = makeSession(context, daysAgo: daysAgo, durationMin: 50, bodyweightKg: 80)
            addSets(context, session: session, exerciseID: "bench_press",
                    variationKey: "bench_press|angle=flat|equipment=barbell",
                    attributes: ["angle": "Flat", "equipment": "Barbell"],
                    entries: Array(repeating: (lb(135), 8, 2), count: 6), startOrder: 1)
        }
        try? context.save()
        UserDefaults.standard.set(80.0, forKey: UserDefaultsKeys.defaultBodyweightKg)
    }
}
#endif
