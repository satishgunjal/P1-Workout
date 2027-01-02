import Foundation

enum UserDefaultsKeys {
    static let displayUnit = "displayUnit"
    static let lastSelectedExerciseID = "lastSelectedExerciseID"
    static let defaultBodyweightKg = "defaultBodyweightKg"
    static let barWeightKg = "barWeightKg"
    static let appearance = "appearance"  // "system" | "light" | "dark"
    /// Set to true when a store migration failure occurred and files were preserved.
    /// ContentView reads this to show a one-time recovery notice; cleared on dismiss.
    static let storeRecoveryOccurred = "storeRecoveryOccurred"
    /// Set to true once the one-time ghost-data cleanup (discarded-session rows) has run.
    static let ghostCleanupV1Done = "ghostCleanup_v1_done"
    /// Set to true once the one-time v4→v5 bodyweight backfill (per-session
    /// bodyweightKg → BodyweightEntry) has run. Guards BodyweightBackfill.run.
    static let didBackfillBodyweightV5 = "didBackfillBodyweight_v5"
    /// Set to true once the one-time v8→v9 load-mode backfill (resolving `WorkoutSet.loadMode`
    /// for existing rows) has run. Guards `LoadModeBackfill.run`.
    static let didBackfillLoadModeV9 = "didBackfillLoadMode_v9"
    /// Set to true once the one-time repair of bodyweight-exercise sets stored without a load has run at the app's
    /// start. Guards `BodyweightLoadRepair.runOnce`; the repair after a restore neither reads nor sets it.
    static let didRepairBodyweightLoadsV1 = "didRepairBodyweightLoads_v1"
    /// Set to true once we have presented the Health authorization sheet at least
    /// once. This is APP UI STATE (which card to show — Connect vs. readiness), NOT
    /// a Health reading, so it does not violate the no-storage rule. Used because
    /// iOS hides read-authorization status.
    static let hasRequestedHealthAuth = "hasRequestedHealthAuth"

    /// Opt-in Face ID app-lock (Phase 3, Build 2b). Default false → the app is unlocked and
    /// existing behavior/UI tests are unaffected. Flipped ONLY through the auth-gated Settings
    /// toggle (`AppLock.setEnabled`), never written directly by a view binding.
    static let lockEnabled = "lockEnabled"

    /// Opt-in: include voice-recording `.m4a` files in the backup container (Phase 3, Backup
    /// gate B1). Default false → backups carry text/transcript only (words live in `text`/`note`).
    static let backupIncludeAudio = "backupIncludeAudio"

    /// The Automatic Backup switch (Settings → Backup and Restore). A DEVICE PREFERENCE: not in a backup, and not
    /// changed by a restore or an import. ABSENT reads as off — nothing leaves the phone unless the user turned it on.
    /// Read and written through `AutoBackupSettings.store`.
    static let autoBackupEnabled = "autoBackupEnabled"

    /// The automatic backup's frequency in days — 1, 7, 14 or 30 (`AutoBackupSettings.options`). A DEVICE PREFERENCE:
    /// not in a backup, and not changed by a restore or an import. ABSENT reads as 30
    /// (`AutoBackupSettings.defaultFrequencyDays`). Kept when the switch is turned off.
    static let autoBackupFrequencyDays = "autoBackupFrequencyDays"

    /// The day of the last automatic backup attempt ("yyyy-MM-dd", `AutoBackupSchedule.dayKey`). A DEVICE PREFERENCE:
    /// not in a backup, and not changed by a restore or an import. Written by the schedule's trigger
    /// (`AutoBackupTrigger`) just before each automatic backup it starts, and read by it for the once-a-day retry after
    /// a remembered failure.
    static let autoBackupLastAttemptDay = "autoBackupLastAttemptDay"

    /// Operator-set monthly Coach spend ceiling, USD (agent-layer #14, Phase 5.2 Build 4). Adjustable
    /// from the Settings "Coach Usage" card — a ceiling only a rebuild could change is useless the first
    /// time it is wrong. `0` is legitimate and means Coach is paused. ABSENT reads as
    /// `defaultMonthlyCapUSD`, never as unlimited: an unset cap behaving as no-limit would make the
    /// guardrail silently absent on a fresh install, which is the case it exists for.
    static let agentMonthlyCapUSD = "agentMonthlyCapUSD"

    /// The "clear conversation" cutoff (L14, Phase 5.2 Build 9a) — a timestamp stored as a Double
    /// (`timeIntervalSinceReferenceDate`). Coach hides every `AgentTurn` created at or before it from
    /// BOTH the visible thread and the prompt's conversation window; **no rows are deleted** (LOCKED #4
    /// keeps rated turns as the feedback corpus and the golden set's raw material). ABSENT = never
    /// cleared. A DEVICE PREFERENCE, not user data: not in the schema, not in backups. Read/written only
    /// through `ConversationCutoffStore` (Agent/ConversationCutoff.swift), never a raw view binding.
    static let agentConversationCutoff = "agentConversationCutoff"
    /// When the turn-log retention prune (LOCKED #4) last ran — a launch-time guard so it runs at most
    /// once per 24h rather than on every launch (Build 9d).
    static let lastAgentPruneAt = "lastAgentPruneAt"

    /// Coach's AI provider and the model remembered for each provider (`Agent/AIProviderChoice.swift`): the raw
    /// provider word ("openai" | "anthropic") and one model id per provider. A DEVICE PREFERENCE, not schema, and not
    /// in the backup. Read and written only through `AIProviderChoiceStore`; reads are validated by
    /// `AIProviderResolver`, so an unknown word or an unlisted model reads as the default.
    static let agentProvider = "agentProvider"
    static let agentModelOpenAI = "agentModelOpenAI"
    static let agentModelAnthropic = "agentModelAnthropic"

    /// US standard Olympic bar, 45 lb ≈ 20.41 kg. Used for the plate-math hint.
    static let defaultBarWeightKg = 20.41

    /// Default monthly Coach ceiling, USD. Deliberately low enough that a runaway sitting trips it
    /// while a normal month of use does not — the operator raises it once they know their own rate.
    static let defaultMonthlyCapUSD = 10.0
}

extension DateFormatter {
    static func localDayKey(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    /// The full weekday name for a date in the device's current zone, e.g. "Thursday". English (POSIX) so it
    /// reads stably for the model regardless of device locale. Companion to `localDayKey`: the per-turn date
    /// anchor (`AgentLoop.dateAnchorMessage`) pairs the two so the model can resolve "yesterday"/"Friday".
    static func localWeekday(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}
