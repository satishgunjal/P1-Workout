# Settings & export/import

The Settings screen, the app-wide error-surfacing convention, and the backup: its 4.0 format and contents, export,
import, restore-replace with its pre-restore safety copy and undo, iCloud backup and restore, and FitLog's own
temporary-file clean-up.

## Scope

**Owns:** the Settings screen — the main screen's groups, rows, values, footnotes and version line, their order, the
General settings (units, appearance, bar weight), the Body Weight screen's layout, the Developer Tools screen (debug
builds only), the Coach screen's groups (Permissions, Usage, Memory, Conversation, Data), and the Backup and Restore screen's
groups (Back Up, Restore, Add Workouts); the
error-surfacing convention (blocking alerts vs the failure message: `ErrorReporter`, its texts `FailureText`,
`FailureMessageBoard`, `ErrorToastHost`, `ToastWindowManager`); the backup — the 4.0 container and `BackupPayload`, what it carries and what it
leaves out, export, import, restore-replace, the pre-restore snapshot and undo (`BackupService`), the backup coupling
guard and the store-schema stamp; iCloud backup and restore (`ICloudBackup`); and the temporary-file clean-up
(`TempFileSweeper`, `ExportShareSheet`).

**Does not own** (each is a pointer, never restated here):
- The tab bar, the Coach slot and the "Stats" label → `docs/features/coach.md` (C1 the Coach slot, C2 the five slots
  and "Stats"; AppShellModel/AppTab); the Analytics screen → `docs/features/analytics.md`.
- What the bar weight does in the logger (a static "enter total incl. bar" reminder, never added to a load) →
  `docs/features/logger.md` LG17.
- The App Lock switch's rules → `docs/features/app-lock.md` (AK1, AK8, AK9); where the switch sits is here.
- The Routines screens → `docs/features/routines.md`; the custom-exercise screens →
  `docs/features/exercise-catalog.md`; the Apple Health row's states → `docs/features/healthkit.md`; logging a
  weigh-in → `docs/features/analytics.md`.
- The Coach tools' mechanisms: Coach Usage and Coach Spend → `docs/features/agent-layer.md` "Consent and spend"; Coach
  Memory → agent-layer.md "Memory"; Clear Conversation → `docs/features/coach.md` C13; Delete All Coach Data →
  agent-layer.md A44, "Turn log, retention and delete-all"; Coach Feedback → agent-layer.md "Evaluation"; the API key →
  agent-layer.md "Provider"; Golden Set → `docs/testing-the-agent.md`; Coach's `get_settings` tool → agent-layer.md
  "Read tools".
- The DECISIONS behind the backup's contents, each held in its feature's doc: routines always in it →
  `docs/features/routines.md` RT7; voice-note audio only when opted in → `docs/features/voice-notes.md` VN14; finished
  workouts only → `docs/features/history.md` HI6; agent memory in it, the turn log not → agent-layer.md "Memory". This
  doc owns the format that carries them and is the one place their contents are listed.
- The load fields in `SetBackup` and how a restore resolves a missing load mode → `docs/features/load-model.md`.
- The voice-note filename guard and `.complete` protection → `docs/features/voice-notes.md` VN3; the recording temp →
  voice-notes.md "The recording temp".
- The threat model, the iCloud data flow and the network-cache sweep → `docs/security.md`.
- That a failed create/save/rename/delete/reorder is never silent — the DECISION → CLAUDE.md Conventions "CRUD-failure
  surfacing (LOCKED)"; each screen's sites → that screen's doc.
- Device checks → `docs/device-signoff.md`.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered SE1, SE2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/settings-export-2026-10-14.md`). A lock's bold label replaces its own leading list marker, and
any list inside it is kept byte-exact. Each lock's status was checked against the code on 2026-10-14. An amended rule
shows its new wording with the original quoted beneath it; SE7 and SE8 were promoted to locks on 2026-10-14 (formerly
MANDATORY, never LOCKED). SE9 is a new lock (2026-10-16, operator-approved), so it has no original.

### Error surfacing

**SE1** *(Amended 2027-01-01, operator-approved; original kept below.)*

**The failure message's host = a UIWindow-level overlay that takes a touch only on a message (LOCKED).** Failure
  messages are hosted in their OWN `UIWindow` at `.alert` level (`ToastWindowManager` + `PassthroughWindow`,
  `Utilities/ToastWindow.swift`), NOT the `ContentView` root ZStack, so they render above the main window's
  sheets, full-screen covers and the keyboard, in every context. They sit at the TOP of the screen, under the
  status bar, one under the other, the newest lowest; at most three show at once, and a further one waits until
  one of them is closed. **A message STAYS** until the user taps it — anywhere on it; it carries a ✕ — or until
  the same kind of action then succeeds; nothing removes it after a time. The same text never shows twice at
  once. **Touches:** `PassthroughWindow.hitTest` returns a view only for a touch on a message; every other touch
  falls through to the app beneath — the window never blocks the UI around the messages. Installed once from
  `ContentView.onAppear` (`ToastWindowManager.shared.install`), torn down on scene-disconnect. **Lock gating
  lives in the host:** `ErrorToastHost` draws nothing while `lock.isLocked || lock.showPrivacyCover`, so no
  message ever draws over the Face ID lock screen or the app-switcher privacy cover; a message raised meanwhile
  is KEPT and shows when the user is back in the unlocked, active app. VoiceOver is told each message when it
  shows. Messages live in memory only: quitting the app drops them. This UIWindow overlay is the app's standard
  TOP-LEVEL transient-surface mechanism (the lock and the privacy cover share one opaque window above this one
  — see `docs/features/app-lock.md` AK5, AK10).

Original, verbatim:

> **Toast host = a UIWindow-level passthrough overlay (Build 3, LOCKED).** The toast is hosted in its
>   OWN `UIWindow` at `.alert` level (`ToastWindowManager` + `PassthroughWindow`, `Utilities/ToastWindow.swift`),
>   NOT the `ContentView` root ZStack. WHY: the root ZStack sits BELOW any presented `.sheet`/`.fullScreenCover`,
>   so mid-workout (active-workout fullScreenCover) and Routines/Settings/Finish-sheet failures rendered the
>   toast HIDDEN behind their modal. A separate window at `.alert` level renders above the main window's
>   modals + the keyboard, in every context. **Passthrough:** `PassthroughWindow.hitTest` returns nil for the
>   (non-interactive) toast content, so every touch falls through to the app beneath — the window never blocks
>   the UI. Installed once from `ContentView.onAppear` (`ToastWindowManager.shared.install`), torn down on
>   scene-disconnect. **Lock gating moved INTO the host:** `ErrorToastHost` self-suppresses when
>   `lock.isLocked || lock.showPrivacyCover`, so — even though the window is physically above everything — the
>   toast never draws over the Face ID lock screen or the app-switcher privacy cover. This UIWindow overlay is
>   the app's standard TOP-LEVEL transient-surface mechanism (the privacy cover's own UIWindow migration shipped
>   in C1, 2026-08-07: the lock and the privacy cover share one opaque window above this one — see
>   `docs/features/app-lock.md` AK5, AK10).

*formerly "Error surfacing" — Toast host = a UIWindow-level passthrough overlay (Build 3, LOCKED) · decisions.md: 2026-08-06 — CRUD-UX gate, Build 3: moved the failure toast to a UIWindow-level passthrough host (visible over sheets/covers) · status: TRUE · amended 2027-01-01 by operator decision (wording approved): the message stays until tapped or until the same action succeeds, waits while the app is away, sits at the top and takes a tap — decisions.md: 2027-01-01 — The trust fixes: a failed action never looks done, and no voice note is lost*

**SE2** *(Amended 2027-01-01, operator-approved; original kept below.)*

**Standard call-site pattern (LOCKED convention):** a CRUD mutation is
  `do { try … } catch { print("[FitLog] ⚠️ … \(error)"); ErrorReporter.shared.report(FailureText.…) }`.
  The message NAMES THE ACTION that failed and nothing else — "Couldn't save the set — please try again",
  "Couldn't delete the workout — please try again": its form is "Couldn't <do> <the thing> — please try again",
  and every such text is one constant of `Utilities/FailureText.swift`, used alike by the screen and by Coach's
  card for the same action. The raw `error.localizedDescription` stays in the `[FitLog] ⚠️` log ONLY (never in
  the message). Errors already propagate to the view layer (repo methods and `context.save()` throw), so this
  is a call-site catch — NO repository re-plumbing.

Original, verbatim:

> **Standard call-site pattern (LOCKED convention):** a CRUD mutation is
>   `do { try … } catch { print("[FitLog] ⚠️ … \(error)"); ErrorReporter.shared.report("Couldn't save — please try again") }`.
>   The toast message is GENERIC and user-facing; the raw `error.localizedDescription` stays in the
>   `[FitLog] ⚠️` log ONLY (never in the toast). Errors already propagate to the view layer (repo methods
>   and `context.save()` throw), so this is a call-site catch — NO repository re-plumbing.

*formerly "Error surfacing" — Standard call-site pattern (LOCKED convention) · decisions.md: 2026-08-05 — CRUD-failure UX gate, Build 1: app-wide error reporter + passive toast (proven on Routines) · status: TRUE · amended 2027-01-01 by operator decision (wording approved): the message names the action — decisions.md: 2027-01-01 — The trust fixes: a failed action never looks done, and no voice note is lost*

**SE3**

**Classification rule (STANDING convention for all future CRUD):** at each catch, classify the op —
  **USER DATA → toast** (the user's logged data: sets, notes, session start/finish/delete/discard,
  bodyweight entries — a failed persist means their action was lost, so surface it), vs. **TRANSIENT /
  recomputable → QUIET, log-only** (high-frequency background state that self-heals — e.g. the rest-timer
  `restEndsAt` persistence — a toast there would be noise). Both styles LOG via `[FitLog] ⚠️`; only USER
  DATA toasts. Convert even the quiet ones from bare `try?` to `do/catch` (log-only) so nothing is silent.

*formerly "Error surfacing" — Classification rule (STANDING convention for all future CRUD) · (Confirmed a lock 2026-10-14, operator-approved; formerly STANDING; CLAUDE.md locks the same rule.) · decisions.md: 2026-08-05 — CRUD-failure UX gate, Build 2: swept remaining CRUD sites onto the reporter (user-data toasts, transient stays quiet) · status: TRUE, with known exceptions in the code: the export's bare `try?` (`SettingsView` ~:1197, (bv)); and `VoiceNoteStore`'s `try?` file deletes (~:60, :81, :128), which the original doc (archive ~:161–163) lists as an exclusion*

### Restore

**SE4** *(Amended 2026-11-19 and again 2026-11-19, operator-approved; the previous wording and the original kept below.)*

**ONE `.fileImporter`, mode-keyed (LOCKED — SwiftUI one-importer-per-view).** Import and Restore
  share a SINGLE `.fileImporter` on the Backup and Restore screen (pushed from Settings), keyed by a `FilePickerMode`
  (`.importMerge` → `handleImport`/`importBackup`; `.restoreReplace` → `handleRestore`/`restoreReplace`).
  Import sets the mode and presents directly; Restore sets the mode from the confirmation alert's Restore
  button (so the deliberate-action confirm + the pre-restore seatbelt still gate it). **WHY:** SwiftUI honors
  only ONE `.fileImporter` per view — a second one attached to the same view silently wins, so having
  separate Import and Restore importers made **"Import Workout Data" do nothing** (Restore's importer
  shadowed it and never presented Import's picker). Do NOT re-add a second `.fileImporter` to this view.
  See docs/decisions.md 2026-08-07.

Previous wording (the first amendment, 2026-11-19), verbatim:

> **ONE `.fileImporter`, mode-keyed (LOCKED — SwiftUI one-importer-per-view).** Import and Restore
>   share a SINGLE `.fileImporter` on the Settings view, keyed by a `FilePickerMode`
>   (`.importMerge` → `handleImport`/`importBackup`; `.restoreReplace` → `handleRestore`/`restoreReplace`).
>   Import sets the mode and presents directly; Restore sets the mode from the confirmation alert's Restore
>   button (so the deliberate-action confirm + the pre-restore seatbelt still gate it). **WHY:** SwiftUI honors
>   only ONE `.fileImporter` per view — a second one attached to the same view silently wins, so having
>   separate Import and Restore importers made **"Import Workout Data" do nothing** (Restore's importer
>   shadowed it and never presented Import's picker). Do NOT re-add a second `.fileImporter` to this view.
>   See docs/decisions.md 2026-08-07.

Original, verbatim:

> **ONE `.fileImporter`, mode-keyed (LOCKED — SwiftUI one-importer-per-view).** Import and Restore
>   share a SINGLE `.fileImporter` on the Settings view, keyed by a `FilePickerMode`
>   (`.importMerge` → `handleImport`/`importBackup`; `.restoreReplace` → `handleRestore`/`restoreReplace`).
>   Import sets the mode and presents directly; Restore sets the mode from the confirm dialog's Continue
>   (so the deliberate-action confirm + the pre-restore seatbelt still gate it). **WHY:** SwiftUI honors
>   only ONE `.fileImporter` per view — a second one attached to the same view silently wins, so having
>   separate Import and Restore importers made **"Import Workout Data" do nothing** (Restore's importer
>   shadowed it and never presented Import's picker). Do NOT re-add a second `.fileImporter` to this view.
>   See docs/decisions.md 2026-08-07.

*formerly "Restore-replace" — ONE `.fileImporter`, mode-keyed (LOCKED — SwiftUI one-importer-per-view) · decisions.md: 2026-08-07 — Bug fix: "Import Workout Data" silently broken by two `.fileImporter`s on one view · amended 2026-11-19 by operator decision (wording only): the restore's confirmation is an alert, and its button is Restore, not Continue · amended again 2026-11-19 by operator decision (wording only), the Settings redesign: the importer lives on the Backup and Restore screen · status: TRUE (as amended)*

**SE7** *(Amended 2026-10-24, operator-approved; original kept below.)*

**Pre-restore seatbelt (MANDATORY).** Before clearing anything, Restore writes a full safety copy of the current
  store; it gets its trusted name, `pre-restore-<timestamp>/`, only once the restore's save succeeds. A copy from a
  failed or interrupted restore is never trusted. If that export fails, Restore **ABORTS** (nothing cleared) and surfaces
  the failure — no seatbelt → no restore. The snapshot is a complete 4.0 container (recover by
  restoring it back). A successful restore never deletes a snapshot, and a failed restore removes only the safety copy it just wrote (rename-aside
  philosophy; it persists in Application Support, surviving relaunch — not tmp). **Refined (Phase 3):**
  the UNDO path may prune STRICTLY-OLDER snapshots after a newer one is written, but NEVER the current
  recovery path — see the "Last pre-restore backup line" undo entry below.

Original as at 2026-10-24 (the 2026-10-16 wording), verbatim:

> **Pre-restore seatbelt (MANDATORY).** Before clearing anything, Restore **auto-exports the current
>   store** to a full (audio-inclusive) 4.0 snapshot under **`Application Support/PreRestoreSnapshots/
>   pre-restore-<timestamp>/`**. If that export fails, Restore **ABORTS** (nothing cleared) and surfaces
>   the failure — no seatbelt → no restore. The snapshot is a complete 4.0 container (recover by
>   restoring it back). A successful restore never deletes a snapshot, and a failed restore removes only the safety copy it just wrote (rename-aside
>   philosophy; it persists in Application Support, surviving relaunch — not tmp). **Refined (Phase 3):**
>   the UNDO path may prune STRICTLY-OLDER snapshots after a newer one is written, but NEVER the current
>   recovery path — see the "Last pre-restore backup line" undo entry below.

Earlier original (before 2026-10-16), verbatim:

> **Pre-restore seatbelt (MANDATORY).** Before clearing anything, Restore **auto-exports the current
>   store** to a full (audio-inclusive) 4.0 snapshot under **`Application Support/PreRestoreSnapshots/
>   pre-restore-<timestamp>/`**. If that export fails, Restore **ABORTS** (nothing cleared) and surfaces
>   the failure — no seatbelt → no restore. The snapshot is a complete 4.0 container (recover by
>   restoring it back); `restoreReplace` itself **never hard-deletes** a snapshot (rename-aside
>   philosophy; it persists in Application Support, surviving relaunch — not tmp). **Refined (Phase 3):**
>   the UNDO path may prune STRICTLY-OLDER snapshots after a newer one is written, but NEVER the current
>   recovery path — see the "Last pre-restore backup line" undo entry below.

*formerly "Restore-replace" — Pre-restore seatbelt (MANDATORY) · (Promoted to a lock 2026-10-14, operator-approved; formerly MANDATORY, never LOCKED.) · decisions.md: 2026-08-04 — v2 Phase 3 Backup gate, Build B2: restore-replace + pre-restore seatbelt (local only); 2026-08-08 — Undo: restore from the most-recent pre-restore snapshot (the safety net is now usable, U1–U7) · status: TRUE · amended 2026-10-16 by operator decision (wording approved) · amended 2026-10-24 by operator decision (wording approved), (du): the first sentence replaced — a safety copy is trusted only once the restore's save succeeds, by its name alone; the rest of the 2026-10-16 wording unchanged; both earlier wordings quoted above, verbatim*

### The backup's shape

**SE5** *(Amended 2026-11-01, operator-approved; the previous wording and the original kept below.)*

**THE RULE (LOCKED):** any NEW `@Model` field must be added to its backup DTO
    **AND** to the guard's expected list — UNLESS it is deliberately transient and backup-excluded, in
    which case keep it in the expected list and document the exclusion. The guard covers EIGHT backed-up
    models, each with its DTO: `WorkoutSession` (`SessionBackup`), `WorkoutSet` (`SetBackup`),
    `ExerciseNote` (`NoteBackup`), `BodyweightEntry` (`BodyweightEntryBackup`), `Routine` (`RoutineBackup`),
    `RoutineExercise` (`RoutineExerciseBackup`), `CustomExercise` (`CustomExerciseBackup`) and
    `AgentMemory` (`AgentMemoryBackup`). **`AgentTurn`** (a diagnostic log) and **`ReadinessDay`** (the
    daily readiness history, which stays in the iPhone's own backup) are deliberately excluded from backup
    (no DTO); the guard pins their shapes too. Today the ONLY excluded field is
    **`WorkoutSession.restEndsAt`** (rest-timer state; intentionally not in `SessionBackup`) — it appears
    in the expected list because the guard pins the MODEL shape and forces a conscious include-or-exclude
    decision on every field-add.

Previous wording (the first amendment, 2026-10-14), verbatim:

> **THE RULE (LOCKED):** any NEW `@Model` field must be added to its backup DTO
>     **AND** to the guard's expected list — UNLESS it is deliberately transient and backup-excluded, in
>     which case keep it in the expected list and document the exclusion. The guard covers EIGHT backed-up
>     models, each with its DTO: `WorkoutSession` (`SessionBackup`), `WorkoutSet` (`SetBackup`),
>     `ExerciseNote` (`NoteBackup`), `BodyweightEntry` (`BodyweightEntryBackup`), `Routine` (`RoutineBackup`),
>     `RoutineExercise` (`RoutineExerciseBackup`), `CustomExercise` (`CustomExerciseBackup`) and
>     `AgentMemory` (`AgentMemoryBackup`). **`AgentTurn`** is deliberately excluded from backup (a diagnostic
>     log, no DTO); the guard pins its shape too. Today the ONLY excluded field is
>     **`WorkoutSession.restEndsAt`** (rest-timer state; intentionally not in `SessionBackup`) — it appears
>     in the expected list because the guard pins the MODEL shape and forces a conscious include-or-exclude
>     decision on every field-add.

Original, verbatim:

> **THE RULE (LOCKED):** any NEW `@Model` field must be added to its backup DTO
>     (`SessionBackup`/`SetBackup`/`NoteBackup`/`BodyweightEntryBackup`/`RoutineBackup`/`RoutineExerciseBackup`)
>     **AND** to the guard's expected list — UNLESS it is deliberately transient and backup-excluded, in
>     which case keep it in the expected list and document the exclusion. Today the ONLY such exclusion is
>     **`WorkoutSession.restEndsAt`** (rest-timer state; intentionally not in `SessionBackup`) — it appears
>     in the expected list because the guard pins the MODEL shape and forces a conscious include-or-exclude
>     decision on every field-add.

*formerly "Backup coupling guard" — THE RULE (LOCKED) · decisions.md: 2026-08-08 — Phase 4 Build 0: backup coupling guard + informational store-schema stamp · amended 2026-10-14 by operator decision (wording only) · amended 2026-11-01 by operator decision (ReadinessDay, the daily readiness history, named as excluded beside AgentTurn — Phase 5.4, schema v13) · status: TRUE (as amended)*

### iCloud

**SE6**

**iCloud Documents, NOT CloudKit (LOCKED).** We push/pull the container FILE; we do NOT mirror the SwiftData
  store via CloudKit. **`FitLogApp.sharedModelContainer` sets `ModelConfiguration(cloudKitDatabase: .none)`** —
  REQUIRED, because merely having the iCloud entitlement makes SwiftData auto-enable CloudKit mirroring, which
  demands all attributes be optional/defaulted (ours aren't) → the store won't load → launch crash. `.none`
  opts out and upholds the NOT-CloudKit decision. See docs/decisions.md 2026-08-07.

*formerly "iCloud backup" — iCloud Documents, NOT CloudKit (LOCKED) · decisions.md: 2026-08-07 — iCloud backup (Build A, WRITE): 4.0 container → iCloud Drive as a `.fitlogbackup` package · status: TRUE*

**SE8**

**IC3 download-gate (MANDATORY — correctness, not polish).** The package may exist only as a `.icloud`
  placeholder. `ICloudBackup.restore` checks `resourceValues([.ubiquitousItemDownloadingStatusKey])`; if not
  `.current`, it calls `startDownloadingUbiquitousItem` and WAITS (polls to `.current`, with a timeout) BEFORE
  calling `restoreReplace`. WHY: a placeholder read would make `importAudioFiles`' `fileExists` skip
  not-yet-downloaded `.m4a` → **audio silently drops**. The wait/trigger/timeout logic is the injectable
  `awaitDownload(status:startDownload:maxPolls:poll:)` (unit-tested without iCloud).

*formerly "Restore from iCloud" — IC3 download-gate (MANDATORY — correctness, not polish) · (Promoted to a lock 2026-10-14, operator-approved; formerly MANDATORY, never LOCKED.) · decisions.md: 2026-08-07 — iCloud restore (Build B): pull the package (download-gated) → feed the existing restoreReplace · status: TRUE*

### Restore during a workout

**SE9**

A restore — from a file, from iCloud, or the undo — is refused while a workout is in progress. Each entry point checks before its confirmation, picker or download, and restoreReplace refuses at its very start, before the safety copy. A refused restore changes nothing; if the check can't tell, it refuses.

*new · (New lock 2026-10-16, operator-approved.) · decisions.md: 2026-10-16 (this slice's entry, written at commit time) · tests: `BackupRestoreAllOrNothingTests` (`testRestore_workoutInProgress_isRefused_andNothingChanges`, `testUndo_workoutInProgress_isRefused_andNothingChanges`, `testEntryPointCheck_refusesOnlyWhileAWorkoutIsInProgress`, `testRestore_noWorkoutInProgress_restoresAsBefore`, `testRestoreFailedAlert_messages`) and `RestoreWorkoutInProgressUITests` (`testRestore_workoutInProgress_eachEntryPointShowsFinishYourWorkoutFirst` — Restore from a File and the Undo row; Restore from iCloud can't be reached in the simulator) · status: TRUE*

## Current behaviour

### The Settings screen
Settings opens as a sheet from Today's gear, titled "Settings"; **Done**, top right, closes it. A typed bar weight is
saved when Settings closes — by **Done** or by swiping the sheet down. The main screen (`SettingsView.body`) is a
standard inset-grouped list: each row a short name with its value on the right in the secondary colour, the system
chevron on a row that opens a screen, and a small grey footnote under a group that has one. Its groups and rows, in
order:
- **General** — Units · Appearance · Bar Weight. Footnote: "Bar Weight is shown in the logger's reminder to log the
  total, including the bar."
- **Workouts** — Routines · Custom Exercises · Body Weight.
- **Coach** — Coach.
- **Health and Privacy** — Apple Health · App Lock. Footnote: two lines — the Health line for the current state (below),
  then "App Lock requires Face ID or your passcode to open Priority One Workout."
- **Data** — Backup and Restore.
- **Developer** (debug builds only) — Developer Tools.

Under the last group, centred and grey, the version line "Priority One Workout {version} ({build})" — the bundle's
short version (`CFBundleShortVersionString`) and build number (`CFBundleVersion`); nothing to tap. The rows:
- **Units:** "lbs" or "kg" on the right; a tap opens the standard inline menu (a `.menu` `Picker`) to pick the other.
  It writes `displayUnit` (default lbs) — display only; storage stays kg (CLAUDE.md architecture #4).
- **Appearance:** "System", "Light" or "Dark"; the same inline menu; it writes `appearance` (default System).
- **Bar Weight:** a number edited in its row with the unit beside it (accessibility identifier "barWeightUnit") —
  typed in the display unit and stored in kg as `barWeightKg` (default `defaultBarWeightKg`, 20.41 kg ≈ 45 lb). Its
  rules are below.
- **Routines:** the number of routines ("1", "3") or "None"; opens the Routines screen (`RoutinesView`).
- **Custom Exercises:** the number of custom exercises, archived ones included, or "None"; opens `CustomExercisesView`.
- **Body Weight:** the last weigh-in in the display unit with the display rounding (80 kg reads "176.5 lbs") or
  "None"; opens the Body Weight screen (below). The three Workouts values are read with `@Query`, so each is current
  when the user comes back from its screen.
- **Coach:** the month's estimate and the limit in the allowance's money format ("$0.26 of $10"); "Paused" when the
  limit is $0; "Limit reached" once the estimate has reached the limit — from the same `AgentSpendMeter` summary the
  Coach screen's Usage group reads. Opens the Coach screen (below). A limit change or a delete-all on the Coach screen
  redraws this row: the Coach screen calls back (`onUsageChanged`), which bumps `SettingsView.coachUsageRevision`, a
  state `coachGroup` reads.
- **Apple Health:** "Connected", "Not Connected", "Off", "Unavailable", or "Reading…" while it loads. Connected opens
  the Readiness detail screen; Not Connected opens the Health primer; Off opens FitLog's page in the iPhone's Settings
  app; Unavailable and Reading… are not tappable and show no chevron. The two Button rows (Not Connected, Off) are
  drawn like the link rows — the name in the primary colour, the value in the secondary colour and a chevron matching
  the system's — not in the accent colour; the colours are explicit (`Color.primary`, `Color.secondary`,
  `Color(.tertiaryLabel)`) because inside a Button's label the hierarchical styles are levels of the button's tint. The
  footnote's Health line: "Read sleep, HRV, and heart rate for readiness." (Not Connected), "Used for
  readiness." (Connected), `HealthCopy.accessOffGuidance` (Off), "Apple Health isn't available on this device."
  (Unavailable), none while Reading…. The states themselves → `docs/features/healthkit.md`.
- **App Lock:** a switch in its row. Every change goes through `AppLock.setEnabled` (AK1, AK8, AK9) — the binding never
  writes `lockEnabled` — and with no device passcode the "Passcode Required" alert explains why it can't be turned on.
- **Backup and Restore:** opens the Backup and Restore screen (below). Its value on the right is the backup's state
  (`SettingsRowValues.backup`, from the Back Up to iCloud row's model): the date of the last fully uploaded backup —
  "Today", "Yesterday", or the short date ("Mar 10": the abbreviated month and the day, no year; decided by calendar
  days, not hours) — also during the 3-second tick after a backup, which carries the uploaded copy's own date, so the
  row reads that date (one rule for both, never "Backed up"); "Preparing…" while a backup is being built (whoever
  started it, the tap or the automatic schedule); "Uploading…" while iOS reports the copy uploading — never a
  percentage; "Waiting to upload" while
  the copy is present but neither uploaded nor uploading; "Not backed up yet" with no copy; and, after a failure
  (remembered until the next backup starts — an upload failure, iCloud full or an upload error, also goes away as soon
  as iOS reports the copy fully uploaded, and the date shows), in orange: "iCloud Full" (capital F) for the iCloud-full
  failure — shown only after a backup failed for it, since FitLog never checks free space in advance; no VoiceOver
  label of its own, so VoiceOver reads the row's name then "iCloud Full"; no icon beside it — and the "!" with the
  VoiceOver label "Last backup failed" for the other two failures, the upload error and the backup that could not be
  made. Both in the same orange, and both show and go away as above. In the model's three states with no status line
  (below, "Back up") the row reads, in the same secondary colour (grey): "iCloud Off" when iCloud is not available to
  FitLog — signed out, known without a reading (`.iCloudOff`); "Checking…" (the last character the ellipsis U+2026) while signed in, before the model's first
  reading returns (`.checking`); and "Unavailable" when signed in with no usable answer from iOS (`.unavailable`).
  "iCloud Off" and "Unavailable" read so also with a remembered failure — never the orange "!" or "iCloud Full". The
  row always has a
  value. Words only: no spinner, tick, bar or percentage on this row ("Checking…" included). The
  date is the iCloud copy's own; the app stores no backup date. The row's
  label (`SettingsBackupRowLabel`) reads the model's state itself, so the main screen's body is not redrawn by every
  reading, and `SettingsView` keeps the model current with `follow()` on its NavigationStack for as long as the
  sheet is open.
- **Developer Tools** (debug builds only): opens the Developer Tools screen (below).

The row values, the Health footnote line and the version line are pure functions in `SettingsRowValues`
(`Utilities/SettingsRowValues.swift`, no view, no store, no UserDefaults): `count`, `bodyWeight`, `coachSpend` ("Paused"
is checked first — a $0 limit is also at the limit), `health` (the value and whether the row is tappable),
`healthFootnote` and `versionLine` (a missing field reads as an empty string); for the Coach screen's Memory row,
`memoryFacts`; `backup` (the Backup and Restore row's value from an `ICloudBackupRow.State`, `now`, a calendar and a
locale: a non-optional `BackupRow` for every state — `.text(value)` in
the secondary colour, `.warning(text)` — words drawn in orange, the same orange as the "!", with no accessibility label,
value, hint or identifier of their own — or `.failed`, drawn as the orange `backupFailedMark` "!" with the VoiceOver
label `backupFailedLabel`, "Last backup failed"; `.failed(.iCloudFull)` is `.warning("iCloud Full")`, `.failed(.upload)`
and `.failed(.couldNotBackUp)` are `.failed`;
`.iCloudOff` is `.text("iCloud Off")`, `.checking` `.text("Checking…")`, `.unavailable` `.text("Unavailable")`;
`.preparing` is `.text("Preparing…")`, and the tick `.backedUp(date)` and `.lastBackedUp(date)` share one case and so
one Today / Yesterday / short-date rule); and, for the Backup and
Restore screen, `undoLastRestore` (the Undo Last Restore row's value and whether
the row is tappable) and `backUpFootnote` (the Back Up footnote from whether iCloud is available and whether Automatic
Backup is on: the sign-in sentence when not available, the base footnote, the automatic sentence when on). Each
main-screen header, row and the
version line carries an accessibility identifier (`settingsHeaderGeneral` … `settingsHeaderDeveloper`,
`settingsUnitsRow`, `settingsAppearanceRow`, `settingsRoutinesRow`, `settingsCustomExercisesRow`,
`settingsBodyWeightRow`, `settingsCoachRow`, `settingsAppleHealthRow`, `settingsAppLockToggle`, `settingsBackupRow`,
`settingsDeveloperToolsRow`, `settingsVersionLine`).

- **The Body Weight screen** (`Views/SettingsBodyWeightView.swift`), titled "Body Weight": one group with the weight
  field (hint "0"), the unit and **Log**; its footnote is "Last logged: <weight> · <date, time>" from the most recent
  entry, or "No weight logged yet", then "Each weigh-in is added to your history." After Log the field clears and the
  footnote updates; the screen stays open. The field's logic is `BodyWeightField` (`Utilities/BodyWeightField.swift`,
  no view; the app hands it `.standard`); `SettingsView` holds it and hands it to the screen as a binding, so a typed
  number survives going back to the main screen and a Units change there still converts it once. **Log** is enabled
  for a usable number — the bar's rule: above 0, "." or ",", spaces ignored — and logs it: "80,5" in kg logs 80.5 kg. A
  Units change with a usable typed number converts it to kilograms once, from the unit shown while it was typed, keeps
  it, and re-shows it in the new unit with the display rounding: "180" typed in lbs reads "81.75" in kg and "180" again
  back in lbs, and Log from either unit stores 180 lbs in kilograms (81.6467… kg), never 180 kg. An unusable entry is
  left as typed and Log stays disabled. Typing again replaces the kept number. Its accessibility identifier is
  "bodyWeightField". A failed save toasts "Couldn't save the weigh-in — please try again" and logs the raw error.
- **The Bar Weight field's rules:** its logic is `BarWeightField` (`Utilities/BarWeightField.swift`, no view; the app
  hands it `.standard`):
    - From the moment Settings opens, the field shows the SAVED bar weight (or the default) in the current unit, with
      the display rounding (`UnitConversion`): 20.41 kg reads "45" in lbs and "20.5" in kg.
    - It is saved only when the user typed a usable new number — a number above 0, with "." or "," as the decimal
      separator ("20.5" and "20,5" are the same), spaces around it ignored. Opening and closing Settings without typing
      never writes `barWeightKg`: 20.41 kg saved reads "20.5" in kg, and closing leaves 20.41 kg.
    - A Units change re-shows the bar from kilograms, never from the text on screen, and saves nothing. With
      nothing typed, from the saved kilograms: 35 lbs saved reads "16" in kg and "35" again in lbs, never "35.5". After
      a usable number is typed, it is converted to kilograms once, from the unit shown while it was typed, and kept:
      "16" typed in kg reads "35.5" in lbs and "16" back in kg, and closing saves 16 kg. Typing again replaces the kept
      number.
    - An unusable entry — empty, "0", below 0, or not a number such as "20.5.5" — saves nothing and shows no message; a
      unit change leaves it as typed, and the saved bar shows the next time Settings opens.
    - A typed bar is saved however Settings closes — **Done**, or swiping the sheet down (`.onDisappear` on the
      `NavigationStack`, so a pushed screen doesn't save) — and saved once.
    - After a SUCCESSFUL restore — from a file, from iCloud, or from the "Undo Last Restore" row — and after a
      successful import, the field reloads (`BarWeightField.reload()`, the same one call on all four paths): it shows
      the bar now saved, in the unit now set, and drops any typed number not yet saved, so closing Settings never writes
      the old value back over the restored one. The four calls are on the Backup and Restore screen, which reports each
      success to the main screen: each goes through `SettingsBackupActions`, which calls its `onDataReplaced` once,
      after the call returned without throwing and before the success alert; the main screen passes
      `SettingsBackupActions.barWeightReload(for: $barWeight)` as that report, which calls `reload()` on the field. A
      failed or refused restore or import reports nothing and leaves the field as it was.
    - Empty, it shows a grey hint: "45" in lbs, "20" in kg. The hint is only a hint; the default stays 20.41 kg.
    - Its accessibility identifier is "barWeightField".
    - Stored values are never repaired.
- **The Backup and Restore screen** (`Views/SettingsBackupView.swift`), titled "Backup and Restore": an inset-grouped
  list of three groups in order, each header carrying an accessibility identifier (`backupHeaderBackUp`,
  `backupHeaderRestore`, `backupHeaderAddWorkouts`) and each with a small grey footnote. The action rows are standard
  list buttons in the accent colour — no icon, no chevron, no caption under the name.
  - **Back Up:** **Back Up to iCloud** (the row below) · the **Automatic Backup** switch (`backupAutomaticToggle`, the
    `autoBackupEnabled` preference, default off) · **Frequency** (`backupFrequencyRow`, only while the switch is on) ·
    **Export a Backup File** (`backupExportRow`) · the **Include voice recordings** switch (`backupIncludeAudioToggle`,
    the `backupIncludeAudio` setting, default off — it governs every backup FitLog writes). Footnote: "iCloud keeps your
    latest backup. Export saves a copy wherever you choose — use it if iCloud is full or off. Voice recordings make a
    backup larger." — and, while Automatic Backup is on, one space and "Priority One Workout backs up when you open it,
    once your last backup is older than this — never during a workout." (`SettingsRowValues.backUpFootnote`; still one
    text). The Frequency row is a `.menu` `Picker`, the same kind of row as Units and Appearance, writing `autoBackupFrequencyDays`:
    "Daily", "Every 7 days", "Every 14 days", "Every 30 days" (`AutoBackupSettings.options`; default "Every 30 days"),
    its value on the right. It is hidden while the switch is off; the choice is kept when the switch is turned off and on
    again and across relaunches. The switch and the frequency are device preferences (below), read by the automatic
    schedule ("iCloud backup and restore" → "The automatic schedule"): turning the switch on asks the schedule at once
    whether a backup is due and, when it is, starts one with no delay; turning it off does nothing.
  - **The Back Up to iCloud row** (`Views/SettingsICloudBackUpRow.swift`): the button "Back Up to iCloud"
    (`backupICloudBackUpRow`; its label is exactly that in every state; disabled when iCloud is not available and while
    the backup is being built), and under its name, only when `ICloudBackupRow.text` gives a text, a status line in the
    footnote size (`backupICloudStatus`) — the secondary colour, orange for a failure. The states, in turn
    (`ICloudBackupRow`, `Utilities/ICloudBackupRow.swift`; the model and the rules → "iCloud backup and restore"):
    "Preparing…" with a spinner beside it (`backupICloudSpinner`) while the backup is built; "Uploading…", or
    "Uploading… {percent}%" when iOS gives a percentage, with a thin progress bar under the text
    (`backupICloudProgress`; with a percentage its value is the percentage and its VoiceOver label "Uploading, {percent}
    percent", without one it is empty and hidden from VoiceOver); a green tick (`checkmark.circle.fill`,
    `backupICloudTick`, VoiceOver label "Backed up") beside "Backed up", for about 3 seconds; then "Last backed up:
    Today at {time}", "Last backed up: Yesterday at {time}" or "Last backed up: {date} at {time}" ({time} the locale's
    short time style, {date} its medium date style). Also "Waiting to upload", "Not backed up yet", and the three
    failures: "iCloud is full — the backup couldn't upload. Free up space, or use Export a Backup File.", "The backup
    couldn't upload. Please try again later." and "Couldn't back up — please try again.". The status text, the bar and
    the tick are their own accessibility elements, outside the button's label. With no status the row is the button
    alone.
  - **Restore:** **Restore from iCloud** (`backupICloudRestoreRow`; "Downloading backup…" at its right edge in the
    secondary colour while it downloads, no spinner) · **Restore from a File** (`backupRestoreFromFileRow`) · **Undo
    Last Restore** (`backupUndoRow`; below, "Last pre-restore backup line"). Footnote: "A restore replaces all current
    data. Priority One Workout saves a copy of your current data first, so you can undo it."
  - **Add Workouts:** **Add from a Backup File** (`backupAddFromFileRow`) — the add/merge import: it sets the importer
    to import mode and opens it, with no alert. Footnote: "Adds what's in a backup file but not on this iPhone —
    workouts, routines, weigh-ins and more. Nothing is deleted. Your units, appearance and bar weight are taken from the
    file."
  - **Signed out of iCloud** (IC5, below), the two iCloud rows are dimmed and not tappable (`.disabled` alone), the
    Back Up to iCloud row shows no status line (the model's state `.iCloudOff`), and the Back Up footnote is one text
    that starts "Sign into iCloud to back up or restore." followed by the footnote above. Each iCloud row is also disabled while its own operation runs.
    The Automatic Backup switch and, when the switch is on, the Frequency row are dimmed and not tappable the same way
    (`.disabled` alone, one line on each); the saved switch and frequency are kept, and the footnote's sentences run in
    this order: the sign-in sentence, the base footnote, and — with the switch on — the automatic sentence.
  - On this screen's list: the three confirmations ("Restore from a File?", "Undo Last Restore?", "Restore from iCloud
    Backup?"), the two import alerts ("Import Failed", "Import Successful") and the ONE file importer (SE4); no other
    view in Settings has a `.fileImporter`. The screen refreshes the newest safety copy's date and iCloud availability
    when it appears, and re-checks availability on `NSUbiquityIdentityDidChange`; while it shows, it watches the Back
    Up to iCloud row's model (`.task { await iCloudBackupRow.watch() }`), which stops when the screen goes away.
  - The five result alerts — "Restore Complete", "Restore Failed", "Finish Your Workout First", "iCloud Backup Failed",
    "No iCloud Backup Found" (`SettingsBackupOutcomeAlerts`, `Views/SettingsBackupAlerts.swift`) — are attached to
    Settings' `NavigationStack`, driven by `SettingsBackupOutcome`: the MAIN screen's state
    (`SettingsView.backupOutcome`), handed to this screen as a binding, beside the iCloud restore's in-flight flag and
    the iCloud restore's in-flight flag (the Back Up to iCloud row's model is the app's, below). So a result that arrives after the user left this screen while an iCloud backup
    or restore ran still shows, over whichever Settings screen is on top. The iCloud backup raises only "iCloud Backup
    Failed" (not signed in, or unavailable); its success and its other failures show in its row.
  - The Back Up to iCloud row's model (`ICloudBackupRowModel`) is the APP's one model (`ICloudBackupRowModel.shared`,
    held by `SettingsView.iCloudBackupRow` and handed to this screen), alive as long as the app: leaving this screen, or
    closing Settings and opening it again, while a backup is built still shows "Preparing…" and keeps its row
    disabled, and a remembered failure still shows. The iCloud restore's in-flight flag is the MAIN screen's state
    (`SettingsView`), handed to this screen as a binding, so it lives as long as the Settings sheet: leaving this
    screen and coming back while a restore runs still shows it and keeps its row disabled. The main
    screen's Backup and Restore row reads the same model (`SettingsBackupRowLabel`). The rest — the
    confirmations' and import alerts' state, the importer's mode, the safety copy's date and iCloud availability — is
    this screen's own state.
  - The four calls that replace or add to the data — Add from a Backup File, Restore from a File, Undo Last Restore,
    Restore from iCloud — go through `SettingsBackupActions` (`Utilities/SettingsBackupActions.swift`, no view), built
    from `BackupService(context:)` and the screen's `onDataReplaced`: `addFromBackupFile(at:)` → `importBackup(at:)`,
    `restoreFromFile(at:)` → `restoreReplace(from:)`, `undoLastRestore()` → `restoreFromLatestPreRestoreSnapshot()`,
    `restoreFromICloud()` → its `iCloudRestore` call (`ICloudBackup.restore(context:)` in the app; a test passes its
    own). After its call returned without throwing, each first runs the bodyweight load repair on the service's context
    (`BodyweightLoadRepair.runAfterRestore`, owner: `docs/features/load-model.md` "The repair of sets stored without a
    load"), then calls `onDataReplaced` exactly once. A failed repair is logged only: the restore or import still counts as
    succeeded and is reported. An error of the call itself is rethrown unchanged, and repairs and reports nothing.
    After a restore the screen refreshes the safety copy's date, then shows "Restore Complete"; after an import,
    "Import Successful". The main screen's answer to the report is the Bar Weight reload (above).
- **The Coach screen** (`Views/SettingsCoachView.swift`), titled "Coach": an inset-grouped list of five groups in order,
  each header carrying an accessibility identifier (`coachHeaderPermissions`, `coachHeaderUsage`, `coachHeaderMemory`,
  `coachHeaderConversation`, `coachHeaderData`) and each with a small grey footnote:
  - **Permissions** (its own view, `Views/SettingsCoachPermissionsGroup.swift`, and model,
    `Views/SettingsCoachPermissionsModel.swift`): two switches, **Workout Data** (`coachWorkoutDataToggle`) and
    **Health Data** (`coachHealthDataToggle`). Each shows whether that scope's consent is granted for the provider
    chosen at the moment it is read — the workout consent and the Health consent (`docs/features/agent-layer.md`
    "Consent and spend", A49), read through the one consent source (`AgentHealthConsentSource.live`; in a UI-test launch
    its in-memory store) — so after the provider is changed on Developer Tools the switches show that provider's
    records; they are read again each time the group comes on screen. Footnote (`coachPermissionsFootnote`), by the
    chosen provider: "What Coach may send to the OpenAI API to answer your questions. Turning Health Data off also
    clears your Coach conversation." / "What Coach may send to Anthropic's Claude API to answer your questions. Turning
    Health Data off also clears your Coach conversation." With nothing chosen — and in every Release build — the
    provider is the default, Anthropic, so the footnote and the alerts name Anthropic's Claude API, and the switches
    read Anthropic's records. Turning a switch on never grants by itself; the switch stays
    as it was until its alert is answered:
    - **Workout Data on** → an alert, "Send workout data to AI?", with the workout consent prompt's sentence for the
      chosen provider (`AgentConsentPrompt.sentence(for:)`) and Cancel / Allow. Allow records a granted workout consent
      for the chosen provider; Cancel records nothing.
    - **Health Data on** → an alert, "Send Health data to AI?", with the Health data card's sentence for the chosen
      provider (`AgentConsentPrompt.healthSentence(for:)`) and Cancel / Allow. Allow records a granted Health consent for
      the chosen provider (nothing for workout); Cancel records nothing.
    - **Workout Data off** → a declined workout consent for the chosen provider at once, with no alert; the Health
      record is not touched.
    - **Health Data off** → an alert, "Turn Off Health Data?", with "Coach stops reading your Health data. Your Coach
      conversation is cleared too, because earlier answers may hold Health figures — nothing is deleted, and this can't
      be undone here." and Cancel / a red Turn Off. Turn Off records a declined Health consent for the chosen provider
      AND sets the conversation cutoff to now — the same cutoff Clear Conversation sets (`UserDefaultsConversationCutoff`;
      agent-layer A49). Cancel changes nothing. Nothing is deleted: the turns, the memory facts, the workout consent,
      the spend limit and the other provider's records stay.
  - **Usage:** one row with a headline ("About $0.26 of $10 used this month", identifier `coachUsageHeadline`), a
    progress bar (red at the limit, the accent colour otherwise) and a detail line ("3 questions · $9.74 left",
    `coachUsageDetail`), every figure computed from `AgentTurn`'s input, output and reasoning tokens, each turn at its
    own model's list price (`AgentConfiguration.listPrices(forModelId:)`, `docs/features/agent-layer.md` "Consent and
    spend"; no cost is stored); at the cap, one more line (`coachUsageAtCap`) — "Coach is paused —
    the monthly limit is set to $0. Raise it in Settings to ask again." when the limit is $0, otherwise "You've reached
    this month's $10 Coach limit. Raise it in Settings, or wait for the reset." (`AgentSpendSummary.capReachedMessage`).
    Then, its own row, a Stepper "Monthly limit · $10" (`coachUsageCapStepper`) from $0 to $200 in $5 steps, writing
    `agentMonthlyCapUSD` through `@AppStorage` — the same key the spend-cap store reads. Footnote: "An estimate from
    this app's own usage, not a bill. The limit stops Coach on this device only — reinstalling resets it. Set $0 to
    pause Coach." It lives in Settings, not Coach: Coach has exactly two controls (`docs/features/coach.md` C7), and an
    allowance is a standing fact checked occasionally.
  - **Memory:** the row "What Coach Remembers" (`coachMemoryRow`), the number of stored facts on the right — "1 fact",
    "{n} facts", or "None" (`SettingsRowValues.memoryFacts`; the facts are read with `@Query`, so the count is current
    when the user comes back from Coach Memory) — pushing **Coach Memory** (`AgentMemoryView`): each fact with "Added
    <date>"; tap to edit ("Edit Memory"), swipe to delete, **+** or "Add Memory" to add. A fact added here is the
    user's own statement (`.userStated`); provenance is not shown. The list is held by `AgentMemoryListModel`, not a
    `@Query`: it changes only after the store write succeeds, so a failed add or edit toasts "Couldn't save the
    memory — please try again" (a delete, "Couldn't delete the memory — please try again") and leaves the list
    unchanged; an edit or a delete of a fact the store no longer has counts as failed. Footnote: "Coach uses these
    facts on every question."
  - **Conversation:** **Clear Conversation** in red (`clearConversationButton`) and its confirmation dialog, "Clear
    conversation?" (it hides, deletes nothing — `docs/features/coach.md` C13). Footnote: "Hides your Coach conversation
    from the screen and from what Coach reads next. Your rated answers are kept, and this can't be undone here."
  - **Data:** **Delete All Coach Data** in red (`deleteAllCoachDataButton`), whose confirmation is a centred alert,
    "Delete all Coach data?", with Cancel and a red Delete; its message says it permanently deletes the conversation
    history and saved diagnostic runs, keeps the memory facts, consent and settings, and resets this month's usage
    figure. Cancel deletes nothing. Delete runs `CoachDataModel.eraseAll()` (a failure toasts "Couldn't delete the
    Coach data — please try again"; no success is shown before it happened). Footnote: "Permanently deletes your Coach conversation history
    and any saved diagnostic runs. Your stored memory facts, consent, and other settings are kept — delete individual
    facts in Coach Memory above. This can't be undone."
  - A limit change and a delete-all call the screen's `onUsageChanged`, so the main screen's Coach row is redrawn
    (above).
- **The Developer Tools screen** (`Views/SettingsDeveloperToolsView.swift`), debug builds only: the whole file, the
  Developer group and its row are `#if DEBUG`, so none of them exists in a Release build (App Store, TestFlight).
  Titled "Developer Tools", six groups in order (header identifiers `developerHeaderAIProvider`,
  `developerHeaderAPIKey`, `developerHeaderCoachSpend`, `developerHeaderCoachFeedback`, `developerHeaderGoldenSet`,
  `developerHeaderFailedSave`), each holding one tool:
  - **AI Provider** — the choice of AI provider and model (`Agent/AIProviderChoiceModel.swift`, `#if DEBUG`), three
    list rows: the **Provider** menu row (`aiProviderPicker`), offering "OpenAI" then "Anthropic"; the **Model** menu
    row (`aiModelPicker`), offering the chosen provider's model ids as they are — `gpt-5.6-terra` for OpenAI;
    `claude-sonnet-5-6`, `claude-opus-5-6`, `claude-haiku-5-5`, in that order, for Anthropic; and the footnote
    (`aiProviderFootnote`), exactly "Debug builds only. Coach uses this provider and model from your next question."
    One model is remembered per provider: picking a provider stores only the provider and shows that provider's
    remembered model — its default (`gpt-5.6-terra`, `claude-sonnet-5-6`) on the first pick — so choosing the other
    provider and back again finds the model chosen before. Before any pick the Provider row reads "Anthropic" and the
    Model row `claude-sonnet-5-6` — the app's default (`docs/features/agent-layer.md` "Provider"). The choice is kept
    in UserDefaults in a debug build, and in memory, starting at Anthropic with `claude-sonnet-5-6`, for a UI-test
    launch. Coach's next question goes to the chosen
    provider with the chosen model; with no key stored for that provider, Coach sends nothing and shows "Coach isn't
    set up — the AI key is missing or not working." The store and its rules:
    `docs/features/agent-layer.md` "Provider".
  - **API Key** — two key blocks, always (whichever provider is chosen), "OpenAI" then "Anthropic", in ONE list row
    with the footnote once under both. Each block, top to bottom: the small label (the provider's name), the
    presence line with its icon ("API key stored on this device" / "No API key stored"), a `SecureField` with its
    placeholder ("Paste OpenAI API key" / "Paste Anthropic API key"), then Save (enabled once something is typed; it
    empties the field after saving) and Clear (enabled while a key is stored). Identifiers: OpenAI's `agentKeyLabel`,
    `agentKeyStatus`, `agentKeyField`, `agentKeySave`, `agentKeyClear`; Anthropic's `anthropicKeyLabel`,
    `anthropicKeyStatus`, `anthropicKeyField`, `anthropicKeySave`, `anthropicKeyClear`. Each block saves to and
    clears only its own provider's Keychain item, so one never changes the other (`docs/features/agent-layer.md`
    "Provider"). The key is never shown.
  - **Coach Spend** — "Last turn · $X" (priced at that turn's own model's list price) with "in N · out N ·
    reasoning N" (or "No turns yet this install."), and "Month total · N tokens across N turns"; reasoning tokens are
    billed and included. Its last line: "Reasoning tokens are billed and are included above. Each turn is priced at
    its own model's list price — an estimate, not a bill."
  - **Coach Feedback** — a summary line ("N turns logged · N unrated · N made no tool call"), a Rating filter
    (All turns · Rated only · Thumbs up · Thumbs down · Unrated only; default All turns), a Dates filter (All time ·
    Last 30 days · Last 7 days; default All time), a Prompt version filter (All versions, or one; shown only when the
    log has versions), and **Export feedback…**, which writes a temporary markdown file and shares it with a plain
    `UIActivityViewController` (no share-completion clean-up — see "Temporary files").
  - **Golden Set** — "Run the golden set" with "N known-good questions · measures a prompt/model change", opening the
    golden-set screen. The screen runs on the provider and model chosen in the AI Provider group and shows its "~$…"
    estimate at that model's list price (its words stay the same; only the figure follows the choice).
  - **Test a Failed Save** (`Views/SettingsDeveloperFailedSaveSection.swift`) — the switch "Fail the next save"
    (`failNextSaveSwitch`), off by default, and under it the footnote (`failNextSaveFootnote`), exactly "Debug builds
    only. The next save of a set, an RIR change, a workout start or finish, or a voice recording fails once, on purpose,
    and this switch turns itself off. Nothing is written by the failed save." Turned on, it makes the next save of one of
    these kinds fail, by a tap or by a Coach card: a set's log, update or delete (Coach's sets card included); an RIR
    change on a logged set; a workout's start; a workout's finish, from Today or the finish screen; the save that
    attaches a recording to its note in the logger. The fault (`DebugSaveFault`, `Utilities/DebugSaveFault.swift`) stands
    in for the store's save, so the write's own undo runs and the failure message shows, as after a real failed save
    (a recording's file is already in place by then and stays there — `docs/features/voice-notes.md`, "Putting the file
    in place"). No other save is failed, and the switch stays on through one. It turns itself off at the moment it fires, before the
    save throws, so the same action made again is saved; it is held in memory only, so it is off after a relaunch. It is
    DEBUG only, and it works on a real phone too: the one exception named in `docs/security.md` ("UI-test launch
    arguments are simulator-only").

Files: `Views/SettingsView.swift`, `Views/SettingsBodyWeightView.swift`, `Views/SettingsCoachView.swift`,
`Views/SettingsBackupView.swift`, `Views/SettingsBackupAlerts.swift`, `Views/SettingsICloudBackUpRow.swift`,
`Views/SettingsBackupRowLabel.swift`,
`Views/SettingsDeveloperToolsView.swift`, `Views/SettingsDeveloperFailedSaveSection.swift`,
`Utilities/DebugSaveFault.swift`, `Utilities/SettingsRowValues.swift`, `Utilities/ICloudBackupRow.swift`,
`Utilities/ICloudBackupRowModel.swift`,
`Utilities/SettingsBackupActions.swift`, `Utilities/BodyweightLoadRepair.swift`, `Utilities/BarWeightField.swift`,
`Utilities/BodyWeightField.swift`, `Utilities/UserDefaultsKeys.swift`, `Utilities/AutoBackupSettings.swift`,
`Views/AgentMemoryView.swift`, `Agent/AgentMemoryListModel.swift`, `Agent/AgentSpend.swift`, `Agent/FeedbackExport.swift`,
`Agent/AIProviderChoiceModel.swift`.

### Error surfacing
FitLog shows a failure one of two ways — and the iCloud backup a third, in its row.
- **A blocking `.alert`, for a failure the user can act on** — in Settings: "Import Failed", "Restore Failed" (with the
  error's message — for a rolled-back import, "The backup couldn't be imported. Nothing was changed."), "Finish Your
  Workout First", "iCloud Backup Failed", "Passcode Required"; successes have their own alerts ("Import Successful",
  "Restore Complete"). At launch, "Database Recovery", after the store could not be opened and was set aside
  (`ContentView.swift`): "Priority One Workout couldn't open its data and started with an empty history. Your original
  data files are kept on this device and were not deleted. If you have a backup, you can restore it in Settings, under
  Backup and Restore. Contact support if you need help recovering the original files.", with the one button "OK".
- **The iCloud backup's row** — its success ("Backed up", then "Last backed up: …") and its failures (iCloud full, an
  upload error, a backup that couldn't be built or written) show in the Back Up to iCloud row, in orange for a failure,
  never as an alert or a toast; only not signed in and unavailable raise "iCloud Backup Failed" ("iCloud backup and
  restore" → "Back up").
- **The failure message (the toast), for a save the user can't fix** — a call site does `do { try … } catch { print("[FitLog] ⚠️ …");
  ErrorReporter.shared.report(FailureText.…) }` (SE2); background state that recomputes itself (the rest timer's
  `restEndsAt`) logs only (SE3). The one home of the texts is `FailureText` (`Utilities/FailureText.swift`): twenty
  constants, each naming the action that failed ("Couldn't save the set — please try again", "Couldn't discard the
  workout — please try again"), passed alike by the screens and by Coach's cards (`CoachModel.failureText(for:)`,
  `docs/features/agent-layer.md`). Only the debug-only API-key tool (`AgentKeyDebugStore`) reports two texts of its own.
  - **What is held** (SE1): `ErrorReporter` (`@Observable`, in memory only) keeps the reported texts in `messages`, oldest
    first, none twice — a text reported again while held keeps its place. `message` is the one reported most recently
    among those still held; `token` goes up by one on every report and never otherwise. Nothing is timed: a text leaves
    by `close(_:)` (the user's tap), by `succeeded(_:)`, or by `clear()`.
  - **A success removes its message.** Every place that reports a `FailureText` calls
    `ErrorReporter.shared.succeeded(FailureText.…)` with the same constant right after the save succeeded — Coach's cards
    with their own text, on the confirmed path only — and never when nothing was saved (a refused or gone card). One
    action that saves several things does not hide its own failure: removing routine entries counts as a success only when
    none failed, and the logger's `flushAllNotes` and the Coach Memory list's delete report again at the end when one of
    several failed.
  - **What shows**: `FailureMessageBoard.visible` — nothing while the app is locked or behind the privacy cover (the texts
    stay held and show on return), else the first three held; a fourth takes the lowest place when one of them goes.
    `ErrorToastHost` draws them at the top of the screen, directly under the status bar, 16 points from each side and 8
    between two, the newest lowest. Each (`FailureMessageRow`) is a red rounded rectangle with the whole text and a ✕: one
    button, whose tap anywhere closes that message only.
  - **VoiceOver** hears each message's exact text once each time it becomes visible. Each message is one element
    (identifier `failureMessage`) with the hint "Double-tap to dismiss."
  - **The window**: `ToastWindowManager` hosts them in their own `PassthroughWindow` at `.alert` level — above sheets,
    full-screen covers and the keyboard. Its `hitTest` returns a view only for a point inside a visible message's frame
    (`FailureMessageBoard.holdsMessage(at:)`); every other touch reaches the app beneath. It can't become the key window,
    so a tap on a message never closes the keyboard. Installed from `ContentView.onAppear`, hidden when the scene
    disconnects.

Files: `Utilities/FailureText.swift`, `Agent/CoachModelFailureText.swift`, `Utilities/ErrorReporter.swift`,
`Views/FailureMessageBoard.swift`, `Views/FailureMessageRow.swift`, `Views/ErrorToastHost.swift`,
`Utilities/ToastWindow.swift`, `ContentView.swift`.

### Export / import
**The 4.0 container** is a folder: `payload.json` and, with audio, a `VoiceNotes/` folder of `.m4a` files — a folder
rather than a zip, because Foundation has no dependency-free unzip. The payload format version (`"4.0"`,
`BackupService.currentFormatVersion`) is distinct from the store schema version.
**What `payload.json` carries** (`BackupPayload`):
- `sessions`, `sets` and `notes` — FINISHED workouts only, with their sets and notes (`status == "finished"`; HI6);
- `bodyweightEntries` — every weigh-in;
- `routines` and `routineExercises` — every routine and entry (RT7); each routine `id`, `name`, `createdAt`,
  `sortOrder` and, since v14, `weekdayMask` — its weekdays (optional and nil by default: an older backup restores its
  routines with no weekdays; an import that skips a routine already on the device keeps the device's weekdays; a 0 or
  stray bit in a file goes through `RoutineWeekdays.storedMask`, so none is stored as nil);
- `customExercises` — every custom exercise, archived ones included (dimensions JSON verbatim, load type and kind,
  defaults, `archivedAt`);
- `memories` — every Coach memory fact (`AgentMemory`);
- `settings` — `displayUnit`, `appearance` and `barWeightKg` only;
- the audio references on sessions and notes (`audioFilename` `"<owner id>.m4a"`, `audioDurationSec`) — only with the
  audio toggle on (VN14); off, they are nil and no `.m4a` is copied;
- `storeSchemaVersion` — the store schema at export (`fitLogStoreSchemaVersion`, 14 today), informational only;
- `schemaVersion` and `exportedAt`.

Never in it: the Coach turn log (`AgentTurn`, a diagnostic log), the daily readiness history (`ReadinessDay` — it stays
in the iPhone's own device backup, `docs/features/healthkit.md` HK3), the App Lock flag, `hasRequestedHealthAuth`, the last
selected exercise, one-time flags, the API key, and the three automatic-backup preferences (the Automatic Backup switch,
its frequency and the day of the last automatic attempt — device preferences, `autoBackupEnabled`,
`autoBackupFrequencyDays`, `autoBackupLastAttemptDay`). A restore or an import does not change them: the settings
whitelist applies only the three settings above. So neither the iCloud backup (the same container) nor the
pre-restore safety copy (the same payload) holds the history either.

**Export.** Export a Backup File (Settings → Backup and Restore, the Back Up group) builds
`tmp/fitlog-backup-<yyyy-MM-dd>/` with `BackupService.exportContainer()` — which
first sweeps earlier export copies from `tmp/` — and presents it with `ExportShareSheet`. A failed export shows nothing
((bv)).
**Import** (add/merge). Add from a Backup File (the Add Workouts group) opens the one file importer directly, with no
alert (a `.json` or a folder; SE4); on success it goes through `SettingsBackupActions.addFromBackupFile(at:)`. `importBackup(at:)`
takes a folder as a container (payload and audio) and a `.json` as a payload only (no audio) — so a 3.0 single-file
backup still imports its history. Rows are inserted only for ids not already present; custom exercises go first, for
clarity only (sets name them by string id). Audio is copied only for files named exactly `<UUID>.m4a`
(`VoiceNoteStore.isValidAudioFilename`), that are REGULAR files — a symbolic link (or anything else) in the backup is
skipped and logged, its target never read — and that a newly inserted owner references; never over an existing file,
with `.complete` protection; a rejected entry leaves the note's text. Each copy is written under a hidden temporary
name in `VoiceNotes/` (`.<UUID>.restoring`; one an app death leaves behind is removed at the next launch by the
staged-copy clean-up, `VoiceNoteStore.sweepStagedCopies` — docs/features/voice-notes.md, "Storage, the funnel and the
sweep"), then moved into place in one step by `FileManager.moveItem`, which REFUSES an existing
destination — so an import never overwrites a recording, even one that appeared after its rows were saved; "already
exists" is the skip, not a failure (restore, which replaces, uses `VoiceNoteStore.placeRecording` instead). Each
whitelisted setting present in the backup overwrites the
current one; absent ones are left. Then "Import Successful", or "Import Failed" with the error's message: a
rolled-back failure (a fetch or the save) is `BackupService.ImportError.applyFailed`, "The backup couldn't be imported.
Nothing was changed."; a payload that can't be read or decoded fails before anything is touched and keeps its own
system message; a failure of the file picker itself shows the picker's message.
**An import is all or nothing (DATA SAFETY, operator decisions 2026-10-17 — the restore's pattern).** Every
"existing" fetch is strict: a failed one stops the import, never reads as "none exists" (which would insert same-id
duplicates, and overwrite a custom exercise, whose id is unique). The rows are committed by ONE save; on any throw —
a fetch or the save — `context.rollback()` drops the pending inserts, so the main context's autosave can't commit
them later; the raw error is logged (`[FitLog] ⚠️ Import failed and was rolled back: …`) and the user sees
`ImportError.applyFailed`. **The trade-off (operator decision 2026-10-18):** the rollback covers the WHOLE main
context — the same choice as the restore (2026-10-16) and the deletes (2026-10-17) — so it can also discard an
unrelated unsaved edit; that is rare, since FitLog saves almost everything immediately. "Nothing was changed." refers
to the backup's data. In order: the rows and their one save; then, only after it, the audio (a container only); then
the settings. A failed import leaves the store, the audio and the settings exactly as they were. A recording that
fails to copy after the save is logged and skipped — its note keeps its text — and the import still succeeds.
An import never touches the daily readiness history: the payload has none, and nothing in the import reads or writes
`ReadinessDay`.
After an import that succeeded, `SettingsBackupActions` runs the bodyweight load repair (`docs/features/load-model.md`
"The repair of sets stored without a load").
Code: `BackupService.importContainer`, `importData`, `applyPayload`.

Files: `Repository/BackupService.swift`, `Views/SettingsBackupView.swift`, `Utilities/SettingsBackupActions.swift`,
`Utilities/BodyweightLoadRepair.swift`, `Utilities/ExportShareSheet.swift`.

### Restore-replace
**Never while a workout is in progress** (operator decision, 2026-10-16). The safety copy holds FINISHED workouts only,
but a restore deletes EVERY workout — so a restore during a workout would lose the in-progress one for good, beyond
even Undo. So each of the three restore entry points on the Backup and Restore screen — Restore from a File, Restore
from iCloud, and the "Undo Last Restore" row — first calls `SettingsBackupView.restoreAllowed()`, BEFORE its
confirmation, file picker or iCloud download. With a workout in progress (any session with `status == "active"`) it shows "Finish Your Workout First" —
"Finish or discard your current workout before restoring a backup.", one OK — and nothing starts. The check is
`BackupService.refuseIfWorkoutInProgress()`, and `restoreReplace` makes the SAME check as its very first step, before
the safety copy and before reading the source, so no path — the undo, the iCloud restore after its download, or any
future caller — can bypass the rule: it throws `RestoreError.workoutInProgress` with the same message, which every
restore call site in Settings shows in the same alert. If the check can't tell (its fetch fails), it refuses too, with
"Restore Failed" — "The backup couldn't be applied. Nothing was changed." A refused restore changes nothing: no safety
copy, nothing cleared, no file picker or download.

"Restore from a File" (the Restore group) REPLACES all data, distinct from Add from a Backup File's merge. Its
confirmation is a centred alert — "Restore from a File?", "This replaces ALL current data with the backup you choose
next. Your current data is backed up first. This can't be undone from within the app.", with Cancel and a red Restore.
Restore sets the importer to restore mode and opens it; Cancel does nothing. The chosen file goes through
`SettingsBackupActions.restoreFromFile(at:)`.
`BackupService.restoreReplace(from:)`, in order:
0. No workout may be in progress (above) — `RestoreError.workoutInProgress`, before anything else.
1. The source must be a folder — a single `.json` is refused: "This looks like an older single-file backup. Full
   restore needs a 4.0 backup folder — use Import to merge its history instead. Your current data was not changed."
2. `payload.json` must decode — else "This backup couldn't be read — it may be incomplete or corrupted. Your current
   data was not changed." — and its `schemaVersion` must be `"4.0"`: a 1.x–3.x container gets "This backup (format
   <v>) predates full restore. Use Import to merge its history instead. Your current data was not changed.", any other
   "This backup format (<v>) isn't supported for restore. Your current data was not changed."
   The store-schema stamp is logged (`[FitLog] ℹ️ Restore: …`), never a gate.
3. The pre-restore snapshot: the current store is exported, WITH audio whatever the toggle says, to
   `Application Support/PreRestoreSnapshots/`. **Trust is by NAME** ((du)): the "Undo Last Restore" row, the
   undo's source and the pruning read ONLY `pre-restore-<unix seconds>/` folders, and a copy gets that name only once
   its restore's save has succeeded (step 4b). It is written ATOMICALLY: first under `incomplete-pre-restore-<UUID>/`,
   and renamed, once complete, to `pending-pre-restore-<UUID>/` — a PENDING name nothing trusts; on any failure the
   incomplete folder is deleted. So a crash at any point before the save leaves no trusted copy of today's data.
   **The clean-up** (`BackupService.removeIncompleteSnapshots`), at the start of every snapshot write and at every
   launch (`AppDelegate.runIncompleteSafetyCopyCleanup()`, on the main thread, so it can't race a write), removes any
   `incomplete-pre-restore-<UUID>` folder (a crash mid-write leaves a full copy of the data there) and any
   `pending-pre-restore-<UUID>` copy NAMED IN THE DISCARD MARKER (step 4) — exactly those prefixes and a UUID. It NEVER
   removes an UNMARKED pending copy: that means a crash between the copy and the save, and it may be the only copy of
   the user's pre-restore data, so it stays, untrusted (Known issues). It never removes a `pre-restore-<timestamp>`
   snapshot. A failed removal is logged. The snapshot is STRICT
   (`writeContainer(strict: true)`): a fetch that fails, for any model, or an audio copy that fails, fails it — unlike
   export and iCloud, where a newer model that can't be fetched exports as empty and a failed audio copy is skipped. A
   recording whose file is missing is skipped, as in an export (nothing on disk to lose). If the snapshot fails the
   restore stops, nothing changed: "Couldn't create a safety backup of your current data, so the restore was
   cancelled. Nothing was changed." A SUCCESSFUL restore never deletes a snapshot — only the undo prunes (below)
   (SE7); a FAILED one removes its own (step 4).
4. **All or nothing.** Every row of the eight backed-up models is marked deleted — sets, notes, sessions, routine
   entries, routines, weigh-ins, custom exercises, memories (`clearAllData`); the payload's rows are inserted
   (`insertPayload`); and ONE `save()` commits both. Every fetch in this step is strict: a failure stops the restore,
   it never reads as "nothing to delete". Rows the clear has marked deleted are not seen by the insert's
   skip-existing check, so a backup row with the same id as a device row — the unique `CustomExercise.id` included —
   is inserted fresh. On ANY throw here — a fetch, or the save itself — the context is rolled back
   (`context.rollback()`) before the error is rethrown, so the main context's autosave has nothing left to commit. The
   rollback discards EVERY unsaved change in that context, so an edit made elsewhere in the app and not yet saved when
   the restore began is discarded too. Then this attempt's own snapshot is removed (`discardFailedAttemptSafetyCopy`):
   it holds today's data, and trusted it would become the undo's source — and an undo prunes everything older. It is
   still under its pending name, so nothing trusts it. It is renamed to `incomplete-pre-restore-<UUID>/`, then
   deleted; if the rename fails it is deleted in place; if that fails too, it stays under its pending name —
   untrusted by that name — and its name is added to the DISCARD MARKER, `failed-restore-copies-to-discard.json` in
   the snapshots folder: a JSON array of `pending-pre-restore-<UUID>` names, written atomically. The marker only
   ALLOWS the next clean-up to delete a named copy (step 3); it never decides trust. If it can't be written, the copy
   simply stays, untrusted. A marker that can't be read, isn't a JSON array of strings, or holds any name that isn't
   exactly `pending-pre-restore-<UUID>` deletes nothing; after a clean-up it keeps only the names still there, and is
   removed when none is. The snapshot folder (but for a copy that couldn't be deleted), the store, the audio and the
   settings are exactly as before, and the alert reads "Restore Failed" — "The backup couldn't be applied. Nothing was
   changed." (`RestoreError.applyFailed`). Nothing after this step throws. The turn log and the daily readiness
   history (`ReadinessDay`) are not touched — `clearAllData` never fetches them, and the payload carries neither.

   **The old untrusted list.** Before (du), a failed restore's copy that couldn't be deleted had its `pre-restore-<ts>`
   name recorded in UserDefaults `untrustedPreRestoreSnapshots`. That list is still READ — every name on it stays
   untrusted, skipped by the Undo Last Restore row, the undo and the pruning — and the clean-up drops only a name whose folder is gone,
   from the list belonging to that folder (`SnapshotLocation`, (ga)). No code writes a new name to it. The key is
   never just dropped: a listed copy would be trusted again.
4b. Only once that save has succeeded is the copy renamed from its pending name to `pre-restore-<unix seconds>/` —
   trusted (`trustSafetyCopy`). Its seconds are MONOTONIC: the larger of now and the newest trusted copy's seconds + 1,
   then the next free second past any name that exists or is on the old untrusted list. So a snapshot is never
   overwritten, never takes a listed name, and the new one sorts as the newest whatever the device clock says — set
   back, or set ahead for one restore and then back. If that rename fails, the restore still succeeds (the store is already committed)
   and the copy is KEPT under its pending name, untrusted; an undo then prunes nothing, since no newer trusted copy
   exists.
5. Only after that save, in this order: the backup's recordings are put in place FIRST — regular files only (a
   symbolic link is skipped and logged), each copied under a hidden temporary name in `VoiceNotes/`
   (`.<UUID>.restoring`, removed at the next launch by the staged-copy clean-up, `VoiceNoteStore.sweepStagedCopies`,
   if an app death leaves it) and then moved into
   place in ONE step (`replaceItemAt` over a same-name file), so a copy that fails leaves the old recording where it
   was; THEN every old `.m4a` no restored owner names is removed — except any name on a store recovery's recordings
   list ((dm), `docs/features/voice-notes.md` VN4 and "The recovery's recordings list"): that recording's owner is in a
   store set aside, which the restore never saw. Nor is a listed recording REPLACED: a backup recording whose name is
   on any list, or ANY backup recording while the recovery check is unsure, goes in only if no file of that name
   exists (`moveItem`); otherwise the device's recording stays, byte for byte, and the skip is logged only — the
   "Restore Complete" message doesn't mention it (a known issue, `docs/features/voice-notes.md`). The set-aside store's
   own take is also kept in the recovery's copies folder. A restore never reads or writes that folder: only the
   recovery itself writes copies there, and clones are added only before a recording is deleted or replaced — by the
   delete funnel, the workout and exercise deletes, and a re-record (`docs/features/voice-notes.md` VN6). A restore's
   own replacement of an unlisted recording, and its removal of old ones, happen only while every set-aside store has a
   usable list, when VN6 asks for no clone. If any
   set-aside store beside the store has no readable, well-formed list, NO old recording is removed at all. The check
   is read once for both (`BackupService.recoveryCheck`), finding the store as the launch sweep does — an in-memory
   store, or no store file at that location, reads as unsure. Then the settings whitelist is applied. A file that
   can't be copied or removed is logged, not fatal: the store is already restored, so a recording whose copy failed
   keeps its old same-name file if there was one, or leaves its note text-only (the source and the snapshot still
   hold it), and an old file that can't be removed is left for the launch orphan sweep.

After a restore that succeeded — from a file, from iCloud, or the undo — `SettingsBackupActions` runs the bodyweight load
repair (`docs/features/load-model.md` "The repair of sets stored without a load"). It is no part of `restoreReplace`,
which keeps every set as the backup holds it.

The App Lock flag is not in the payload, so the device's lock setting is unchanged. A failure shows "Restore Failed"
with its message — every restore failure message says nothing was changed; success, "Restore Complete".

### Last pre-restore backup line
The Restore group of Settings → Backup and Restore ends with the row "Undo Last Restore" (`backupUndoRow`), whose value
on the right, in the secondary colour, is the newest snapshot's date and time in the medium-date, short-time style
(`latestPreRestoreSnapshotDate()`, read from the trusted `pre-restore-<timestamp>` folder names only), or "None yet"
(`SettingsRowValues.undoLastRestore`). The snapshot lives in the app's private container, so this row is the on-device
sign that the safety copy ran. With a snapshot the row is a button, and — after the workout-in-progress check (SE9) — it
opens the alert "Undo Last Restore?" — "Restore your data from before the last restore? Your current data is backed up
first.", with Cancel and a red Undo; Cancel does nothing. Undo → `SettingsBackupActions.undoLastRestore()` →
`restoreFromLatestPreRestoreSnapshot()`: it restores
the MOST RECENT snapshot only (no list) through `restoreReplace` — which writes its own fresh snapshot first, so the
undo can itself be undone — and only after that succeeds AND its new copy got its trusted name (step 4b),
`pruneOldPreRestoreSnapshots(keepLatest: 1, protecting:)` deletes the STRICTLY OLDER trusted snapshots; a pending or
incomplete copy is never pruned, and neither is the copy the Undo just wrote, whatever the sort order (its name sorts
as the newest — step 4b — and the protection holds even if it didn't). `keepLatest` is floored to 1, so the current recovery path is never deleted and there is
never a moment with no snapshot. No snapshot → the row reads "None yet" and is not a button, so it is not tappable; a
snapshot gone between read and tap → "There's no pre-restore backup to restore from. Your current data was not changed."

Files: `Repository/BackupService.swift`, `Views/SettingsBackupView.swift`, `Utilities/SettingsBackupActions.swift`,
`Utilities/SettingsRowValues.swift`.

### The coupling guard and the store-schema stamp
A `@Model` can gain a field while its backup DTO does not, and nothing else would notice — backup decoding is lenient
on unknown keys — so the field would silently drop out of every export and restore. `BackupCouplingGuardTests` reads each backed-up model's persisted fields from the SwiftData schema entity
(not `Mirror`, which sees only the macro's hidden storage) and compares them with a literal list: `WorkoutSession`,
`WorkoutSet`, `ExerciseNote`, `BodyweightEntry`, `Routine`, `RoutineExercise`, `CustomExercise`, `AgentMemory` — and
`AgentTurn` and `ReadinessDay`, pinned as excluded (no DTO). Each exclusion is also proven end to end: no turn survives
an export and restore; and for the daily readiness history, `payload.json` holds none, a restore leaves the device's
history rows exactly as they were and adds none, the restore's safety copy holds none, and an import leaves them
untouched (SE5). The one field deliberately left out of a DTO is `WorkoutSession.restEndsAt`
(rest-timer state). Per-model round-trips back the shape check, including the signed loads 0, +N, −N and nil (SE5).
The payload's `storeSchemaVersion` comes from the single constant `fitLogStoreSchemaVersion`; it is optional, so older
payloads decode it as nil, and restore only logs it.

Files: `FitLogTests/BackupCouplingGuardTests.swift`, `Data/StoreSchemaVersion.swift`, `Repository/BackupService.swift`.

### iCloud backup and restore
iCloud is a transport for the same 4.0 container, beside the local flows. The store itself is never mirrored: the
model container is opened with `cloudKitDatabase: .none` (SE6).
- **The package (IC1):** a `.fitlogbackup` folder, a registered package type (`com.satish.fitlog.backup`, conforming to
  `com.apple.package`), so iCloud treats it as one item; no zip.
- **Single latest (IC4):** one fixed name, `FitLogBackup.fitlogbackup`, in the app's iCloud Documents container
  (`iCloud.com.satish.FitLog`), replaced each time through `NSFileCoordinator` `.forReplacing`; no history.
- **App-private (IC10):** not visible in the Files app.
- **Not `.complete` (IC2):** the copy keeps the container's default protection, so iCloud can upload it while the
  device is locked; the local `VoiceNotes/` files stay `.complete`.
- **Availability (IC5):** `ubiquityIdentityToken` gates both rows — Back Up to iCloud and Restore from iCloud on the
  Backup and Restore screen — re-checked when the screen appears and on `NSUbiquityIdentityDidChange`; unavailable,
  both rows are dimmed and not tappable, and the Back Up footnote starts with "Sign into iCloud to back up or
  restore."
- **Back up:** only from the user's tap on Back Up to iCloud, or from the automatic schedule the user turned on (below),
  both through the app's one model (its live `write` seam is the only call of `ICloudBackup.backUp`) →
  `ICloudBackup.backUp` removes any earlier temp copy, builds the container with `exportContainer(to:)` as
  `tmp/FitLogBackup.fitlogbackup`, replaces the iCloud copy, and deletes the temp on SUCCESS only — a failure after
  the build leaves it ((cg)). The iCloud container URL is resolved OFF the main thread (`ubiquityContainerURL()`),
  because the first access can block. The tap starts an unstructured Task (so it survives leaving the screen) that
  runs `ICloudBackupRowModel.backUp(context:)`, which handles the whole result; the view only shows the alert it asks
  for.
  Surfacing (IC6): the progress, the tick, the date and the failures in the row; an alert only for not signed in and
  unavailable; no success alert and no toast.
  - **The upload-status seam** (`ICloudBackup.copyState(available:present:read:)`, injectable like `awaitDownload`)
    turns a raw reading (`ICloudBackup.UploadReading`) into an `ICloudCopy`: not available → `.unavailable`; no copy
    (not even a placeholder) → `.absent`; a reading that throws or has no date → `.unavailable` (a date is never
    invented); otherwise `.present(ICloudUploadStatus)` — uploaded, uploading (a missing flag reads as false), the
    percentage when finite (limited to 0…100), the failure, and `madeAt`, the copy's own date.
    `ICloudBackup.uploadFailure(from:)` maps iOS's upload error, in this order: none → none; the error ITSELF the
    quota error (`NSCocoaErrorDomain`, `NSUbiquitousFileNotUploadedDueToQuotaError`) → iCloud full — checked first, so
    a quota error wrapping a network error is still iCloud full; an offline or network error, or an error that wraps
    one at any depth → none, because no internet is not an error (the row then shows "Waiting to upload" or
    "Uploading…" from the copy's flags); any other → an upload failure. The offline or network errors are exactly seven
    domain and code pairs: `NSURLErrorDomain` `NSURLErrorNotConnectedToInternet`, `NSURLErrorNetworkConnectionLost`
    and `NSURLErrorTimedOut`; `NSCocoaErrorDomain` `NSUbiquitousFileUbiquityServerNotAvailable`;
    "NSFileProviderErrorDomain" -1004 (`NSFileProviderErrorServerUnreachable`); "CKErrorDomain" 3
    (`CKErrorNetworkUnavailable`) and 4 (`CKErrorNetworkFailure`) — the last two domains written as strings, so neither
    CloudKit nor FileProvider is imported. "Wraps" follows `NSError.underlyingErrors` (`NSUnderlyingErrorKey` and
    `NSMultipleUnderlyingErrorsKey`) recursively: one offline or network error anywhere inside is enough.
  - **The live reading** (`ICloudBackup.liveCopyState(percentUploaded:)`): signed out → `.unavailable` at once; the
    container through `ubiquityContainerURL()`; the package URL built fresh on every call (a URL caches its resource
    values); the presence check and the resource values (`ubiquitousItemIsUploaded`, `ubiquitousItemIsUploading`,
    `ubiquitousItemUploadingError`, `contentModificationDate` — the date the copy was made) read OFF the main thread,
    never inside an `NSFileCoordinator` block. Reading never starts an upload or a download and never writes, moves or
    deletes anything.
  - **The percent query** (`ICloudBackupPercentQuery`, `Repository/ICloudBackupPercentQuery.swift`): ONE
    `NSMetadataQuery` over the ubiquitous Documents scope for the package's name, giving
    `NSMetadataUbiquitousItemPercentUploadedKey` of its first result and nothing else. It runs only while the Backup and
    Restore screen watches the row (`watch()` starts and stops it), so it is never left running after Settings closes.
  - **The row's model** (`ICloudBackupRowModel`, `Utilities/ICloudBackupRowModel.swift`) is the APP's one model:
    `ICloudBackupRowModel.shared`, built once (by a private builder; nothing else builds it, and tests build their own
    with `init(seams:)`) and alive as long as the app. `SettingsView` holds it in a `@State` and hands it down, so every
    Settings sheet reads the same one: a sheet opened during a backup shows "Preparing…" in the row and the main
    screen's row, and a tap meanwhile does nothing. It has two starts, both the same backup: `backUp(context:)`, the
    tap's, which reads the "Include voice recordings" setting (`UserDefaultsKeys.backupIncludeAudio`, from
    `seams.settings`) at the moment it is called and runs the core `backUp(_:)` with `seams.write(context, thatValue)`;
    and `backUpAutomatically(context:)`, the same through `backUp(context:)` with the returned alert request dropped —
    no alert, no toast, no text of its own; its one caller is the automatic schedule's trigger (`AutoBackupTrigger`,
    below), and it guards nothing beyond the tap's own rule. For the trigger the model also offers, read-only:
    `isBackingUp` (a backup is being built or written), `readCopy()` (one reading of the `status` seam and nothing
    else — `state` unchanged, no failure remembered or cleared), `rememberedFailure`, and the static
    `iCloudIsAvailable` (an identity token exists, or, in a DEBUG simulator build, a fake status is active — the rule
    the Backup and Restore screen's rows use too). Two seams beside the others, each
    without a default: `settings` (where the setting lives; `.standard` in the app; only read) and `write` (the
    backup's write, given the store and whether recordings are included; live: `ICloudBackup.backUp(context:includeAudio:)`).
    And `isSignedIn`, declared last with the default `{ true }` (signed in): whether iCloud is available to FitLog,
    read when the model is built and at every reading, so signed out is known without a reading; live:
    `ICloudBackup.isAvailable` (an identity token exists); the fake status keeps the default.
    **Three states with no status line**, each with its own grey value on the main screen's row ("iCloud Off",
    "Checking…", "Unavailable"), and none showing or clearing a remembered failure: `.iCloudOff` — iCloud not available to FitLog (signed out, or iCloud Drive not
    usable by FitLog), from `isSignedIn` alone; `.checking` — signed in, before the first reading returns;
    `.unavailable` — signed in, but the reading gave no usable answer (`ICloudCopy.unavailable`). The model's state
    when it is built is `.iCloudOff` when `isSignedIn` is false at that moment, otherwise `.checking`; the first
    reading's result replaces `.checking`, and nothing sets it again (while a later reading is on its way the state
    stays the previous reading's).
    The tap: a tap while a backup is built or written does nothing; otherwise it clears
    a remembered failure, shows "Preparing…" and writes. A write that returns → the model awaits that backup's upload
    and reads the copy once; no alert. Not signed in or unavailable → nothing remembered, one refresh (which makes no
    reading when `isSignedIn` is false), and the
    "iCloud Backup Failed" alert with its unchanged message ("You're not signed into iCloud. Sign in from the iOS
    Settings app, then try again." / "iCloud isn't available right now. Check that iCloud Drive is on for P1 Workout in the
    iOS Settings app."). Any other failure → the raw error logged (`[FitLog] ⚠️ iCloud backup failed: …`), "Couldn't
    back up — please try again." in the row, remembered; never a toast. A reading (`refresh()`): nothing while a backup
    is built or written (R1); a reading in flight when a backup started is dropped (R2); while the tick shows the row
    is left alone (R3); then `isSignedIn` false → `.iCloudOff` at once, with NO reading; otherwise one reading of the
    seam, and a reading with no usable answer → `.unavailable`, or `.iCloudOff` if `isSignedIn` has turned false
    meanwhile — in both cases no status line, a remembered failure neither shown nor cleared; a present copy iOS
    reports fully uploaded removes a remembered iCloud full or upload failure (never a remembered "Couldn't back up", which stays
    until the next backup starts) and has its own failure, if it carries one, NOT remembered; a present copy not fully
    uploaded that carries a failure has it remembered; a remembered failure then shows, whatever the seam says;
    otherwise the copy's state
    (`ICloudBackupRow.state(for:)` — uploaded → its date, a failure, uploading with the rounded percentage, else
    waiting; no copy → "Not backed up yet"; no usable answer → `.unavailable`). The first fully uploaded reading of
    the model's own backup shows the tick for `tickDuration` (3 s), then the date — unless a new backup started meanwhile; the tick's state,
    `.backedUp(date)`, carries that reading's copy date, so the main screen's Backup and Restore row shows the date
    during the tick while the Back Up to iCloud row reads "Backed up"; a copy already uploaded with no
    backup awaited shows its date at once, with no tick. `follow()` reads the copy every `pollInterval` (1 s) until its
    task is cancelled; `SettingsView` runs it on its NavigationStack for as long as the Settings sheet is open (so the
    main screen's Backup and Restore row stays current), and it does not start the percent query. `watch()` is
    `follow()` with the watching seams (the percent query) started before it and stopped after it; the Backup and
    Restore screen runs it while it shows.
  - **The remembered failure** is the model's ONLY stored value: one string, the failure's raw value, under
    `iCloudBackupLastFailure` (`ICloudBackupRowModel.failureKey`) in `UserDefaults.standard`. It survives closing the
    screen, closing Settings and a relaunch, and is cleared when the next backup starts; an upload failure (iCloud full
    or an upload error) is also cleared by the first reading that reports the copy fully uploaded, and the row shows the
    copy's date (after the tick when this model's own backup is awaited), while "Couldn't back up" waits for the next
    backup. The app stores no backup date:
    "Last backed up" is the iCloud copy's own date, shown only once iOS reports it fully uploaded.
  - **The fake status** (`Utilities/ICloudBackupFakeStatus.swift`, wholly `#if DEBUG && targetEnvironment(simulator)`),
    for the UI tests and the pictures (the simulator has no iCloud), one launch flag per scenario, in memory only:
    `-uitestICloudBackupWaiting`, `-uitestICloudBackupUploading40`, `-uitestICloudBackupUploaded`,
    `-uitestICloudBackupFull`, `-uitestICloudBackupPreparing` (a tap's write never returns), `-uitestICloudBackupTick`
    (the tick's wait does not end), `-uitestICloudBackupFailsOnce` (the first write fails; a later one succeeds,
    then two readings at 40, then fully uploaded), `-uitestICloudBackupChecking` (a reading never returns while the
    Settings sheet is open — it returns no copy only once its task is cancelled, the sheet closed — so the main
    screen's row stays on "Checking…"; a tap's write returns at once), `-uitestICloudBackupNoAnswer` (every reading
    gives no usable answer, `ICloudCopy.unavailable`, so the main screen's row reads "Unavailable"; a tap's write
    returns at once) and `-uitestICloudBackupUploadError` (a copy present, not uploaded, not uploading, with the upload
    error, `.upload`, so the main screen's row shows the "!"; a tap's write returns at once). With
    `-uitestICloudBackupFull` the main screen's row reads "iCloud Full". A copy's date is 09:41 local time today. With
    one active, the screen
    treats iCloud as available, the write is the fake's (its `write` seam ignores its arguments and runs the fake's own,
    so the real `ICloudBackup.backUp` is never called), the percent
    query never starts, the `isSignedIn` seam keeps its default (signed in), and the remembered failure lives in the
    fake's own UserDefaults suite, emptied once per launch.
    The main screen's Backup and Restore row shows the fake's state too (it reads the same model).
- **The automatic-backup preferences:** three device preferences in `UserDefaults.standard`, none in a backup (not in
  the settings whitelist) and none changed by a restore or an import: `autoBackupEnabled` (the switch; absent reads as
  off), `autoBackupFrequencyDays` (1, 7, 14 or 30; absent reads as 30) and `autoBackupLastAttemptDay` (the day of the
  last automatic attempt, "yyyy-MM-dd" — written by the schedule's trigger just before each automatic backup it
  starts, and read by it for the once-a-day retry after a remembered failure). `AutoBackupSettings` (`Utilities/AutoBackupSettings.swift`) holds the Frequency menu's four
  `options` (days and label: 1 "Daily", 7 "Every 7 days", 14 "Every 14 days", 30 "Every 30 days", each label a literal
  string), `defaultFrequencyDays` (30), the three `keys`, and `store`, where the preferences live
  (`UserDefaults.standard`); the Backup and Restore screen reads and writes the switch and the frequency through
  `@AppStorage(…, store: AutoBackupSettings.store)`. In a DEBUG simulator build, `store`'s initializer (a static, built
  once per launch) first calls `AutoBackupSettings.resetForUITestLaunch(arguments:in:)`: on a UI-test launch (a launch
  argument starting `-uitest`) without `-uitestKeepStore` it removes the three keys — and no other — from the
  defaults, because the UI-test store reset empties the store only, so without it a switch one UI test turned on would
  still be on in the next test; a relaunch inside one test keeps the preferences by passing `-uitestKeepStore`. The
  Automatic Backup switch and the Frequency row are shown in the UI tests and the pictures through the fake status
  (above), which makes iCloud available in the simulator; `Utilities/UITestSeed.swift` is not touched. The automatic
  schedule (below) reads all three and writes only the attempt day.
- **The automatic schedule:** FitLog backs up on its own, when the user turned Automatic Backup on, at an opening or
  when the switch is turned on — never while FitLog is closed (no background task, no `Info.plist` change).
  - **The decision** (`AutoBackupSchedule`, `Utilities/AutoBackupSchedule.swift`) is ONE pure function of its inputs
    (`Inputs`: now, the calendar, the copy, the remembered failure, the day of the last automatic attempt, the
    frequency, the switch, signed in, a workout in progress, a backup running, a Restore from iCloud in progress —
    being confirmed, downloading or running — FitLog holds a workout) — no store, no UserDefaults, no clock of its
    own. `shouldBackUp` is true only when ALL hold: the switch is on, signed in, no workout in progress, no backup
    running, no Restore from iCloud being confirmed, downloading or running, FitLog holds a workout, and `isDue`. `isDue`, in this order: (1) the copy
    is `.unavailable` → not due, also with a remembered failure; (2) a remembered failure (iCloud full, an upload
    error or "Couldn't back up") → due exactly when the last attempt day is not today's day key (none is not today),
    whatever the copy; (3) no copy → due; (4) a copy → due exactly when its own date (`madeAt`) is the frequency's
    number of CALENDAR days or more before today, in the given calendar — only the date counts, not its upload flags
    or its own failure, so a copy still waiting for internet counts as done, by the date it was made. `dayKey(for:calendar:)`
    is "yyyy-MM-dd" from the date's year, month and day in the given calendar, zero-padded.
  - **The two store reads** (`AutoBackupStore`, `Utilities/AutoBackupStore.swift`), each a fresh count (fetch limit 1)
    on the given context, never cached: `workoutInProgress(in:)` (a `WorkoutSession` with status "active") and
    `holdsAWorkout(in:)` (any `WorkoutSession`, finished or not). A read that throws answers on the side that starts
    no backup (in progress → true; holds a workout → false) and logs `[FitLog] ⚠️ Automatic backup: couldn't read the
    store: …`. They never write, save or delete.
  - **The trigger** (`AutoBackupTrigger`, `Utilities/AutoBackupTrigger.swift`; the app's one is `shared`, tests build
    their own with `init(seams:)`; seams: the clock, the calendar, the delay, the lock, signed in — the model's
    `iCloudIsAvailable` — the preferences — `AutoBackupSettings.store` — and the app's one model). A PERIOD is the time
    FitLog is in the foreground (`.active`) and not locked (`AppLock.shared.isLocked`, only read). Exactly one check
    per period: when a period starts — `.active` while unlocked, or unlocking while active — `check` becomes a task
    that waits `AutoBackupTrigger.delay` (5 seconds, so the opening is never slowed) and then runs the conditions; a
    repeated `.active` within the period starts nothing. With the Face ID lock showing, no wait starts until it is
    unlocked. The period ends on `.inactive`, `.background` or the lock showing: a pending check is DROPPED (`check`
    nil) and, when its wait returns, does nothing at all — no reading, no store read, no attempt, no backup. A backup
    already started is not stopped.
  - **The conditions**, in order (after the opening's 5 seconds, or at once when the switch is turned on —
    `switchTurnedOn(context:)`): (1) the switch off or iCloud signed out → stop, asking iCloud for nothing; (2) one
    reading of the copy (`readCopy()`), then, for an opening, stop if its period ended meanwhile; (3) with NO
    suspension point from here to the start, the two store reads fresh and every input gathered (the switch and signed
    in read again, the frequency absent read as 30, the trigger's `restoreInProgress` — true while its count of
    restores is above zero), and
    `AutoBackupSchedule.shouldBackUp` asked — the decision is that
    function's alone; (4) yes → today's day key written under `autoBackupLastAttemptDay`, then
    `backUpAutomatically(context:)`. A second opening while a backup runs starts none and records no attempt. The
    trigger raises no alert and no toast, shows no text, and writes nothing but the attempt day.
  - **The empty-FitLog guard:** an automatic backup never starts while the store holds no workout session at all,
    finished or not — read fresh immediately before each start (step 3), never from a value read earlier — so after a
    "Database Recovery" the empty store can't replace the last good iCloud copy. It is silent: the row keeps the last
    backup's date. A tap on Back Up to iCloud is NOT guarded and works as before. No other "data looks wrong" check is
    made, and FitLog keeps one copy in iCloud.
  - **Wiring:** `ContentView`'s one root scene-phase observer calls `AutoBackupTrigger.shared.scenePhaseChanged` after
    the lock has handled the phase; its `lock.isLocked` observer calls `lockChanged`; and its `onAppear` forwards the
    current phase once (SwiftUI does not reliably deliver the launch's first `.active` to `onChange`; the one check per
    period makes a double delivery harmless). The Backup and Restore screen's `.onChange(of: automaticBackup)` starts
    `switchTurnedOn` in an unstructured Task (like the tap's, so it survives leaving the screen) when the switch turns
    on; turning it off does nothing. The trigger counts Restores from iCloud: `restoreBegan()` adds one,
    `restoreEnded()` takes one away, never below zero, and `restoreInProgress` is true while the count is above zero.
    The Backup and Restore screen calls `restoreBegan()` when the tap on Restore from iCloud shows the confirmation
    "Restore from iCloud Backup?", and `restoreEnded()` on its Cancel; on its Restore, `restoreFromICloud()` calls
    `restoreBegan()` before its restore starts and `restoreEnded()` when it ends, success or failure, beside
    `iCloudRestoreInFlight`, and only after that call does the alert's button release the confirmation's hold. Why: an
    automatic backup started while the confirmation shows or during the download would replace the very iCloud copy
    being restored; and a count, because a second restore can start while the first still downloads
    (`iCloudRestoreInFlight` is rebuilt with each Settings sheet), so one ending never releases another's hold. The
    restore is never held back by a backup, a backup that started before the user asked for a restore is not stopped,
    and a tap on Back Up to iCloud is not held back.
- **Restore:** Restore from iCloud, after the workout-in-progress check (SE9), shows an alert, "Restore from iCloud
  Backup?" — "This replaces ALL current data with your iCloud backup. Your current data is backed up first. This can't
  be undone from within the app.", with Cancel and a red Restore; Cancel restores nothing (it only releases the
  schedule's hold — "The automatic schedule", Wiring). Restore →
  `SettingsBackupActions.restoreFromICloud()` → `ICloudBackup.restore` finds the package
  (absent → "No iCloud Backup Found" — "Back up to iCloud first, then you can restore here.", informational, IC4), waits
  until it is fully downloaded (IC3, SE8 — `awaitDownload`: start the download, then poll up to 200 × 0.3 s; not
  current → `downloadFailed`), because a placeholder would make the audio import skip the not-yet-downloaded `.m4a` and
  audio would silently drop; only then does it call `restoreReplace` — so every transport failure happens before the store is
  touched, and the pre-restore snapshot runs as for a local restore. Meanwhile the row's value is "Downloading
  backup…", in the secondary colour, with no spinner. The package's audio goes through the same import (IC7). Failures
  → "Restore Failed"; success → "Restore Complete".

Files: `Repository/ICloudBackup.swift`, `Repository/ICloudBackupPercentQuery.swift`, `Utilities/ICloudBackupRow.swift`,
`Utilities/ICloudBackupRowModel.swift`, `Utilities/ICloudBackupFakeStatus.swift`, `Utilities/AutoBackupSettings.swift`,
`Utilities/AutoBackupSchedule.swift`, `Utilities/AutoBackupStore.swift`, `Utilities/AutoBackupTrigger.swift`,
`ContentView.swift`, `Views/SettingsICloudBackUpRow.swift`,
`Views/SettingsBackupRowLabel.swift`, `Utilities/SettingsRowValues.swift`,
`Views/SettingsBackupView.swift`, `Utilities/SettingsBackupActions.swift`, `FitLogApp.swift`.

### Temporary files
iOS does not reliably empty an app's `tmp/` (a device held every export since July), so FitLog removes its own
leftovers, all through `TempFileSweeper`.
- **What may be deleted** — exact names, directly inside `tmp/`: `fitlog-backup-<yyyy-MM-dd>/` (an export container,
  a folder), `fitlog-backup-<yyyy-MM-dd>.json` (an older export), `fitlog-coach-feedback-<yyyy-MM-dd>.md` (the DEBUG
  feedback export) and `<UUID>.m4a` (a recording temp, in the recorder's uppercase form). Each must be the right type.
- **Never deleted:** a near-miss name, anything inside a subfolder, any symlink (never followed or deleted), iOS's
  `TemporaryItems/`, the iCloud transport's `FitLogBackup.fitlogbackup`, and everything outside `tmp/`.
- **When:** after a share — `ExportShareSheet`'s completion deletes THAT export's copy when the share finished (an
  activity completed, or the sheet closed with none chosen; an activity that did not complete keeps it until the sheet
  closes); before each export (export copies only); and at every launch — `AppDelegate.runTempFileSweep()`, once per
  process, off the main thread, all four patterns, only entries modified BEFORE launch.
- **Failures** are logged (`[FitLog] ⚠️ Temp sweep …`) and skipped — no toast; the next sweep retries. The feedback
  export has no share-completion clean-up; the launch sweep removes it.

Files: `Utilities/TempFileSweeper.swift`, `Utilities/ExportShareSheet.swift`, `FitLogApp.swift`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The export carries finished workouts only** (HI6). → `verify-fitlog` step 3.3 (the `status == "finished"`
  predicate in `BackupService.swift`).
- **Every backed-up model round-trips; audio only when opted in; a 3.0 `.json` still imports; non-`<UUID>.m4a` audio is
  skipped and the text kept; import never duplicates** → `BackupFormatTests` (`testRoundTrip_…`, `testAudioOff_…`,
  `testAudioOn_…`, `testBackCompat_3_0_json_imports`, `testFilenameSafety_…`, `testSkipExisting_…`);
  `BackupCustomExerciseTests`; `BackupLoadModeTests`; the round-trips in `BackupCouplingGuardTests`.
- **A backup brought in with the phone in another time zone keeps each workout's stored day (`dayKey`, the exact text)
  and each moment (`startedAt`, `finishedAt`)** — through Add from a Backup File's import and through restore, both of
  which insert through `insertPayload`, which carries them across unchanged and never works the day out again; it
  includes a workout that started before midnight and finished after it → `BackupStoredDayTimeZoneTests`
  (`testRestoreInAnotherTimeZone_keepsEachStoredDayAndMoment_eastAndWest`: New York → Kolkata and Kolkata → Los
  Angeles, the process's default time zone set by the test and put back).
- **No restore while a workout is in progress — at every entry point, before its confirmation, picker or download,
  and again at the start of `restoreReplace`; a refused restore changes nothing; a check that can't tell refuses** →
  `BackupRestoreAllOrNothingTests` (`testRestore_workoutInProgress_isRefused_andNothingChanges`,
  `testUndo_workoutInProgress_isRefused_andNothingChanges`, `testEntryPointCheck_refusesOnlyWhileAWorkoutIsInProgress`,
  `testRestore_noWorkoutInProgress_restoresAsBefore`, `testRestoreFailedAlert_messages`). That each button on the
  Backup and Restore screen calls `restoreAllowed()` first → `RestoreWorkoutInProgressUITests` for Restore from a File
  and the "Undo Last Restore" row (`-uitestSeedActiveHome -uitestSeedPreRestore`); Restore from iCloud → NO GUARD (its
  row needs a signed-in iCloud account, which the simulator doesn't have). (SE9)
- **A restore is all or nothing** — a failed fetch in the clear or the apply throws, one save commits the clear and the
  apply, a throw rolls the context back, and the audio and the settings change only after that save; the safety copy
  is strict (a failed fetch or audio copy aborts it), while export keeps its partial-schema leniency →
  `BackupRestoreAllOrNothingTests` (each of the eight models' fetch failing in the clear, the apply and the safety
  copy; a failed audio copy; the save failing; the one-save success with same-id rows; the alert's messages). Any new
  fetch in the restore path goes through `fetchAll(…, strict: true)`, or the fault seam cannot reach it.
- **An import is all or nothing** — every "existing" fetch throws on failure, one save commits the rows, a throw rolls
  the context back and logs the raw error, and the audio and the settings change only after that save; a successful
  import adds exactly the backup's new rows, never a same-id one; and its audio never overwrites a recording (the
  placement itself refuses an existing name) → `BackupRestoreAllOrNothingTests`
  (`testImport_existingFetchFails_forEachModel_…`,
  `testImport_customExerciseFetchFails_neverOverwritesTheUsersCustomExercise`,
  `testImport_saveFails_throws_andNothingChanges_containerAndJSON`,
  `testImport_success_addsExactlyTheNewRows_inOneSave_thenAudioAndSettings`,
  `testImport_existingSameNameRecording_isNeverOverwritten`, `testImportFailedAlert_messages`). Any new fetch in the
  import path goes through `fetchAll(…, strict: true)`, or the fault seam cannot reach it; never place an imported
  recording with a replacing operation.
- **The safety copy is atomic, a failed restore removes its own, and an incomplete copy never survives** — the
  snapshot folder is exactly as before after any failure; a copy that can't be removed is never trusted; a failed undo
  never leaves today's data as the undo's source; the clean-up removes only `incomplete-pre-restore-<UUID>` and a
  `pending-pre-restore-<UUID>` copy the discard marker names →
  `BackupRestoreAllOrNothingTests` (`testRestore_safetyCopyFailsPartway_…`, `testRestore_applyFails_…`,
  `testUndo_failsThenUndoAgain_…`, `testIncompleteCleanup_…`, `testRestore_safetyCopyWrite_firstRemoves…`,
  `testRestore_failed_…`). The launch call itself → NO GUARD (a test can't run `didFinishLaunching`).
- **A safety copy is trusted only once its restore's save has succeeded, by its name alone** ((du), SE7) — written
  `incomplete-…`, then `pending-pre-restore-<UUID>` (untrusted), and renamed to `pre-restore-<unix seconds>` only after
  the save; the Undo Last Restore row, the undo's source and the pruning read only that name. A failed restore's copy that can't be
  deleted stays pending and is named in the discard marker, which only ALLOWS the clean-up to delete it and never
  decides trust; a marker that isn't well-formed deletes nothing. An UNMARKED pending copy (a crash before the save) is
  never deleted — not by the clean-up, not by the undo's pruning. A copy that saved but couldn't be given its trusted
  name is kept, and the undo then prunes nothing. Every name on the OLD untrusted list stays untrusted; no code writes
  a new one → `BackupRestoreAllOrNothingTests`
  (`testRestore_crashAfterTheCopyBeforeTheSave_copyIsPending_untrusted_andKept`,
  `testRestore_success_copyIsTrusted_namedPreRestoreSeconds_onlyAfterTheSave`,
  `testRestore_failed_deletesItsPendingCopy`,
  `testRestore_failed_copyCantBeDeleted_staysPending_markerNamesIt_nextCleanUpDeletesIt`,
  `testRestore_applyFails_safetyCopyCantBeRemovedNorMarked_staysPending_isNeverTrusted`,
  `testUnmarkedPendingCopy_isNeverDeleted_byTheCleanUpOrTheUndosPruning`,
  `testOldUntrustedList_aListedCopyStaysUntrusted_andNoNewNameIsWritten`, `testCleanUp_malformedMarker_deletesNothing`,
  `testUndo_savedButItsCopyCantBeTrusted_copyKeptPending_andNothingIsPruned`), through the `safetyCopyFault` and
  `saveFault` seams. Never trust a copy by anything but its `pre-restore-` name, never give it that name before the
  save, never delete a pending copy the marker doesn't name, and never just drop the old list's key.
- **After the save, the backup's audio goes in before any old file is removed, and a symlinked entry is never
  imported** → `BackupRestoreAllOrNothingTests` (`testRestore_afterSave_audioCopyFails_oldSameNameRecordingKept`,
  `testImportAndRestore_symlinkedAudioEntry_isSkipped_targetUntouched`).
- **After a store recovery, the restore never removes or replaces a listed recording, and removes or replaces none
  while the recovery is unsure (an in-memory store included)** → `BackupRestoreAllOrNothingTests`
  (`testRestore_afterRecovery_keepsAListedRecording_removesAnUnlistedOne`,
  `testRestore_afterRecovery_keepsTheDevicesNewerListedRecording_byteForByte`,
  `testRestore_afterRecovery_unsure_keepsTheDevicesNewerRecording_byteForByte`,
  `testRestore_afterRecovery_unsure_aBackupRecordingWithNoSameNameFile_stillGoesIn`,
  `testRestore_afterRecovery_setAsideStoreWithoutAList_removesNoOldRecording`,
  `testRestore_afterRecovery_malformedList_removesNoOldRecording`,
  `testRestore_inMemoryStore_noOverride_readsAsUnsure_replacesAndRemovesNothing`,
  `testRestore_readsTheRecoveryCheckExactlyOnce_andBothStepsUseIt`,
  `testAfterRestore_deleteOrReRecordAListedOwner_leavesTheSetAsideCopyUntouched`), through
  `BackupService.storeURLOverride`. Never treat a missing or malformed list as an empty one, and never place a listed
  or unsure name with a replacing operation.
- **Restore validates before it clears, writes the snapshot first and aborts if it can't, refuses a single file and a
  pre-4.0 payload** (SE7) → `BackupFormatTests` (`testRestoreReplace_…`,
  `testRestore_seatbeltExportFails_abortsUnchanged`, `testRestore_corruptContainer_refusedBeforeClear`,
  `testRestore_3_0_refusedForReplace_butImportStillMerges`, `testRestore_audioOn_…`, `testRestore_traversingAudio…`).
- **Undo restores the newest snapshot, writes a new one, and pruning never deletes the newest or leaves none** →
  `BackupFormatTests` (`testLatestSnapshot_…`, `testUndo_…`, `testPrune_…`).
- **A new trusted copy always sorts as the newest, whatever the device clock says, and the Undo's pruning never deletes
  the copy the Undo just wrote** ((du)) — its seconds are the larger of now and the newest trusted copy's + 1, past any
  existing or listed name → `BackupRestoreAllOrNothingTests`
  (`testRestoreThenUndo_afterAFutureDatedCopy_undoRestoresTheRestoresOwnCopy_andItsOwnCopySurvives`,
  `testPrune_neverDeletesTheUndosOwnCopy_whateverTheSortOrder`). Never name a trusted copy from the clock alone. A
  trusted name whose seconds don't fit an `Int` (say `pre-restore-1e300`) can't be stepped past → NO GUARD (only the
  app writes these names).
- **Every `@Model` field is in its DTO or deliberately excluded** (SE5). → `BackupCouplingGuardTests`: a field-add fails
  until it is added to the DTO AND the test's list.
- **The daily readiness history is never in a backup — the export, the iCloud backup, the safety copy — and a restore or
  an import never touches it** (SE5; `docs/features/healthkit.md` HK3) → `BackupCouplingGuardTests`
  (`testReadinessDayShape_excludedFromBackup`,
  `testReadinessDay_excludedFromBackupRoundTrip_restoreLeavesItUntouched_safetyCopyHoldsNone`,
  `testReadinessDay_importLeavesItUntouched`). Never add a `ReadinessDay` DTO, and never fetch it in `clearAllData`.
- **The store-schema stamp is informational and never gates a restore** → `BackupStoreSchemaStampTests`.
- **One `.fileImporter` in Settings, on the Backup and Restore screen** (SE4) — no other Settings view has one. → NO
  GUARD; a second one compiles and silently shadows the first. That Add from a Backup File and Restore from a File's
  Restore each open it → `SettingsBackupScreenUITests.testAddFromABackupFile_opensTheFilePicker`,
  `SettingsConfirmAlertUITests.testRestoreFromFileAlert_restoreOpensTheFilePicker`.
- **The store is never mirrored to CloudKit** (SE6). → NO GUARD; keep `cloudKitDatabase: .none`.
- **iCloud: fixed names, availability, the package is the export's output, the copy is not `.complete`, the replace
  overwrites, the download gate** (SE8) → `ICloudBackupTests`. A real iCloud round-trip → device-only (`docs/device-signoff.md`).
- **The upload-status seam: not available → unavailable, no copy → absent, an unreadable or undated reading →
  unavailable, a present copy's five values exactly, a percentage limited to 0…100; the quota error is iCloud full, also
  when it wraps a network error; each of the seven offline or network errors is no failure, alone or wrapped at any
  depth (`NSUnderlyingErrorKey`, `NSMultipleUnderlyingErrorsKey`); any other error — a right code in the wrong domain,
  a wrapper around no network error — is an upload failure** →
  `ICloudBackupTests` (`testCopyState_notAvailable_noCopy_unreadable_andAPresentCopysValues`,
  `testUploadFailure_quotaIsICloudFull_noInternetIsNoFailure_anyOtherErrorIsUpload`,
  `testUploadFailure_everyOfflineOrNetworkError_alsoWrapped_isNoFailure_andNothingElseIs`). Offline, a backup
  shows "Waiting to upload", remembers nothing, and runs through "Uploading…" and the tick to the date once the copy
  uploads, through the real seam fed a fake reading; an error that is not offline or network shows the upload failure
  and is remembered → `ICloudBackupRowModelTests.testOffline_theRowWaits_remembersNothing_thenRunsToTheDateOnceUploaded`.
  The live reading
  (`liveCopyState` — off the main thread, a fresh URL, never coordinated, never starting a transfer) and the percent
  query (`ICloudBackupPercentQuery`) → NO GUARD (the simulator has no iCloud; device-only).
- **The Back Up to iCloud row's state for every reading of the seam, and its texts word for word — "Not backed up
  yet", "Waiting to upload", "Uploading…", "Uploading… 40%", "Last backed up: Today / Yesterday / {date} at {time}",
  the three failures; no usable answer → `.unavailable`; no status line for each of `.checking`, `.iCloudOff` and
  `.unavailable`; the tick's and the bar's VoiceOver labels** → `ICloudBackupRowTests`
  (`testState_followsTheICloudCopy_stateByState`, `testText_eachState_wordForWord_todayYesterdayAndEarlier`,
  `testVoiceOverLabels_theTickAndTheProgressBar`).
- **A tap shows "Preparing…", then the upload states, then the tick — carrying exactly the reading's copy date — for
  exactly 3 seconds, then the date, and no second tick** → `ICloudBackupRowModelTests.testBackUp_showsPreparing_thenTheUploadStates_thenTheTick_thenTheDate`.
- **A failed build or write shows "Couldn't back up — please try again." in the row, is remembered and raises no
  toast; a successful backup asks for no alert; only not signed in and unavailable ask for one, remembering nothing**
  → `ICloudBackupRowModelTests` (`testFailedWrite_showsInTheRow_remembersIt_andRaisesNoToast`,
  `testBackUp_asksForAnAlertOnlyWhenNotSignedInOrUnavailable`). On screen, the failure in the row with no alert and no
  toast → `SettingsBackupScreenUITests.testBackUp_failureShowsInTheRow_staysUntilTheNextBackup_whichRunsToTheDate_withNoAlert`.
- **A failure — the row's own or the seam's — stays after the screen is closed and opened again and after a
  relaunch, until the next backup starts, which clears it; the seam's failure is checked while the copy is not fully
  uploaded** → `ICloudBackupRowModelTests.testFailure_staysAfterReopeningAndARelaunch_untilTheNextBackupStarts`.
  **A remembered upload failure (iCloud full or an upload error) clears by itself on the first reading that reports
  the copy fully uploaded — also when remembered before a relaunch — and the row shows the date, after the tick when
  this model's own backup is awaited and at once otherwise; a fully uploaded reading's own failure is not remembered;
  a remembered "Couldn't back up" stays, whatever the copy reports** →
  `ICloudBackupRowModelTests.testRememberedUploadFailure_clearsOnceTheCopyIsFullyUploaded_theRowsOwnFailureStays`.
  On screen, the row's own failure staying, through the fake status (the screen reopened, Settings closed with Done and
  reopened, then a backup that runs to the date) →
  `SettingsBackupScreenUITests.testBackUp_failureShowsInTheRow_staysUntilTheNextBackup_whichRunsToTheDate_withNoAlert`.
- **The date shown is the iCloud copy's own; the model stores nothing but the remembered failure** →
  `ICloudBackupRowModelTests.testDate_isTheICloudCopysOwn_withEmptySettings_andNothingIsStored`.
- **iCloud not available or no usable answer → no status line, even with a remembered failure** → no usable answer
  (`.unavailable`): `ICloudBackupRowModelTests.testNotAvailable_showsNothing_evenWithARememberedFailure`; on screen,
  signed out (`.iCloudOff`) →
  `SettingsBackupScreenUITests.testBackupScreen_threeGroupsInOrder_theirRows_theFootnotes_andTheSignedOutICloudRows`.
- **The three states with no status line** → `ICloudBackupRowModelTests`: signed out at the build → `.iCloudOff` before any
  reading, and a refresh makes no reading, even one that would never return →
  `testSignedOut_isICloudOffBeforeAnyReading_andARefreshMakesNoReading`; signed in at the build → `.checking`, still
  while the first reading is on its way, then the first reading's result (no copy → `.notBackedUp`, a fully uploaded
  copy → its date), and while a later reading is on its way the previous reading's state, never `.checking` again →
  `testSignedIn_isCheckingUntilTheFirstReadingReturns_thenTheReadingsState_neverCheckingAgain`; signed in with no
  usable answer → `.unavailable`, signed out at a refresh → `.iCloudOff`, each also with a remembered failure of each
  kind, not shown and still stored afterwards →
  `testNoUsableAnswer_isUnavailable_signedOutIsICloudOff_aRememberedFailureNeitherShownNorCleared`; signed in, out
  and in again across three refreshes over a fully uploaded copy → its date, `.iCloudOff`, its date, and signed out
  while a reading with no usable answer is on its way → `.iCloudOff`, the remembered failure kept →
  `testSignedInOutIn_readsTheDate_iCloudOff_theDate_andSignedOutDuringAReading_isICloudOff`.
- **`follow()` reads the copy every poll interval until its task is cancelled, and starts and stops no watching seam;
  `watch()` is the same loop with the watching seams started once and stopped once** →
  `ICloudBackupRowModelTests.testFollow_readsTheCopyEveryPollInterval_untilCancelled_withoutTheWatchingSeams`. That the
  Settings sheet calls `follow()` while it is open and the Backup and Restore screen calls `watch()` while it shows, and
  that each stops (the percent query with it) when its screen goes away → no test of its own beyond the row's value on
  screen (below). A reading in flight when a backup starts is dropped (R2); a reading while the tick shows leaves the
  row alone (R3) → NO GUARD.
- **The status line's colours — the secondary colour, orange for a failure — and the tick's green** → NO GUARD (a UI
  test cannot read a colour; the pictures `settings-11` to `settings-16` show them).
- **The backup runs only from the user's tap or from the automatic schedule the user turned on** (`docs/security.md`, "user-initiated"), both through the app's one backup model (`ICloudBackupRowModel.shared`) → NO GUARD; never add another caller of `ICloudBackup.backUp`, or another start of the model.
- **The fake status exists only in DEBUG simulator builds and never calls the real `ICloudBackup.backUp`** → NO GUARD;
  keep `ICloudBackupFakeStatus.swift` wholly inside `#if DEBUG && targetEnvironment(simulator)`, and each call site.
- **A failure message stays until it is tapped or its kind of action succeeds** (SE1) — held whatever else is reported
  and however much time passes; no double, `token` on every report, which text `message` is →
  `FailureMessageReporterTests`, `ErrorReporterTests`; on screen after 5 seconds → UI
  `TrustFixesFailureMessageUITests.testFailedUpdate_messageIsStillThereAfterFiveSeconds`; after the sheet that raised it
  was cancelled → UI `SessionDetailEditSetUITests.testFailedUpdate_thenCancel_rowKeepsTheStoredValues`.
- **Three at once, in order; a message waits under the lock and the cover; VoiceOver is told once each time one shows;
  the window takes a touch only on a message and never becomes key** (SE1) → `FailureMessageBoardTests` (the board, and
  the real host in the real window). On screen: a tap closes that message only and never reaches the Finish button
  beneath → UI `TrustFixesFailureMessageUITests.testTapOnAMessage_closesOnlyIt_andReachesNothingUnderIt`; at the top, the
  newest lowest → UI `testTwoFailures_standAtTheTop_theNewestLowest` (the pictures `trust-fixes-02-failure-message-dark`
  and `trust-fixes-03-failure-messages-stacked-dark`). Above sheets and covers → NO GUARD of its own (device-verified at
  the CRUD-failure gate, `docs/decisions.md` 2026-08-06).
- **A success removes its own kind's message and no other** (SE1) — Coach's cards, the memory offer, the Coach Memory
  list, Delete All Coach Data; a refused card removes nothing; in the app's source, every constant a file reports is also
  passed to `succeeded` there, and no success call is missing → `FailureMessageSuccessTests`. On screen → UI
  `TrustFixesFailureMessageUITests.testSuccessOfTheSameKind_removesTheMessage`. That each call stands on its save's
  success path, and that `flushAllNotes` and `removeEntries` keep the message when one of several failed → NO GUARD (the
  views are not unit-testable; read in review).
- **Every failure text names its action and comes from `FailureText`** (SE2) — the twenty texts character for
  character and no twenty-first; no generic text in the app's source, and no call site but the debug key tool's passing
  a string literal; the Coach Memory list's texts for a fact the store no longer has → `FailureTextTests`. Each Coach
  card's text and a failed Remember's → `CoachCardFailureTextTests`; a failed rating's → `CoachRatingTests`; the set
  texts on screen → UI `LoggerFailedSaveUITests`, `SessionDetailAddSetUITests`, `SessionDetailEditSetUITests`,
  `SessionDetailDeleteSetUITests`. That every other call site passes the constant of its OWN action → NO GUARD (read
  in review).
- **The "Database Recovery" alert's message, exactly, and its one button "OK"** → UI
  `TrustFixesDatabaseRecoveryUITests` (the picture `trust-fixes-01-database-recovery-alert-dark`).
- **The temp sweep deletes exactly its patterns and nothing else; the cutoff; the share-completion clean-up** →
  `TempFileSweeperTests`.
- **Tests never read or write the app's real settings, untrusted list, recordings or safety copies** ((ga)). Unit
  tests run inside the app, so `UserDefaults.standard` and `Application Support/` are the app's own — on a phone, the
  user's. Every `BackupService` a test builds is `.isolated(sandbox)` (`FitLogTests/TestIsolation.swift`): its own
  UserDefaults suite for the settings whitelist (`BackupService.defaults`), its own temp `audioDirectoryOverride`, and
  its own `snapshotLocation`. A `SnapshotLocation` is ONE value — the safety-copy folder together with the defaults
  holding that folder's untrusted list — so the list is only ever read, written or pruned against the folder it
  belongs to: its initializer stops the process if the real list (`.standard`) is paired with any other folder, or the
  real folder with any other list; production uses `.real` only, and `removeIncompleteSnapshots(at:)` takes the
  location. `ICloudBackup.backUp` and `restore` take a `service:` transform, so a test can isolate their service too.
  `BarWeightField` takes its defaults (the app passes `.standard`), and `BarWeightFieldTests` builds every field on its
  own suite (`makeTestDefaults()`); `BodyWeightField` also takes its defaults, and `BodyWeightFieldTests` builds every
  field on its own suite.
  Never set or remove a real key in a test's `setUp` or `tearDown`. →
  `BackupRestoreAllOrNothingTests.testRestore_safetyCopyWrite_prunesTheUntrustedListInItsOwnDefaults_againstItsOwnFolder`;
  the tripwire, `armRealStateTripwire()`, which every backup test class calls first in `setUp`: it fails a test that
  changes a real FitLog key, anything in the real `VoiceNotes/`, the real `PreRestoreSnapshots/` (two levels deep),
  or a store recovery's set-asides beside the real store (`*.corrupt-*`, `*.recordings`, the `*.corrupt-*.VoiceNotes/`
  copies). A test class that doesn't arm it is covered only by the next armed test's "changed since" check.
- **The Bar Weight field shows the saved bar, saves only a typed usable number — exactly and once — re-shows the bar
  from kilograms (saved, or typed and converted once) on a unit change, never from the text, leaves an unusable entry
  as typed, reloads after a restore, and hints "45" / "20"** → `BarWeightFieldTests`
  (`testOpens_showingTheSavedBar_orTheDefault`,
  `testSaved35Lbs_unitChangesWithNothingTyped_show16Then35_andSaveWritesNothing`,
  `testSaved2041Kg_reads20Point5_andSaveWithoutTypingWritesNothing`,
  `testTypedNumber_isKeptInKilogramsAcrossUnitChanges_andSavedExactly`,
  `testTypingAgainAfterAUnitChange_replacesTheKeptNumber`, `testSave_writesOnce`, `testCommaAndPoint_bothSave20Point5Kg`,
  `testUnusableEntries_saveNothing_andAUnitChangeLeavesThemAsTyped`,
  `testDataReplaced_dropsTheTypedNumber_showsTheStoredBar_andSaveWritesNothing`, `testHint_is45InLbs_and20InKg`). On
  screen — a typed bar is saved by **Done** and by swiping Settings down, a unit change shows the same bar, and the
  empty field's hints → `BarWeightUnitFlipUITests` (`testTypedBar_doneSavesIt_andAUnitChangeShowsTheSameBar`,
  `testTypedBar_swipingSettingsDownSavesIt`, `testEmptyBarField_hintIs45InLbs_and20InKg`; a unit change there is a
  pick from the Units menu); each test records the unit and the bar the field showed when it began and puts them back
  through Settings itself. That each of the four success
  paths — the import, the restore from a file, the undo and the iCloud restore — reports once and only on success, and
  that the main screen's handler reloads the field (a typed bar is dropped, the restored bar shows, and `save()` then
  writes nothing; a failed call reports nothing and the typed bar stays) → `SettingsBackupActionsTests`
  (`testRestoreFromAFile_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing`,
  `testAddFromABackupFile_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing`,
  `testUndoLastRestore_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing`,
  `testRestoreFromICloud_success_reportsOnce_theTypedBarIsDropped_andSaveWritesNothing`,
  `testFailedRestoreImportUndoAndICloudRestore_reportNothing_andTheTypedBarStays`), each through
  `SettingsBackupActions.barWeightReload(for:)` over a binding on a field. That each of the four runs the bodyweight
  load repair before its one report, that a call that throws repairs and reports nothing, and that a failed repair
  doesn't fail the restore → `WrongNumbersLoadRepairTests` (`testAddFromBackupFile_repairsTheRestoredSet_andReportsOnce`,
  `testRestoreFromFile_repairsTheRestoredSet_andReportsOnce`,
  `testUndoLastRestore_repairsTheRestoredSet_andReportsOnce`,
  `testRestoreFromICloud_repairsTheRestoredSet_andReportsOnce`, `testFailedActions_repairNothing_andReportNothing`,
  `testRepairFailsAfterARestoreThatSucceeded_theActionStillSucceeds_andReportsOnce`). That the
  Backup and Restore screen makes those four calls through `SettingsBackupActions`, and that the main screen passes that
  handler as the screen's `onDataReplaced` → NO GUARD (a UI test can't complete a restore or an import in
  Settings). `BarWeightInput.reexpress` → `BarWeightInputTests` pins the helper only; Settings no longer calls it.
- **The Body Weight field enables Log for a usable number ("80,5" in kg logs 80.5 kg), converts a usable typed number
  to kilograms once on a unit change and keeps it ("180" typed in lbs reads "81.75" in kg and "180" back in lbs, and Log
  stores 180 lbs in kilograms, never 180 kg), leaves an unusable entry as typed, replaces the kept number when the user
  types again, and clears after Log** → `BodyWeightFieldTests` (`testOpens_empty_inTheSavedUnit_andLogIsOff`,
  `testComma_enablesLog_andLogs80Point5Kg`,
  `testUnusableEntries_cannotLog_andAUnitChangeLeavesThemAsTyped`,
  `testTyped180Lbs_unitChanges_show81Point75Then180_andLogStoresExactly180Lbs`,
  `testTypingAgainAfterAUnitChange_replacesTheKeptNumber`, `testAfterLog_theFieldIsEmpty_andLogIsOff`). On screen →
  `BodyWeightFieldUITests.testTyped180Lbs_unitChangeToKg_logStores180Lbs` (it records the unit and puts it back through
  Settings itself; each unit change goes back to the main screen's Units menu and into Body Weight again, so it also
  shows a typed number surviving the trip). `SettingsBodyWeightView.logWeight()` takes its kilograms only from
  `BodyWeightField.takeKilogramsToLog()`; that the button's wiring does → the UI test above.
- **The four data confirmations — the three restores and "Delete all Coach data?" — are alerts with exactly two
  buttons, Cancel and a red button that names the action ("Restore"; "Undo" on "Undo Last Restore?"; "Delete"), never
  "Continue"; Cancel does nothing**
  → "Restore from a File?": `SettingsScreenshotTests.testRestoreFromFileConfirmDark` (Cancel opens no file picker) and
  `SettingsConfirmAlertUITests.testRestoreFromFileAlert_restoreOpensTheFilePicker` (Restore opens it); "Undo Last
  Restore?" — its message, exactly Cancel and Undo, no button "Restore", and no alert titled "Restore from Last
  Backup?": `SettingsConfirmAlertUITests.testUndoLastRestoreAlert_cancelRunsNothing_undoRunsTheUndo`; "Delete all
  Coach data?": `CoachDataScreenshotTests.testDeleteAllCard_andConfirm` (Cancel deletes no turn) and
  `SettingsCoachScreenUITests.testCoachScreen_fiveGroupsInOrder_theirControls_andTheDeleteAlert`. "Restore from iCloud
  Backup?" → NO GUARD (its row needs a signed-in iCloud account, which the simulator doesn't have). The action button's
  red style → NO GUARD (a UI test cannot read a button's role).
- **The main screen lists its groups and rows in order — General (Units, Appearance, Bar Weight), Workouts (Routines,
  Custom Exercises, Body Weight), Coach (Coach), Health and Privacy (Apple Health, App Lock), Data (Backup and
  Restore), Developer (Developer Tools) — with the General and App Lock footnote lines, none of the old cards' headers
  or labels, and the version line "Priority One Workout {version} ({build})"** →
  `SettingsMainScreenUITests.testMainScreen_groupsAndRowsInOrder_noOldCards_andTheVersionLine`.
- **The row values — a count reads "None", "1", "3"; no weigh-in reads "None" and 80 kg in lbs "176.5 lbs"; the Coach
  spend reads "Paused" at a $0 limit (checked first), "Limit reached" at or over the limit, else "$0.19 of $10"; each
  Health state's value, and only Connected, Not Connected and Off tappable — the Health footnote line for each state,
  and the version line built from the bundle's two fields; the Coach screen's memory count reads "None", "1 fact",
  "3 facts"; the Backup and Restore screen's Undo Last Restore row reads "None yet" and is not tappable with no safety
  copy, and with one reads its date and time (medium date, short time) and is tappable** → `SettingsRowValuesTests`
  (`testCount_zeroIsNone_oneAndThreeAreTheirNumbers`, `testMemoryFacts_zeroIsNone_oneIsOneFact_andThreeIsThreeFacts`,
  `testBodyWeight_noWeighInIsNone_and80KgReads176Point5Lbs`,
  `testCoachSpend_pausedAtAZeroLimit_limitReachedAtOrOverIt_elseSpentOfLimit`,
  `testHealth_eachStatesValue_andOnlyConnectedNotConnectedAndOffAreTappable`,
  `testHealthFootnote_eachStatesLine_andNoneWhileReading`, `testVersionLine_isBuiltFromTheBundlesTwoFields`,
  `testUndoLastRestore_noSafetyCopyIsNoneYetAndNotTappable_aCopyReadsItsDateAndTimeAndIsTappable`). On screen, the row
  is a button with a safety copy seeded → `SettingsBackupScreenUITests` (below) and
  `SettingsConfirmAlertUITests.testUndoLastRestoreAlert_cancelRunsNothing_undoRunsTheUndo`; that with none it is a
  plain row, not a button → NO GUARD on screen (only the value's tappable flag is unit-tested).
- **The Apple Health row, Not Connected (the simulator, `-uitestHealthNotAsked`), reads "Apple Health" and "Not
  Connected", and a tap opens the Health primer ("Not Now" closes it and the row still reads "Not Connected"; the test
  never taps "Continue")** →
  `SettingsMainScreenUITests.testAppleHealthRow_notConnected_readsNotConnected_andATapOpensTheHealthPrimer`. The row's
  colours (primary name, secondary value, system-style chevron, not the accent colour) → NO GUARD (a UI test cannot read
  a colour; the pictures `settings-01-overview-dark` and `settings-02-overview-light` show the row). The Off row on
  screen → NO GUARD (the simulator cannot reach Off; its value and tappable flag are unit-tested above).
- **The Units and Appearance menus write their settings — picking "kg" makes the Units row and the Bar Weight unit read
  "kg", picking "Dark" makes the Appearance row read "Dark", and both survive closing Settings** →
  `SettingsMainScreenUITests.testUnitsAndAppearanceMenus_writeTheirSettings` (it puts both back through the menus);
  `SettingsScreenshotTests.testDarkModePersistence`.
- **The Body Weight screen: the field, Log (disabled until a number is typed), the footnote "No weight logged yet" /
  "Last logged: …" then "Each weigh-in is added to your history."; after Log the footnote updates, the field clears and
  the screen stays open** → `SettingsMainScreenUITests.testBodyWeightScreen_logUpdatesTheFootnote_andTheScreenStaysOpen`.
- **Developer Tools holds AI Provider, API Key, Coach Spend, Coach Feedback and Golden Set, in that order, each tool
  under its header, and the main screen holds none of them** →
  `SettingsMainScreenUITests.testDeveloperTools_holdsTheFiveTools_andTheMainScreenHoldsNone`. **The sixth and last
  group, Test a Failed Save, stands under the Golden Set row, its switch off, with its footnote word for word** →
  `TrustFixesDeveloperFailedSaveUITests.testDeveloperTools_failedSaveGroup_isLast_switchOff_withItsFootnote`
  (`trust-fixes-07-developer-tools-failed-save-dark`).
- **"Fail the next save" fails one save and turns itself off: armed, a set's log, update or delete, Coach's sets card,
  an RIR change, a start, either finish and the save of a recording's note each throw once, store nothing — also after a
  later save — and leave the switch off, and the same write made again is stored; a routine, a routine card and a weigh-in
  are stored and leave it on; a fresh one is off** → `DebugSaveFaultTests`. On screen, with the switch on, Start Workout
  shows "Couldn't start the workout — please try again" and opens no logger, the switch is then off, and the next Start
  opens the logger → `TrustFixesDeveloperFailedSaveUITests.testSwitchOn_startFailsOnce_opensNoLogger_andTheSwitchIsOffAgain`.
- **The AI Provider group comes first, above the API Key header, and the main screen holds none of it; at launch,
  nothing picked, the Provider row reads "Anthropic" and the Model row `claude-sonnet-5-6`; the Provider menu offers
  exactly "OpenAI" then "Anthropic"; after picking "OpenAI" the Model row reads `gpt-5.6-terra`, and after "Anthropic"
  again `claude-sonnet-5-6`; the Model menu offers exactly `claude-sonnet-5-6`, `claude-opus-5-6`,
  `claude-haiku-5-5`, in that order, and no other id; after `claude-opus-5-6`, then "OpenAI", then "Anthropic" again
  it reads `claude-opus-5-6`, and still does after leaving Developer Tools and coming back; the footnote reads exactly
  "Debug builds only. Coach uses this provider and model from your next question.", once** →
  `AIProviderGroupUITests.testAIProviderGroup_menusFollowTheProvider_andRememberTheModel_dark`
  (`settings-32-ai-provider-anthropic-dark`, `settings-33-ai-provider-model-menu-dark`); the launch state, pictured →
  `SettingsScreenshotTests.testDeveloperToolsScreenDark` (`settings-10-developer-tools-dark`); a fresh model showing
  Anthropic and its three models (`testFreshModel_showsAnthropicAndItsThreeModels`), one remembered model per
  provider, a provider pick writing only the provider, the picks landing in the injected store, and the exact footnote
  → `AIProviderChoiceModelTests`.
- **The Golden Set screen's estimate follows the chosen model: at launch, nothing picked, it reads "~$1.44" and "an
  estimated $1.44 total" (claude-sonnet-5-6's list price); after picking "OpenAI" it reads "~$1.62" and "an estimated
  $1.62 total" (gpt-5.6-terra's); the placeholder figure, $1.24, never shows** →
  `AIProviderGoldenSetUITests.testGoldenSetEstimate_followsTheChosenModel`.
- **The API Key group holds two key blocks in order — "OpenAI" (label, `agentKeyStatus`, `agentKeyField` with "Paste
  OpenAI API key", Save, Clear), then "Anthropic" (label, `anthropicKeyStatus`, `anthropicKeyField` with "Paste
  Anthropic API key", Save, Clear) — and one footnote under both; with both empty no Save or Clear is enabled; a save
  in the Anthropic block makes only its line read "API key stored on this device" (OpenAI's still reads "No API key
  stored"), empties the field and shows the value nowhere, and its Clear returns it to "No API key stored"** →
  `AIProviderKeyUITests.testAPIKeyGroup_twoBlocksInOrder_anthropicSaveAndClear_dark`
  (`settings-31-agent-key-anthropic-present-dark`); through spy stores, each block calls only its own store with the
  trimmed value → `AIProviderKeyTests`. **The OpenAI block's three states, the Anthropic block empty in each** →
  `AgentKeyScreenshotTests.testAgentKeySectionStates` (`settings-04-agent-key-empty-dark`,
  `settings-05-agent-key-present-dark`, `settings-06-agent-key-cleared-dark`). **`-uitestClearAgentKey` clears both
  keys, and two saved keys survive a relaunch without it** →
  `AIProviderKeyUITests.testClearAgentKeyArgument_clearsBothKeys`.
- **The Coach screen lists Permissions, Usage, Memory, Conversation and Data, in that order, each header's words, with
  the Workout Data and Health Data switches (labelled, both off on a clean launch) and the Anthropic Permissions
  footnote (nothing picked),
  the headline, the detail line, the "Monthly limit" stepper between the detail line and the Memory header, the Usage
  footnote, "What Coach Remembers" reading "None" on an empty store, the footnote "Coach uses these facts on every
  question.", Clear Conversation, the Conversation footnote, Delete All Coach Data and the Data footnote; Delete All
  Coach Data's alert has exactly Cancel and Delete, and Cancel leaves the Coach screen showing** →
  `SettingsCoachScreenUITests.testCoachScreen_fiveGroupsInOrder_theirControls_andTheDeleteAlert` (it never taps a
  switch, Delete, "Clear" or the stepper).
- **The Permissions group on screen: the first header, above Usage; both switches off; nothing picked, the Anthropic
  footnote exactly; Health Data on shows "Send Health data to AI?" with the Anthropic Health sentence and exactly
  Cancel and Allow — Cancel leaves it off, Allow turns it on; Workout Data on shows "Send workout data to AI?" with the
  Anthropic workout sentence and the same two buttons, and Allow turns it on; Workout Data off goes off with no alert;
  Health Data off shows "Turn Off Health Data?" with its message and exactly Cancel and Turn Off, and Cancel leaves it
  on; with OpenAI picked on Developer Tools the footnote and the Health alert's sentence name OpenAI** →
  `SettingsCoachPermissionsUITests` (`testPermissionsGroup_switchesAndAlerts_dark` — pictures
  `settings-34-coach-permissions-dark`, `settings-35-coach-health-allow-alert-dark`,
  `settings-36-coach-health-off-alert-dark`; `testPermissionsGroup_withOpenAIChosen_namesOpenAI`). It never taps
  Turn Off or "Clear" (the cutoff lives in the simulator's UserDefaults). The red style of Turn Off → NO GUARD (a UI
  test cannot read a button's role).
- **What the switches store: Allow on the Health alert grants Health and nothing for workout; Allow on the workout
  alert grants workout; Workout Data off declines workout, with no alert, and leaves the Health record as it was; Turn
  Off declines Health AND sets the conversation cutoff to now, leaving the workout record; Cancel on any of the three
  alerts changes neither the consent records nor the cutoff; after Turn Off the next turn's loop offers
  `request_health_access` and not `get_readiness`; on the UserDefaults store the switches read the chosen provider's
  records (Health on with OpenAI, Health and Workout off with Anthropic, on again back on OpenAI); the footnote and the
  alerts' words follow the chosen provider — Anthropic's with nothing chosen, OpenAI's once OpenAI is chosen** →
  `CoachHealthPermissionsTests` (through `SettingsCoachPermissionsModel`,
  with an injected cutoff store, clock and provider choice).
- **The main screen's Coach row is redrawn after a limit change or a delete-all on the Coach screen** → NO GUARD.
- **The Backup and Restore screen lists Back Up, Restore and Add Workouts, in that order, each header's words, with the
  rows Back Up to iCloud, the Automatic Backup switch, Export a Backup File, the Include voice recordings switch,
  Restore from iCloud, Restore from a
  File, Undo Last Restore and Add from a Backup File in that order, each plain button's name exactly; signed out of
  iCloud (the simulator) the two iCloud rows are not tappable, the Back Up to iCloud row has no status line, progress
  bar, tick or spinner, and the Back Up footnote is the one text starting "Sign
  into iCloud to back up or restore."; the Restore and Add Workouts footnotes word for word; the Undo row, with a safety
  copy seeded, a button reading "Undo Last Restore" and not "None yet"; and none of the old cards' headers or labels
  ("On This Device", "iCloud", "Export Workout Data", "Import Workout Data", "Back up to iCloud", "Include voice
  recordings in backup", "Last pre-restore backup", "Sign into iCloud to back up", "Sign into iCloud to restore")** →
  `SettingsBackupScreenUITests.testBackupScreen_threeGroupsInOrder_theirRows_theFootnotes_andTheSignedOutICloudRows`.
  Signed out, the Automatic Backup switch is reached in that walk between Back Up to iCloud and Export a Backup File,
  reads off, is not enabled, and no Frequency row exists. Signed in, through the fake status: the Back Up group's order
  and footnote → `SettingsBackupScreenUITests.testAutomaticBackup_offByDefaultWithNoFrequencyRow_turnedOnShowsFrequencyEvery30DaysAndTheFootnoteSentence`
  (below); Restore from iCloud enabled while signed in → NO GUARD (no test reads it enabled; a restore needs a
  signed-in iCloud account).
- **Automatic Backup is off by default, and the Back Up group reads, in order: Back Up to iCloud, Automatic Backup (a
  switch, off), Export a Backup File, Include voice recordings, with no Frequency row; turned on, Frequency appears
  right under the switch reading "Every 30 days"; turned off, it is gone** →
  `SettingsBackupScreenUITests.testAutomaticBackup_offByDefaultWithNoFrequencyRow_turnedOnShowsFrequencyEvery30DaysAndTheFootnoteSentence`
  (through the fake status `-uitestICloudBackupUploaded`; the switch is turned with the shared `setSettingsSwitch`, which
  confirms its result). Every picture that opens the screen through `SettingsScreenshotTests.openBackupScreen(fake:)`
  asserts first that the switch is labelled exactly "Automatic Backup", reads off, is on screen, and that no Frequency
  row exists. A row out of order, a switch on by default or a Frequency row shown while off fails these.
- **The Frequency menu offers exactly "Daily", "Every 7 days", "Every 14 days", "Every 30 days", in that order, default
  "Every 30 days"; a choice shows as the row's value and is kept when the switch is turned off and on and after a
  relaunch** → `AutoBackupSettingsTests.testOptions_areExactlyDailyAnd7And14And30Days_inOrder_andTheDefaultIs30Days`
  (the order and the words); `SettingsBackupScreenUITests.testFrequencyMenu_offersItsFourOptions_andTheChoiceIsKeptThroughOffAndOnAndARelaunch`
  (each option a hittable button, once; each choice read back; kept through off and on and a relaunch with
  `-uitestKeepStore`). The options' order on screen → NO GUARD (the unit test pins the order of the list).
- **The Back Up footnote follows the switch: with Automatic Backup on it ends with " Priority One Workout backs up when
  you open it, once your last backup is older than this — never during a workout."; off, it has no such sentence;
  signed out, the sign-in sentence comes first** → `SettingsRowValuesTests.testBackUpFootnote_endsWithTheAutomaticBackupSentence_onlyWhileTheSwitchIsOn`
  (the four combinations, each whole string); on screen, on and off →
  `SettingsBackupScreenUITests.testAutomaticBackup_offByDefaultWithNoFrequencyRow_turnedOnShowsFrequencyEvery30DaysAndTheFootnoteSentence`;
  signed out with the switch on →
  `SettingsBackupScreenUITests.testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept`.
- **Signed out of iCloud, the Automatic Backup switch and the Frequency row are dimmed and not tappable, and the saved
  switch and frequency are kept** → `SettingsBackupScreenUITests.testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept`
  (launch 1 signed in sets the switch on and "Every 14 days"; launch 2 signed out reads the switch on and not enabled,
  the row "Every 14 days" with no enabled button, a flip attempted three ways changes nothing, a tap on the row opens no
  menu; launch 3 signed in again reads both back, the switch enabled); the dimmed look → NO GUARD (a UI test cannot see
  dimming; the picture `settings-24-backup-automatic-signed-out-dark` shows it). That no automatic backup runs while
  signed out → `AutoBackupScheduleTests.testRunConditions_dueButEachConditionAloneStartsNoBackup` (signed out alone)
  and `AutoBackupTriggerTests.testOpening_readsNothingFromICloud_whileTheSwitchIsOffOrSignedOut` (not even a reading).
- **The switch, the frequency and the day of the last automatic attempt are not in a backup, and a restore or an import
  leaves them as they were** → `AutoBackupSettingsTests.testTheThreePreferences_areNotInABackup_andARestoreOrAnImportLeavesThemAsTheyWere`
  (`payload.json`'s settings hold exactly the three whitelisted keys, its text holds none of the three key names nor their
  values; a restore and an import each apply the whitelisted settings and leave the three preferences). Never add one of
  them to `SettingsBackup`.
- **The UI-test reset removes the three preferences, and only them, on a UI-test launch without `-uitestKeepStore`** →
  `AutoBackupSettingsTests.testUITestReset_removesTheThreePreferences_onlyOnAUITestLaunchWithoutKeepStore` (the reset
  function; DEBUG simulator only). That `store`'s initializer calls it with the process's launch arguments → NO GUARD
  (the static is built once per launch; a test cannot rebuild it). Keep both inside `#if DEBUG && targetEnvironment(simulator)`.
- **Add from a Backup File opens the file picker directly, with no alert** →
  `SettingsBackupScreenUITests.testAddFromABackupFile_opensTheFilePicker`.
- **The Back Up to iCloud row's model is the app's one model, and the iCloud restore's in-flight flag is the main
  screen's state, so a running iCloud backup still shows when the user leaves the Backup and Restore screen, or closes
  Settings and opens it again, and a running restore still shows when the user leaves and comes back to the Backup and
  Restore screen** → for the row's model, a remembered failure still showing after the screen is reopened →
  `SettingsBackupScreenUITests.testBackUp_failureShowsInTheRow_staysUntilTheNextBackup_whichRunsToTheDate_withNoAlert`;
  "Preparing…" still showing, with its spinner and the button not enabled, after Settings is closed and opened again →
  `SettingsBackupScreenUITests.testBackUp_stillShowsPreparing_andCannotBeTapped_afterSettingsIsClosedAndOpenedAgain`;
  the restore's flag → NO GUARD (the restore needs a signed-in iCloud account).
- **One backup model for the whole app: a backup started by the schedule shows "Preparing…" (exactly) in the row, a
  tap on Back Up to iCloud meanwhile starts no second write and asks for no alert, and a start while a backup is built
  or written does nothing, in either order; a backup can start again once the first is over** →
  `ICloudBackupStartTests.testBackupStartedAutomatically_showsPreparing_andATapMeanwhileStartsNoSecondWrite`. That a
  Settings sheet opened during a backup shows it → the UI test above. Only `ICloudBackupRowModel.shared` builds the
  app's model; tests build their own with `init(seams:)` and never touch it.
- **Each start passes the "Include voice recordings" setting, read when the backup starts, to the write, with the
  store it was given, and the model writes nothing to the settings suite** →
  `ICloudBackupStartTests.testEachStart_passesIncludeVoiceRecordingsToTheWrite_asItReadsWhenTheBackupStarts`.
- **The automatic start raises no toast whatever the write throws, and leaves the row as after a tap (not signed in
  and unavailable remember nothing; any other failure shows "Couldn't back up" and is remembered); the tap still asks
  for its two alerts and raises no toast either** →
  `ICloudBackupStartTests.testAutomaticBackup_raisesNoToast_whateverTheWriteThrows_andTheTapStillAsksForItsAlerts`.
- **The due rule: no copy → due; a copy fully uploaded, uploading or waiting → due when made the frequency's number of
  calendar days or more before today (1, 7, 14, 30), whatever its upload flags; a remembered failure of any of the
  three kinds → due only when no automatic attempt was made today, whatever the copy; unavailable → not due, also with
  a remembered failure; the day key is the calendar's day, zero-padded** →
  `AutoBackupScheduleTests.testDueRule_noCopy_aCopyByCalendarDays_aRememberedFailureOncePerDay_andUnavailable` (a fixed
  clock and a gregorian calendar in "Asia/Kathmandu"; each frequency and each kind of copy at 23:59 / 00:01 day
  boundaries, so 24-hour spans or another time zone give a different answer).
- **The run conditions: due, but the switch off, signed out, a workout in progress, a backup already running, a
  Restore from iCloud in progress, or no workout in the store → no backup, each alone** →
  `AutoBackupScheduleTests.testRunConditions_dueButEachConditionAloneStartsNoBackup`.
- **A Restore from iCloud in progress starts no automatic backup, from an opening or the switch, until it ends** →
  `AutoBackupTriggerTests.testRestoreFromICloudInProgress_startsNoBackup_untilItEnds`. That the Backup and Restore
  screen calls `restoreBegan()` and `restoreEnded()` at the confirmation, on Cancel and around its restore → NO GUARD
  (a restore needs a signed-in iCloud account, which the simulator doesn't have, and a UI test of the confirmation
  would have to reach it inside the opening's 5 seconds).
- **Two Restores from iCloud in progress: one ending starts no automatic backup until both have ended; the count never
  goes below zero** → `AutoBackupTriggerTests.testTwoRestoresFromICloud_oneEnding_startsNoBackup_untilBothHaveEnded`.
- **A Restore from iCloud begun during the opening's delay starts no automatic backup — the hold is read just before
  the start, never earlier** →
  `AutoBackupTriggerTests.testRestoreFromICloudBegunDuringTheDelay_startsNoBackup_theHoldIsReadJustBeforeTheStart`.
- **The opening: becoming active, unlocked, with a backup due starts exactly one backup after the 5-second delay and
  records today as the last attempt; leaving the foreground (`.inactive`, `.background`) or locking during the delay
  starts none and reads nothing from iCloud; with the lock showing the delay starts only once unlocked; a second
  opening while a backup runs starts no second backup and records no attempt** → `AutoBackupTriggerTests`
  (`testOpening_startsOneBackupAfterTheDelay_andRecordsTodayAsTheLastAttempt`,
  `testOpening_leavingTheForegroundOrLockingDuringTheDelay_startsNoBackup`,
  `testOpening_whileTheLockShows_theDelayStartsOnlyOnceUnlocked`,
  `testSecondOpening_whileABackupRuns_startsNoSecondBackup_andRecordsNoAttempt`). The app's trigger's own seams (the
  real sleep, `AppLock.shared`) are built in no unit test; the real delay runs in the opening's UI test (below), which
  allows it 30 seconds; that it waits at least 5 → NO GUARD.
- **The switch off or signed out: the trigger asks iCloud for nothing** →
  `AutoBackupTriggerTests.testOpening_readsNothingFromICloud_whileTheSwitchIsOffOrSignedOut`.
- **Turning the switch on with a backup due starts one at once, with no delay; with none due, none** →
  `AutoBackupTriggerTests.testSwitchTurnedOn_startsOneBackupAtOnceWhenDue_andNoneWhenNotDue`.
- **The empty-FitLog guard: with no workout session in the store, neither an opening nor the switch starts an
  automatic backup, and no toast or row change follows; one finished workout lets the next opening start one; a
  workout deleted during the delay leaves none (the store is read just before the start); a tap with an empty store
  still writes** → `AutoBackupTriggerTests`
  (`testEmptyStore_noAutomaticBackupFromTheOpeningOrTheSwitch_oneWorkoutStartsOne_andATapStillWrites`,
  `testWorkoutDeletedDuringTheDelay_startsNoBackup_theStoreIsReadJustBeforeTheStart`). Never put this guard in
  `ICloudBackupRowModel`: the tap must stay unguarded. That a store read which throws answers on the no-backup side →
  NO GUARD (an in-memory store's count does not throw on demand).
- **A workout in progress (a session with status "active") starts no automatic backup until it is finished** →
  `AutoBackupTriggerTests.testWorkoutInProgress_startsNoBackup_untilItIsFinished`.
- **The wiring: the Automatic Backup switch turned on starts the backup from the screen, and opening FitLog with the
  switch on and a backup due starts one, shown as "Preparing…", with no alert** →
  `SettingsBackupScreenUITests.testAutomaticBackup_turnedOnWithABackupDue_showsPreparingAtOnce` and
  `SettingsBackupScreenUITests.testAutomaticBackup_onAndDue_openingFitLogStartsABackup_shownAsPreparing` (through the
  fake status; the first turns the switch on only after it has waited out the opening's check with the switch off,
  asserting the row never read "Preparing…" meanwhile; the second's first launch reads the copy's date with the switch
  on and nothing due). That a return
  from the background or an unlock starts the check in the app (not the trigger alone) → NO GUARD (no UI test sends
  FitLog to the background and brings it back, and none turns the Face ID lock on).
- **The five result alerts are the main screen's state (`SettingsBackupOutcome`) and present on Settings'
  NavigationStack (`SettingsBackupOutcomeAlerts`), so they show after the user left the Backup and Restore screen** →
  NO GUARD (it needs a signed-in iCloud account).
- **The main screen's Backup and Restore row value — "Today", "Yesterday" or the short date ("Mar 10") for a fully
  uploaded copy by calendar days, "Not backed up yet", "Uploading…" (never a percentage), "Waiting to upload", exactly
  "iCloud Full" (orange words, `.warning`) for the iCloud-full failure — never the mark, never "iCloud full" or "iCloud
  is full" — and the "!" with the VoiceOver label "Last backup failed" for the upload error and the backup that could
  not be made — never "iCloud Full" — a remembered upload failure while the copy is not fully uploaded, then "Today"
  once it is — "Preparing…" (the last character U+2026) while a backup is built, during
  the tick the copy's own date exactly as `.lastBackedUp` with the same date reads (never "Backed up"), and in the
  three states with no status line exactly "iCloud Off" (`.iCloudOff`), "Checking…" (`.checking`, the last character
  U+2026) and "Unavailable" (`.unavailable`) — text, never the "!", never "iCloud off", "Checking..." or "Not
  Available"; the row always has a value** →
  `SettingsRowValuesTests`
  (`testBackup_eachStatesValue_todayYesterdayAndTheShortDate_neverAPercentage`,
  `testBackup_whileABackupIsBuilt_readsPreparingWithTheEllipsis`,
  `testBackup_duringTheTick_isTheCopysOwnDate_exactlyAsLastBackedUp`,
  `testBackup_throughTheRowsModel_followsTheICloudCopy_andARememberedFailureIsTheMark` — no usable answer reads
  "Unavailable", also with a remembered upload failure); the three grey values exactly, and none of the wrong texts
  or the mark →
  `SettingsBackupRowValueTests.testBackup_theThreeGreyValues_iCloudOff_checkingWithTheEllipsis_andUnavailable_exactly`;
  through the model — signed out → "iCloud Off" before and after a refresh, also with a remembered failure of each
  kind → `SettingsBackupRowValueTests.testThroughTheModel_signedOut_isICloudOff_beforeAndAfterARefresh_evenWithARememberedFailure`;
  signed in → "Checking…" before the first reading, then the reading's value ("Not backed up yet", "Today") →
  `SettingsBackupRowValueTests.testThroughTheModel_signedIn_isCheckingBeforeTheFirstReading_thenTheReadingsValue`;
  signed in with no usable answer → "Unavailable", also with a remembered failure of each kind, never the mark and
  never "iCloud Full" →
  `SettingsBackupRowValueTests.testThroughTheModel_signedInWithNoUsableAnswer_isUnavailable_evenWithEachRememberedFailure`;
  iCloud full exactly `.warning("iCloud Full")` (not the mark, not "iCloud full", "iCloud is full" or grey text), the
  upload error and the backup that could not be made the mark (not "iCloud Full"), the mark "!" and its label "Last
  backup failed" →
  `SettingsBackupRowValueTests.testBackup_iCloudFull_isTheWarningICloudFull_exactly_andTheOtherFailuresKeepTheMark`;
  through the model, "iCloud Full" from a reading of a copy not fully uploaded that carries iCloud full (and remembered
  under `failureKey`), still "iCloud Full" after a relaunch's first reading, "Preparing…" from the next backup's start →
  `SettingsBackupRowValueTests.testThroughTheModel_iCloudFull_isRemembered_outlivesARelaunch_andTheNextBackupsStartIsPreparing`,
  and with iCloud full remembered a fully uploaded reading → the copy's date ("Today"), the stored failure gone →
  `SettingsBackupRowValueTests.testThroughTheModel_iCloudFullRemembered_aFullyUploadedReading_isTheCopysDate_andClearsIt`;
  "Preparing…" while the write runs, the tick carrying EXACTLY the reading's copy date for its one 3-second wait, the
  same value after it →
  `ICloudBackupRowModelTests.testBackUp_theMainRowsValue_preparing_thenTheTickCarriesTheReadingsCopyDate_thenTheSameValue`
  (and the three tick entries of `ICloudBackupRowModelTests` assert `.backedUp(madeAt)` exactly); the status line still
  "Backed up" during the tick, whatever the date → `ICloudBackupRowTests.testText_eachState_wordForWord_todayYesterdayAndEarlier`.
  On screen, through the fake
  status or none, the ten `SettingsScreenshotTests` below (`testMainBackupRowTodayDark` and the nine after it — the
  upload error through `-uitestICloudBackupUploadError` showing the mark, read as "Last backup failed" →
  `testMainBackupRowFailedDark`; iCloud full through `-uitestICloudBackupFull` reading "iCloud Full", the row's text
  without "Last backup failed" and no element so labelled in the row → `testMainBackupRowICloudFullDark`), a failed
  backup showing the mark and the next backup taking the row to "Today", with no alert →
  `SettingsMainScreenUITests.testBackupRow_aFailureShowsTheMark_andTheRowFollowsTheNextBackupToToday`, and the row
  reading "Today" during the tick while the Backup and Restore screen still reads "Backed up" with the tick →
  `SettingsMainScreenUITests.testBackupRow_duringTheTick_readsToday_andTheBackupScreenStillReadsBackedUp`. Signed out (the
  simulator without the fake status), exactly "iCloud Off" →
  `SettingsMainScreenUITests.testMainScreen_groupsAndRowsInOrder_noOldCards_andTheVersionLine` and
  `SettingsScreenshotTests.testMainBackupRowICloudOffDark`; "Checking…" through `-uitestICloudBackupChecking` →
  `SettingsScreenshotTests.testMainBackupRowCheckingDark`; "Unavailable" through `-uitestICloudBackupNoAnswer`, and the
  Backup and Restore screen then showing the Back Up to iCloud row with no status line →
  `SettingsScreenshotTests.testMainBackupRowUnavailableDark`. The mark's orange, the orange of "iCloud Full" and the
  three values' grey → NO GUARD (a UI test cannot read a colour; the pictures `settings-21-main-backup-failed-dark`,
  `settings-29-main-backup-icloud-full-dark`, `settings-26-main-backup-icloud-off-dark`,
  `settings-27-main-backup-checking-dark` and `settings-28-main-backup-unavailable-dark` show them).
- **Developer Tools — its group, its row and its screen — is compiled in Debug builds only** → NO GUARD (the gate
  builds Debug); keep `SettingsDeveloperToolsView.swift`, `SettingsDeveloperFailedSaveSection.swift` and
  `DebugSaveFault.swift` wholly inside `#if DEBUG`, and the Developer group too; each use of `DebugSaveFault` outside
  them (`WriteCommandExecutor`, `VoiceNoteCapture`) sits in its own `#if DEBUG`.
- **Coach spend reads at each turn's own model's list price on every surface — with `-uitestSeedAgentSpend` the
  Coach row shows "$0.26 of $10" (never the placeholder's "$0.19") and the Usage headline reads exactly "About $0.26
  of $10 used this month"; Coach Spend's "Last turn" is that turn's own price, its month total reads 69,400 tokens
  across 3 turns, and its last line is exactly the new sentence, once, with no "Prices are placeholders"** →
  `AIProviderSpendUITests.testSeededSpend_coachRowAndHeadline_atListPrices`,
  `AIProviderSpendUITests.testCoachSpendGroup_listPricesAndTheNewSentence_dark`
  (`settings-30-developer-tools-coach-spend-dark`); the meter's arithmetic → `AIProviderPricesTests`
  (`docs/features/agent-layer.md` "Rules for changing it").
- **The Settings screens** → `SettingsScreenshotTests` (`testSettingsLayout`, `testDarkModePersistence` — the two
  overview tests assert, before their shots, that the Apple Health row is on screen and reads "Not Connected" —
  `testBackupDataCardDark` — the top of the Backup and Restore screen, its Back Up and Restore groups and their
  footnotes, without scrolling, the Automatic Backup switch among the rows (off, not enabled signed out) —
  `testCoachUsageCardDark` — the top of the Coach screen: the Permissions header and both switches, then the Usage
  header and headline in frame (`settings-07-coach-usage-dark`), the rest of the Usage group and the Memory group
  checked after the picture — `testRestoreFromFileConfirmDark` — "Restore from a File?"
  over the Backup and Restore screen — `testBodyWeightScreenDark`, `testDeveloperToolsScreenDark` — at the top of
  Developer Tools, the AI Provider header, the Provider menu reading "Anthropic" and the Model menu reading
  `claude-sonnet-5-6` (nothing picked: the default), and the API Key header in frame, both key fields there and both
  keys empty;
  `settings-10-developer-tools-dark` —
  and the Back Up to
  iCloud row's states through the fake status, each asserting first (`openBackupScreen(fake:)`) the button's exact
  label, the Automatic Backup switch (labelled exactly "Automatic Backup", off, on screen, with no Frequency row), the
  Back Up footnote and that what it names is on screen: `testBackupPreparingDark` ("Preparing…", the spinner, the button not tappable;
  `settings-11-backup-preparing-dark`), `testBackupUploadingDark` ("Uploading… 40%", the bar labelled "Uploading, 40
  percent"; `settings-12-backup-uploading-dark`), `testBackupBackedUpDark` ("Backed up", the tick labelled "Backed up";
  `settings-13-backup-backed-up-dark`), `testBackupLastBackedUpDark` ("Last backed up: Today at …", no tick, no bar;
  `settings-14-backup-last-backed-up-dark`), `testBackupWaitingToUploadDark` ("Waiting to upload";
  `settings-15-backup-waiting-dark`), `testBackupFailedDark` (the iCloud-full failure;
  `settings-16-backup-failed-dark`), and the main screen's Backup and Restore row through the same fake status (or
  none, signed out), each
  asserting first the row's value through `assertSettingsBackupRow`, the bar "Settings" and the "Data" header on screen:
  `testMainBackupRowTodayDark` ("Today"; `settings-17-main-backup-today-dark`), `testMainBackupRowNotBackedUpDark`
  ("Not backed up yet"; `settings-18-main-backup-not-backed-up-dark`), `testMainBackupRowUploadingDark` ("Uploading…",
  no "%" and no "40"; `settings-19-main-backup-uploading-dark`), `testMainBackupRowWaitingDark` ("Waiting to upload";
  `settings-20-main-backup-waiting-dark`), `testMainBackupRowFailedDark` (`-uitestICloudBackupUploadError`: the "!",
  read as "Last backup failed"; `settings-21-main-backup-failed-dark`), `testMainBackupRowICloudFullDark`
  (`-uitestICloudBackupFull`: "iCloud Full", and not "Last backup failed"; `settings-29-main-backup-icloud-full-dark`),
  `testMainBackupRowPreparingDark` ("Not backed up yet", then Back Up to iCloud
  tapped on the Backup and Restore screen, its status "Preparing…", and back on the main screen the row reads
  "Preparing…"; `settings-25-main-backup-preparing-dark`), `testMainBackupRowICloudOffDark` (no fake status, signed
  out: "iCloud Off"; `settings-26-main-backup-icloud-off-dark`), `testMainBackupRowCheckingDark`
  (`-uitestICloudBackupChecking`: "Checking…"; `settings-27-main-backup-checking-dark`),
  `testMainBackupRowUnavailableDark` (`-uitestICloudBackupNoAnswer`: "Unavailable";
  `settings-28-main-backup-unavailable-dark`, taken on the main screen; then the Backup and Restore screen opened, the
  Back Up to iCloud row there and, after a moment's wait, no status line), and Automatic Backup through the same fake status, each reached with the
  shared `setSettingsSwitch`: `testBackupAutomaticOnDark` (the switch on, the Frequency row reading "Every 30 days", the
  footnote with the automatic sentence; `settings-22-backup-automatic-on-dark`), `testBackupFrequencyMenuDark` (the
  menu open with its four options, then closed by choosing "Every 30 days"; `settings-23-backup-frequency-menu-dark`)
  and `testBackupAutomaticSignedOutDark` (relaunched signed out, the switch on and dimmed, the Frequency row reading
  "Every 30 days" and dimmed, Back Up to iCloud dimmed, the footnote with the sign-in sentence first and the automatic
  sentence last; `settings-24-backup-automatic-signed-out-dark`), …), `AgentKeyScreenshotTests`, `AIProviderKeyUITests`
  (`settings-31-agent-key-anthropic-present-dark`), `AIProviderGroupUITests` (`settings-32-ai-provider-anthropic-dark`,
  `settings-33-ai-provider-model-menu-dark`), `SettingsCoachPermissionsUITests` (`settings-34-coach-permissions-dark`,
  `settings-35-coach-health-allow-alert-dark`, `settings-36-coach-health-off-alert-dark`),
  `FeedbackExportScreenshotTests`,
  `CoachDataScreenshotTests`, `AgentMemoryScreenshotTests`, `CustomExercisesScreenshotTests`; regenerated with
  `scripts/regen-screenshots.sh`. Any screenshot target is brought fully into view with the shared
  `ScreenshotVisibility.scrollUntilFullyVisible`. The shared Settings helpers (opening Settings, a row's text and
  value, picking from a menu row, opening and leaving a pushed screen, walking a list in order) are in
  `FitLogUITests/ScreenshotVisibility.swift`, which also holds the shared switch helpers: `readSettingsSwitch` (a switch's
  value "1" or "0" as on or off; fails on no such switch or another value), `setSettingsSwitch` (up to three different
  tries, each followed by a 4-second wait for the value, re-read before the next try; fails with every try's note) and
  `attemptSettingsSwitchFlip` (the same three ways, a second apart, asserting nothing — for a switch that must not
  change), and `openSettingsMenu` (opens a row's inline menu and waits for an option to be a hittable button).

## Known issues

- A failed export shows no message (`SettingsBackupView.exportWorkouts`, `try?`). → roadmap: (bv)
- An iCloud backup that fails after building its package leaves `tmp/FitLogBackup.fitlogbackup`; the temp sweep
  deliberately doesn't match that name. → roadmap: (cg)
- Code comments citing old facts or section names (in `BackupService`, `SettingsView` and `BackupCouplingGuardTests`;
  the list is in the follow-up). → roadmap: (dh)
- A device with a store set aside by a recovery from before the recordings list existed (before 2026-10-19) has no
  list for it, so every restore there removes no old recording and replaces none: a backup recording whose name is
  already on the device keeps the device's take, logged only (`docs/features/voice-notes.md` Known issues). → roadmap:
  (fv)
- A crash between a restore's safety copy and its save leaves that copy under its pending name, kept and untrusted
  (it may be the only copy of the user's pre-restore data): the app never shows it, never offers it to the undo, and
  never deletes it, so it takes space and stays in device backups until it is discarded by hand. Likewise a copy whose
  saved restore couldn't give it the trusted name. → roadmap: (fv), the planned Settings action to discard recovered
  data.

## History

The original doc, verbatim and not authoritative: `docs/archive/features/settings-export-2026-10-14.md` — including the
build-by-build notes, the CRUD-toast rollout, the screenshot list and the rejected Google Drive transport. The why
behind every decision above is in `docs/decisions.md`. No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| "Error surfacing" — Toast host = a UIWindow-level passthrough overlay (Build 3, LOCKED) | SE1 |
| "Error surfacing" — Standard call-site pattern (LOCKED convention) | SE2 |
| "Error surfacing" — Classification rule (STANDING convention) | SE3 (the decision: CLAUDE.md Conventions "CRUD-failure surfacing (LOCKED)") |
| "Restore-replace" — ONE `.fileImporter`, mode-keyed (LOCKED) | SE4 |
| "Backup coupling guard" — THE RULE (LOCKED) | SE5 |
| "iCloud backup" — iCloud Documents, NOT CloudKit (LOCKED) | SE6 |
| "Restore-replace" — Pre-restore seatbelt (MANDATORY) | SE7 (promoted to a lock 2026-10-14) |
| "Restore-replace" — validate-before-clear; 4.0 container only; order | Current behaviour "Restore-replace"; Rules for changing it |
| "Restore from iCloud" — IC3 download-gate (MANDATORY) | SE8 (promoted to a lock 2026-10-14) |
| IC1, IC2, IC4, IC5, IC6, IC7, IC10 | Current behaviour "iCloud backup and restore" (each named there) |
| U1, U2, U3, U4, U5, U6, U7 (the undo) | Current behaviour "Last pre-restore backup line" |
| "Security review #5" (the audio filename guard on import and restore) | `docs/features/voice-notes.md` VN3; `docs/security.md` (review #5); Current behaviour "Export / import" |
| B1, B2, B2.1 (backup builds) | Current behaviour "Export / import", "Restore-replace", "Last pre-restore backup line" |
| "App structure (UI note)" — five slots, "Stats", the Coach slot | `docs/features/coach.md` C2 (five slots, "Stats"), C1 (the Coach slot); AppShellModel/AppTab; `docs/features/analytics.md` |
| "Settings items" — Bar weight; "LG17" | Current behaviour "The Settings screen"; `docs/features/logger.md` LG17 |
| "Settings items" — Units; "Architecture decision #4" | Current behaviour "The Settings screen"; CLAUDE.md architecture #4 |
| "Settings items" — Apple Health card | `docs/features/healthkit.md` (its states); its place → Current behaviour "The Settings screen" |
| "Settings items" — Exercises card | `docs/features/exercise-catalog.md`; its place → Current behaviour |
| "Settings items" — App Lock toggle | Current behaviour "The Settings screen" (the App Lock row); its rules → `docs/features/app-lock.md` (AK1, AK8, AK9) |
| "Settings items" — Coach Usage card ("C7", the cap) | Current behaviour "The Settings screen"; `docs/features/agent-layer.md` "Consent and spend"; `docs/features/coach.md` C7 |
| "Settings items" — Coach Memory card ("#17") | Current behaviour "The Settings screen"; the memory itself → `docs/features/agent-layer.md` "Memory" |
| "Settings items" — Coach Conversation card ("C13", "LOCKED #4") | `docs/features/coach.md` C13; "LOCKED #4" → `docs/features/agent-layer.md` A44 (formerly #4) |
| "Settings items" — Coach Data card | `docs/features/agent-layer.md` A44, "Turn log, retention and delete-all" |
| "Settings items" — Coach Spend, Coach Feedback ("#18"), Agent API Key · DEBUG | Current behaviour "The Settings screen" (the Developer Tools screen); their mechanisms → `docs/features/agent-layer.md` ("Consent and spend", "Evaluation", "Provider") |
| "Settings items" — Data area = two grouped cards; the "Restore from a File" rename | Current behaviour "The Settings screen" |
| "Agent access (Phase 5.2 Build 7c)" | `docs/features/agent-layer.md` "Read tools" |
| "Error surfacing" — two surfaces | Current behaviour "Error surfacing" |
| "Error surfacing" — toast-host detail; "AK5, AK10" (the lock window) | SE1; Current behaviour "Error surfacing"; `docs/features/app-lock.md` AK5, AK10 |
| "Error surfacing" — Rollout COMPLETE (Build 2), the site counts | retired — fulfilled (2026-08-05; every site converted; the per-screen sites are each screen's doc) |
| "Export / import" — container, payload, audio opt-in, import, back-compat, audio safety, settings overwrite; "HI6" | Current behaviour "Export / import"; `docs/features/history.md` HI6 |
| "Restore-replace" — import vs restore; confirm UX; failures | Current behaviour "Restore-replace" |
| "Last pre-restore backup line" | Current behaviour "Last pre-restore backup line" |
| "Temporary files" | Current behaviour "Temporary files" |
| "Backup coupling guard + store-schema stamp" (Build 0) | SE5; Current behaviour "The coupling guard and the store-schema stamp" |
| — "v9 load mode in `SetBackup`" | `docs/features/load-model.md`; Current behaviour "Export / import" |
| — "v10 custom exercises in the payload" | Current behaviour "Export / import" |
| — "v12 agent memory in the payload" | Current behaviour "Export / import"; `docs/features/agent-layer.md` "Memory" |
| — "Store-schema stamp" | Current behaviour "The coupling guard and the store-schema stamp" |
| "iCloud backup (write + restore)" — transport helper, surfacing | Current behaviour "iCloud backup and restore" |
| — "Tier-2 device-only" | `docs/device-signoff.md` |
| — "Superseded: Google Drive was REJECTED" | `docs/decisions.md` "2026-08-08 — v2 Phase 3 (Security & Backup) CLOSE" |
| "Screenshots (simulator, dark)" | Rules for changing it (the screenshot suites) |
