# Voice notes

An optional voice recording on a per-variation note or on the workout's session note: recorded in the logger or the
finish sheet, transcribed on the device into the note's text, played back inline, and listen-only in session detail.

## Scope

**Owns:** the audio fields on `ExerciseNote` and `WorkoutSession`; `VoiceNoteStore` (storage, filename guard, file
protection, the delete funnel, the orphan sweep); `VoiceNoteRecorder` (permissions, recording, transcription);
`VoiceNotePlayer`; the shared `VoiceNoteControlRow`; the session note's recording in `FinishWorkoutSheet`;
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

**VN4** *(Amended 2026-10-18, operator-approved; original kept below.)*

**Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id), these two only AFTER their one save succeeds. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Four paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`), the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6), and the launch staged-copy clean-up, which removes only the hidden staging copies a restore or an import left behind — normally duplicates; if a restore is killed mid-replace, one may hold the previous recording, which the restore's safety copy also keeps (`VoiceNoteStore.sweepStagedCopies`). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)

Original, verbatim:

> **VN4** *(Amended 2026-10-17, operator-approved; original kept below.)*
>
> **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id), these two only AFTER their one save succeeds. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
>
> Original, verbatim:
>
> > **VN4** *(Amended 2026-10-17, operator-approved; original kept below.)*
> >
> > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id, before `context.delete`). It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record replacing its old file in one step, only once the new recording is in place (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> >
> > Original, verbatim:
> >
> > > **VN4** *(Amended 2026-10-16, operator-approved; original kept below.)*
> > >
> > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id, before `context.delete`), and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore removing the old audio only AFTER its store save succeeds, keeping any file a restored note still names (`BackupService.removeAudioFiles`), a re-record clearing its old file first (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> > >
> > > Original, verbatim:
> > >
> > > > **VN4** *(Amended 2026-10-12, operator-approved; original kept below.)*
> > > >
> > > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** Every normal audio-removal path calls it: the empty-text delete in `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession` (both the per-note loop AND the session-note, keyed by session id, before `context.delete`), and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and session-note paths pass the session id — ONE funnel, no parallel session variant. Three paths deliberately delete audio directly: a restore clearing all audio before it re-imports (`BackupService` `clearAllData`), a re-record clearing its old file first (`VoiceNoteStore.store`), and the launch orphan sweep (`VoiceNoteStore.sweepOrphans`, VN6). WHY: one funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old `deleteAudio(for: ExerciseNote)`.)
> > > >
> > > > Original, verbatim:
> > > >
> > > > > **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** EVERY audio-removal
> > > > >    path calls it and no other code does audio-file deletion: the empty-text delete in
> > > > >    `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession`
> > > > >    (both the per-note loop AND the session-note, keyed by session id, before `context.delete`),
> > > > >    and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and
> > > > >    session-note paths pass the session id — ONE funnel, no parallel session variant. WHY: one
> > > > >    funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old
> > > > >    `deleteAudio(for: ExerciseNote)`.)

*formerly #4 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired; 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2026-10-16 by operator decision (wording approved) · amended 2026-10-17 by operator decision (wording approved) · amended 2026-10-17 by operator decision (wording approved) · amended 2026-10-18 by operator decision (wording approved)*

**VN5**

**Empty/deletable rule (CHANGED for v6):** a note is empty/deletable ONLY when `text` is
   empty **AND** `audioPath == nil`. A voice-only note (audio present, text cleared) is KEPT.

*formerly #5 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired*

**VN6** *(Amended 2026-10-16, operator-approved; original kept below.)*

The launch sweep deletes an unowned recording only when it can be sure: both owner reads succeed, no set-aside store from a recovery is present and no recovery is awaiting acknowledgement, and the file is under 7 days old. It runs once per launch, at app startup.

Original, verbatim:

> **Startup orphan sweep, every launch — unions BOTH owners.** `VoiceNoteStore.sweepOrphans`
>    deletes any `VoiceNotes/*.m4a` whose filename is referenced by NEITHER `ExerciseNote.audioPath`
>    NOR `WorkoutSession.audioPath`. **The union is mandatory** — matching notes only would delete
>    live session-note audio on the next launch. Not flag-guarded — cheap and idempotent; it
>    reconciles a file left behind by a crash (or a session-note recording made then cancelled
>    without Save).

*formerly #6 · decisions.md: 2026-08-01 — v2 Phase 2b Voice notes Build 1 (capture): schema v6, storage funnel, on-device transcription; clear-script rewired; 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2026-10-16 by operator decision (wording approved)*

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

**VN17**

**Save on finish (LOCKED):** the session note saves ON-FINISH only (`saveWorkout`), exactly like
  the note text. A recording is held in local state (`sessionAudioFilename`/`sessionAudioDuration`),
  written to `session.audioPath`/`durationSec` in `saveWorkout` alongside `note`. Cancel does not
  persist (the stray file is swept). Discard deletes the file via the funnel.

*formerly "Session-level voice note (v7)" — Save on finish (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire*

**VN18** *(Amended 2026-10-17, operator-approved; original kept below.)*

**Discard cleanup (LOCKED):** `discardWorkout` → `deleteSession`, which calls
  `deleteAudio(forId: session.id)` AFTER its one save succeeds — so a session recording made
  then discarded is removed even though `audioPath` was never persisted (id-based funnel).

Original, verbatim:

> **Discard cleanup (LOCKED):** `discardWorkout` → `deleteSession`, which calls
>   `deleteAudio(forId: session.id)` BEFORE `context.delete(session)` — so a session recording made
>   then discarded is removed even though `audioPath` was never persisted (id-based funnel).

*formerly "Session-level voice note (v7)" — Discard cleanup (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire · amended 2026-10-17 by operator decision (wording approved)*

**VN19**

**Stop-on-leave (LOCKED):** a NEW `.onDisappear` on `FinishWorkoutSheet` stops recording AND
  playback — fires on finish, discard, AND cancel — plus `onChange(scenePhase)` for backgrounding.
  Independent of `session.status`; does NOT touch the 2026-07-27 black-screen dismissal machinery
  (`onEnded`/`workoutEnded`/`activeSessions.isEmpty`).

*formerly "Session-level voice note (v7)" — Stop-on-leave (LOCKED) · decisions.md: 2026-08-01 — v2 Phase 2b Session-level voice note (schema v7): id-based funnel refactor, sweep union, clear-script v7 rewire*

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
one card records. The first Record asks for the microphone, then speech recognition (VN7); with the microphone denied
nothing records and "Microphone access needed" appears. `VoiceNoteRecorder` records AAC `.m4a`, mono, 44.1 kHz, medium
quality, to `tmp/<UUID>.m4a` (VN9), with a 0.2 s timer. On Stop it transcribes the file on the device
(`makeRecognitionRequest`: `requiresOnDeviceRecognition = true`, `shouldReportPartialResults = false`, VN8); it returns no
transcript when speech is not authorized or on-device recognition is unsupported. `attachRecording` then creates a
voice-only note if none exists and puts the file at `VoiceNotes/<note.id>.m4a` with `VoiceNoteStore.store(tempURL:as:)`
— through `placeRecording`, the one helper that also places a restore's audio. A re-record REPLACES the earlier take in
ONE step (`replaceItemAt`), only once the new recording is in place: the earlier take is never deleted first, so a
cancelled re-record keeps it, and a failed replace keeps it too. A first take is a plain move. `.complete` protection
then goes on the placed file. `placeRecording` CONSUMES its source — it moves it, or removes it after a failure only
once the destination holds a recording again — so callers pass a throwaway copy and never delete it themselves.
**When placing fails**, "Couldn't save — please try again" appears and `attachRecording` stops there: nothing about the
note changes — no `audioPath`/`durationSec`, no save, no transcript, no "Replace note text?" — so the note keeps its old
take under its old text, and a note that didn't exist yet is never created. If the rare failure Apple documents happens
— `replaceItemAt` failing AFTER moving the original aside, reporting where in `NSFileOriginalItemLocationKey` —
`placeRecording` moves the original BACK; if it can't (or no location is reported) it puts the NEW take in instead, so
one take survives, and returns as a success; only if neither can be put in place does it fail, and then the new take is
KEPT in `tmp/` (logged with its path) as possibly the only copy — the launch temp sweep removes it at the next start. A
first take whose move fails is kept the same way. The session note's recording in the finish sheet
(`attachSessionRecording`) is placed the same way, at `VoiceNotes/<session.id>.m4a`, and also stops on a failure,
leaving the temp file to the helper.
On success it sets `audioPath`/`durationSec`, and fills empty note text with the transcript — or asks "Replace note text?" when there is
text. Transcription is best-effort: a recording with pauses can come back truncated or empty (the recognizer finalizes
only the file's last segment); the audio is the reliable record. Diagnostics: `[FitLog] 🎤` (counts and text length,
never the words) and a `[FitLog] ⚠️` error line.
Files: `Views/ActiveWorkoutView.swift` (`VoiceNoteControlRow`, `attachRecording`), `Views/VoiceNoteRecorder.swift`,
`Repository/VoiceNoteStore.swift`.

### Playback and stopping
`VoiceNotePlayer.toggle(key:url:)` plays, pauses, or stops one note to start another; each screen (the logger, the
finish sheet, session detail) holds one player, so notes on a screen never overlap (VN11). The logger stops playback on a
variation or exercise change, on leaving the foreground, on Close and Finish, and on disappearing (VN12).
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
`removeAudioFiles`, and `sweepStagedCopies` removes the hidden staging copies a restore or an import left behind (normally duplicates; if a restore is killed mid-replace, one may hold the previous recording, which the restore's safety copy also keeps) — the four direct paths VN4 names. A restore touches this folder only AFTER its store save succeeds, in this order: each backup recording is
put in place FIRST (`BackupService.importAudioFiles`, restore mode) — copied under a hidden temporary name in this folder,
then moved into place in ONE step, replacing a same-name file (`replaceItemAt`), so a copy that fails keeps the old file —
and only after every import has run does `removeAudioFiles` remove the old files that aren't kept (those no restored
owner names).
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
   store, so every older recording's owner sits in the files set aside. The sweep deletes nothing while the
   `storeRecoveryOccurred` flag is set (until the user taps OK on "Database Recovery") OR while ANY set-aside store file
   exists — the durable signal, since the flag clears on OK — OR when it can't tell (no store URL, or its folder can't
   be listed).
2. **Not on a failed owner read.** It reads both owner sets before deleting anything; if EITHER read throws, it deletes
   nothing — a failed read never stands in for "no owners".
3. **Never an old orphan.** An unowned `.m4a` is deleted only if it is under `orphanDeleteWindow` (7 days) old — now
   minus its modification date is less than the window, so a file exactly 7 days old is kept; an older one, an undated
   one or one dated in the future is kept, and the log counts each
   kind. A legitimate orphan is always fresh (a recording whose save never happened — a crash, a cancelled
   session-note recording — is swept at the next launch).
A folder that can't be listed is logged and nothing is deleted; a failed delete is logged and not counted as removed.
Its core, `sweepOrphans(in:noteAudioPaths:sessionAudioPaths:isRecoveryPending:now:modificationDate:remove:)`,
returns an `OrphanSweepOutcome` (what it removed, kept and skipped); `sweepOrphans(in:context:storeURL:defaults:now:)`
reads the owners from a store and the recovery state; `sweepOrphans(context:)` runs that over the real folder, with
the container's own store URL. After the sweep, `reprotectAll()` re-applies `.complete` (VN3).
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
Files: `Repository/VoiceNoteStore.swift`, `Repository/WorkoutRepository.swift`, `FitLogApp.swift`,
`Repository/BackupService.swift`.

### The empty-note rule
An emptied note is deleted only when it also has no audio; a voice-only note keeps its row with empty text (VN5). The rule
is in `WriteCommandExecutor.applyNoteText`, shared by the logger and Coach; the logger then calls `deleteAudio(forId:)` on
a deleted note.
Files: `Agent/WriteCommandExecutor.swift`, `Views/ActiveWorkoutView.swift`.

### The recording temp
A temp is created by `startRecording`; on Stop it is moved into `VoiceNotes/`, or deleted if the move fails; `cancel()`
deletes it. So a temp left in `tmp/` is an orphan only if the app died while recording or transcribing; the launch temp
sweep (`TempFileSweeper`) deletes it, and only if it was last modified before launch, so a live recording is never
touched.
Files: `Views/VoiceNoteRecorder.swift`, `Utilities/TempFileSweeper.swift`.

### The session note
`FinishWorkoutSheet` has its own recorder and player (VN16) and the same control row, keyed by `session.id.uuidString`.
A recording is moved straight into `VoiceNotes/<session.id>.m4a` and held in the sheet's state; Save persists `audioPath`
and `durationSec` with the note through `finishSession` (VN17). Cancel persists nothing, so the moved file has no owner
until the next orphan sweep. Discard deletes the session through `deleteSession`, which removes the file once its save has succeeded (VN18). The
sheet cancels any recording and stops playback on disappearing and on leaving the foreground (VN19). The note field's
keyboard dismisses by scrolling or with "Done"; a tap-outside gesture was deliberately NOT added — a full-sheet tap
swallows the Save and Discard taps and breaks `DiscardWorkoutUITests`. A session note counts as present when it has text or audio (VN20).
Files: `Views/FinishWorkoutSheet.swift`, `Agent/WriteCommandExecutor.swift`.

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
  `attachSessionRecording` delete nothing first and STOP on a placement failure (no save, no transcript) → NO GUARD:
  view code that runs only after a real microphone recording.
- **The recognition request is on-device with partials off** (VN8). → `VoiceNoteRecorderTests`.
- **The empty-note rule** (VN5). → `NoteClearRuleTests`.
- **Missing or invalid audio shows "Audio unavailable"; session audio plays like a note's** (VN13, VN21). →
  `NotePlaybackControlTests`; UI `VoiceNotesScreenshotTests.testSessionDetailPlaybackControlDark`. Any screenshot target
  is brought fully into view with the shared `ScreenshotVisibility.scrollUntilFullyVisible` (which fails if it can't) —
  never a bare wait or an `isHittable` loop.
- **The orphan sweep deletes only when it can be sure** (VN6): NOTHING while a recovery is unresolved (the flag set,
  or any set-aside store file present, or it can't tell), NOTHING when either owner read fails, and never an unowned
  recording older than 7 days, undated or future-dated; otherwise exactly the fresh unowned `.m4a` go and both owners'
  files stay. → `VoiceNoteOrphanSweepTests` (temp folders and its own UserDefaults suite; failing reads, the recovery
  state, a fixed clock, the date reader and the remover injected; the real launch path's reads through an in-memory
  store; the review's case — the flag cleared, a set-aside store present, 2-day-old recordings). Never let a failed
  read fall back to an empty owner set, never sweep while a set-aside store exists, and keep the window one named
  constant (`orphanDeleteWindow`).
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
- **Permissions, recording, transcription, playback and stop-on-leave on a real phone** (VN7–VN12, VN19). → NO GUARD;
  device-only (Phase 2b sign-off).
- **The recording temp is swept only when older than launch** → `TempFileSweeperTests`.

## Known issues

- The logger never cancels a recording in progress when it disappears or leaves the foreground (it stops only playback;
  the finish sheet does cancel). And a recognizer that returns neither a final result nor an error would leave the card
  "Transcribing…" — not seen on a device. → roadmap: (cx)
- After an interrupted UNDO (the app killed while the undo puts its recordings in place), the undo's source snapshot
  is still on disk but is no longer the one Undo picks: the undo's own newer safety copy is, so a second Undo restores
  that and then prunes the source snapshot. A recording the killed undo hadn't yet put in place has no way back
  through the app. The staged-copy clean-up does not cause this — its copy could never be matched back to its note.
  → roadmap: a follow-up, to be added at commit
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
