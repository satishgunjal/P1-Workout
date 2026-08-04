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
- Local JSON export/import. Export (BackupService) filters to status=="finished" and scopes sets/notes to finished session IDs (see docs/features/history.md for the delete/discard + export-scoping decision).
