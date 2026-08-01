# Voice notes

Voice recording attached to a per-variation note, with on-device transcription into
the note `text`. Read before touching voice capture, `ExerciseNote` audio fields,
`VoiceNoteStore`, `VoiceNoteRecorder`, or the logger note area.

**Build status:** Builds 1 & 2 shipped — capture (Build 1) + inline playback (Build 2).
Backup is documentation-only: audio is OUT of the JSON backup (see "Backup" below); no
`BackupService` code change. Session-level voice notes remain a deferred item (roadmap
Phase 2b carried-forward a).

## What it does

Each per-variation note can carry ONE voice recording. In the logger note area a
control row (below the note text field) lets you:
- **Record** (mic button) → records audio while showing a running timer + a Stop button.
- **Stop** → saves the audio and transcribes it on-device; the transcript fills the
  note `text`.
- **Re-record** (when audio already exists) → discards the old audio and records again.
- **Play / pause** (when audio exists) → an inline play/pause button + a duration readout.
  No scrubber, waveform, or speed control. One note plays at a time (shared player).

The note text field stays visible and editable throughout.

## Key files

- `Models/ExerciseNote.swift` — schema v6 adds `audioPath: String?`, `durationSec: Double?`.
- `Repository/VoiceNoteStore.swift` — file storage: directory resolver, filename rule,
  the single `deleteAudio(for:)` funnel, and `sweepOrphans(context:)`.
- `Views/VoiceNoteRecorder.swift` — `@MainActor @Observable` capture engine: mic/speech
  permissions, `.m4a` AAC recording, on-device transcription.
- `Views/VoiceNotePlayer.swift` — `@MainActor @Observable` shared SINGLE playback engine
  (Build 2): play/pause toggle, one note at a time, `stop()` for teardown.
- `Views/ActiveWorkoutView.swift` — `VoiceNoteControlRow` (the UI), the record/stop/attach
  handlers, the replace-confirm + mic-denied alerts, and the stop-on-leave hooks.
- `FitLogApp.swift` — `runVoiceNoteOrphanSweep()` at launch.
- `Data/FitLogSchema.swift` — v6 stamp (history comment).
- `FitLogTests/VoiceNoteMigrationTests.swift` + `FitLogTests/Fixtures/store-v5.sqlite`
  — the v6 migration-sim test and its committed pre-migration store.
- `.claude/hooks/schema-guard-clear.sh` — now runs BOTH v5 and v6 migration tests.

## How it works

1. **Tap Record** → `VoiceNoteRecorder.startRecording(for:vk)` requests mic THEN speech,
   configures the audio session, and records `.m4a` to a temp file. A 0.2s timer drives
   the elapsed readout.
2. **Tap Stop** → `stopRecording()` stops, captures `durationSec`, sets phase
   `.transcribing`, runs `SFSpeechURLRecognitionRequest` with
   `requiresOnDeviceRecognition = true`, then returns `(tempURL, duration, transcript?)`.
3. **Attach** (`ActiveWorkoutView.attachRecording`) → ensures an `ExerciseNote` exists for
   the variation (creating a voice-only note with empty text if needed), discards any prior
   audio via the funnel, moves the temp file to `VoiceNotes/<note.id>.m4a`, sets
   `audioPath`/`durationSec`, then applies the transcript to `text`.
4. **Transcript → text**: if `text` was empty, fill it; if non-empty, show a "Replace note
   text?" confirm. Declining keeps the old text; the audio is kept either way.

`audioPath` stores the FILENAME only; the full Application Support path is resolved at
runtime (its absolute path is not stable across installs).

5. **Playback** (`VoiceNotePlayer`, Build 2) → the has-audio control state shows play/pause +
   the `durationSec` readout + re-record. `player.toggle(key:url:)` pauses/resumes the current
   note or stops-then-plays a different one (one shared player, no overlap). The card resolves
   the file URL and checks it exists; a missing file → disabled "Audio unavailable". The logger
   stops the player on chip switch, finish, backgrounding, and teardown.

## LOCKED decisions

1. **Schema v6 = two OPTIONAL fields on `ExerciseNote`** (`audioPath`, `durationSec`),
   added by lightweight migration — no plan, no backfill; pre-v6 notes migrate with both
   nil. **No `transcript` field** — transcribed words live in `text` (same field a typed
   note uses). WHY: a transcript is just note text; a separate column would duplicate it.
2. **One audio per note.** Re-record discards the previous file. There is no multi-clip note.
3. **Storage = `Application Support/VoiceNotes/`, filename `"<note.id>.m4a"`.** `audioPath`
   holds the filename only; resolve the full path via `VoiceNoteStore` at runtime.
4. **Single delete funnel — `VoiceNoteStore.deleteAudio(for:)`.** EVERY note-removal path
   calls it and no other code does audio-file deletion: the empty-text delete in
   `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops),
   `deleteSession`, and re-record. WHY: one funnel prevents orphaned files and per-site I/O drift.
5. **Empty/deletable rule (CHANGED for v6):** a note is empty/deletable ONLY when `text` is
   empty **AND** `audioPath == nil`. A voice-only note (audio present, text cleared) is KEPT.
6. **Startup orphan sweep, every launch.** `VoiceNoteStore.sweepOrphans` deletes any
   `VoiceNotes/*.m4a` with no owning `ExerciseNote.audioPath`. Not flag-guarded — cheap and
   idempotent; it reconciles a file left behind by a crash between file-write and DB-save.
7. **Permissions: mic THEN speech, both at the FIRST record tap** (not launch, not
   workout-start). Mic denied → no recording (mic-needed alert). Mic granted but speech
   denied/unsupported → recording still works, transcript skipped, `text` left as-is.
8. **On-device transcription only** (`requiresOnDeviceRecognition = true`). If on-device
   recognition is unavailable/unsupported → keep the audio, skip the transcript. Audio is
   never sent off device.
9. **Format = `.m4a` (AAC), mono, 44.1 kHz, medium quality.**
10. **Playback = inline play/pause + duration only** (Build 2). NO scrubber, waveform, or
    speed control.
11. **ONE shared player across the logger** (`VoiceNotePlayer`). Starting playback on any
    note STOPS any other note's audio — no overlap. Play/pause toggles the current note.
12. **Stop-on-leave (LOCKED).** Playback is STOPPED (not paused) on variation/exercise chip
    switch, workout finish, app backgrounding, and logger view teardown — audio must never
    outlive the screen that owns it. Wired via `onChange(currentVariationKey)`,
    `onChange(scenePhase)`, Finish/Close, and `onDisappear` → `player.stop()`.
13. **Missing-file degradation (LOCKED).** If a note's `audioPath` is set but the file is
    absent on disk, the control shows a disabled "Audio unavailable" state (with re-record) —
    never a dead play button, never a crash.
14. **Backup: audio is OUT of the JSON backup (LOCKED).** See the Backup section below.

## Backup (documentation — no `BackupService` code change)

- **Audio files are NOT in the JSON backup.** The note `text` (the transcript) IS backed up
  and rides along in `NoteBackup`; the `.m4a` files are not exported. **Restore recovers the
  words, not the recordings.** WHY: the backup is a portable JSON of the workout log; bundling
  binary audio is out of scope (and Google Drive backup is a later phase).
- **`BackupService.schemaVersion "3.0"` tracks the backup PAYLOAD format, NOT the store schema
  version.** Adding `audioPath`/`durationSec` to the store (v6) did NOT change the exported
  payload shape (`NoteBackup` has no audio fields → audio is omitted), so the payload format
  stays **3.0**. This resolves the 2026-07-30 parked ambiguity — do NOT bump it to the store
  version. (The store schema version lives in `FitLogSchema.swift`; the two axes are separate.)
- **Old backups import cleanly.** `NoteBackup` carries no audio fields, and the importer builds
  each note via `ExerciseNote(...)` whose `audioPath`/`durationSec` default to nil — so a
  restored note has nil audio, the same structural adaptivity the importer already applies
  (schema-2.x notes with no `variationKey` are skipped; 3.0+ import normally). Confirmed by
  reading `importData` — no code change was needed.

## Edge cases & nuances

- **Voice-only note:** recording on a card with empty text creates a note with `text == ""`
  and `audioPath` set. It persists (rule #5) and reloads with the audio indicator.
- **Re-record discards on SUCCESS only:** the old file is funnel-deleted inside
  `attachRecording` when the new recording lands; cancelling/failing a re-record keeps the old.
- **One recording at a time:** other cards' record buttons are disabled while any card is
  capturing (`otherBusy`).
- **Migration test fixture:** `Fixtures/store-v5.sqlite` is a real pre-v6 store; the test
  copies it to a temp dir before opening (opening writes the migration — the committed
  fixture must stay pristine v5).
- **DURABLE LEARNING (schema-guard sim):** the v4→v5 "exclude a model from the old Schema"
  trick does NOT generalize to field-adds — once `ExerciseNote` carries the new columns you
  can't build an old-shaped store in-process. Every field-adding migration needs its own
  captured store fixture + its own test, and that test must be added to the clear-script run.

## Open items

- **Device sign-off (gate cannot prove):** mic/speech permission prompts + order, real
  recording/transcription, transcript→text with replace-confirm, re-record discard, mic-denied
  alert, voice-only-note persistence, orphan sweep, AND (Build 2) real playback: play/pause,
  duration readout, single-player no-overlap, stop-on-leave, missing-file degradation. Tracked
  in `docs/device-signoff.md` (Phase 2b).
- **Session-level voice note (deferred):** `WorkoutSession.note` is text-only; adding voice to it
  is a NEW design gate (possible ~v7 migration), decided at end of Phase 2b — see roadmap
  "Phase 2b carried-forward / deferred" item a + `docs/decisions.md` 2026-08-01.
- **Transcription hang guard:** `transcribe` resolves on `isFinal` or error; a recogniser that
  produces neither would leave phase `.transcribing`. Not observed on-device; revisit if seen.

## Changelog

- 2026-08-01 — Build 2 (playback) shipped: inline play/pause + duration in the has-audio
  control state; one shared `VoiceNotePlayer` (no overlap); stop-on-leave (chip switch /
  finish / background / teardown); missing-file → disabled "Audio unavailable" state. Backup
  decision documented (audio out of JSON backup; `schemaVersion` "3.0" = payload format, not
  store version; old backups import with nil audio) — NO `BackupService` code change, no schema.
- 2026-08-01 — Build 1 (capture) shipped: schema v6 (`audioPath`/`durationSec`),
  `VoiceNoteStore` (storage + delete funnel + orphan sweep), `VoiceNoteRecorder`
  (record + on-device transcription), logger capture UI, permissions, v6 migration test +
  committed v5 fixture, clear-script rewired to run both migration tests.
