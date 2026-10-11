# History

Authoritative reference for the History views: card ordering, delete/discard
behavior, export scoping, and session-title derivation. Read before touching
History views, delete/discard, or export.

## Ordering (history parts — see docs/features/logger.md for logger card-order, set-order, and metrics rules)
- History CARD order = first-appearance / chronological. Intentionally DIFFERENT from logger (live workspace vs. record).

> The remaining Ordering rules are cross-cutting and documented in
> docs/features/logger.md: SET order within a card = oldest-first everywhere
> (applies here too), Metrics = WORKING sets only, everywhere, and the set-number
> DISPLAY style (LOCKED: plain 1-based position, no "#" prefix — History's
> `VariationCard` matches the logger).

## Delete & Discard
- Discard DELETES outright (session + sets + notes via repo.deleteSession). No "discarded" status retained.
- Whole-session delete lives ONLY in History detail via last-variation cascade. No delete control on History list rows.
- Variation delete removes that variation's sets AND its ExerciseNote (no orphan notes).
- No SwiftData cascade — sessions/sets/notes are flat tables linked by sessionID. Every delete must be EXPLICIT (sets, notes, then session).
- Export (BackupService) filters to status=="finished" and scopes sets/notes to finished session IDs.

## Session title (derived)
- Session title is **derived** at display time (not stored, not a routine name), via `Utilities/SessionFormatting.swift`, in two parts:
  - **Exercise line:** cap names at 2, then `· +N more` — e.g. `Bench Press, Squat · +1 more`.
  - **Date line:** weekday-prefixed short date joined by the ` · ` separator — e.g. `Wed · Jul 22`.
- Both Home (`TodayView`, `SessionRow`) and History use the same `SessionFormatting` helper so the two screens read identically. This includes the History **session-detail header** (`SessionDetailView.header`, `HistoryView.swift:353`) — it routes its exercise line through `SessionFormatting.exerciseTitle` (cap-at-2 + `· +N more`), NOT a full uncapped `joined(", ")`, so the detail header matches the list rows / Today card. (Resolved 2026-08-03 — was the open 2026-07-30 consistency item.)
  - **Today active-session card title (2026-09-21, display-only):** `TodayView.activeExerciseNames` now also routes through `SessionFormatting.exerciseTitle` (cap-at-2, `A, B · +N more`) — it previously joined the full uncapped exercise list, and was the last surface not using the shared formatter. Intended visible change only for an active session with **>2** distinct exercises; ≤2 unchanged.
  - **Today "Last Workout" hero card volume (2026-09-21, B1, display-only):** `TodayView.lastWorkoutStatLine` now shows **VOLUME** in the order `count · volume · minutes · Top:`, mirroring `SessionRow` (same `repo.sessionVolume` source as the detail header, incl. the reps-only `—` fallback), plus a separate excluded-volume note line via `SetFormatting.excludedVolumeNote`. Previously the hero card showed only `count · minutes · Top:`. Volume was ADDED, `Top:` KEPT. The prior omission was incidental, not a locked decision (decisions.md 2026-07-25 #1 governs only how the top-set is formatted); the hero-card volume equals what SessionRow / the detail header show for the same session.

## Error surfacing
- Session delete (whole-workout) and variation delete in `SessionDetailView` now surface a failed
  delete via the app-wide toast ("Couldn't delete — please try again", keeping the `[FitLog] ⚠️` log)
  instead of a silent `try?` (CRUD-UX gate Build 2). Mechanism + classification: docs/features/settings-export.md.

## Session detail — voice-note playback
- The session-detail view (`SessionDetailView`, opened by BOTH the Today last-workout card and
  History rows) now offers **read-only voice-note playback**: any per-variation note (v6) or the
  session-level note (v7) with `audioPath` shows a play/pause + duration control beside its text
  (`Views/NotePlaybackControl.swift`, reusing the shared `VoiceNotePlayer`). LISTEN-ONLY — no
  record/re-record/delete/edit from here. Missing/invalid audio → "Audio unavailable". See
  docs/features/voice-notes.md ("Read-only playback in session detail").

## Known issues
- **Calendar flicker on momentum re-entry — PARKED (cosmetic).** Scrolling down through history then
  pulling back to the top with momentum overlaps the calendar's day numbers for one frame. FOUR root-cause
  theories disproven; a device probe measured the mechanism (the grid container is assigned a one-row-too-short
  height by the parent scroll layout for one frame). Deliberately unfixed — see `docs/decisions.md` 2026-08-10
  ("History calendar flicker: PARKED") for the measurement, front-runner cause, and reopen condition.

## Changelog
- 2026-08-09 — Build 3d: session rows + the session-detail totals strip now render stack/band set
  notation (`Stack N × R` / `Label × R`, via the shared `SetFormatting`) and show the excluded-volume
  note ("N sets not counted (stack/band)") when a session mixes kg with stack/band sets. Display-only;
  no schema change. See docs/features/load-model.md.
- 2026-08-05 — Session detail now offers read-only note playback (v6 + v7); listen-only, reuses
  `VoiceNotePlayer`. See docs/features/voice-notes.md + docs/decisions.md 2026-08-05.
- 2026-08-03 — Session-detail header routed through `SessionFormatting.exerciseTitle` (was a hand-formatted uncapped `exerciseNames.joined(", ")`), closing the 2026-07-30 cross-screen-consistency open item. Display-only; no behavior/schema change.
