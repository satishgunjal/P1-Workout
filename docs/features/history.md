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

## Changelog
- 2026-08-03 — Session-detail header routed through `SessionFormatting.exerciseTitle` (was a hand-formatted uncapped `exerciseNames.joined(", ")`), closing the 2026-07-30 cross-screen-consistency open item. Display-only; no behavior/schema change.
