# Settings & export/import

Authoritative reference for the Settings screen, backup/import, units, and the
remaining app-wide UI notes. Read before touching Settings, backup/import, or
units.

## App structure (UI note)
- 4 tabs (Today/History/Progress/Analytics) + gear (Settings). (Analytics tab added in Phase 1, 2026-07-25.)

## Settings items
- **Bar weight** (`barWeightKg`, US default 45 lb ≈ 20.41 kg): stored setting whose value appears in the logger's STATIC "enter total incl. bar" reminder — there is NO per-side calculation (see docs/features/logger.md §"UI notes (logger)"). Bar weight is never auto-added to what the user enters; user logs the **total** for barbell lifts.
- **Units:** internal unit is kg (see Architecture decision #4 in CLAUDE.md); display converts to lbs at the view layer only.
- **Apple Health card** (v2 Phase 2, shipped): a per-access-state entry point (Connect → primer / Connected → Readiness detail / access-off → iOS Settings) inserted between the Profile and Data cards. See docs/features/healthkit.md ("Stage 5"). (Superseded the earlier v1 "Connect Apple Health" placeholder note.)
- **App Lock toggle** (v2 Phase 3, shipped): a **Security** card with a single "App Lock" toggle (`@AppStorage(UserDefaultsKeys.lockEnabled)`, default off) that turns on the opt-in Face ID / passcode app-lock. The toggle NEVER writes the flag directly — it routes through `AppLock.setEnabled`, which requires a successful auth (and, when enabling, an enrolled passcode; otherwise a "Passcode Required" warning and the toggle stays off). See docs/features/app-lock.md.

## Export / import

**Backup format v4.0 (Phase 3, Backup gate B1) — the authoritative reference.** (The payload
format version is DISTINCT from the store schema version, currently v8.)

- **Container, not a single `.json`.** A 4.0 backup is a **directory** = `payload.json` + an
  optional `VoiceNotes/` dir of `.m4a` files. WHY a folder (not a zip): there is no
  dependency-free unzip in Foundation and the app ships zero networking / zero third-party deps;
  a directory round-trips in tests and shares via the folder-capable share sheet / `.folder`
  importer. Export builds the container in a temp dir (`BackupService.exportContainer()`); the
  Settings share sheet shares that folder; import uses `.fileImporter([.json, .folder])`.
- **`payload.json` (schemaVersion `"4.0"`) carries all six models + a settings whitelist:**
  - `sessions` + `sets` + `notes` — **unchanged finished-only scoping** (status=="finished"
    sessions; sets/notes scoped to those session IDs — see docs/features/history.md).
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
- Not built here (later gates): full **restore-replace** + pre-restore safety export (B2);
  **Google Drive** sync (B3). No networking in this build.
