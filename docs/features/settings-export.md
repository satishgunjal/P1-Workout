# Settings & export/import

Authoritative reference for the Settings screen, backup/import, units, and the
remaining app-wide UI notes. Read before touching Settings, backup/import, or
units.

## App structure (UI note)
- 3 tabs (Today/History/Progress) + gear (Settings).

## Settings items
- **Bar weight** (`barWeightKg`, US default 45 lb ≈ 20.41 kg): stored setting whose value appears in the logger's STATIC "enter total incl. bar" reminder — there is NO per-side calculation (see docs/features/logger.md §"UI notes (logger)"). Bar weight is never auto-added to what the user enters; user logs the **total** for barbell lifts.
- **Units:** internal unit is kg (see Architecture decision #4 in CLAUDE.md); display converts to lbs at the view layer only.
- **Readiness card** stays in v1 as a **"Connect Apple Health"** prompt placeholder (no data until v2).

## Export / import
- Local JSON export/import. Export (BackupService) filters to status=="finished" and scopes sets/notes to finished session IDs (see docs/features/history.md for the delete/discard + export-scoping decision).
