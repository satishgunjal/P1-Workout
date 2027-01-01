# Voice notes

An optional voice recording on a per-variation note or on the workout's session note: recorded in the logger or the
finish sheet, transcribed on the device into the note's text, played back inline, and listen-only in session detail.

## Scope

**Owns:** the audio fields on `ExerciseNote` and `WorkoutSession`; `VoiceNoteStore` (storage, filename guard, file
protection, the delete funnel, the orphan sweep); a store recovery's recordings list (`RecoveryRecordingsList`); `VoiceNoteRecorder` (permissions, recording, transcription);
the capture types — `VoiceNoteCapture` (the logger's) and `VoiceNoteSessionCapture` (the finish screen's): which note a
recording belongs to, storing it at Stop, and where its text goes; `VoiceNotePlayer`; the shared `VoiceNoteControlRow`;
`NotePlaybackControl` (listen-only playback in session detail); the audio-aware empty-note rule; and the recording-temp
lifecycle.

**Does not own** (each is a pointer, never restated here):
- The logger's note lifecycle (which variation a note saves to) → `docs/features/logger.md` (LG15).
- The session-detail screen itself, and deleting a variation or workout from it → `docs/features/history.md` (HI3,
  HI4); the delete funnel those deletes use is VN4 here.
- Audio in the backup — the opt-in toggle, the container's `VoiceNotes/`, import and restore → 
  `docs/features/settings-export.md` "Export / import".
- The temporary-folder sweep's patterns and cutoff → `docs/features/settings-export.md` "Temporary files".
- File protection and the threat model → `docs/security.md` (review #5).
- Coach's `write_exercise_note` and how it reports dictated notes → `docs/features/agent-layer.md`.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered VN1, VN2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/voice-notes-2026-10-12.md`); VN1–VN14 match its old #1–#14. A lock's bold label replaces its own
leading list marker, and any list inside it is kept byte-exact; an amended rule shows its new wording with the original
quoted beneath it.

### The note's audio

**VN1**

**Schema v6 = two OPTIONAL fields on `ExerciseNote`** (`audioPath`, `durationSec`),
   added by lightweight migration — no plan, no backfill; pre-v6 notes migrate with both
   nil. **No `transcript` field** — transcribed words live in `text` (same field a typed
   note uses). WHY: a transcript is just note text; a separate column would duplicate it.

*formerly #1 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired*

**VN2**

**One audio per note.** Re-record discards the previous file. There is no multi-clip note.

*formerly #2 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired*

**VN3**

**Storage = `Application Support/VoiceNotes/`, filename `"<note.id>.m4a"`.** `audioPath`
   holds the filename only; resolve the full path via `VoiceNoteStore` at runtime.
   **Filename-safety guard (security review #5, finding #2):** `VoiceNoteStore.url(forFilename:)`
   resolves ONLY the exact `"<UUID>.m4a"` shape (`isValidAudioFilename`, via `UUID(uuidString:)`).
   A malformed / traversing `audioPath` (e.g. `"../x.m4a"` from a corrupted store) resolves to a
   NON-EXISTENT path inside `VoiceNotes/` → the existing missing-file degradation ("Audio
   unavailable"); a traversing path is never constructed. This is the READ/playback path only —
   writes/deletes/sweep are already UUID-derived and unchanged.
   **File protection = `.complete` (security review #5, finding #3a; Phase 3, 2026-08-03).** Every
   stored `.m4a` is written with `.complete` file protection (unreadable/unwritable while the device
   is locked). It is applied in ONE place — the write funnel `VoiceNoteStore.store(tempURL:as:)` that
   both attach sites (`attachRecording`, `attachSessionRecording`) route their move through — and
   re-applied to any pre-existing file by an idempotent pass (`VoiceNoteStore.reprotectAll`) piggybacked
   on the launch orphan sweep. Safe because no audio path holds a `VoiceNotes/` file open across a lock
   (record writes to `tmp/`; playback stops on backgrounding) and the app has no `audio` background mode.
   The store SQLite file is a SEPARATE, still-container-default concern — deferred (see docs/security.md).

*formerly #3 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired; 2026-08-02 — Voice file-handling hardening: filename-safety guard + Swift-6 capture-warning fix; 2026-08-03 — v2 Phase 3 Security gate, Build 1: `.complete` file protection on `VoiceNotes/*.m4a`*

**VN4** *(Amended 2026-10-19, operator-approved; original kept below.)*

**Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id), these two only AFTER their one save succeeds. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Five paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names, or that any recovery's list names (`BackupService.removeAudioFiles`); a restore's audio placement (`BackupService.importAudioFiles`) never replaces, with the backup's copy, a recording any recovery's list names — or any recording at all while a recovery is unsure — and while a recovery is unsure, a restore removes no old recording at all; a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`); the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6); and the launch staged-copy clean-up, which removes only the hidden staging copies a restore or an import left behind — normally duplicates; if a restore is killed mid-replace, one may hold the previous recording, which the restore's safety copy also keeps (`VoiceNoteStore.sweepStagedCopies`). Before deleting or replacing a recording, the delete funnel and the re-record first clone it if a set-aside store may own it, as VN6 describes. WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)

Original, verbatim:

> **VN4** *(Amended 2026-10-18, operator-approved; original kept below.)*
>
> **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id), these two only AFTER their one save succeeds. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Four paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`), the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6), and the launch staged-copy clean-up, which removes only the hidden staging copies a restore or an import left behind — normally duplicates; if a restore is killed mid-replace, one may hold the previous recording, which the restore's safety copy also keeps (`VoiceNoteStore.sweepStagedCopies`). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
>
> Original, verbatim:
>
> > **VN4** *(Amended 2026-10-17, operator-approved; original kept below.)*
> >
> > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id), these two only AFTER their one save succeeds. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> >
> > Original, verbatim:
> >
> > > **VN4** *(Amended 2026-10-17, operator-approved; original kept below.)*
> > >
> > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id, before `context.delete`). It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> > >
> > > Original, verbatim:
> > >
> > > > **VN4** *(Amended 2026-10-16, operator-approved; original kept below.)*
> > > >
> > > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id, before `context.delete`), and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record clearing its old file first (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> > > >
> > > > Original, verbatim:
> > > >
> > > > > **VN4** *(Amended 2026-10-12, operator-approved; original kept below.)*
> > > > >
> > > > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id, before `context.delete`), and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore clearing all audio before it re-imports (`BackupService` `clearAllData`), a re-record clearing its old file first (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> > > > >
> > > > > Original, verbatim:
> > > > >
> > > > > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** EVERY audio-removal
> > > > > >    path calls it and no other code does audio-file deletion: the empty-text delete in
> > > > > >    `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession`
> > > > > >    (both the per-note loop AND the session-note, keyed by session id, before `context.delete`),
> > > > > >    and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and
> > > > > >    session-note paths pass the session id — ONE funnel, no parallel session variant. WHY: one
> > > > > >    funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old
> > > > > >    `deleteAudio(for: ExerciseNote)`.)

*formerly #4 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired; 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2026-10-16 by operator decision (wording approved) · amended 2026-10-17 by operator decision (wording approved) · amended 2026-10-17 by operator decision (wording approved) · amended 2026-10-18 by operator decision (wording approved) · amended 2026-10-19 by operator decision (wording approved)*

**VN5**

**Empty/deletable rule (CHANGED for v6):** a note is empty/deletable ONLY when `text` is
   empty **AND** `audioPath == nil`. A voice-only note (audio present, text cleared) is KEPT.

*formerly #5 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired*

**VN6** *(Amended 2026-10-20, operator-approved; original kept below.)*

The launch sweep deletes an unowned recording only when it can be sure: both owner reads succeed; no recovery is awaiting acknowledgement; every set-aside store from a recovery has a readable list of the recordings present when it was set aside, and the file is on no such list; and the file is under 7 days old. It runs once per launch, at app startup. A recovery also keeps a copy of every recording beside the set-aside store. Before anything deletes or replaces a recording the set-aside store may own — one its list names that has no copy yet, or any recording while a set-aside store has no usable list — a copy is first cloned beside it; if that copy can't be made, nothing is deleted or replaced, and the operation fails. If FitLog can't find the store file, or can't look in the store's folder or in a copies folder, or can't find where a copy should go, nothing is deleted or replaced, and the operation fails.

Original, verbatim:

> **VN6** *(Amended 2026-10-19, operator-approved; original kept below.)*
>
> The launch sweep deletes an unowned recording only when it can be sure: both owner reads succeed; no recovery is awaiting acknowledgement; every set-aside store from a recovery has a readable list of the recordings present when it was set aside, and the file is on no such list; and the file is under 7 days old. It runs once per launch, at app startup. A recovery also keeps a copy of every recording beside the set-aside store. Before anything deletes or replaces a recording the set-aside store may own — one its list names that has no copy yet, or any recording while a set-aside store has no usable list — a copy is first cloned beside it; if that copy can't be made, nothing is deleted or replaced, and the operation fails. If FitLog can't look in the store's folder or in a copies folder, or can't find where a copy should go, nothing is deleted or replaced, and the operation fails.
>
> Original, verbatim:
>
> > **VN6** *(Amended 2026-10-16, operator-approved; original kept below.)*
> >
> > The launch sweep deletes an unowned recording only when it can be sure: both owner reads succeed, no set-aside store from a recovery is present and no recovery is awaiting acknowledgement, and the file is under 7 days old. It runs once per launch, at app startup.
> >
> > Original, verbatim:
> >
> > > **Startup orphan sweep, every launch — unions BOTH owners.** `VoiceNoteStore.sweepOrphans`
> > >    deletes any `VoiceNotes/*.m4a` whose filename is referenced by NEITHER `ExerciseNote.audioPath`
> > >    NOR `WorkoutSession.audioPath`. **The union is mandatory** — matching notes only would delete
> > >    live session-note audio on the next launch. Not flag-guarded — cheap and idempotent; it
> > >    reconciles a file left behind by a crash (or a session-note recording made then cancelled
> > >    without Save).

*formerly #6 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired; 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2026-10-16 by operator decision (wording approved) · amended 2026-10-19 by operator decision (wording approved) · amended 2026-10-20 by operator decision (wording approved)*

**VN7**

**Permissions: mic THEN speech, both at the FIRST record tap** (not launch, not
   workout-start). Mic denied → no recording (mic-needed alert). Mic granted but speech
   denied/unsupported → recording still works, transcript skipped, `text` left as-is.

*formerly #7 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired*

**VN8**

**On-device transcription only** (`requiresOnDeviceRecognition = true`), with
   **`shouldReportPartialResults = false` (LOCKED, 2026-08-05; commit `640958f`)**. Partials stay off:
   the flag defaults to `true`; off, the recognizer returns ONE cumulative final rather than rolling
   partials. Kept off because it's marginally cleaner — **but it does NOT fix the truncation.** The
   CONFIRMED root cause (three device-diagnostic rounds; see [[decisions]] 2026-08-05) is FILE
   SEGMENTATION: the on-device
   `SFSpeechURLRecognitionRequest` segments the SAVED audio file on internal silence/pause boundaries and
   its single `isFinal` covers only the LAST segment (empty when the tail is silence) — so paused/longer
   notes transcribe truncated or empty **regardless of this flag** (flipping it only changed WHICH
   fragment survived). Duration-independent — it tracks how the recording splits, not its length. The
   request is built by the testable `VoiceNoteRecorder.makeRecognitionRequest(url:)`. **Two hypotheses are
   DISPROVEN and on record (do not re-propose):** the "~1-minute on-device duration ceiling," and
   "`shouldReportPartialResults` as the sole cause" — see [[decisions]] 2026-08-05 (root cause CONFIRMED)
   and "Transcription behavior & limitation" below. Transcription is BEST-EFFORT; the recorded AUDIO is
   the reliable artifact. If on-device recognition is unavailable/unsupported → keep the audio, skip the
   transcript. Audio is never sent off device.

*formerly #8 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired; 2026-08-05 — Voice-note transcription: root cause CONFIRMED (file segmentation); best-effort accepted, streaming fix PARKED*

**VN9**

**Format = `.m4a` (AAC), mono, 44.1 kHz, medium quality.**

*formerly #9 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired*

### Playback

**VN10**

**Playback = inline play/pause + duration only** (Build 2). NO scrubber, waveform, or
    speed control.

*formerly #10 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 2 (playback): inline play/pause + shared player; backup-format ambiguity resolved (docs-only)*

**VN11**

**ONE shared player across the logger** (`VoiceNotePlayer`). Starting playback on any
    note STOPS any other note's audio — no overlap. Play/pause toggles the current note.

*formerly #11 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 2 (playback): inline play/pause + shared player; backup-format ambiguity resolved (docs-only)*

**VN12**

**Stop-on-leave (LOCKED).** Playback is STOPPED (not paused) on variation/exercise chip
    switch, workout finish, app backgrounding, and logger view teardown — audio must never
    outlive the screen that owns it. Wired via `onChange(currentVariationKey)`,
    `onChange(scenePhase)`, Finish/Close, and `onDisappear` → `player.stop()`.

*formerly #12 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 2 (playback): inline play/pause + shared player; backup-format ambiguity resolved (docs-only)*

**VN13**

**Missing-file degradation (LOCKED).** If a note's `audioPath` is set but the file is
    absent on disk, the control shows a disabled "Audio unavailable" state (with re-record) —
    never a dead play button, never a crash.

*formerly #13 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 2 (playback): inline play/pause + shared player; backup-format ambiguity resolved (docs-only)*

**VN14** *(Amended 2026-10-12, operator-approved; original kept below.)*

**Backup: voice-note audio is in the JSON backup only when the user opts in (LOCKED).** "Include voice recordings in backup" (Settings, off by default) adds each finished session's and note's `.m4a` to the backup; import and restore bring them back. Off, the backup carries the text only. See `docs/features/settings-export.md` "Export / import".

Original, verbatim:

> **Backup: audio is OUT of the JSON backup (LOCKED).** See the Backup section below.

*formerly #14 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 2 (playback): inline play/pause + shared player; backup-format ambiguity resolved (docs-only) · amended 2026-10-12 by operator decision (a meaning change)*

### The session note

**VN15**

**Schema v7 (LOCKED):** two OPTIONAL fields on `WorkoutSession` — `audioPath` (filename
  `"<session.id>.m4a"`) + `durationSec`. No `transcript` field — words go into `note`. Lightweight
  migration, same as v6; pre-v7 sessions migrate nil.

*formerly "Session-level voice note (v7)" — Schema v7 (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire*

**VN16**

**Shared classes, own instances (LOCKED):** the sheet reuses the `VoiceNoteRecorder`,
  `VoiceNotePlayer`, and `VoiceNoteControlRow` from Builds 1/2 (no new types). It holds its OWN
  instances so the sheet's audio is isolated — teardown here never affects a logger recording.
  The row is keyed by `session.id.uuidString`.

*formerly "Session-level voice note (v7)" — Shared classes, own instances (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire*

**VN17** *(Amended 2027-01-01, operator-approved; original kept below.)*

**Save on finish (LOCKED):** the session note saves ON-FINISH only (`saveWorkout`), exactly like
  the note text. A recording is stored in `VoiceNotes/` the moment Stop is tapped and held in local state
  (`sessionAudioFilename`/`sessionAudioDuration`), written to `session.audioPath`/`durationSec` in
  `saveWorkout` alongside `note`. ONE write may follow the finish: a transcript that arrives after Save
  is written into the workout's note, and only when that note is still empty. Cancel does not
  persist (the stray file is swept). Discard deletes the file via the funnel.

Original, verbatim:

> **Save on finish (LOCKED):** the session note saves ON-FINISH only (`saveWorkout`), exactly like
>   the note text. A recording is held in local state (`sessionAudioFilename`/`sessionAudioDuration`),
>   written to `session.audioPath`/`durationSec` in `saveWorkout` alongside `note`. Cancel does not
>   persist (the stray file is swept). Discard deletes the file via the funnel.

*formerly "Session-level voice note (v7)" — Save on finish (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2027-01-01 by operator decision (wording approved)*

**VN18** *(Amended 2026-10-17, operator-approved; original kept below.)*

**Discard cleanup (LOCKED):** `discardWorkout` → `deleteSession`, which calls
  `deleteAudio(forId: session.id)` AFTER its one save succeeds — so a session recording made
  then discarded is removed even though `audioPath` was never persisted (id-based funnel).

Original, verbatim:

> **Discard cleanup (LOCKED):** `discardWorkout` → `deleteSession`, which calls
>   `deleteAudio(forId: session.id)` BEFORE `context.delete(session)` — so a session recording made
>   then discarded is removed even though `audioPath` was never persisted (id-based funnel).

*formerly "Session-level voice note (v7)" — Discard cleanup (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2026-10-17 by operator decision (wording approved)*

**VN19** *(Amended 2027-01-01, operator-approved; original kept below.)*

**Stop-on-leave (LOCKED):** `FinishWorkoutSheet` never leaves a recorder or a player running behind it.
  PLAYBACK stops when the sheet disappears — on finish, discard AND cancel — and when the app is no longer
  active, as before. A RECORDING in progress is stopped too, and what happens to it depends on how the user
  left: Save Workout stops it and KEEPS it — it is stored and saved with the workout; the app going to the
  BACKGROUND stops it and keeps what was recorded; the app merely becoming inactive (Control Center, a
  notification banner) leaves it running; Cancel and Discard stop it and drop it.
  Independent of `session.status`; does NOT touch the 2026-07-27 black-screen dismissal machinery
  (`onEnded`/`workoutEnded`/`activeSessions.isEmpty`).

Original, verbatim:

> **Stop-on-leave (LOCKED):** a NEW `.onDisappear` on `FinishWorkoutSheet` stops recording AND
>   playback — fires on finish, discard, AND cancel — plus `onChange(scenePhase)` for backgrounding.
>   Independent of `session.status`; does NOT touch the 2026-07-27 black-screen dismissal machinery
>   (`onEnded`/`workoutEnded`/`activeSessions.isEmpty`).

*formerly "Session-level voice note (v7)" — Stop-on-leave (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2027-01-01 by operator decision (wording approved)*

**VN20**

**Session-note delete rule (LOCKED):** empty/clearable only when `note` text is empty AND
  `audioPath == nil`; text and audio are independent fields — a voice-only session note is kept.

*formerly "Session-level voice note (v7)" — Session-note delete rule (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire*

### Session-detail playback

**VN21** *(Amended 2026-10-12, operator-approved; original kept below.)*

**LISTEN-ONLY (LOCKED):** NO record / re-record / note editing from session detail. Deleting a workout or an exercise there (`docs/features/history.md` HI3, HI4) still removes its notes' audio, through the funnel (VN4). Editing notes in history is a separate, unopened question.

Original, verbatim:

> **LISTEN-ONLY (LOCKED):** NO record / re-record / delete / note editing from session detail. Editing
>   notes in history is a separate, unopened question.

*formerly "Read-only playback in session detail" — LISTEN-ONLY (LOCKED) · decisions.md: 2026-08-05 — Voice-note playback added to session detail (closes the History/Today no-playback gap)*

## Current behaviour

### Recording in the logger
Each variation card's note area has a control row (`VoiceNoteControlRow`, keyed by the variation key): **Record**; while
recording, **Stop** with a running timer and a red dot; "Transcribing…"; with audio, **Play/Pause** with the duration and
**Re-record**; with the file missing, "Audio unavailable" and **Re-record** (VN13). Other cards' Record is disabled while
one card records. The first Record asks for the microphone, then speech recognition (VN7). `VoiceNoteRecorder` records
AAC `.m4a`, mono, 44.1 kHz, medium quality, to `tmp/<UUID>.m4a` (VN9), with a 0.2 s timer.

**What a start comes to** (`VoiceNoteRecorder.StartOutcome`; the logger and the finish screen alike, through
`VoiceNoteCaptureShared.startRecording`):
- **Started** — it records, and a "Couldn't start the recording …" message still showing goes.
- **The microphone is not allowed** — nothing records and the "Microphone access needed" alert appears (the capture's
  `microphoneNeeded`); no message.
- **Busy** — a recording is running, or one is being transcribed: nothing happens, no alert and no message.
- **Failed for any other reason** (the audio session or the recorder could not start) — nothing records and "Couldn't
  start the recording — please try again" appears; no alert. The error itself is in the `[FitLog] ⚠️` log.

The user can leave while a start is still asking for the permissions. A start that finishes when the logger no longer
shows that workout and exercise (or the finish screen is no longer open) is dropped at once with `cancel()` — nothing was
said yet — so no recorder runs on unseen.

**Whose recording it is.** `VoiceNoteCapture` takes the card whose Record was tapped — the workout, the exercise and the
variation key, fixed at the tap — and keeps it for that recording. The exercise shown at Stop or later never decides the
note. A start the recorder refuses leaves the card of a running recording alone.

**Leaving while it records** is a Stop at that moment: the recording is stopped and KEPT, in the same one synchronous
call as at Stop (below), on the card its Record was tapped on.
- **Stopped and kept:** Close; Finish, before the finish screen opens (the logger stays shown under it); another exercise,
  from the picker or "Next in routine" (kept first, then the other exercise counts as shown); the logger disappearing in
  any other way; the app going to the background.
- **Runs on:** a variation change within the exercise; the same exercise picked again; the app merely becoming inactive
  (Control Center, a notification banner).

With no recording running, none of these does anything. A recording that can't be stored on leaving says so as at Stop.

**At Stop**, in ONE synchronous call, before anything is transcribed: (1) the recorder stops and hands over the temp file
and the duration, and holds no file any more; (2) `attachRecording` looks the card's note up in the context (a note not
saved yet is found too) or builds a new one with empty text; (3) the file is put in place; (4) a new note is inserted,
`audioPath`/`durationSec` are set and the note is saved; (5) only then the STORED file is transcribed on the device
(`VoiceNoteRecorder.transcribe`, `makeRecognitionRequest`: `requiresOnDeviceRecognition = true`,
`shouldReportPartialResults = false`, VN8), while the card says "Transcribing…". So switching the exercise, closing the
logger or leaving the app after Stop can't lose the recording. There is no transcript when speech is not authorized or
on-device recognition is unsupported, and none counts when it is only spaces: the recording and the note's text then stay
as they are.

**Where the text goes** when the transcript arrives. The note is looked up again by its id; if it is gone (deleted, or its
workout discarded) the transcript is dropped.
- **Still there** — a logger on screen shows that workout AND that exercise: what the note's field shows counts, or the
  stored text while the field is not loaded. Empty: the transcript is saved as the note's text and shown in the field. Not
  empty: nothing changes and "Replace note text?" asks. This goes for ANY logger on screen: one closed and opened again on
  the same exercise has loaded an empty field for that note and would later save it over the transcript, so the words go
  through the capture of the logger now on screen (`VoiceNoteLoggerOnScreen`, a weak reference; the view says when it
  appears, which exercise it shows and when it goes away).
- **Moved on** — another exercise is shown, or the logger is closed: the transcript is saved only if the stored text is
  empty; a note with text is left alone, with no question.

**Putting the file in place.** The file goes to `VoiceNotes/<note.id>.m4a` with `VoiceNoteStore.store(tempURL:as:)`
— through `placeRecording`, the one helper that also places a restore's audio. A re-record REPLACES the earlier take in
ONE step (`replaceItemAt`), only once the new recording is in place: the earlier take is never deleted first, so a
cancelled re-record keeps it, and a failed replace keeps it too. A first take is a plain move. `.complete` protection
then goes on the placed file. `placeRecording` CONSUMES its source — it moves it, or removes it after a failure only
once the destination holds a recording again — so callers pass a throwaway copy and never delete it themselves.
**When placing fails**, "Couldn't save the recording — please try again" appears and `attachRecording` stops there:
nothing about the note changes — no `audioPath`/`durationSec`, no save, no transcript, no "Replace note text?" — so the note keeps its old
take under its old text, and a note that didn't exist yet is never created. **When the note's save fails** after the file
was put in place, the same message appears, nothing is transcribed and no half-made change stays: a note made for this
recording is taken back out of the context, and an existing one gets its `audioPath` and `durationSec` back, by hand, never
a rollback — so no later save stores what the user was told did not save. The file itself stays where it was put: for a new
note it has no owner and the next launch's sweep removes it; for a re-record it has already replaced the earlier take, so
the note plays the new take under the old duration. If the rare failure Apple documents happens
— `replaceItemAt` failing AFTER moving the original aside, reporting where in `NSFileOriginalItemLocationKey` —
`placeRecording` moves the original BACK; if it can't (or no location is reported) it puts the NEW take in instead, so
one take survives, and returns as a success; only if neither can be put in place does it fail, and then the new take is
KEPT in `tmp/` (logged with its path) as possibly the only copy — the launch temp sweep removes it at the next start. A
first take whose move fails is kept the same way. The session note's recording in the finish sheet
(`attachSessionRecording`) is placed the same way, at `VoiceNotes/<session.id>.m4a`, and also stops on a failure, with
the same message, leaving the temp file to the helper. A failed save of a transcript, or of "Replace" in "Replace note
text?", says "Couldn't save the note — please try again", puts the note's old text back and leaves the field as it was. The
texts are constants of `FailureText` (`docs/features/settings-export.md` SE2).
Transcription is best-effort: a recording with pauses can come back truncated or empty (the recognizer finalizes
only the file's last segment); the audio is the reliable record. Diagnostics: `[FitLog] 🎤` (counts and text length,
never the words) and a `[FitLog] ⚠️` error line.
Files: `Views/VoiceNoteCapture.swift` (`VoiceNoteCapture`, `attachRecording`, `VoiceNoteLoggerOnScreen`),
`Views/VoiceNoteCaptureShared.swift` (what both captures do alike), `Views/VoiceNoteRecorder.swift` (with the protocol
`VoiceNoteRecording`), `Views/ActiveWorkoutView.swift` (`VoiceNoteControlRow`, `voiceNoteScreen`),
`Repository/VoiceNoteStore.swift`.

### Playback and stopping
`VoiceNotePlayer.toggle(key:url:)` plays, pauses, or stops one note to start another; each screen (the logger, the
finish sheet, session detail) holds one player, so notes on a screen never overlap (VN11). The logger stops playback on a
variation or exercise change, on leaving the foreground, on Close and Finish, and on disappearing (VN12). That is playback
only: what a leave does to a recording in progress is in "Recording in the logger" and "The session note".
Files: `Views/VoiceNotePlayer.swift`, `Views/ActiveWorkoutView.swift`.

### Storage, the funnel and the sweep
`VoiceNoteStore.directory()` is `Application Support/VoiceNotes/` (created if missing; not injectable). `audioPath` holds
only the filename `"<owner id>.m4a"`; `url(forFilename:)` resolves only that exact UUID shape — anything else points at a
non-existent `invalid.m4a`, so it shows "Audio unavailable" (VN3). `deleteAudio(forId:)` is called by `deleteSession` (each
note and the session note), `deleteVariation` (its notes, and on a last-variation cascade the rest and the session note),
and the logger's empty-note delete. `deleteSession` and `deleteVariation` remove these files only AFTER their one save has
succeeded — a failed delete rolls back and leaves every file (`docs/features/history.md`, "Deleting") — through the
funnel's folder form, `deleteAudio(forId:in:)` (the repository's folder is injectable for tests). A missing file is a
no-op; any other failed removal is logged and the file left, a rare leak accepted. Other code that changes files there: a re-record's `store` replaces the old file
in one step (`placeRecording`, never a delete first), `sweepOrphans` removes unowned files, a restore's
`removeAudioFiles`, a restore's `importAudioFiles` replaces a same-name file (never a listed one, nor any while a recovery is unsure), and `sweepStagedCopies` removes the hidden staging copies a restore or an import left behind (normally duplicates; if a restore is killed mid-replace, one may hold the previous recording, which the restore's safety copy also keeps) — the five direct paths VN4 names. A restore touches this folder only AFTER its store save succeeds, in this order: each backup recording is
put in place FIRST (`BackupService.importAudioFiles`, restore mode) — copied under a hidden temporary name in this folder,
then moved into place in ONE step, replacing a same-name file (`replaceItemAt`), so a copy that fails keeps the old file —
and only after every import has run does `removeAudioFiles` remove the old files that aren't kept — kept are those a
restored owner names AND any name on a store recovery's list (below), since that recording's owner is in a store set
aside, which the restore never saw. A store recovery's recordings are never REPLACED either (VN4): a backup recording
whose name is on any list — or ANY backup recording while the recovery check is unsure — is placed import-style
(`moveItem`, which refuses an existing file), so the device's take stays, byte for byte, and "already exists" is a
logged skip; with no file of that name, the backup's copy goes in. (A re-record after the backup, a store failure and
a restore of the older backup would otherwise replace the newer take, which the safety copy — the fresh store's owners'
audio only — doesn't hold.) If any set-aside store has no readable, well-formed list, it also removes NO old recording
at all. The restore reads the recovery check ONCE (`BackupService.recoveryCheck`), for both steps, finding the store
exactly as the launch sweep does (`RecoveryRecordingsList.storeURL(of:)`): an in-memory store, or no configuration,
reads as unsure in both. Every other restore replaces and removes as before.

**Where the store is** ((dn), operator decisions 2026-10-20, VN6). The store's configuration is defined ONCE,
`FitLogApp.storeConfiguration` (with `FitLogApp.storeSchema`). The launch opens it through ONE step,
`FitLogApp.openStore(_:schema:voiceNotesDirectory:)`, which takes the configuration: it opens the container, and if that
fails it sets aside the files at `RecoveryRecordingsList.storeURL(of:)` on that configuration, sets the recovery flag
and opens a fresh store — the same lookup the launch sweep, a restore, the delete funnel, the re-record and the
repository's deletes use on the container's first configuration (`RecoveryRecordingsList.RecoveryStore.of`). If the
store FILE isn't at that location when a check runs — a REGULAR file; a folder or a symlink at the path doesn't count —
the answer is unsure / can't tell — never clear: a wrong location whose folder exists would otherwise find no set-aside
files there and read as clear. So the sweep deletes nothing, a restore replaces and removes no old recording, and the
delete funnel, the re-record and the repository's deletes destroy nothing and fail (logged `[FitLog] ⚠️ Store recovery
check: no store file <name> in <folder> …`). No legitimate check meets a missing store file: every check runs after the launch container
has opened, and opening creates the file — on a first launch, and on the launch after a recovery, where the
preservation's renames are followed by the fresh store opening, before the sweep.

**The launch sweep** (VN6) runs ONCE per launch, at app startup: `AppDelegate.runVoiceNoteOrphanSweep()`, beside the
temp-file sweep in `didFinishLaunching`, before any screen can create a recording, through a fresh context from the
shared container (FitLogApp hands it to `AppDelegate.launchModelContainer` as it builds it — before didFinishLaunching
— and the sweep deletes nothing if it is missing). `LaunchSweepGate` makes any second call a no-op: a fresh context
can't see another context's unsaved changes, so a mid-session run could delete a just-attached recording. It deletes
any `.m4a` named by neither `ExerciseNote.audioPath` nor `WorkoutSession.audioPath` — but only when it can be SURE
(operator decisions 2026-10-16); each check logs `[FitLog] ⚠️ Voice-note orphan sweep …`, and the next launch tries
again:
1. **Not while a store recovery is unresolved** (`recoveryPending`). When the store fails to load, launch renames it
   aside (`default.store`, `-wal`, `-shm` → `<name>.corrupt-<timestamp>`, beside the store) and opens a fresh, EMPTY
   store, so every older recording's owner sits in the files set aside — which is why the recovery also writes the
   recordings list (below). The sweep deletes nothing while the `storeRecoveryOccurred` flag is set (until the user
   taps OK on "Database Recovery") OR while ANY set-aside store has no readable, well-formed list — the set-aside files
   are the durable signal, since the flag clears on OK — OR when it can't tell (no store URL, no store file at it,
   its folder can't be listed, or a name there carries `.corrupt-` in a form the code doesn't recognise).
2. **Never a listed recording.** With every list in order, a name on ANY recovery's list is never deleted (counted as
   `keptListed`): its owner may be in a store set aside. The rest go through the rules below as before.
3. **Not on a failed owner read.** It reads both owner sets before deleting anything; if EITHER read throws, it deletes
   nothing — a failed read never stands in for "no owners".
4. **Never an old orphan.** An unowned `.m4a` is deleted only if it is under `orphanDeleteWindow` (7 days) old — now
   minus its modification date is less than the window, so a file exactly 7 days old is kept; an older one, an undated
   one or one dated in the future is kept, and the log counts each
   kind. A legitimate orphan is always fresh (a recording whose save never happened — a crash, a cancelled
   session-note recording — is swept at the next launch).
A folder that can't be listed is logged and nothing is deleted; a failed delete is logged and not counted as removed.
Its core, `sweepOrphans(in:noteAudioPaths:sessionAudioPaths:isRecoveryPending:listedNames:now:modificationDate:remove:)`,
returns an `OrphanSweepOutcome` (what it removed, kept and skipped); `sweepOrphans(in:context:storeURL:defaults:now:)`
reads the owners from a store and the recovery state (`recoveryState`: the flag, then `RecoveryRecordingsList.check`);
`sweepOrphans(context:)` runs that over the real folder, with the container's own store URL. After the sweep,
`reprotectAll()` re-applies `.complete` (VN3).
**The recovery's recordings list** ((dm), DATA SAFETY, operator decisions 2026-10-19). In the same step that sets the
store aside — `FitLogApp.preserveCorruptStore`, FIRST, before it renames the store's files, before the fresh store
opens and before any sweep — the recovery writes the name of EVERY entry then in `VoiceNotes/` (recordings, staged
copies, anything else) into `<store>.corrupt-<timestamp>.recordings`, beside the store: one list per recovery
(`RecoveryRecordingsList.write`). Writing it before the renames means an app death between the two leaves a LONE
list, never a set-aside store without its list (which would keep the guard on for good). It is written atomically —
under a hidden temporary name in the same folder, then renamed into place; the rename never replaces an existing list.
If listing `VoiceNotes/`, a name (one with a `/`, a line break or a NUL can't go on a list), the write or the rename
fails, NO list is written and the temporary file is removed — so the guard stays fully on. A set-aside `-wal` or
`-shm` (or the store itself) whose rename fails is logged, never swallowed; it stays where it was, under its own
name. No clock is involved: the list records what existed, so a clock correction or
a device migration can't make an old recording look new (a creation-date comparison was rejected for that reason).
The format is plain, versioned and strict — UTF-8, every line ending in a line feed, the last included:
`FitLog recordings list` / `version 1` / `count <N>` / the N names, one per line / `end`. `<N>` is plain decimal with
no sign or leading zero; no name is empty, `.` or `..`, holds a `/`, line feed, carriage return or NUL, or appears
twice; the writer sorts them, the reader doesn't require it. Anything else — another header or version, a wrong count,
a missing `end` or final line feed, anything after it, invalid UTF-8 or a byte-order mark — is UNREADABLE, the same as
no list. `RecoveryRecordingsList.check(storeURL:)` is what the sweep and a restore read: `.clear(listed:)` only when the
store file exists, the store's folder can be listed, every name there carrying `.corrupt-` is a set-aside store file or a list, every
set-aside store has its list, and each of those lists is well-formed; otherwise `.unsure`. A LONE list — one whose
timestamp no set-aside store file carries — is IGNORED: it protects nothing and never makes the check unsure, even if
malformed. Since the list is written before the renames, a lone list means no store was set aside for it (the app
died in between, or every rename failed), so its recordings' owners are still in the store in place, or in a later
recovery's set-aside store, which needs its own list; ignoring it exposes nothing set aside, while honouring a damaged
one would switch the sweep off for good over a store that was never set aside. Nothing reads the list's
names as paths, and nothing set aside — store files, lists or the copies folders — is ever deleted or moved; the only
writes to a copies folder are the recovery's copies and the clones made before a delete or replace (below). The timestamp is a FREE one
(`RecoveryRecordingsList.freeTimestamp`): the given second, or the first later one for which none of that recovery's
names — the three set-aside store files, the list, the copies folder — exists yet, so two recoveries in the same
second (or after a clock set back) never share a timestamp or adopt each other's list; with no free second in the
next 10,000, nothing is set aside. The list is flushed to disk (`FileHandle.synchronize`) before it is renamed into
place.
**The recovery's copies** (operator decision 2026-10-19, VN6). In the same step, after the list and BEFORE the
renames, the recovery copies every entry then in `VoiceNotes/` into `<store>.corrupt-<timestamp>.VoiceNotes/`, beside
the set-aside store (`RecoveryRecordingsList.copyRecordings`, `copyItem` — an APFS clone, taking almost no extra
space). `VoiceNotes/` is listed ONCE for both the list and the copies (`listVoiceNotes`); if it can't be listed,
neither is made. Each copy is made under a hidden temporary name (`.<name>.<UUID>.partial`), given `.complete`
protection like the recordings themselves (VN3), then renamed into place — so a copy that fails partway never sits
under the recording's name. A copy that fails is logged and the rest go on; whatever was copied is kept, and the list
and its protections are exactly as without the failure. The list protects a name only while no live owner claims it:
once a restore or an import brings a listed owner back, deleting it (the funnel) or re-recording it (the one-step
replace) acts on the live file — and the set-aside store's take survives in this folder.
**Privacy — what the copies keep** (operator decision 2026-10-19, confirmed after the security review). Every recording
present at a store recovery is kept as a copy in `<store>.corrupt-<ts>.VoiceNotes/`, and it STAYS there even if the
user later deletes its note: it is part of keeping the set-aside data whole, under CLAUDE.md's store-preservation
rule. In the rare no-list state, a recording deleted later is also cloned there first. These copies are not visible
in the app and can't be removed from it; they are NOT in the app's own export, and they ARE included in iCloud and
computer device backups. Planned follow-up: a Settings action to discard recovered data (see Known issues).
**Clone before destroying — never move** (operator decisions 2026-10-19, VN6). A copy can fail at a recovery — a full
disk, or a locked phone, since recordings are `.complete` — and a set-aside store can lack a usable list. So before
anything deletes or replaces a recording, `RecoveryRecordingsList.cloneBeforeDestroying` CLONES it (`copyItem`, under the
hidden `.partial` name, given `.complete`, then renamed into place; the folder created if missing) into: (a) the copies
folder of every recovery whose list names it and whose copies folder doesn't hold it yet — "uncopied", computed, no
marker; and (b) while ANY set-aside store has no readable, well-formed list (or a set-aside name isn't recognised), the
NEWEST set-aside store's copies folder, for ANY recording, unless that folder already holds the name — the accepted
trade-off: in that rare state, a deleted recording's copy stays beside the set-aside data. The live recording is never
moved: a delete removes it only after its save, as for any recording; a re-record replaces it only after the clone is
in place. If a needed clone can't be made, NOTHING is deleted or replaced and the operation the user sees fails: a
re-record (`store`) throws before anything is replaced ("Couldn't save the recording — please try again"; the new take
stays in `tmp/`, removed by the launch temp sweep), and `WorkoutRepository`'s deletes clone BEFORE their one save, so a
failed clone rolls the delete back (the delete's own failure text: `docs/features/history.md` "Deleting"). There is no undo: a clone kept after a failed save — or a crash
between the clone and the save — is simply the copy that recovery should have had; the live recording is untouched.
The funnel (`deleteAudio(forId:in:)`) makes the same check for every caller, deleting nothing on a failed clone
(logged). If FitLog can't tell — it can't find the store file (see "Where the store is", below), or can't look in the
store's folder or in a copies folder (no container or configuration to look at; the store's folder can't be listed; a copies folder that exists can't be listed — never read
as empty), or can't find where a copy should go (a set-aside name it doesn't recognise, with no set-aside store file to
name a copies folder after) — nothing is deleted or replaced, and the operation fails. An unreadable or malformed LIST
is not one of these: it is case (b), which clones. A copies folder that doesn't exist holds nothing;
the first clone creates it. Only an EXPLICIT in-memory configuration (`RecoveryRecordingsList.RecoveryStore.of`) has
nothing to protect, since no recovery can set anything aside beside a store with no file. A recording is cloned into
each folder it belongs in ONCE: `ClonePlan.folders(for:)` names each folder once, even when the newest set-aside store
is both the recovery whose list names it and the no-list target. What each copies folder holds is read the first time
that folder is needed (`ClonePlan.heldNames`, through `RecoveryRecordingsList.IO`) and updated after every clone, so a
later recording or a later step of the same operation never clones the same name there twice. With no file to delete,
the funnel reads no plan at all. Each operation reads the
store's folder, every list and every copies folder ONCE (`clonePlan`, built on the same `scan` that `check` uses, so
both apply the same rules), then decides every recording from memory. The app reads only WHICH names a copies folder
holds; it never reads, moves or deletes a copy, and the check recognises the folder's name and ignores it. The
recovery's own copies and every clone are made by ONE helper (`clone`).
**The staged-copy clean-up** ((dt), DATA SAFETY and privacy) runs in the SAME once-per-launch gate, FIRST — before
the orphan sweep, and even when the container is missing (it needs no store). A restore or an import copies each
backup recording into this folder under a hidden name, `.<UUID>.restoring` — THE staging name,
`VoiceNoteStore.stagedCopyName()`, which `BackupService.stagedCopyURL(in:)` uses and `isStagedCopyName` matches (a
fresh random `UUID().uuidString`: uppercase, hyphenated) — then moves it into place; an app death between the two leaves
the copy for good — the orphan sweep reads only `.m4a`, and `reprotectAll` never gives it `.complete`.
`VoiceNoteStore.sweepStagedCopies(in:changedBefore:entryInfo:remove:)` removes them. Its PRIMARY protection is the
timing: it runs once, at startup, on the main thread like every restore and import, before any screen exists — so no
restore or import can be staging while it runs. On top of that it removes ONLY regular files directly inside
`VoiceNotes/` whose names are exactly that pattern and whose CHANGE time (`attributeModificationDate`, the inode's
ctime) is before this launch. The change time, not the modification date: a copy keeps its source's modification date,
so a copy staged this launch from an old backup would look as old as a leftover; every copy resets the change time.
Never a `<UUID>.m4a` recording, a near-miss name, a folder, a symbolic link (its target never followed), anything in a
subfolder, or an entry with no readable change time. It deletes with `unlink(2)` (`VoiceNoteStore.unlinkEntry`), which
can never remove a folder or its contents. A folder that can't be listed or a failed delete is logged
(`[FitLog] ⚠️ Staged-copy clean-up …`) and skipped — never thrown, so it never blocks a launch.
Why removing a leftover loses nothing: the staged copy carries a fresh random name, so nothing in the app could ever
match it back to its note — no restore, import, undo or note looks for it; and it is normally a duplicate of a
recording still on disk where it came from (a user-picked backup and the iCloud package are read in place, never
moved; an undo's source snapshot is pruned only after the restore returns, which a killed run never reaches); if a
restore is killed mid-replace, one may hold the previous recording, which the restore's safety copy also keeps. So
the sweep's removal loses
nothing recoverable through the app. Getting such a recording back is a separate matter: running an import or restore
again from the same backup puts it in place, but after an interrupted UNDO the undo's source snapshot is no longer the
one Undo picks — the undo's own newer safety copy is — so the app offers no way back to it (see Known issues).
Files: `Repository/VoiceNoteStore.swift`, `Repository/RecoveryRecordingsList.swift`,
`Repository/WorkoutRepository.swift`, `FitLogApp.swift`, `Repository/BackupService.swift`.

### The empty-note rule
An emptied note is deleted only when it also has no audio; a voice-only note keeps its row with empty text (VN5). The rule
is in `WriteCommandExecutor.applyNoteText`, shared by the logger and Coach; the logger then calls `deleteAudio(forId:)` on
a deleted note.
Files: `Agent/WriteCommandExecutor.swift`, `Views/ActiveWorkoutView.swift`.

### The recording temp
A temp is created by `startRecording`. At Stop the recorder hands it over and it is moved into `VoiceNotes/` at once, before
the transcription, which reads the stored file; a leave that keeps the recording is such a Stop. `cancel()` deletes the
temp of a recording IN PROGRESS — called only when the finish screen goes away without keeping it (Cancel, a swipe down,
Discard) and for a start that finished after its screen had left; after Stop the
recorder holds no file, so `cancel()` deletes nothing and "Transcribing…" goes on. So a temp left in `tmp/` is an orphan
only if the app died while recording, or if placing it failed and it was kept as possibly the only copy; the launch temp
sweep (`TempFileSweeper`) deletes it, and only if it was last modified before launch, so a live recording is never
touched.
Files: `Views/VoiceNoteRecorder.swift`, `Repository/VoiceNoteStore.swift`, `Utilities/TempFileSweeper.swift`.

### The session note
`FinishWorkoutSheet` has its own capture (`VoiceNoteSessionCapture`, with its own recorder) and player (VN16) and the same
control row, keyed by `session.id.uuidString`. At Stop, before any transcription, `attachSessionRecording` puts the
recording at `VoiceNotes/<session.id>.m4a` and the capture holds its name and duration from that moment; nothing is written
to the workout yet. Save persists `audioPath` and `durationSec` with the note through `finishSession` (VN17) — also while
the card still says "Transcribing…". When the file can't be stored, the earlier take, its name and its duration stay.
What a start comes to is as in the logger ("Recording in the logger").

**Leaving while it records** (VN19):
- **Save Workout** ("Finish anyway" included) stops and stores it first (`recordingToSave()`), then saves the workout with
  it. If it can't be stored, "Couldn't save the recording — please try again" appears and the workout is saved with the
  earlier take, or with none. After a Save Workout that failed, the recording is still held for the second try.
- **The app going to the background** stops and stores it, held for Save as after a Stop; the workout is not written.
- **The app merely becoming inactive** (Control Center, a notification banner) leaves it running.
- **Cancel, a swipe down and Discard Workout** stop it and drop it: its temp file is deleted and nothing is stored. A
  Discard that failed leaves the screen open and the recording running.

Where the transcript goes:
- **The screen is open** (also after a Save Workout that failed): an empty field is filled, a field with text gets "Replace
  note text?"; nothing is stored until Save.
- **After a saved Save Workout:** the workout is looked up by its id, and the transcript is saved as its note only if that
  note is still empty; a typed note is left alone, with no question. A failed save puts the note back and says "Couldn't
  save the note — please try again". A workout that is gone gets nothing.
- **After Cancel, a swipe down or Discard Workout:** it is dropped.

Cancel persists nothing, so the file of a recording already stopped has no owner
until the next orphan sweep. Discard deletes the session through `deleteSession`, which removes the file once its save has succeeded (VN18). The
sheet stops playback on Cancel, on disappearing and on leaving the foreground (VN19). The note field's
keyboard dismisses by scrolling or with "Done"; a tap-outside gesture was deliberately NOT added — a full-sheet tap
swallows the Save and Discard taps and breaks `DiscardWorkoutUITests`. A session note counts as present when it has text or audio (VN20).
Files: `Views/VoiceNoteCaptureSession.swift`, `Views/VoiceNoteCaptureShared.swift`, `Views/FinishWorkoutSheet.swift`,
`Agent/WriteCommandExecutor.swift`.

### Listen-only playback in session detail
`SessionDetailView` (History and Today's "Last Workout" card) shows `NotePlaybackControl` — play/pause and the duration —
for the session note (in the header) and each variation note that has audio, through one player stopped on disappearing
and on leaving the foreground, resolving files with the SAME `VoiceNoteStore.url(forFilename:)` as the logger; a missing
or invalid file shows "Audio unavailable" (VN13). No record, re-record or note edit there (VN21).
Files: `Views/HistoryView.swift`, `Views/NotePlaybackControl.swift`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The v6 and v7 migrations open older stores with the audio fields nil** (VN1, VN15). → `VoiceNoteMigrationTests`
  (fixture `store-v5.sqlite`), `SessionVoiceNoteMigrationTests` (fixture `store-v6.sqlite`); both run by
  `schema-guard-clear.sh`. Each test copies its committed fixture to a temp folder before opening it (opening writes the
  migration, and the fixture must stay pristine). Each field-adding migration needs its own captured fixture and test.
- **Only `<UUID>.m4a` resolves; stored files are `.complete`; `reprotectAll` upgrades old files** (VN3). →
  `VoiceNoteStoreTests` (temp folders; the simulator does not report the protection class).
- **A recording is put in place in ONE step and never by deleting the destination first; on a failure the old take
  survives, the source is removed only once the destination holds a recording again, and the rare stranded-original
  replace is recovered — the original moved back, else the new take put in, else the new take kept** (VN4). →
  `VoiceNoteStoreTests` (`testPlace_…`: a failing replace and move injected through `RecordingPlacementOps`; a stranded
  original with and without its reported location, and with each recovery move failing; and one test on the REAL
  file operations, the new take's folder read-only — the destination is never left empty). That `attachRecording` and
  `attachSessionRecording` STOP on a placement failure — no save, no transcript, the old take, its name and duration as
  before, the temp file not deleted by the capture → `VoiceNoteCaptureLoggerTests` (`testStoringTheFileFails_…`),
  `VoiceNoteCaptureSessionTests` (`testStoringTheFileFails_…`).
- **A recording is stored at Stop, before any transcription; only the STORED file is transcribed, and `cancel()` after
  Stop deletes nothing** (VN17) → `VoiceNoteCaptureLoggerTests.testStop_storesTheFileAndTheNote_beforeTheTranscriptionAnswers`,
  `VoiceNoteCaptureSessionTests.testStop_storesTheFileAndHoldsIt_beforeTheTranscriptionAnswers` and
  `testSaveWorkout_whileTranscribing_savesTheRecording` (a transcription the test holds back, a stand-in recorder, a temp
  folder). Never put an `await` between Stop and the note's save.
- **A recording stays with the card its Record was tapped on** → `VoiceNoteCaptureLoggerTests`
  (`testAnotherExerciseShownAfterStop_…`, `testAnotherExerciseShownBeforeStop_…`, `testARefusedStart_…`).
- **A transcript never overwrites a text without asking, and is never lost while the note is empty** → the logger:
  `VoiceNoteCaptureLoggerTests` (`testStillThere_…`, `testMovedOn_…`, `testReopenedLogger_…`, `testNoTranscript_…`,
  `testNoteDeletedMeanwhile_…`); the finish screen, before and after Save and after Cancel: `VoiceNoteCaptureSessionTests`
  (`testOpen_…`, `testAfterAFailedSaveWorkout_…`, `testAfterSave_…`, `testGoneWithoutASave_…`). A failed text save, and
  Replace → `testTranscriptSaveFails_…`, `testReplace_…`, `testAfterSave_transcriptSaveFails_…`.
- **A failed save of the recording leaves no half-made note**, also after a later save → `VoiceNoteCaptureLoggerTests`
  (`testAttachSaveFails_…`, `testAttachSaveFailsAfterPendingChangesProcessed_…`).
- **A recording in progress is kept when the user leaves, and only Cancel and Discard drop it** (VN19) →
  `VoiceNoteCaptureLeavingTests`: the logger's Close or going away, Finish, another exercise and the background
  (`testLogger_closeOrGoingAway_…`, `testLogger_finish_…`, `testLogger_anotherExercise_…`, `testLogger_background_…`), each
  kept at once, before any transcription answers; the same exercise again and a merely inactive app leave it recording
  (`testLogger_sameExerciseAgain_…`, `testLogger_inactive_…`); nothing without a recording, and the message when it can't
  be stored (`testLogger_leavingWithoutARecording_…`, `testLogger_leaving_whenTheFileCantBeStored_saysSo`); the finish
  screen's Save Workout, also after a failed one, and the background (`testFinishScreen_saveWorkout_…`,
  `testFinishScreen_aFailedSaveWorkout_…`, `testFinishScreen_background_…`, `testFinishScreen_inactive_…`); Cancel and
  Discard (`testFinishScreen_cancel_…`, `testFinishScreen_discard_…`). Keep the stop BEFORE the logger counts as gone or as
  showing the other exercise.
- **A start that finishes after the user left records nothing** → `VoiceNoteCaptureLeavingTests`
  (`testLogger_aStartThatFinishesAfterTheLoggerLeft_recordsNothing`,
  `testFinishScreen_aStartThatFinishesAfterTheScreenLeft_recordsNothing`).
- **A start that did not work says the real reason** — the alert only for the microphone, the message only for another
  failure, neither while busy; a start that works takes only its own message away → `VoiceNoteCaptureStartTests`
  (`…_microphoneNotAllowed_…`, `…_failedForAnotherReason_…`, `…_busy_…`, `…_aStartThatWorks_…`, for both captures). The
  REAL recorder's four outcomes, and that a refused speech recognition never blocks a recording (VN7), through the
  recorder's own seam, its init's arguments → `testRealRecorder_…` there.
- **The views' own wiring of the captures** — when the logger and the finish screen say they appeared, which exercise is
  shown, that Finish was tapped, that the app moved, that they saved or went away; that Save Workout saves
  `recordingToSave()`; the alert bound to `microphoneNeeded`; the control row — → NO GUARD (view code, read in review).
  That the REAL recorder opens the audio session and records, hands its file over at Stop and holds it no longer → NO
  GUARD (it needs a microphone; device-only).
- **The recognition request is on-device with partials off** (VN8). → `VoiceNoteRecorderTests`.
- **The empty-note rule** (VN5). → `NoteClearRuleTests`.
- **Missing or invalid audio shows "Audio unavailable"; session audio plays like a note's** (VN13, VN21). →
  `NotePlaybackControlTests`; UI `VoiceNotesScreenshotTests.testSessionDetailPlaybackControlDark`. Any screenshot target
  is brought fully into view with the shared `ScreenshotVisibility.scrollUntilFullyVisible` (which fails if it can't) —
  never a bare wait or an `isHittable` loop.
- **The orphan sweep deletes only when it can be sure** (VN6): NOTHING while a recovery is unresolved (the flag set,
  or any set-aside store without a readable, well-formed list, or it can't tell), NOTHING when either owner read
  fails, never a name on any recovery's list, and never an unowned recording older than 7 days, undated or
  future-dated; otherwise exactly the fresh unowned, unlisted `.m4a` go and both owners' files stay. →
  `VoiceNoteOrphanSweepTests` (temp folders and its own UserDefaults suite; failing reads, the recovery state, a fixed
  clock, the date reader and the remover injected; the real launch path's reads through an in-memory store; the
  review's case — the flag cleared, a set-aside store without a list, 2-day-old recordings; with a real recovery's
  list, a listed fresh orphan kept and an unlisted one deleted; a failed list write, two set-aside stores one without
  a list, each kind of malformed list, a pending recovery with a good list, an unrecognised set-aside name → nothing
  deleted; a lone list → ignored, its names swept as before, and an in-memory store → unsure, in
  `RecoveryRecordingsListTests`). Never let a failed read fall back to an empty owner set, never treat a missing or malformed list as an
  empty one, never sweep while a set-aside store has no list, and keep the window one named constant
  (`orphanDeleteWindow`).
- **A recovery writes the list of every `VoiceNotes/` entry, atomically, or none; the format is strict** ((dm)). →
  `RecoveryRecordingsListTests` (temp folders; the exact bytes; an empty folder; the listing, the write and the rename
  failing through `RecoveryRecordingsList.IO`, and a name that can't go on a list — no list and no temporary file
  left; written under a hidden temporary name, then renamed, before the store is set aside
  (`testRecovery_writesUnderATemporaryName_thenRenames_beforeTheStoreIsSetAside`); a second write never replaces a
  list; each kind of set-aside file needing its list; the copies byte for byte, a partial copy failure keeping the
  list and its protections; two recoveries in the same second getting different timestamps, and every recovery name
  making a second taken), and
  `StorePreservationTests`. That FitLogApp passes the REAL `VoiceNoteStore.directory()` at the real recovery → NO
  GUARD (the container closure can't be run in a test).
- **A restore never removes or replaces a listed recording, and removes or replaces none while a recovery is unsure;
  an in-memory store is unsure** (VN4) → `BackupRestoreAllOrNothingTests` (`testRestore_afterRecovery_…` — the device's
  newer listed take kept byte for byte, and the same while unsure; `testRestore_inMemoryStore_…`), through
  `BackupService.storeURLOverride`; restore tests that need the old replace-and-remove pass a clean store folder
  (`cleanStoreURL()`). The check is read exactly once per restore, for both steps
  (`testRestore_readsTheRecoveryCheckExactlyOnce_andBothStepsUseIt`, through `BackupService.recoveryCheckReader`).
  That the restore reads the container's own store in production → NO GUARD beyond review.
- **A delete or re-record of a restored, listed owner never destroys the set-aside store's take** (VN6) →
  `BackupRestoreAllOrNothingTests.testAfterRestore_deleteOrReRecordAListedOwner_leavesTheSetAsideCopyUntouched`.
  App code may list WHICH names a `<store>.corrupt-<ts>.VoiceNotes/` folder holds and add clones to it; never let it
  read, move or delete a copy there, and never read a folder it can't list as empty.
- **Before a delete or replace, a recording the set-aside store may own is CLONED — never moved; a failed clone
  deletes or replaces nothing and fails what the user sees** (operator decisions 2026-10-19, VN6) →
  `UncopiedListedRecordingTests` — (a) a listed, uncopied recording: the funnel clones it byte for byte, then removes
  the live file; a failed clone deletes nothing; a copied one is removed as normal with no clone; a copies folder that
  couldn't be created is made by the first delete; the re-record clones, then replaces, and a failed clone throws with
  nothing replaced. (b) no usable list: a deleted or re-recorded recording — even one made after the recovery — is
  cloned into the NEWEST set-aside store's copies; a failed clone deletes or replaces nothing; a missing store
  folder destroys nothing. The repository's delete: the clone exists, and the live file still does, AT the save
  (observed from `deleteSaveFault`), the live file removed only after; a failed clone fails the delete with nothing
  changed; a failure between the clone and the save leaves both; the no-list case through the repository; every copy
  given `.complete`. Never let the funnel, the re-record path or a repository delete remove or replace a recording
  before `cloneBeforeDestroying` has run, never move the live recording, and never treat "can't tell" as nothing to
  protect.
- **The recovery lookups find the file the real container opens; a missing store file is never clear** ((dn), VN6) →
  `StoreLocationTests` — the proof
  (`testLaunchContainer_opensTheSharedConfigurationsFile_theOneEveryRecoveryLookupUses`, SIMULATOR ONLY — it writes into
  the real store it runs against, so elsewhere it is skipped: a probe — a failed, unanswered turn-log row dated 1970,
  not user data, which a leftover would show nowhere but the DEBUG diagnostics in Settings — saved through the REAL
  launch container is read back through a separate, read-only container opened at exactly the looked-up URL, and is
  absent from another store file, so a lookup naming any other file fails; `storeURL(of:)` is also
  `FitLogApp.storeConfiguration.url` and `launchRecoveryStore()` is `.at` it, and after the save its `-wal` exists;
  nothing renamed or deleted; the probe's clean-up is registered before the insert, saves with `try` and confirms the
  row gone); the open-and-preserve step — a failed open renames exactly the configuration's three files, bytes intact,
  and nothing beside them, writes the list, sets the flag and opens a fresh store at the same URL
  (`testOpenStore_aFailedOpen_…`); a healthy open sets nothing aside, writes no list or copies, leaves the flag unset
  and opens the same store (`testOpenStore_aHealthyOpen_…`); both opens failing throws after setting the store aside
  once (`testOpenStore_bothOpensFail_…`); a fresh container creating its store file as it opens, before any save (the
  first launch); a location whose folder exists but whose store file doesn't → unsure for the sweep, and can't tell for
  the delete funnel and the re-record, destroying nothing; a folder or a symlink at the store path → the same
  (`testAFolderAtTheStorePath_…`, `testASymlinkAtTheStorePath_…`); the store file present but its folder unlistable →
  the same (`testStoreFolderCantBeListed_…`); the same for a restore,
  `BackupRestoreAllOrNothingTests.testRestore_storeFileMissingAtTheLocation_readsAsUnsure_replacesAndRemovesNothing`.
  Tests that set a store aside put the fresh store file back before they check, as the launch does. Never build the
  launch container from any configuration but `FitLogApp.storeConfiguration`, and never let a missing store file read as
  clear. That the launch container's closure calls `openStore` with `FitLogApp.storeConfiguration`, and that it stops
  the launch (`fatalError`) when `openStore` throws → NO GUARD beyond review (the closure can't be run in a test); the
  proof test covers the container it built.
- **The production sweep entry finds the store as at launch** → `VoiceNoteOrphanSweepTests.testProductionEntry_…`
  (`sweepOrphans(context:in:defaults:)` with an injected folder: an on-disk store with and without a recovery, an
  in-memory store → nothing deleted).
- **The launch sweep runs once per launch, at startup** (VN6). → `VoiceNoteOrphanSweepTests.
  testLaunchSweepGate_runsTheSweepOncePerLaunch` (the gate). WHERE it is called — `AppDelegate.didFinishLaunching`, and
  not from a view's `.onAppear` — → NO GUARD; the gate keeps any extra call harmless.
- **The staged-copy clean-up removes only stale, exactly-named staged copies** ((dt)): only regular files directly
  inside the folder, named exactly `.<UUID>.restoring` in `uuidString`'s form, whose CHANGE time is before the launch;
  never a `<UUID>.m4a` recording, a near-miss name, a folder or a symlink (or its target); an entry with no readable
  change time is kept; it deletes with `unlink(2)`; a failed delete never throws. → `VoiceNoteStagingSweepTests` (temp
  folders; the cut-off, the entry reader and the remover injected; the cut-off tested on a real `copyItem` from an
  old-dated source, so comparing the modification date fails it). Never widen the pattern to reach a recording, never
  compare the modification date, never drop the cut-off, and never follow a link. The staging name is ONE function,
  `VoiceNoteStore.stagedCopyName()`, used by `BackupService.stagedCopyURL(in:)` and matched by `isStagedCopyName` →
  `testStagedCopyURL_isWhatTheSweepMatches`; `importAudioFiles` must stage only through `stagedCopyURL` (that call →
  NO GUARD beyond review). That it runs in the launch gate, at startup before any screen, and before the orphan sweep —
  its primary protection → NO GUARD (the call site, as above).
- **`reprotectAll(in:)` re-protects every `.m4a`** (VN3). → `VoiceNoteStoreTests` (temp folders).
- **The delete funnel and the real-folder calls (`deleteAudio(forId:)`, `sweepOrphans(context:)`, `reprotectAll()`)**
  (VN4, VN6). → NO GUARD: `VoiceNoteStore.directory()` is not injectable, so no test touches the real files; these were
  device-verified (Phase 2b sign-off, 2026-10-12). Any change to a removal path must be re-verified on the device.
- **The permission prompts, the microphone, transcription, playback and stop-on-leave on a real phone** (VN7–VN12, VN19).
  → NO GUARD; device-only (Phase 2b sign-off). What the captures decide on a leave and on a start is guarded above.
- **The recording temp is swept only when older than launch** → `TempFileSweeperTests`.
- **The backup, restore, import and delete tests never touch the real recordings folder** ((ga)). Unit tests run
  inside the app, so `VoiceNoteStore.directory()` is the app's real `VoiceNotes/` — on a phone, the user's. Those tests
  pass a temp folder of their own: `BackupService.isolated(sandbox)` (`FitLogTests/TestIsolation.swift`), the
  repository's `audioDirectoryOverride`, `WriteCommandExecutor(context:notifier:audioDirectoryOverride:)`, or
  `CoachModel(…, audioDirectoryOverride:)` for a confirmed discard. → `AgentDiscardSessionTests`
  (`testDiscard_throughTheExecutorsAudioSeam_removesTheRecordingFromTheTestsFolder`,
  `testDiscard_confirmedInCoach_throughCoachModelsAudioSeam_removesTheRecordingFromTheTestsFolder`: each seam's discard
  removes a recording from the TEST's folder); the tripwire, `armRealStateTripwire()`, armed by those test classes: it
  fails a test that changes anything in the real `VoiceNotes/` folder (a missing folder reads as an empty one) or in a
  store recovery's set-asides beside the real store. Not yet every test: the other users of `WriteCommandExecutor` and
  `CoachModel` (about 36 test files) still build them without the seam, so a delete there would use the real folder.

## Known issues

- A recognizer that returns neither a final result nor an error would leave the card at "Transcribing…" — not seen on a
  device. → roadmap: (cx)
- After an interrupted UNDO (the app killed while the undo puts its recordings in place), the undo's source snapshot
  is still on disk but is no longer the one Undo picks: the undo's own newer safety copy is, so a second Undo restores
  that and then prunes the source snapshot. A recording the killed undo hadn't yet put in place has no way back
  through the app. The staged-copy clean-up does not cause this — its copy could never be matched back to its note.
  → roadmap: (fg)
- A store set aside by a recovery BEFORE the recordings list existed (before 2026-10-19) has no list, so on that
  device the orphan sweep stays off, and a restore removes no old recording AND replaces none — every backup recording
  whose name is already on the device keeps the device's take — until its set-aside files are dealt with; by design
  (on doubt, delete nothing). → roadmap: (fv)
- The recovery's copies folders (`<store>.corrupt-<ts>.VoiceNotes/`) are never cleaned up — by design, under
  CLAUDE.md's store-preservation rule (a set-aside store and everything kept with it is never deleted); APFS clones
  take almost no space, and neither does a clone made before a delete. → roadmap: (fv)
- Privacy: a recording deleted after a store recovery can survive the delete. Every recording present at the recovery
  stays as a copy in `<store>.corrupt-<ts>.VoiceNotes/` even after the user deletes its note, and in the rare no-list
  state a recording deleted later is cloned there first. The copies aren't visible in the app and can't be removed
  from it; they're NOT in the app's own export but ARE in iCloud and computer device backups. By design (operator
  decision 2026-10-19, store-preservation rule). Planned follow-up: a Settings action to discard recovered data. →
  roadmap: (fv)
- A crash mid-copy leaves a hidden `.<name>.<UUID>.partial` file in a copies folder, which the app never touches. A copies
  folder is created with `.complete` protection, so a file CREATED in it takes that class from its creation; whether
  an APFS clone (`copyItem`) takes the folder's class or keeps its source's isn't visible in the simulator — the
  sources are recordings, `.complete` themselves — and `protect` then sets it explicitly. A crash before `protect`
  could therefore leave a `.partial` without it only if the clone neither inherited nor kept `.complete`; to be
  confirmed on a device. → roadmap: (fv)
- The orphan sweep and a restore honour the lists, but the staged-copy clean-up does not: a leftover
  `.<UUID>.restoring` copy that was in `VoiceNotes/` at a recovery is on its list and is still removed at the next
  launch. It is normally a duplicate ((dt)); the one case where it could hold the only copy — a restore killed while
  replacing a LISTED recording — can no longer happen, since a restore never replaces one. A crash between the list's
  temporary write and its rename leaves a hidden `.<list name>.<UUID>.tmp` beside the store, which nothing removes or
  reads (it comes before the renames, so the store was never set aside). → roadmap: (fv)
- A restore can SILENTLY keep the device's recording instead of the backup's: a listed name — or any name while a
  recovery is unsure — whose file already exists keeps the device's take, logged only (`[FitLog] ⚠️ Restore kept the
  device's …`); "Restore Complete" doesn't say so, and the backup's take for that note is not put in place (it is still
  in the backup). → roadmap: (dv)
- The delete funnel and the calls that use the real folder have no automated test, because `VoiceNoteStore.directory()`
  is not injectable; the sweep's logic and `reprotectAll(in:)` are tested against temp folders. → roadmap: (da)
- A recording with pauses transcribes truncated or empty; the fix — streaming recognition during recording, still on
  the device — is parked. → roadmap: "PARKED — streaming voice-note transcription"

## History

The original doc, verbatim and not authoritative: `docs/archive/features/voice-notes-2026-10-12.md` — including the
transcription investigation, the backup notes, the screenshot hardening and the changelog. The why behind every decision
above is in `docs/decisions.md`. No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| LOCKED #1–#14 | VN1–VN14 |
| "Session-level voice note (v7)" — Schema v7, Shared classes, Save on finish, Discard cleanup, Stop-on-leave, Session-note delete rule (all LOCKED) | VN15–VN20 |
| "Read-only playback in session detail" — LISTEN-ONLY (LOCKED) | VN21 |
| "LOCKED stop-on-leave, decision #12" (cited in session-detail playback) | VN12 |
| "On-device-only decision #8 stays LOCKED"; "LOCKED #8" (in the transcription section) | VN8 |
| "What it does", "Key files", "How it works" | Current behaviour |
| "Backup" (audio OUT; payload 3.0) | `docs/features/settings-export.md` (the backup's owner); VN14, amended 2026-10-12 (audio in the backup when opted in) |
| "Session-level voice note" — missing-file safety, keyboard dismissal | Current behaviour "The session note" |
| "Edge cases & nuances" — voice-only note, re-record, one at a time, the recording temp | Current behaviour |
| "Edge cases & nuances" — migration fixture; the field-add learning | Rules for changing it |
| "Transcription behavior & limitation" | VN8; Current behaviour "Recording in the logger"; Known issues (the parked streaming fix) |
| "Read-only playback in session detail" (the rest) | Current behaviour "Listen-only playback in session detail" |
| "Open items" — device sign-off | retired — fulfilled (Phase 2b signed off 2026-10-12) |
| "Open items" — transcription hang guard | Known issues (cx) |
| "Open items" — session-note surfacing in History | retired — fulfilled (the session note plays in the session-detail header) |
| "Open items" — transcription completeness; History/Today playback | retired — fulfilled / superseded (VN8; session-detail playback shipped 2026-08-05) |
| "Testing limitations (audio file cleanup)" | Rules for changing it; Known issues (da) |
| "Screenshots (simulator, dark)" | Rules for changing it (`VoiceNotesScreenshotTests`) |
| "Changelog" | History (the archive) |
