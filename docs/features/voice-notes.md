# Voice notes

Voice recording attached to a per-variation note, with on-device transcription into
the note `text`. Read before touching voice capture, `ExerciseNote` audio fields,
`VoiceNoteStore`, `VoiceNoteRecorder`, or the logger note area.

**Build status:** Per-variation notes (`ExerciseNote`) — capture (Build 1) + inline playback
(Build 2) shipped. **Session-level note (`WorkoutSession`) — capture + playback shipped (v7).**
Backup is documentation-only: audio is OUT of the JSON backup (see "Backup" below); no
`BackupService` code change.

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
- `Views/ActiveWorkoutView.swift` — `VoiceNoteControlRow` (the SHARED capture+playback UI, keyed
  by `audioKey`), the per-variation record/stop/attach handlers, alerts, and stop-on-leave hooks.
- `Views/FinishWorkoutSheet.swift` — the SESSION-level voice note (v7): its own instances of the
  shared `VoiceNoteRecorder`/`VoiceNotePlayer`, the same `VoiceNoteControlRow`, on-finish persist,
  and the sheet-`.onDisappear` stop-on-leave.
- `Models/WorkoutSession.swift` — schema v7 adds `audioPath: String?`, `durationSec: Double?`.
- `FitLogApp.swift` — `runVoiceNoteOrphanSweep()` at launch; `runTempFileSweep()` (removes an
  orphaned recording temp from `tmp/`).
- `Utilities/TempFileSweeper.swift` — the `tmp/` sweep (recording temps among FitLog's patterns).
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
4. **Single id-based delete funnel — `VoiceNoteStore.deleteAudio(forId:)`.** EVERY audio-removal
   path calls it and no other code does audio-file deletion: the empty-text delete in
   `saveNote(for:)`, `WorkoutRepository.deleteVariation` (both note-delete loops), `deleteSession`
   (both the per-note loop AND the session-note, keyed by session id, before `context.delete`),
   and re-record. It resolves `"<id>.m4a"` from a UUID, so note paths pass the note id and
   session-note paths pass the session id — ONE funnel, no parallel session variant. WHY: one
   funnel prevents orphaned files and per-site I/O drift. (v7 refactor from the old
   `deleteAudio(for: ExerciseNote)`.)
5. **Empty/deletable rule (CHANGED for v6):** a note is empty/deletable ONLY when `text` is
   empty **AND** `audioPath == nil`. A voice-only note (audio present, text cleared) is KEPT.
6. **Startup orphan sweep, every launch — unions BOTH owners.** `VoiceNoteStore.sweepOrphans`
   deletes any `VoiceNotes/*.m4a` whose filename is referenced by NEITHER `ExerciseNote.audioPath`
   NOR `WorkoutSession.audioPath`. **The union is mandatory** — matching notes only would delete
   live session-note audio on the next launch. Not flag-guarded — cheap and idempotent; it
   reconciles a file left behind by a crash (or a session-note recording made then cancelled
   without Save).
7. **Permissions: mic THEN speech, both at the FIRST record tap** (not launch, not
   workout-start). Mic denied → no recording (mic-needed alert). Mic granted but speech
   denied/unsupported → recording still works, transcript skipped, `text` left as-is.
8. **On-device transcription only** (`requiresOnDeviceRecognition = true`), with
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

## Session-level voice note (v7)

The finish-workout note (`WorkoutSession.note`) gets the SAME record → transcribe → play/pause
flow as per-variation notes, in `FinishWorkoutSheet` beside the existing note text field.

- **Schema v7 (LOCKED):** two OPTIONAL fields on `WorkoutSession` — `audioPath` (filename
  `"<session.id>.m4a"`) + `durationSec`. No `transcript` field — words go into `note`. Lightweight
  migration, same as v6; pre-v7 sessions migrate nil.
- **Shared classes, own instances (LOCKED):** the sheet reuses the `VoiceNoteRecorder`,
  `VoiceNotePlayer`, and `VoiceNoteControlRow` from Builds 1/2 (no new types). It holds its OWN
  instances so the sheet's audio is isolated — teardown here never affects a logger recording.
  The row is keyed by `session.id.uuidString`.
- **Save on finish (LOCKED):** the session note saves ON-FINISH only (`saveWorkout`), exactly like
  the note text. A recording is held in local state (`sessionAudioFilename`/`sessionAudioDuration`),
  written to `session.audioPath`/`durationSec` in `saveWorkout` alongside `note`. Cancel does not
  persist (the stray file is swept). Discard deletes the file via the funnel.
- **Discard cleanup (LOCKED):** `discardWorkout` → `deleteSession`, which calls
  `deleteAudio(forId: session.id)` BEFORE `context.delete(session)` — so a session recording made
  then discarded is removed even though `audioPath` was never persisted (id-based funnel).
- **Stop-on-leave (LOCKED):** a NEW `.onDisappear` on `FinishWorkoutSheet` stops recording AND
  playback — fires on finish, discard, AND cancel — plus `onChange(scenePhase)` for backgrounding.
  Independent of `session.status`; does NOT touch the 2026-07-27 black-screen dismissal machinery
  (`onEnded`/`workoutEnded`/`activeSessions.isEmpty`).
- **Missing-file safety:** same as Build 2 — `audioPath` set but file gone → disabled "Audio
  unavailable" (with re-record), no crash.
- **Keyboard dismissal (session note field):** the note `TextField(axis: .vertical)` dismisses the
  keyboard two ways — `.scrollDismissesKeyboard(.interactively)` on the sheet ScrollView (swipe) and
  a keyboard `ToolbarItemGroup` "Done" button that resigns a `@FocusState noteFocused`. Both are
  gesture-free / focus-only — they NEVER touch `dismiss()`/`workoutEnded`/`.onDisappear` (the
  black-screen machinery stays independent). A tap-outside gesture was deliberately NOT added (a
  full-sheet/content tap swallows the Save/Discard button taps and breaks `DiscardWorkoutUITests`).
- **Session-note delete rule (LOCKED):** empty/clearable only when `note` text is empty AND
  `audioPath == nil`; text and audio are independent fields — a voice-only session note is kept.

## Edge cases & nuances

- **Voice-only note:** recording on a card with empty text creates a note with `text == ""`
  and `audioPath` set. It persists (rule #5) and reloads with the audio indicator.
- **Re-record discards on SUCCESS only:** the old file is funnel-deleted inside
  `attachRecording` when the new recording lands; cancelling/failing a re-record keeps the old.
- **One recording at a time:** other cards' record buttons are disabled while any card is
  capturing (`otherBusy`).
- **Recording temp lifecycle (`tmp/<UUID>.m4a`):** created by `startRecording`; on Stop it is
  MOVED into `VoiceNotes/` (`VoiceNoteStore.store(tempURL:as:)` from `attachRecording` /
  `attachSessionRecording`), or deleted if that move fails; `cancel()` deletes it. So a temp left
  in `tmp/` is an orphan ONLY if the app died mid-recording or mid-transcription. The every-launch
  temp sweep (`TempFileSweeper`, docs/features/settings-export.md "Temporary files") deletes such
  an orphan — and only temps modified before launch, so it never touches a live recording. The
  `VoiceNotes/` orphan sweep is separate and unchanged.
- **Migration test fixture:** `Fixtures/store-v5.sqlite` is a real pre-v6 store; the test
  copies it to a temp dir before opening (opening writes the migration — the committed
  fixture must stay pristine v5).
- **DURABLE LEARNING (schema-guard sim):** the v4→v5 "exclude a model from the old Schema"
  trick does NOT generalize to field-adds — once `ExerciseNote` carries the new columns you
  can't build an old-shaped store in-process. Every field-adding migration needs its own
  captured store fixture + its own test, and that test must be added to the clear-script run.

## Transcription behavior & limitation (CONFIRMED — best-effort, proper fix parked)

Confirmed over three device-diagnostic rounds (see [[decisions]] 2026-08-05):

- **Root cause — file segmentation.** On-device `SFSpeechURLRecognitionRequest`
  (`requiresOnDeviceRecognition = true`) segments the SAVED audio file on internal silence/pause
  boundaries and returns a single `isFinal` result covering only the LAST segment (empty when the tail
  is silence). So a note with mid-recording pauses transcribes **truncated or empty**; a single
  continuous burst transcribes **fully**. **Duration-independent** — it correlates with how the
  recording splits (the `[FitLog] 🎤` callback count), not its length. There is exactly ONE `isFinal`
  per run (proven by the diagnostic), so this is the recognizer's per-(last-)segment final, NOT our
  resume-once guard.
- **Accepted current behavior (NOT a bug to keep chasing):** the recorded **audio always records and
  plays back reliably** — it is the reliable artifact. Auto-transcription **text is best-effort** and
  may be incomplete for longer/paused notes; the user can edit the note text. Transcription is a
  convenience layer over the audio, not the source of truth.
- **`shouldReportPartialResults = false`** (commit `640958f`, LOCKED #8) is kept — one cumulative final
  rather than rolling partials, marginally better — but it does NOT solve the segmentation truncation
  (flipping it only changed which fragment survives).
- **Diagnostics retained in `VoiceNoteRecorder` for future debugging:** the success-path
  `[FitLog] 🎤` log (callback count / isFinal count / text LENGTH — never content) and the error-branch
  `[FitLog] ⚠️` log (domain/code/localizedDescription).
- **PARKED PROPER FIX (unscheduled — see `docs/roadmap.md`):** live/streaming transcription via
  `SFSpeechAudioBufferRecognitionRequest` fed from an `AVAudioEngine` tap DURING recording (accumulating
  the transcript live) instead of recognizing the saved file afterward — Apple's supported path for
  continuous/long-form dictation, which avoids the file-segmentation truncation. It is a real recorder
  rework (recording + recognition become coupled: engine-tap / lifecycle / interruption / permission
  handling), to be built as its own focused effort, not a quick patch. **On-device-only decision #8
  stays LOCKED** — server-side recognition (which would transcribe whole files reliably) is explicitly
  NOT adopted; the streaming fix keeps recognition on-device.

## Read-only playback in session detail (History + Today)

The read-only `SessionDetailView` (`HistoryView.swift` — opened by BOTH the Today last-workout card
AND History rows, one shared view) offers **listen-only** playback for any note that has audio:

- **Both owner kinds:** each per-variation `ExerciseNote` (v6, in its `VariationCard`) and the
  session-level note on `WorkoutSession` (v7, in the detail header) show a play control when
  `audioPath != nil` — placed on the right, so the note text stays visible.
- **Reuses the engine, not a second path:** the control (`Views/NotePlaybackControl.swift`) drives the
  SAME shared `VoiceNotePlayer` and the SAME `VoiceNoteStore.url(forFilename:)` resolver (so the
  `isValidAudioFilename` guard + `.complete`-protected files are unchanged). Play/pause + `durationSec`,
  matching the active-workout player.
- **One at a time:** `SessionDetailView` holds ONE `VoiceNotePlayer`, so starting one note stops any
  other playing on the screen. Playback is stopped on view teardown and backgrounding (`onDisappear` +
  `onChange(scenePhase)`), so audio never outlives the screen (LOCKED stop-on-leave, decision #12).
- **Missing / guard-fail → "Audio unavailable"** (the existing degradation), never a dead button —
  relevant after an audio-OFF restore (text/transcript restored, no files).
- **LISTEN-ONLY (LOCKED):** NO record / re-record / delete / note editing from session detail. Editing
  notes in history is a separate, unopened question.

## Open items

- **Device sign-off (gate cannot prove):** mic/speech permission prompts + order, real
  recording/transcription, transcript→text with replace-confirm, re-record discard, mic-denied
  alert, voice-only-note persistence, orphan sweep, AND (Build 2) real playback: play/pause,
  duration readout, single-player no-overlap, stop-on-leave, missing-file degradation. Tracked
  in `docs/device-signoff.md` (Phase 2b).
- **Transcription hang guard:** `transcribe` resolves on `isFinal` or error; a recogniser that
  produces neither would leave phase `.transcribing`. Not observed on-device; revisit if seen.
- **Session-note surfacing:** the session voice note is captured/played in `FinishWorkoutSheet`;
  it is not yet surfaced in History detail (out of scope for this build).
- **Transcription completeness — see "Transcription behavior & limitation" above.** The long-note
  truncation is now a CONFIRMED, understood limitation (file segmentation → last-segment-only final),
  accepted as best-effort with the proper fix (streaming) parked. Superseded the earlier "unconfirmed
  bug / ~1-min ceiling" framing. See [[decisions]] 2026-08-05.
- **ENHANCEMENT — playback for logged notes in History / Today — ✅ SHIPPED 2026-08-05.** Read-only
  playback now exists in the shared `SessionDetailView` (both entry points) — see "Read-only playback
  in session detail" above. Closed.

## Testing limitations (audio file cleanup)

`VoiceNoteStore.directory()` resolves the REAL `Application Support/VoiceNotes/` and is not
injectable, so the **audio file-side cleanup paths are NOT unit-tested** — a filesystem test would
write to (and could pollute) the host's Application Support. This covers the funnel deletions
(`deleteAudio(forId:)` in `saveNote` empty-delete, `deleteVariation` ×2 + its last-variation session
cascade, `deleteSession` note loop + session note, re-record) and the every-launch **orphan sweep**.

Because there is no test net on the file side, cleanup correctness rests on exactly two things:
1. **A single funnel.** `deleteAudio(forId:)` is the ONE call site every removal path routes through
   (no per-site `FileManager` deletes) — so correctness is a matter of "does this path call the
   funnel," which is auditable by reading, not a scattering of file I/O to test.
2. **Device sign-off** (`docs/device-signoff.md` Phase 2b) — the file actually disappearing is
   verified by hand on device.

**Any future change to a delete/removal path must RE-VERIFY on device — do not assume unit-test
coverage exists for file cleanup.** Note the **DB-cascade** side (row deletion) IS covered
(e.g. `testDeleteLastVariation_removesSession`, `testDiscard_deletesSetsAndNotes`); only the
**file-side** is not.

## Changelog

- 2026-08-06 — **Transcription root cause CONFIRMED; docs reconciled to best-effort + parked streaming
  fix (docs only).** Three device-diagnostic rounds nailed the cause as FILE SEGMENTATION, not the
  partials flag: the on-device `SFSpeechURLRecognitionRequest` segments the saved file on silence/pause
  boundaries and its single `isFinal` covers only the LAST segment (`[FitLog] 🎤` showed `callbacks:1` →
  full text, `callbacks:3` → truncated/empty, always exactly ONE `isFinal`). Accepted current behavior:
  audio always records/plays reliably (the reliable artifact); auto-transcription is best-effort and may
  be incomplete for longer/paused notes. `shouldReportPartialResults = false` (commit `640958f`) is KEPT
  but reframed — marginally cleaner, does NOT solve segmentation. TWO disproven hypotheses on record
  (do not re-propose): the "~1-minute duration ceiling" (DISPROVEN — truncation is duration-independent)
  and "the partials flag as sole cause" (PARTIAL — flipping it only changed which fragment survived). The
  conditional multiple-`isFinal` accumulation follow-up flagged in `640958f` is CLOSED as not-needed
  (exactly one `isFinal` per run). Proper fix parked: streaming `SFSpeechAudioBufferRecognitionRequest`
  (see below + `docs/roadmap.md`); on-device-only decision #8 stays LOCKED. No code/behavior change —
  reconciled decision #8's prose and the superseded 2026-08-05 changelog entry below. See [[decisions]]
  2026-08-05 (root cause CONFIRMED).
- 2026-08-05 — **Transcription truncation — attempted fix (SUPERSEDED 2026-08-06, see above):** set
  `shouldReportPartialResults = false` on the recognition request (was defaulting to `true`), so the
  on-device recognizer returns ONE cumulative final rather than rolling partials. At the time this was
  believed to fix the "only the last few words transcribe" truncation and the earlier ~1-min-ceiling
  hypothesis was DISPROVEN — but the 2026-08-06 device rounds showed the flag does NOT solve it (real
  cause = file segmentation; the flag only changed which fragment survived). Extracted a testable
  `makeRecognitionRequest(url:)` (asserted by `VoiceNoteRecorderTests`) and added a success-path
  `[FitLog] 🎤` diagnostic (callback count / isFinal count / text LENGTH only — never content); the
  error-branch `[FitLog] ⚠️` diagnostic is retained. No change to recording/save/playback/note-save.
  See [[decisions]] 2026-08-05.
- 2026-08-05 — Read-only voice-note PLAYBACK added to `SessionDetailView` (both the Today last-workout
  card and History open it). Per-variation (v6) and session-level (v7) notes with `audioPath` show a
  play/pause + duration control (`Views/NotePlaybackControl.swift`) driving the shared `VoiceNotePlayer`
  + `VoiceNoteStore` resolver (same `isValidAudioFilename` guard, `.complete` files); one-at-a-time,
  stop-on-leave; missing/guard-fail → "Audio unavailable". LISTEN-ONLY (no record/re-record/delete/edit).
  Closes the "no playback in History/Today" enhancement gap. +5 `NotePlaybackControlTests`. No schema
  change. See [[decisions]] 2026-08-05.
- 2026-08-03 — File protection raised to `.complete` on `VoiceNotes/*.m4a` (security review #5,
  finding #3a; Phase 3 Security gate). New centralized write funnel `VoiceNoteStore.store(tempURL:as:)`
  (move + `.protectionKey = .complete`) — both attach sites route their move through it (no protection
  logic at the call sites); `VoiceNoteStore.reprotectAll` re-applies `.complete` to pre-existing files
  via an idempotent pass in the launch orphan sweep. `VoiceNoteStoreTests` cover the funnel/re-protect;
  the actual on-disk `.complete` class is a device-signoff item (the simulator does not surface
  `.protectionKey`). No schema/behavior change beyond the protection attribute. The SwiftData store's
  own protection class is a separate DEFERRED item (docs/security.md).
- 2026-08-02 — Voice file-handling hardening: (1) filename-safety guard on
  `VoiceNoteStore.url(forFilename:)` — only `"<UUID>.m4a"` resolves to its real path; a
  malformed/traversing name → non-existent in-sandbox path ("Audio unavailable"), never a
  traversing read (closes security review #5, finding #2; `VoiceNoteStoreTests`). (2) resolved the
  pre-existing Swift-6 capture warning at `VoiceNoteRecorder.swift:114` (explicit `[weak self]` on
  the inner `@MainActor Task`). No behavior change beyond rejecting a malformed filename; no schema.
- 2026-08-01 — Session-level voice note (schema v7) shipped: `WorkoutSession.audioPath`/
  `durationSec`; capture + playback in `FinishWorkoutSheet` (own instances of the shared
  recorder/player + the shared `VoiceNoteControlRow`); save-on-finish; discard cleanup via the
  funnel; sheet-`.onDisappear` stop-on-leave. Delete funnel refactored to id-based
  `deleteAudio(forId:)` (one funnel for both owners); orphan sweep now unions
  `ExerciseNote.audioPath` AND `WorkoutSession.audioPath`; clear-script runs v5+v6+v7; v7 migration
  test over a committed `store-v6.sqlite`.
- 2026-08-01 — Build 2 (playback) shipped: inline play/pause + duration in the has-audio
  control state; one shared `VoiceNotePlayer` (no overlap); stop-on-leave (chip switch /
  finish / background / teardown); missing-file → disabled "Audio unavailable" state. Backup
  decision documented (audio out of JSON backup; `schemaVersion` "3.0" = payload format, not
  store version; old backups import with nil audio) — NO `BackupService` code change, no schema.
- 2026-08-01 — Build 1 (capture) shipped: schema v6 (`audioPath`/`durationSec`),
  `VoiceNoteStore` (storage + delete funnel + orphan sweep), `VoiceNoteRecorder`
  (record + on-device transcription), logger capture UI, permissions, v6 migration test +
  committed v5 fixture, clear-script rewired to run both migration tests.

## Screenshots (simulator, dark)

- `screenshots/voice-notes/voice-notes-01-playback-control-dark.png` — the session-detail
  **playback control** (play button + `0:12` duration) on a note with audio. Tier-1 simulator capture
  (`VoiceNotesScreenshotTests`, seeded with `-uitestSeedVoiceNote`: a finished session whose
  per-variation `ExerciseNote` carries `audioPath`/`durationSec` + a dummy on-disk `.m4a` so
  `NotePlaybackControl` resolves to `.playable`). Verified on the inbuilt iOS Simulator (dark).
  - **HARDENED (2026-08-30 harness cluster):** the test scrolls the Play button FULLY into the safe content
    area with `ScreenshotVisibility.scrollUntilFullyVisible` before the shot — which `XCTFail`s if it cannot
    get there, so a capture is never taken on an off-frame/clipped button. This replaced a bare
    `waitForExistence` (existence ≠ visible) that flaked ~1 in 5; MEASURED 5/5 pass over 5 iterations after
    the fix. Use that shared helper (never a bare wait or an `isHittable` loop) for any screenshot target.
