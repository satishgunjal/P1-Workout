# Voice notes

Voice recording attached to a per-variation note, with on-device transcription into
the note `text`. Read before touching voice capture, `ExerciseNote` audio fields,
`VoiceNoteStore`, `VoiceNoteRecorder`, or the logger note area.

**Build status:** Build 1 of 2 (CAPTURE) shipped. Build 2 (playback + backup) NOT built.

## What it does

Each per-variation note can carry ONE voice recording. In the logger note area a
control row (below the note text field) lets you:
- **Record** (mic button) → records audio while showing a running timer + a Stop button.
- **Stop** → saves the audio and transcribes it on-device; the transcript fills the
  note `text`.
- **Re-record** (when audio already exists) → discards the old audio and records again.

There is NO playback in Build 1 (no player, no play/pause, no duration readout) — that
is Build 2. The note text field stays visible and editable throughout.

## Key files

- `Models/ExerciseNote.swift` — schema v6 adds `audioPath: String?`, `durationSec: Double?`.
- `Repository/VoiceNoteStore.swift` — file storage: directory resolver, filename rule,
  the single `deleteAudio(for:)` funnel, and `sweepOrphans(context:)`.
- `Views/VoiceNoteRecorder.swift` — `@MainActor @Observable` capture engine: mic/speech
  permissions, `.m4a` AAC recording, on-device transcription.
- `Views/ActiveWorkoutView.swift` — `VoiceNoteControlRow` (the UI), the record/stop/attach
  handlers, and the replace-confirm + mic-denied alerts.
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
10. **Build 1 = capture only.** No playback UI, no duration readout, and `BackupService` is
    untouched — those are Build 2.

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
  alert, voice-only-note persistence, orphan sweep. Tracked in `docs/device-signoff.md` (Phase 2b).
- **Build 2 (not built):** playback (player/duration readout) and `BackupService` support for
  audio (export/import the `.m4a` + the new fields).
- **Transcription hang guard:** `transcribe` resolves on `isFinal` or error; a recogniser that
  produces neither would leave phase `.transcribing`. Not observed on-device; revisit if seen.

## Changelog

- 2026-08-01 — Build 1 (capture) shipped: schema v6 (`audioPath`/`durationSec`),
  `VoiceNoteStore` (storage + delete funnel + orphan sweep), `VoiceNoteRecorder`
  (record + on-device transcription), logger capture UI, permissions, v6 migration test +
  committed v5 fixture, clear-script rewired to run both migration tests.
