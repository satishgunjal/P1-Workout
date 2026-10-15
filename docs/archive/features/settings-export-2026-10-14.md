# Settings & export/import

Authoritative reference for the Settings screen, backup/import, units, and the
remaining app-wide UI notes. Read before touching Settings, backup/import, or
units.

## App structure (UI note)
- **5 tab slots (Today/History/Progress/**Stats**/Coach) + gear (Settings).** (Analytics tab added in
  Phase 1, 2026-07-25; the fifth slot added in Phase 5.2 Build 2a, 2026-08-20.)
- **Analytics is DISPLAYED as "Stats"** — a tab-label string only. The view, its file name, its
  screenshots, and `docs/features/analytics.md` all keep the Analytics name.
- **The Coach slot is NOT a tab destination.** Selecting it presents a full-screen COVER and the selected
  tab never changes, so closing returns the user to the tab they came from (coach.md C1). Only four
  slots are real destinations. Owner doc: `docs/features/coach.md`.

## Settings items
- **Bar weight** (`barWeightKg`, US default 45 lb ≈ 20.41 kg): stored setting whose value appears in the logger's STATIC "enter total incl. bar" reminder — there is NO per-side calculation (see docs/features/logger.md LG17). Bar weight is never auto-added to what the user enters; user logs the **total** for barbell lifts.
- **Units:** internal unit is kg (see Architecture decision #4 in CLAUDE.md); display converts to lbs at the view layer only.
- **Apple Health card** (v2 Phase 2, shipped): a per-access-state entry point (Connect → primer / Connected → Readiness detail / access-off → iOS Settings) inserted between the Profile and Data cards. See docs/features/healthkit.md ("Stage 5"). (Superseded the earlier v1 "Connect Apple Health" placeholder note.)
- **Exercises card** (v2 Phase 4 Build 3c, shipped): an "Exercises" grouped card placed right AFTER
  Routines (card order: Display · Profile · Security · Routines · **Exercises** · Apple Health · Data)
  → pushes `CustomExercisesView` (custom-exercise CRUD). Subtitle mirrors the ROUTINES count
  convention. Owner doc: docs/features/exercise-catalog.md.
- **App Lock toggle** (v2 Phase 3, shipped): a **Security** card with a single "App Lock" toggle (`@AppStorage(UserDefaultsKeys.lockEnabled)`, default off) that turns on the opt-in Face ID / passcode app-lock. The toggle NEVER writes the flag directly — it routes through `AppLock.setEnabled`, which requires a successful auth (and, when enabling, an enrolled passcode; otherwise a "Passcode Required" warning and the toggle stays off). See docs/features/app-lock.md.
- **Coach Usage card (v2 Phase 5.2 Build 4, shipped) — the agent's spend allowance (agent-layer "Consent and spend").**
  A release-visible card BELOW the Data area: a plain-language headline ("About $0.19 of $10 used this
  month"), a progress bar, a one-line detail ("3 questions · $9.81 left"), a **Stepper** that sets the
  operator's monthly ceiling ($0–$200 in $5 steps), and the honest-framing caption. When the ceiling is
  reached the card adds a line saying so.
  - **WHY IT LIVES HERE AND NOT IN COACH.** Coach has exactly two controls (coach.md C7) and its conversation
    area must not compete with the answer; an allowance is a standing fact checked occasionally, which is
    what Settings is for. Coach mentions spend on exactly one path: the send the cap blocked.
  - **PLAIN LANGUAGE, NOT RAW TOKENS.** Money and question counts here; token counts live in the
    DEBUG-only card below. **Every figure is COMPUTED** from `AgentTurn.inputTokens`/`outputTokens`/
    `reasoningTokens` × the prices in `AgentConfiguration` — no cost is ever stored.
  - **THE CAP IS NOT ENFORCEABLE, and the card says so.** Reinstalling or clearing data resets it. It is
    a guardrail against the operator's own runaway session, not a security control; real enforcement is
    the server proxy at release-readiness. `$0` is a legitimate setting and means Coach is paused.
  - The Stepper writes `UserDefaultsKeys.agentMonthlyCapUSD` through `@AppStorage` — the SAME key
    `UserDefaultsAgentSpendCapStore` reads, so there is one source of truth. Owner doc for the mechanism:
    `docs/features/agent-layer.md` ("Consent and spend").
- **Coach Memory card (v2 Phase 5.2 Build 9a, shipped) — the agent's durable memory (agent-layer "Memory").**
  A grouped card placed right AFTER Coach Usage (release card order below), pushing `AgentMemoryView`
  (view/add/edit/delete stored facts). Subtitle mirrors the Routines/Exercises count convention ("N stored
  facts" / "Facts Coach uses on every question"). **WHY visible + deletable:** a stored fact reaches every
  prompt, so a wrong one must have an escape (#17). Adding from Settings is an EXPLICIT user statement
  (`.userStated`); provenance is NOT shown in 9a (uniform until the 9b proposal card). The list follows the
  rating-control write-then-UI discipline (a failed write toasts and leaves the list unchanged), NOT a
  `@Query`. Owner doc: `docs/features/agent-layer.md` ("Memory").
- **Coach Conversation card (v2 Phase 5.2 Build 9a, shipped) — Clear Conversation (coach.md C13).** A single
  destructive **Clear Conversation** button + honest caption, below Coach Memory. It records a CUTOFF
  timestamp (`ConversationCutoffStore`, key `agentConversationCutoff`) that hides older turns from BOTH the
  Coach thread and the prompt window — it **deletes nothing** (LOCKED #4). A confirmation says the
  conversation is hidden, not deleted, and can't be un-cleared here. Lives in Settings, not Coach (coach.md C13).
  Owner doc: `docs/features/coach.md` (C13, "Clear Conversation"); the shared visibility predicate is
  `docs/features/agent-layer.md` ("Conversation history and the cutoff").
- **Coach Data card (v2 Phase 5.2 Build 9d; scope revised 9d-fix) — Delete All Coach Data (agent-layer "Turn log, retention and delete-all").**
  A destructive **Delete All Coach Data** button placed right AFTER Coach Conversation, with a
  deliberate-action confirm (the restore pattern) whose copy NAMES what goes: the Coach **conversation
  history** and any saved **diagnostic (golden-run) files** (plus the Clear Conversation cutoff, coach.md C13). **It KEEPS the stored
  memory facts** (delete those individually in Coach Memory — the 9d-fix reversal, so "clear my chat history"
  doesn't wipe training preferences), consent, the spend cap, and the debug API key. Unlike Clear
  Conversation (which only HIDES), this REMOVES — the promise that made delete-all required. Irreversible.
  **The confirmation also discloses that deleting the conversation resets this month's Coach usage figure**
  (9d-fix 2 — usage is calculated from the deleted turns; the design session accepted the reset and chose to
  DISCLOSE it rather than store a period total). Plain language, one line, dialog only — the card caption
  does not mention usage. A failed wipe is USER DATA (toast + log, no success reported), via `CoachDataModel`.
  Owner doc: `docs/features/agent-layer.md` ("Turn log, retention and delete-all"; A44).
- **Coach Spend · DEBUG (v2 Phase 5.2 Build 4) — `#if DEBUG` ONLY.** The per-turn estimate: last turn's
  cost plus its input/output/**reasoning** token split, and the month's token total. **WHY per-turn:** a
  monthly total says an expensive question happened sometime in the last four weeks; this says it was the
  one just asked, while the operator still remembers asking it. Reasoning tokens are billed and invisible
  and are included — a figure that drops them is not a spend figure.
- **Coach Feedback · DEBUG (v2 Phase 5.2 Build 10) — `#if DEBUG` ONLY, compiled out of release.** A
  card in the DEBUG agent group (after Coach Spend and Golden Set, before the API-key card) that exports
  the Coach turn log (agent-layer "Evaluation") as a readable markdown file via the SAME share-sheet path as the
  backup export. Shows a summary line ("N turns logged · N unrated · N made no tool call"), a rating
  filter (All / Rated / Thumbs up / Thumbs down / Unrated — **default All**), a date filter (All time /
  30 days / 7 days), an optional prompt-version filter, and an **Export feedback…** button. **WHY DEBUG,
  not release:** the turn log is DIAGNOSTIC data (which is exactly why it is excluded from backup), and
  the export dumps raw tool-call JSON / token counts / model ids — a developer / design-session artifact
  (#18's purpose is closing the learning loop into the next build), not an end-user feature. It is the
  ONLY path off the device for the turn log, and 11b (golden-set population) consumes it. Owner doc:
  `docs/features/agent-layer.md` ("Evaluation").
- **Agent API Key · DEBUG (v2 Phase 5.1 Build H) — `#if DEBUG` ONLY, compiled out of release.** A
  card at the BOTTOM of Settings for putting the OpenAI API key on the device during development. A
  `SecureField` to paste, a **Save** (replaces any existing key), a **Clear** (removes it), and a
  presence status line ("API key stored on this device" / "No API key stored"). The stored key is
  **NEVER displayed** (not even masked), never logged, never in an error message. It writes the SAME
  Keychain generic-password item `KeychainKeyProvider` reads — identifiers in `Agent/KeyProvider.swift`
  `AgentKeychain`: **service `com.satish.FitLog.agent`, account `openai-api-key`** — with accessibility
  **`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`** (available after first unlock, THIS DEVICE
  ONLY, never iCloud-synced). Implemented in `Agent/AgentKeyDebugStore.swift` (all `#if DEBUG`:
  `AgentKeyStore` / `KeychainAgentKeyStore` / `AgentKeyDebugModel`). **Release uses a server proxy, not
  this** — the debug entry is a developer convenience only. Owner doc for the agent layer:
  docs/features/agent-layer.md ("Provider" — the key).
- **Data area = TWO grouped cards (Phase 3 cleanup, wording-only).** The former single "Data" card is split into two section-headers so LOCAL vs iCLOUD is unambiguous (a user could not tell "Restore from a File" from "Restore from iCloud" when both sat unlabeled in one card):
  - **"On This Device"** — *Export Workout Data*, *Import Workout Data*, *Restore from a File* (the renamed local restore), the *Include voice recordings in backup* toggle (governs what ANY backup this app writes contains, so it lives with the local backup controls), and the read-only *Last pre-restore backup* line (a LOCAL on-device snapshot).
  - **"iCloud"** — *Back up to iCloud*, *Restore from iCloud* (both availability-gated).
  - `dataSection` now returns a `VStack(spacing: 20)` of `onThisDeviceCard` + `iCloudCard`; the iCloud rows stay in `iCloudBackupRow`/`iCloudRestoreRow`. **Rename:** local "Restore from Backup" → **"Restore from a File"** (row + its confirm-dialog title) to read unambiguously against "Restore from iCloud". Export/Import labels were LEFT unchanged — under the "On This Device" header they're already clear and have no ambiguous iCloud twin. GROUPING + one rename only; NO behavior/flow/handler/schema change.

## Agent access (Phase 5.2 Build 7c)

The agent can READ a DELIBERATELY NARROW slice of settings via the `get_settings` tool
(`AgentToolRegistry`): only **`displayUnit`** and **`barWeight`** — the settings that shape what the agent
reports. It reads them through injectable seams (`DisplayUnitProviding` + `BarWeightProviding`), never
`UserDefaults` directly. **Everything security-adjacent or irrelevant is excluded** — app-lock state,
backup/iCloud toggles, appearance, and (never, not even its presence) the `#if DEBUG` API-key. Owner doc
for the tool: `docs/features/agent-layer.md` ("Read tools"); scope reasoning: `docs/decisions.md` 2026-08-22 (Build 7c).

## Error surfacing — two surfaces (app-wide convention)

FitLog surfaces failures two ways; both are documented here as the cross-cutting UI convention.

- **BLOCKING `.alert` — for user-ACTIONABLE failures.** Import and Restore failures (bad/incompatible
  file, parse error, restore seatbelt/validation) use a per-view `@State String?` + `@State Bool` +
  `.alert` in `SettingsView` (`Import Failed` / `Restore Failed`). The user can act (choose another
  file), so a modal is right. **These stay exactly as-is** — the passive toast does NOT replace them.
- **PASSIVE toast — for non-actionable CRUD-save failures.** A create/save/rename/delete/reorder that
  throws is a rare store/disk failure the user can't fix by editing input — they should just KNOW it
  didn't persist. These route to the app-wide **`ErrorReporter.shared`** (`@Observable` singleton, same
  pattern as `AppRouter`/`AppLock`), rendered by **`ErrorToastHost`**: a brief, auto-dismissing (~3s),
  NON-blocking (`allowsHitTesting(false)`) bottom banner that shifts no layout.
- **Toast host = a UIWindow-level passthrough overlay (Build 3, LOCKED).** The toast is hosted in its
  OWN `UIWindow` at `.alert` level (`ToastWindowManager` + `PassthroughWindow`, `Utilities/ToastWindow.swift`),
  NOT the `ContentView` root ZStack. WHY: the root ZStack sits BELOW any presented `.sheet`/`.fullScreenCover`,
  so mid-workout (active-workout fullScreenCover) and Routines/Settings/Finish-sheet failures rendered the
  toast HIDDEN behind their modal. A separate window at `.alert` level renders above the main window's
  modals + the keyboard, in every context. **Passthrough:** `PassthroughWindow.hitTest` returns nil for the
  (non-interactive) toast content, so every touch falls through to the app beneath — the window never blocks
  the UI. Installed once from `ContentView.onAppear` (`ToastWindowManager.shared.install`), torn down on
  scene-disconnect. **Lock gating moved INTO the host:** `ErrorToastHost` self-suppresses when
  `lock.isLocked || lock.showPrivacyCover`, so — even though the window is physically above everything — the
  toast never draws over the Face ID lock screen or the app-switcher privacy cover. This UIWindow overlay is
  the app's standard TOP-LEVEL transient-surface mechanism (the privacy cover's own UIWindow migration shipped
  in C1, 2026-08-07: the lock and the privacy cover share one opaque window above this one — see
  `docs/features/app-lock.md` AK5, AK10).
- **Standard call-site pattern (LOCKED convention):** a CRUD mutation is
  `do { try … } catch { print("[FitLog] ⚠️ … \(error)"); ErrorReporter.shared.report("Couldn't save — please try again") }`.
  The toast message is GENERIC and user-facing; the raw `error.localizedDescription` stays in the
  `[FitLog] ⚠️` log ONLY (never in the toast). Errors already propagate to the view layer (repo methods
  and `context.save()` throw), so this is a call-site catch — NO repository re-plumbing.
- **Classification rule (STANDING convention for all future CRUD):** at each catch, classify the op —
  **USER DATA → toast** (the user's logged data: sets, notes, session start/finish/delete/discard,
  bodyweight entries — a failed persist means their action was lost, so surface it), vs. **TRANSIENT /
  recomputable → QUIET, log-only** (high-frequency background state that self-heals — e.g. the rest-timer
  `restEndsAt` persistence — a toast there would be noise). Both styles LOG via `[FitLog] ⚠️`; only USER
  DATA toasts. Convert even the quiet ones from bare `try?` to `do/catch` (log-only) so nothing is silent.
- **Rollout — COMPLETE (Build 2, 2026-08-05).** Build 1 proved it on RoutinesView; Build 2 swept every
  remaining silent CRUD `try?`:
  - **Toasted (USER DATA), 21 sites:** ActiveWorkoutView ×10 (set log/edit/delete, note save/empty-delete,
    voice-note attach + transcript, RIR toggle, note-replace) + the voice-note AUDIO-WRITE failure catch
    (a failed `VoiceNoteStore.store` = the recording didn't persist); TodayView ×3 (start/finish/discard
    session), HistoryView ×2 (session + variation delete), FinishWorkoutSheet ×2 (finish save + discard) +
    its session-voice-note audio-write catch, AnalyticsView ×1 (weigh-in delete), SettingsView ×1
    (bodyweight log). Delete/discard ops use a "Couldn't delete — please try again" / "Couldn't discard …"
    variant; saves use "Couldn't save …". (RoutinesView's delete/remove ops from Build 1 were corrected to
    the "Couldn't delete …" variant in this build for cross-screen message consistency.)
  - **Quiet (TRANSIENT), 3 sites:** ActiveWorkoutView rest-timer `restEndsAt` persistence (startRest /
    adjustRest / endRest) — log-only, NO toast.
  - **EXCLUDED (unchanged):** import/restore (`SettingsView`) stay blocking alerts; `@AppStorage`/UserDefaults
    settings writes (units/appearance/bar weight/toggles) don't throw; the `VoiceNoteStore` file-delete
    `try?` (file cleanup, orphan-swept, low-severity).

## Export / import

**Backup format v4.0 (Phase 3, Backup gate B1) — the authoritative reference.** (The payload
format version is DISTINCT from the store schema version, currently v8.)

- **Container, not a single `.json`.** A 4.0 backup is a **directory** = `payload.json` + an
  optional `VoiceNotes/` dir of `.m4a` files. WHY a folder (not a zip): there is no
  dependency-free unzip in Foundation and the app ships zero networking / zero third-party deps;
  a directory round-trips in tests and shares via the folder-capable share sheet / `.folder`
  importer. Export builds the container in a temp dir (`BackupService.exportContainer()`); the
  Settings share sheet shares that folder; import uses `.fileImporter([.json, .folder])`. The temp
  copy is deleted when the share finishes — see "Temporary files" below.
- **`payload.json` (schemaVersion `"4.0"`) carries all six models + a settings whitelist:**
  - `sessions` + `sets` + `notes` — **unchanged finished-only scoping** (status=="finished"
    sessions; sets/notes scoped to those session IDs — see docs/features/history.md HI6).
  - `bodyweightEntries` — ALL `BodyweightEntry` rows. `routines` + `routineExercises` — ALL rows.
  - `settings: {displayUnit, appearance, barWeightKg}` ONLY. **Excludes** `lockEnabled`,
    transient/one-time flags, `lastSelectedExerciseID`, and `hasRequestedHealthAuth`.
  - **audio references** on the note/session transfer structs (`audioFilename` = `"<owner.id>.m4a"`
    + `audioDurationSec`), populated only when the audio opt-in is ON.
- **Audio opt-in** — Settings **Data → "Include voice recordings in backup"** toggle
  (`@AppStorage(UserDefaultsKeys.backupIncludeAudio)`, default **off**). OFF = text + transcript
  only (words live in `text`/`note`; no `.m4a` copied, audio fields nil, empty/absent `VoiceNotes/`).
  ON = each finished session's/note's `.m4a` is copied into the container's `VoiceNotes/`. Audio is
  finished-scoped like the rest.
- **Import = ADD/MERGE, skip-existing-by-id** (B1; replace is B2). New model types insert with the
  same skip-existing guard. **Back-compat:** a 3.0 single `.json` still imports (history only —
  routines/bodyweight/settings/audio empty); `BackupService.importBackup(at:)` auto-detects a
  container folder vs. a `.json`.
- **Audio-on import safety:** every imported `.m4a` filename is run through
  `VoiceNoteStore.isValidAudioFilename` (Security review #5 guard) — a non-`<UUID>.m4a`/traversing
  name is rejected, the text note is kept (graceful "audio unavailable" degradation), and only
  files referenced by a newly-inserted owner are written (into `VoiceNotes/`, with `.complete`
  protection reused from Build 1).
- **Settings-import behavior = OVERWRITE** the three whitelisted keys with the backup's values
  (present values replace current; absent values are left as-is) — matching add/merge intent.
**Restore-replace (Build B2) — the "new phone = my app back" path, DISTINCT from Import.**

- **Import vs. Restore.** *Import* (add/merge, skip-existing) is unchanged — it merges a backup's
  history into the current store. *Restore* (`BackupService.restoreReplace`) **replaces ALL data**:
  clear all six tables + the audio dir, then rebuild from the backup. Two separate Settings → Data
  affordances ("Import Workout Data" vs "Restore from a File").
- **ONE `.fileImporter`, mode-keyed (LOCKED — SwiftUI one-importer-per-view).** Import and Restore
  share a SINGLE `.fileImporter` on the Settings view, keyed by a `FilePickerMode`
  (`.importMerge` → `handleImport`/`importBackup`; `.restoreReplace` → `handleRestore`/`restoreReplace`).
  Import sets the mode and presents directly; Restore sets the mode from the confirm dialog's Continue
  (so the deliberate-action confirm + the pre-restore seatbelt still gate it). **WHY:** SwiftUI honors
  only ONE `.fileImporter` per view — a second one attached to the same view silently wins, so having
  separate Import and Restore importers made **"Import Workout Data" do nothing** (Restore's importer
  shadowed it and never presented Import's picker). Do NOT re-add a second `.fileImporter` to this view.
  See docs/decisions.md 2026-08-07.
- **4.0 container ONLY for Restore.** A 3.0 (or any single `.json`) source is REFUSED with a message
  routing the user to Import ("This looks like an older single-file backup … use Import to merge its
  history instead"). WHY: a 3.0 file carries only 3 of 6 models — replacing from it would wipe
  bodyweight/routines/audio. Restore validates `payload.schemaVersion == "4.0"`.
- **Validate-before-clear (no half-wipe).** Restore parses + version-checks the container payload
  **fully before any mutation**. A bad/old/corrupt container is rejected while the store is still
  intact — the clear only happens once the new data is validated and ready to insert.
- **Pre-restore seatbelt (MANDATORY).** Before clearing anything, Restore **auto-exports the current
  store** to a full (audio-inclusive) 4.0 snapshot under **`Application Support/PreRestoreSnapshots/
  pre-restore-<timestamp>/`**. If that export fails, Restore **ABORTS** (nothing cleared) and surfaces
  the failure — no seatbelt → no restore. The snapshot is a complete 4.0 container (recover by
  restoring it back); `restoreReplace` itself **never hard-deletes** a snapshot (rename-aside
  philosophy; it persists in Application Support, surviving relaunch — not tmp). **Refined (Phase 3):**
  the UNDO path may prune STRICTLY-OLDER snapshots after a newer one is written, but NEVER the current
  recovery path — see the "Last pre-restore backup line" undo entry below.
- **Order:** refuse-non-4.0 → validate payload → seatbelt export → clear all 6 tables + audio →
  repopulate (models + settings whitelist + audio). Audio on restore is filename-guarded
  (`isValidAudioFilename`) and `.complete`-protected, same as Import. `lockEnabled` is NOT in the
  payload → the device's current lock state is left untouched.
- **Confirm UX:** a single deliberate-action confirm ("This replaces ALL current data … Your current
  data is backed up first … Continue?") — NOT type-to-confirm; Cancel = no-op. The automatic seatbelt
  is the real safety net; the confirm is the intent gate.
- **Failures** (bad container, parse error, seatbelt-export failure) surface via the SettingsView
  `.alert` mechanism (same shape as import errors) — never swallowed.
- **Last pre-restore backup line (Build B2.1) — display + UNDO (Phase 3 cleanup, U1–U7).** The
  Settings → "On This Device" card shows **"Last pre-restore backup: <date/time>"** (medium date +
  short time; "None yet" when there are no snapshots), derived by
  `BackupService.latestPreRestoreSnapshotDate()` — a read-only enumeration of `PreRestoreSnapshots/`
  that parses the newest `pre-restore-<timestamp>` folder name. WHY the display: the snapshot lives in
  the app's private container, which isn't user-browsable (and Xcode container download is not available), so this line is the on-device confirmation that the seatbelt ran.
  - **Now tappable → UNDO (U5).** When a snapshot exists the row is a Button ("… · Tap to restore" +
    chevron) → a deliberate-action confirm ("Restore from Last Backup?" / "Restore your data from
    before the last restore? Your current data is backed up first.") → `undoRestoreFromSnapshot()` →
    `BackupService.restoreFromLatestPreRestoreSnapshot()`. **When there is NO snapshot the row is
    informational / NOT tappable** ("None yet") (U6).
  - **Reuses `restoreReplace` VERBATIM (U4).** `restoreFromLatestPreRestoreSnapshot()` resolves the
    MOST-RECENT snapshot's URL (`latestPreRestoreSnapshotURL()`, U2 — most-recent only, no history
    list/picker), feeds it to the existing `restoreReplace(from:)` — which validates-before-clear,
    writes its OWN pre-restore seatbelt FIRST (so the user can **undo the undo**), clears, and rebuilds
    (audio via `importAudioFiles`, `.complete` reapplied). A corrupt/unreadable snapshot is refused by
    that same validate-before-clear (store untouched); a `RestoreError.noSnapshot` guards the rare
    read→tap race. Success reuses the local "Restore Complete" alert; failures the "Restore Failed" alert.
  - **Careful pruning (U3 — a DELIBERATE revision of the B2 "never hard-delete a snapshot" rule).**
    ONLY after `restoreReplace` returns successfully (i.e. the new seatbelt is confirmed written) does
    the undo call `pruneOldPreRestoreSnapshots(keepLatest: 1)` to delete STRICTLY-OLDER snapshots. The
    invariant that HOLDS: **the CURRENT recovery path (the newest snapshot) is NEVER deleted**, and
    there is **never a zero-snapshot window** (`keepLatest` is floored to 1; prune runs after a newer
    one exists). Superseded older snapshots are pruned so they don't accumulate forever. This refines,
    not repeals, the seatbelt's safety stance.

## Temporary files — FitLog cleans its own `tmp/` (roadmap (bs), 2026-10-10)

iOS does NOT reliably purge an app's `tmp/`: a device held every export since July (24 containers, 8
older JSON exports, 3 Coach feedback exports and an orphaned recording — about 93 MB of personal data).
So FitLog removes its own leftovers. All deletion goes through `TempFileSweeper`
(`Utilities/TempFileSweeper.swift`).

- **What may be deleted (exact name patterns, directly inside `tmp/` only).**
  `fitlog-backup-<yyyy-MM-dd>/` (the export container — a directory), `fitlog-backup-<yyyy-MM-dd>.json`
  (an older JSON export), `fitlog-coach-feedback-<yyyy-MM-dd>.md` (the DEBUG Coach feedback export) and
  `<UUID>.m4a` (a recording temp, in the recorder's uppercase `UUID().uuidString` form — see
  docs/features/voice-notes.md "The recording temp"). Each must be the right TYPE (a container is a directory; the rest are
  regular files).
- **What is never deleted.** Anything that does not match exactly (a near-miss such as
  `fitlog-backup-notes.txt`), anything inside a subfolder (the sweep never descends to choose), any
  symlink (never followed, never deleted — its target is untouched), iOS's own items
  (`TemporaryItems/`), the iCloud transport's own temp (`FitLogBackup.fitlogbackup`, which `ICloudBackup`
  manages), and everything outside `tmp/` — `VoiceNotes/`, `Documents/`, the store and the pre-restore
  snapshots.
- **When the export copy is deleted.**
  1. **After the share** — the backup export is presented through `ExportShareSheet` (a
     `UIActivityViewController` wrapper, not a SwiftUI `ShareLink`). Its `completionWithItemsHandler`
     deletes THIS export's copy (`TempFileSweeper.removeExportCopy`) when iOS reports the share finished:
     the chosen activity COMPLETED, or the sheet closed with no activity (cancelled). A chosen activity
     that did NOT complete (e.g. a cancelled Mail draft) can leave the sheet open for another choice, so
     the copy is kept until the sheet's final close. Never mid-transfer.
  2. **Before each new export** — `BackupService.exportContainer()` first sweeps earlier export copies
     (containers + older JSON exports only); the same-day rebuild is unchanged.
  3. **At every launch** — `AppDelegate.runTempFileSweep()` sweeps all four patterns once per process, off
     the main thread, and only entries last modified BEFORE launch, so nothing the running app creates (a
     live recording, a new export) is ever touched.
- **Failures.** A failed delete is logged (`[FitLog] ⚠️ Temp sweep …`) and skipped — TRANSIENT per the
  CRUD convention (no toast); it never blocks a launch or an export. The next sweep retries.
- **The Coach feedback export** (DEBUG) has no share-completion cleanup; the launch sweep removes it.
- **Tests:** `TempFileSweeperTests` — every pattern deleted; nothing else (near-misses, `TemporaryItems/`,
  a nested `.m4a`, symlinks and their targets); the cutoff; a failed delete; the pre-export sweep; the
  share-completion cleanup deleting only its own copy. All run against a per-test temp folder.

## Backup coupling guard + store-schema stamp (Phase 4, Build 0 — 2026-08-08)

Two safety nets added BEFORE the Phase 4 schema work, in response to an investigation finding: a
`@Model` can gain a field while its backup DTO does not, and **nothing catches it** — backup JSON
decoding is lenient on unknown keys, so the new field is silently dropped from every export and
restore with no error and no failing test. Code-only; no UI, no schema change, no payload-format
bump (still `"4.0"`).

- **Coupling guard (tests — `FitLogTests/BackupCouplingGuardTests.swift`).** For each of the six
  models in the 4.0 payload (`WorkoutSession`, `WorkoutSet`, `ExerciseNote`, `BodyweightEntry`,
  `Routine`, `RoutineExercise`) the guard enumerates the model's PERSISTED field names from the
  SwiftData schema (`Schema([Model.self]).entities.first.attributes.map(\.name)`) and compares them
  to an EXPLICIT literal list in the test. Any added or removed `@Model` field breaks the comparison
  with an actionable message ("… gained field 'x' — add it to `<DTO>` AND this test's expected list,
  or backups will silently drop it"). It uses the schema entity, NOT `Mirror`: the `@Model` macro
  turns stored properties into computed accessors, so `Mirror(reflecting: instance)` returns only
  hidden backing storage, never the logical fields (verified empirically). A per-model value
  round-trip (fully-populated instance → export → restore → assert every field equals, incl. the
  signed-load cases 0 / +N / −N / nil on `WorkoutSet`) backs the shape check.
  - **THE RULE (LOCKED):** any NEW `@Model` field must be added to its backup DTO
    (`SessionBackup`/`SetBackup`/`NoteBackup`/`BodyweightEntryBackup`/`RoutineBackup`/`RoutineExerciseBackup`)
    **AND** to the guard's expected list — UNLESS it is deliberately transient and backup-excluded, in
    which case keep it in the expected list and document the exclusion. Today the ONLY such exclusion is
    **`WorkoutSession.restEndsAt`** (rest-timer state; intentionally not in `SessionBackup`) — it appears
    in the expected list because the guard pins the MODEL shape and forces a conscious include-or-exclude
    decision on every field-add.
- **v9 load mode in `SetBackup` (Phase 4 Build 1).** `SetBackup` carries `loadMode`,
  `stackPosition`, `bandLabel` (all optional + defaulted → additive; pre-v9 payloads decode them as
  nil). Export populates them from the set. **RESTORE resolves, does NOT default:** when a payload's
  `loadMode` is ABSENT (any pre-v9 backup), it is resolved via the SHARED `resolveLoadMode` (the same
  function the migration backfill and the read accessor use) using the set's catalog `loadKind` — so a
  restored **assisted** set comes back as `.assisted`, never as external+negative-kg. A PRESENT
  `loadMode` (a v9 backup, incl. `stack`/`band`) is kept verbatim. Payload format stays `"4.0"`
  (additive optional fields; the coupling guard's `WorkoutSet` expected list was extended to match).
  Owner doc: `docs/features/load-model.md`.
- **v10 custom exercises in the payload (Phase 4 Build 3a).** `BackupPayload.customExercises:
  [CustomExerciseBackup]?` (optional + defaulted → additive; pre-v10 backups decode as nil; payload
  format stays `"4.0"`). The DTO carries `dimensionsJSON` verbatim (ORDER-PRESERVING), `loadKind`, and
  `archivedAt`. **Restore ordering:** custom exercises are inserted in `applyPayload` FIRST (before
  sessions/sets), but this is for clarity only — sets reference a custom exercise by its `exerciseID`
  STRING (no SwiftData relationship, no FK), so insert order is not a correctness requirement; a set
  resolves its custom exercise via the merged catalog at read time regardless. `clearAllData`
  (restore-replace) deletes `CustomExercise` rows too. The Build 0 coupling guard's expected list was
  extended for `CustomExercise`. Owner doc: docs/features/exercise-catalog.md.
- **v12 agent memory in the payload (Phase 5.2 Build 8).** `BackupPayload.memories: [AgentMemoryBackup]?`
  (optional + defaulted → additive; pre-v12 backups decode as nil; payload format stays `"4.0"`). The DTO
  carries `id`, `text`, `createdAt`, `provenance`. Memory is USER DATA, so — UNLIKE `AgentTurn`, which is a
  diagnostic log and is DELIBERATELY EXCLUDED (no DTO, asserted excluded) — it IS backed up. Restore
  inserts memories independently (UUID id, no relationship; skip-existing by id), and `clearAllData`
  (restore-replace) deletes `AgentMemory` rows too (a stale pre-restore memory must not survive a replace);
  `AgentTurn` is NOT cleared on restore (it is not part of the backup). The Build 0 coupling guard's
  expected list was extended for `AgentMemory` (with a round-trip test), and the store-schema stamp moved to
  v12 (per-model attribute counts total 74 across nine models). Owner doc: docs/features/agent-layer.md.
- **Store-schema stamp (`BackupPayload.storeSchemaVersion: Int?`).** The exported payload now records
  the current STORE schema version as INFORMATIONAL metadata, sourced from the single constant
  `fitLogStoreSchemaVersion` (`FitLog/Data/StoreSchemaVersion.swift`, currently 8) — never a hardcoded
  literal at the call site. It is **additive + optional**: older payloads (3.0, or 4.0 predating the
  field) decode it as nil; older code ignores it as an unknown key; the payload FORMAT version stays
  `"4.0"` (no format change occurred). **Restore READS and LOGS it (`[FitLog] ℹ️ …`) but NEVER gates,
  branches, or fails on it** — the only restore gate remains `schemaVersion == "4.0"`. Its purpose is
  diagnostics and future migration decisions (e.g. a v9 backup restored on a v9 build). Distinct from
  `BackupService.currentFormatVersion` (the payload format).

## iCloud backup (write + restore) — Backup gate, iCloud Builds A & B (2026-08-07)

The app's FIRST cloud transport. **"Back up to iCloud"** (Settings → Data) writes the existing 4.0 container
to the app's iCloud **Documents** container. TRANSPORT-ONLY — it reuses the local backup verbatim; local
export/import/restore are UNCHANGED alongside it (keep-both). **Restore-from-iCloud shipped in Build B (below).**

- **iCloud Documents, NOT CloudKit (LOCKED).** We push/pull the container FILE; we do NOT mirror the SwiftData
  store via CloudKit. **`FitLogApp.sharedModelContainer` sets `ModelConfiguration(cloudKitDatabase: .none)`** —
  REQUIRED, because merely having the iCloud entitlement makes SwiftData auto-enable CloudKit mirroring, which
  demands all attributes be optional/defaulted (ours aren't) → the store won't load → launch crash. `.none`
  opts out and upholds the NOT-CloudKit decision. See docs/decisions.md 2026-08-07.
- **Transport helper:** `Repository/ICloudBackup.swift` (`ICloudBackup`). Resolves the ubiquity URL
  (`url(forUbiquityContainerIdentifier: "iCloud.com.satish.FitLog")`, OFF-main — first access can block),
  builds the container via `BackupService.exportContainer(to:)` into a temp `.fitlogbackup` dir, then
  coordinated-writes it into the ubiquity Documents dir. `BackupService`/`exportContainer` UNCHANGED.
- **Package format (IC1).** Written as the registered **`.fitlogbackup`** Exported Type (`com.satish.fitlog.backup`
  conforming to `com.apple.package`) — the folder (payload.json + VoiceNotes/) is ONE atomic item to
  iCloud/NSFileCoordinator/NSMetadataQuery. No zip (no dependency-free unzip); internal layout unchanged.
- **Single-latest overwrite (IC4).** A FIXED name `FitLogBackup.fitlogbackup`; each backup OVERWRITES it via
  NSFileCoordinator `.forReplacing` (no app-managed history). iCloud uploads in the background afterward.
- **App-private (IC10).** NOT Files.app-visible (no `NSUbiquitousContainers`).
- **iCloud copy is NOT `.complete` (IC2).** `copyItem` doesn't carry the source's `.complete` over, so the
  iCloud-bound container inherits the container-default class (account-protected), letting iCloud's daemon
  upload it while the device is locked. LOCAL `VoiceNotes/*.m4a` originals stay `.complete` (unchanged).
- **Availability-gating (IC5).** `FileManager.ubiquityIdentityToken != nil` gates the row (observing
  `NSUbiquityIdentityDidChange`). Unavailable → the row is DISABLED with "Sign into iCloud to back up"
  (`icloud.slash`), mirroring the Health card's per-state pattern — never attempt-and-fail.
- **Surfacing (IC6).** not-signed-in / unavailable → blocking `.alert` (the Import/Restore pattern); a transient
  write failure → the app-wide `ErrorReporter` toast ("Couldn't back up to iCloud — please try again"); success
  → a confirmation alert. (Background-upload success/failure is not observed in Build A — Build B/Tier-2.)
### Restore from iCloud (Build B, 2026-08-07)

**"Restore from iCloud"** (Settings → Data, availability-gated like the backup row) LOCATES the single-latest
`FitLogBackup.fitlogbackup` package in the ubiquity Documents dir, DOWNLOAD-GATES it fully local, then feeds
its URL to the EXISTING `BackupService.restoreReplace(from:)`. TRANSPORT-ONLY — `restoreReplace` + the
pre-restore seatbelt + validate-before-clear + `importAudioFiles` are reused VERBATIM (`ICloudBackup.restore`).

- **IC3 download-gate (MANDATORY — correctness, not polish).** The package may exist only as a `.icloud`
  placeholder. `ICloudBackup.restore` checks `resourceValues([.ubiquitousItemDownloadingStatusKey])`; if not
  `.current`, it calls `startDownloadingUbiquitousItem` and WAITS (polls to `.current`, with a timeout) BEFORE
  calling `restoreReplace`. WHY: a placeholder read would make `importAudioFiles`' `fileExists` skip
  not-yet-downloaded `.m4a` → **audio silently drops**. The wait/trigger/timeout logic is the injectable
  `awaitDownload(status:startDownload:maxPolls:poll:)` (unit-tested without iCloud).
- **Safety ordering (reuses B2's guarantees).** EVERY transport failure (not-signed-in, no-backup-found,
  download fail/timeout) throws BEFORE `restoreReplace` runs → the store is NEVER half-mutated. The seatbelt
  fires for an iCloud restore exactly as for a local one (source-agnostic) — the "Last pre-restore backup"
  timestamp updates on an iCloud restore too.
- **No-backup-found (IC4) = informational, NOT an error.** `isUbiquitousItemPresent` distinguishes ABSENT
  (→ "No iCloud Backup Found — back up to iCloud first" alert) from a present-but-placeholder (→ download it).
  First-run / never-backed-up gets the friendly message, not a failure.
- **IC7 audio on restore.** The downloaded package's `.m4a` feed the SAME `restoreReplace → importAudioFiles`:
  `isValidAudioFilename` guard + `.complete` reapplied to the local restored files — identical to a local
  container. The IC3 gate is what guarantees the files are present to import.
- **Confirm + surfacing.** Same deliberate-action confirm wording as local restore (routes through the same
  `restoreReplace`); a "Downloading backup…" indication while pulling. Actionable → blocking `.alert`
  (not-signed-in, download fail/timeout, and `restoreReplace`'s RestoreError for non-4.0/corrupt — reuses the
  local Restore-Failed alert); no-backup-found → the informational alert; success → the local Restore-Complete
  alert.

- **Tier-2 device-only (the combined round-trip):** backup→restore data round-trips; audio round-trips + plays
  (proves IC3 + import + `.complete`); seatbelt fired; no-backup-found; `.complete`×upload-while-locked (IC2);
  unavailable path. The sim can only show the availability-gated rows (no iCloud account). See
  docs/device-signoff.md → iCloud A & iCloud B.
- Superseded: **Google Drive was REJECTED** (OAuth verification burden); iCloud Drive is the cloud transport.
  With Build A + B, the iCloud cloud layer (backup + restore) is feature-complete (pending the device round-trip).

## Screenshots (simulator, dark)

Tier-1 simulator captures (see `docs/device-signoff.md` two-tier model; `SettingsScreenshotTests`
via `scripts/regen-screenshots.sh`):

- `screenshots/settings/settings-01-overview-dark.png` / `settings-02-overview-light.png` —
  refreshed 2026-08-06 to include the **Security** card (App Lock), which the pre-2026-08-03 shots predated.
- `screenshots/settings/settings-03-data-card-dark.png` — the Phase 3 **Data** card: Export · Import ·
  **Restore from a File** row (B2) · **Include voice recordings in backup** toggle · **Last pre-restore
  backup** line (B2.1, shown with a timestamp via the `-uitestSeedPreRestore` snapshot-folder seed).
  Captured/verified on the inbuilt iOS Simulator (dark).
- `screenshots/settings/settings-07-coach-usage-dark.png` — the Phase 5.2 Build 4 **Coach Usage** card
  in its RESTING state (under the cap), with the DEBUG **Coach Spend** card visible below it. Spend is
  seeded through the `AgentTurn` ROWS (`-uitestSeedAgentSpend`) because there is no stored cost to
  inject — every figure is computed. The capture's figures reconcile exactly against the seed: 57,400
  input + 3,000 output + 9,000 reasoning = 69,400 tokens → $0.19 of $10, $9.81 left, 3 questions.
- `screenshots/settings/settings-04-agent-key-empty-dark.png` / `-05-agent-key-present-dark.png` /
  `-06-agent-key-cleared-dark.png` — the Phase 5.1 Build H **Agent API Key · Debug** section: empty
  ("No API key stored"), key-present (after Save; the key is NOT shown), and cleared (after Clear).
  Driven by `AgentKeyScreenshotTests` with `-uitestClearAgentKey` for a deterministic empty start
  (Tier-1 only; the real-Keychain persistence + a live turn using the key is a Tier-2 device sign-off).
- `screenshots/coach-memory/coach-memory-NN-*-dark.png` (Phase 5.2 Build 9a, `AgentMemoryScreenshotTests`):
  the **Coach Memory** Settings card + populated list (seeded through `AgentMemory` rows via
  `-uitestSeedAgentMemory` — the same shape `allMemories` reads), the empty state + add sheet, and the
  **Clear Conversation** row + its confirmation. Captured on the simulator (dark), pending the regen run.
- `screenshots/coach-feedback/coach-feedback-01-settings-card-dark.png` (Phase 5.2 Build 10,
  `FeedbackExportScreenshotTests`): the DEBUG **Coach Feedback** export card. Seeded via
  `-uitestSeedAgentSpend` (turns carrying token counts + empty `toolCallsJSON`), so the card's
  "N made no tool call" line is real, not staged. The export itself is a share sheet (a file), so the
  captured evidence is the card.
- `screenshots/coach-data/coach-data-01-card-dark.png` / `-02-confirm-dark.png` (Phase 5.2 Build 9d,
  `CoachDataScreenshotTests`): the **Coach Data** delete-all card and its itemised confirmation (which
  names each category that will be deleted). The confirm is captured, then Cancel is tapped — the shot is
  the confirm, not an actual wipe. Dark.
