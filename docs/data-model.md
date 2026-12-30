# Data model

Authoritative reference for FitLog's SwiftData schema, bundled catalog, load
model, and repository. Read before any schema/model/catalog/repository change.

## SwiftData models

### WorkoutSession (@Model)
```
id: UUID; startedAt: Date; finishedAt: Date?
dayKey: String                  // local "yyyy-MM-dd"
status: String                  // "active" | "finished" (discard = hard delete, no "discarded" status)
lastInteractionAt: Date
restEndsAt: Date?               // when current rest timer expires (persisted for background accuracy)
note: String?                   // session-level note (optional)
bodyweightKg: Double?           // from Settings; REQUIRED for bodyweight-lift volume/e1RM to be meaningful
audioPath: String?              // v7: FILENAME ("<session.id>.m4a") of a SESSION-level voice note
                                //   under Application Support/VoiceNotes/; nil = text-only. Words → `note`.
durationSec: Double?            // v7: session voice-note length.
```
**Session-note delete rule (v7, LOCKED):** the session note is empty/clearable only when `note`
text is empty **AND** `audioPath == nil` (audio-aware, mirroring the ExerciseNote rule). `note`
and audio are separate fields persisted together on Finish; a voice-only session note (audio,
empty text) is kept. The session-note `.m4a` is removed via the shared `VoiceNoteStore`
funnel inside `deleteSession` (after its one save succeeds), keyed by session `id`. *(Amended 2026-10-17, operator-approved; original kept below.)*

Original, verbatim:

> **Session-note delete rule (v7, LOCKED):** the session note is empty/clearable only when `note`
> text is empty **AND** `audioPath == nil` (audio-aware, mirroring the ExerciseNote rule). `note`
> and audio are separate fields persisted together on Finish; a voice-only session note (audio,
> empty text) is kept. The session-note `.m4a` is removed via the shared `VoiceNoteStore`
> funnel inside `deleteSession` (before the row is deleted), keyed by session `id`.

*amended 2026-10-17 by operator decision (wording approved)*

### WorkoutSet (@Model)
```
id: UUID; sessionID: UUID; exerciseID: String
variationKey: String            // canonical match key (source of truth)
attributes: [String: String]    // resolved dimensions (replaces the old 5 hardcoded columns)
externalLoadKg: Double?         // KILOGRAMS AND NOTHING ELSE (LOCKED v9). Kg-bearing modes only:
                                //   SIGNED for bodyweight-plus (0 = BW, >0 = added, <0 = assisted);
                                //   barbell/external = total bar weight. stack/band store nil here.
reps: Int
rir: Int?                       // reps in reserve, per set
orderIndex: Int
setKind: String                 // "warmup" | "working"
loggedAt: Date
loadMode: String?               // v9: LoadMode.rawValue (external|bodyweight|added|assisted|stack|band).
                                //   OPTIONAL: nil = not-yet-resolved (detectable). Read via resolvedLoadMode.
stackPosition: Int?             // v9: machine-stack pin/plate ORDINAL (NOT kg). .stack only.
bandLabel: String?              // v9: resistance-band identifier (free text, NOT ordered). .band only.
```
**Load-mode invariant (LOCKED v9):** `externalLoadKg` is KILOGRAMS AND NOTHING ELSE, permanently.
`stack`/`band` sets carry nil there and store their value in `stackPosition`/`bandLabel`. Every set's
mode is EXPLICIT in `loadMode`; a nil `loadMode` (pre-v9 row) resolves at read time via
`WorkoutSet.resolvedLoadMode` → `resolveLoadMode`. Owner doc: `docs/features/load-model.md`.

### ExerciseNote (@Model)
```
id: UUID; sessionID: UUID; exerciseID: String; variationKey: String
                                // a note attaches to a (session, exercise, variation) triple
text: String
createdAt: Date
audioPath: String?              // v6: FILENAME ("<id>.m4a") of a voice recording under
                                //   Application Support/VoiceNotes/; nil = text-only.
durationSec: Double?            // v6: recording length.
// NO transcript field — transcribed words go into `text`. See docs/features/voice-notes.md.
```
**Delete rule (v6, LOCKED):** a note is empty/deletable ONLY when `text` is empty **AND**
`audioPath == nil` (a voice-only note is kept). Every audio-removal path routes through the
single id-based funnel `VoiceNoteStore.deleteAudio(forId:)` — shared by note paths (note id)
AND session-note paths (session id); no parallel session variant.

### Routine (@Model) — schema v8
```
id: UUID; name: String; createdAt: Date; sortOrder: Int
weekdayMask: Int?               // v14: the routine's weekdays, a 7-bit mask — bit n−1 = Calendar weekday n
                                //   (1 = Sunday … 7 = Saturday). nil = none (every pre-v14 routine), NEVER 0.
                                //   Read via the computed `weekdays: Set<Int>`.
```
A reusable workout TEMPLATE (Phase 2b). Holds NO logged sets and is never part of workout
history/metrics. Its entries live in `RoutineExercise`, linked by `routineID` (ID-based, NOT a
SwiftData relationship — no cascade). Empty routines (no entries) are valid.
**Weekdays (v14, routines.md RT14):** when a routine is usually done — never a schedule; Today offers the routines
assigned to its calendar weekday. The ONE writer of a value is `RoutineWeekdays.storedMask` ("none" → nil, never 0),
used by `WriteCommandExecutor.setRoutineWeekdays` (UI only) and the backup import. INCLUDED in backup
(`RoutineBackup.weekdayMask`, optional; the payload stays "4.0").

### RoutineExercise (@Model) — schema v8
```
id: UUID; routineID: UUID; orderIndex: Int; exerciseID: String; variationKey: String
```
One entry in a `Routine`: a planned exercise + resolved `variationKey` (built via
`VariationKeyGenerator`; dip → bare `dip`). Duplicate entries allowed. `deleteRoutine` loop-deletes
these rows explicitly BEFORE the `Routine` row (no cascade), mirroring `deleteSession`/`deleteVariation`.

### CustomExercise (@Model) — schema v10
```
id: String (@unique, "custom_<uuid>"); name: String
dimensionsJSON: String          // ORDER-PRESERVING encoded [Dimension]; decode via `dimensions`
loadType: String                // mirrors ExerciseDefinition
loadKind: String                // "external"|"externalAdded"|"stack"|"band" (LoadKind vocab, Build 3b) — REQUIRED, feeds resolveLoadMode
defaultIncrementKg: Double; defaultRestSeconds: Int; createdAt: Date
archivedAt: Date?               // non-nil = archived (excluded from pickable, still resolvable by id)
```
A USER-DEFINED exercise (Phase 4 Build 3a). USER DATA, so it lives in the store — this SCOPES
Architecture #1 (the BUNDLED catalog stays a read-only JSON asset; custom is persisted). `ExerciseCatalog`
merges bundled + custom. `custom_` id prefix makes collision with bundled ids structurally impossible.
Dimensions are FROZEN once any `WorkoutSet` references the id (name stays editable); delete is allowed
only at zero references, else archive. NO stack/band declaration fields yet (Build 3b). Owner doc:
`docs/features/exercise-catalog.md`.

### AgentTurn (@Model) — schema v11
```
id: UUID; createdAt: Date
userText: String                // the user's message this turn
responseText: String            // the agent's final (visible) answer
status: String                  // AgentTurnStatus.rawValue: completed|failed|cancelled|degraded (read via statusKind)
errorMessage: String?           // present only when status == failed
modelId: String                 // model that produced the answer (config-sourced, e.g. "gpt-5.6-terra")
reasoningEffort: String         // effort in effect (e.g. "low") — stamped alongside modelId
promptVersion: String           // system-prompt + primer version in effect
toolCallsJSON: String           // ONE JSON string: tool names + arguments (+ truncated results). No child model.
inputTokens: Int; outputTokens: Int; reasoningTokens: Int   // per-turn token accounting (reasoning is billed + invisible)
durationMs: Int                 // wall-clock turn duration
rating: Int?                    // +1 | -1 | nil (unrated) — drives retention
```
The agent turn/action log (Phase 5.1 Build A) — one record per agent response; see "Turn log, retention and
delete-all" in `docs/features/agent-layer.md`; an action log, if built, extends it (agent-layer A45 — not built). **STANDALONE:
no relationships to any model.** Three build decisions: **cost is NOT stored** (computed from tokens at
read time); **tool calls are ONE JSON string** (`toolCallsJSON`, the `dimensionsJSON` pattern — no child
model); and it is **EXCLUDED from backup** (diagnostic log, not user data — no `AgentTurn` DTO, not in the
4.0 payload; the exclusion is asserted by `BackupCouplingGuardTests`). `AgentTurnStatus` is a String-backed
enum for call sites. Owner doc: `docs/features/agent-layer.md`.

### AgentMemory (@Model) — schema v12
```
id: UUID; text: String
createdAt: Date
provenance: String              // AgentMemoryProvenance.rawValue: userStated | confirmedProposal (read via provenanceKind)
```
Durable user-stated facts/preferences injected into `CoachSystemPrompt` on EVERY request (agent-layer.md
"Memory", Phase 5.2 Build 8). **STANDALONE: no relationships to any model.** Opposite lifecycle to
`AgentTurn` — small, hand-edited, deleted individually, read on every request — and, unlike the turn log,
it is **USER DATA, so it is INCLUDED in backup** (`AgentMemoryBackup`, additive-optional `memories` array
in the 4.0 payload; `clearAllData` deletes it on restore-replace; `BackupCouplingGuardTests` pins both the
shape and the round-trip). **Written ONLY on an explicit user statement or a user-confirmed proposal**
(never silently); `provenance` records which. The write path is `WorkoutRepository.addMemory`, reached through
`WriteCommandExecutor.addMemory` by the Settings memory list (`AgentMemoryListModel`, `userStated`) and the
"Remember this?" card (`CoachModel`, `confirmedProposal`); reading for injection is `StoreAgentMemory`. Text is
delimited as DATA in the prompt (R6). `AgentMemoryProvenance` is a String-backed enum. Owner doc:
`docs/features/agent-layer.md`.

### ReadinessDay (@Model) — schema v13
```
dayKey: String (@unique)        // the waking day, local "yyyy-MM-dd" — ONE record per sleep day (HK11)
day: Date                       // that waking day's start, in the device's calendar
recordedAt: Date                // when it was last written — the refresh time it describes
ruleVersion: Int                // the readiness rule version it was worked out under (ReadinessRecordCoding.ruleVersion)
outcomeCode: String             // learning | waiting | verdict | notEnoughData (ReadinessRecordCodes)
verdictCode: String?            // readyToTrain | takeItEasier | restToday — only with a verdict
learningNights: Int?            // the "N of 14 nights" — only while learning
detailJSON: String              // ONE JSON string (ReadinessRecordDetail): the flags (signal, reason, value, usual), the
                                //   used/missing/learning signal codes, the short-sleep note, resting-heart-rate-not-in-yet,
                                //   allInUsualRange, the strain readings (signal, direction, mean, nights, usual). No child model.
```
The daily readiness history (Phase 5.4) — what the Readiness card showed for one sleep day, as its MEANING: codes from
one stable table (`ReadinessRecordCodes`, never an enum's raw value) and figures in internal units (°C, hours, ms, bpm),
redrawn at display with today's copy and formatting. NEVER a raw Health reading, the training context, a score or an AI
analysis (`docs/features/healthkit.md` HK3 as amended 2026-11-01). **STANDALONE: no relationships to any model.**
Written ONLY by `ReadinessHistoryStore` (called from `TodayView`), upserted until 6 PM on its waking day, then final.
Like `AgentTurn`, it is **EXCLUDED from backup** (no DTO — not in the export, the iCloud backup or the pre-restore safety
copy; `clearAllData` and an import never touch it; SE5) — it stays in the iPhone's own device backup. An unknown stored
code reads as an empty cell, never a crash. Owner doc: `docs/features/healthkit.md` ("The daily readiness history").

## Schema versioning (copied from Extensibility principles — CLAUDE.md remains authoritative for the principle itself)

- **Schema versioning is deliberate.** Schema is versioned and migrated intentionally via SwiftData lightweight migration. Currently at v14 (v1→v2: columns→attributes + rir; v3: restEndsAt; v4: ExerciseNote.variationKey; v5: BodyweightEntry — standalone weigh-in log, shipped Phase 1 2026-07-25; v6: ExerciseNote.audioPath + durationSec — voice notes, Phase 2b 2026-08-01; v7: WorkoutSession.audioPath + durationSec — session-level voice note, Phase 2b 2026-08-01; v8: Routine + RoutineExercise — routines/templates, Phase 2b 2026-08-02 — two NEW models, lightweight migration like the v5 model-add, proven by RoutineMigrationTests against a committed store-v7.sqlite; v9: WorkoutSet.loadMode/stackPosition/bandLabel — explicit load mode, Phase 4 Build 1 2026-08-09 — three OPTIONAL field-adds (lightweight, v6/v7 pattern, pre-v9 rows migrate nil) PLUS a guarded one-time launch backfill (`LoadModeBackfill.run`, flag `didBackfillLoadModeV9`) resolving loadMode via the shared `resolveLoadMode`, proven by `LoadModeMigrationTests` against the committed real-device store-v8.sqlite. `fitLogStoreSchemaVersion` = 9, drift-guarded by StoreSchemaStampTests; v10: CustomExercise — user-defined exercises, Phase 4 Build 3a 2026-08-09 — ONE NEW model (lightweight migration, v5/v8 model-add pattern; no field-add, no plan, no backfill; pre-v10 stores gain one empty table), proven by `CustomExerciseMigrationTests` against the DERIVED store-v9.sqlite; `fitLogStoreSchemaVersion` = 10; v11: AgentTurn — agent turn/action log, Phase 5.1 Build A 2026-08-15 — ONE NEW model (lightweight migration, same v5/v8/v10 model-add pattern; no field-add, no plan, no backfill; pre-v11 stores gain one empty table), a STANDALONE log with no relationships, EXCLUDED from backup, proven by `AgentTurnMigrationTests` against a committed store-v10.sqlite fixture; `fitLogStoreSchemaVersion` = 11, drift-guarded by `BackupStoreSchemaStampTests` (per-model attribute counts, total 70 across eight models); v12: AgentMemory — durable user-stated facts, Phase 5.2 Build 8 2026-08-24 — ONE NEW model (lightweight migration, same v5/v8/v10/v11 model-add pattern; no field-add, no plan, no backfill; pre-v12 stores gain one empty table), a STANDALONE model with no relationships, INCLUDED in backup (USER DATA, unlike AgentTurn), proven by `AgentMemoryMigrationTests` against a committed store-v11.sqlite fixture; `fitLogStoreSchemaVersion` = 12, drift-guarded by `BackupStoreSchemaStampTests` (per-model attribute counts, total 74 across nine models); v13: ReadinessDay — the daily readiness history, Phase 5.4 2026-11-01 — ONE NEW model (lightweight migration, same v5/v8/v10/v11/v12 model-add pattern; no field-add, no plan, no backfill; pre-v13 stores gain one empty table), a STANDALONE model with no relationships, one record per sleep day (`dayKey` unique), EXCLUDED from backup (like AgentTurn — it stays in the iPhone's own device backup), proven by `ReadinessDayMigrationTests` against the committed store-v12.sqlite fixture (every existing row's fields compared with the raw SQLite file before the migration); `fitLogStoreSchemaVersion` = 13, drift-guarded by `BackupStoreSchemaStampTests` (per-model attribute counts, total 82 across ten models); v14: Routine.weekdayMask — routines linked to weekdays, Phase 5.4 2026-11-01 — ONE OPTIONAL field-add on an existing model (lightweight, the v6/v7/v9 field-add pattern; no plan, no backfill; every pre-v14 routine migrates nil — no weekdays), INCLUDED in backup (an optional `RoutineBackup.weekdayMask`), proven by `RoutineWeekdaysMigrationTests` against its OWN committed store-v13.sqlite fixture (every existing row's fields compared with the raw SQLite file before the migration; all six routines open with no weekdays; a weekday write survives reopening); `fitLogStoreSchemaVersion` = 14, drift-guarded by `BackupStoreSchemaStampTests` (per-model attribute counts, total 83 across ten models)). Adding the v5 `@Model` was a lightweight migration; the per-session `bodyweightKg`→`BodyweightEntry` copy is a guarded one-time launch pass (`BodyweightBackfill.run`, flag `didBackfillBodyweightV5`), not a custom migration stage, and `bodyweightKg` stays on `WorkoutSession`. v6 and v7 each add two OPTIONAL fields (lightweight, no plan, no backfill; pre-migration rows migrate nil) — proven by `VoiceNoteMigrationTests` (against `FitLogTests/Fixtures/store-v5.sqlite`) and `SessionVoiceNoteMigrationTests` (against `store-v6.sqlite`). All future schema changes follow the same pattern — stamp, migrate, test against real data (each field-add needs its OWN captured store fixture + test; the exclude-a-model sim trick does not generalize to field-adds).

### Migration-test fixtures (`FitLogTests/Fixtures/`)

Committed pre-migration store snapshots, each opened by its migration test after a copy-to-temp
(opening writes the migration, so the committed fixture must stay pristine):

**Public copy:** all rows in these files are made up. `store-v5` to `store-v7` always were. In `store-v8` to `store-v13`, invented rows
replaced the first files before this repo became public. The number of rows, the empty fields and the schema are the same. Where a line below says that a file holds real
data or came from a phone or a backup, it describes the first file.

- `store-v5.sqlite`, `store-v6.sqlite`, `store-v7.sqlite` — earlier small captures (proving v6/v7/v8
  migrations; see `VoiceNoteMigrationTests`, `SessionVoiceNoteMigrationTests`, `RoutineMigrationTests`).
- `store-v8.sqlite` (added Phase 4 Build 0 — 118,784 B). **The first REAL-DATA fixture**, captured
  from the operator's physical device and WAL-checkpointed via the `sqlite3` CLI
  (`PRAGMA wal_checkpoint(TRUNCATE)`; the device store carried a 2.97 MB WAL that had to be folded in —
  NEVER open a capture through SwiftData or it may auto-migrate/checkpoint it; work on a fresh copy).
  Shape: **15 sessions (all finished), 135 sets, 16 exercise notes, 1 bodyweight entry, 6 routines,
  22 routine-exercises**, dated **2026-07-06 → 2026-08-06**, all six exercises exercised, attributes
  well-formed (keys match every catalog dimension; dip = `{}`). externalLoadKg distribution:
  **56 zero (BW) / 79 positive (loaded) / 0 negative (assisted) / 0 nil.**
  - **KNOWN COVERAGE GAP (LOCKED):** this fixture has **NO assisted (negative) and NO nil load sets**
    (and no active sessions). Any migration/backfill logic that touches the negative-load, nil-load,
    or active-session branches MUST be proven by SYNTHETIC unit tests — it cannot be validated by this
    fixture alone. Real data ≠ exhaustive data.
  - Proven by `LoadModeMigrationTests` (v8→v9) — the first test to consume it.
- `store-v9.sqlite` (added Phase 4 Build 3a — 118,784 B). **DERIVED, not device-captured**: the real
  `store-v8.sqlite` migrated through v8→v9 (`LoadModeBackfill` resolving loadMode) then checkpointed —
  so it INHERITS store-v8's coverage gap (no assisted, no nil loads; no active sessions). Shape is v8's
  rows + resolved loadMode (67 external / 56 bodyweight / 12 added), NO `CustomExercise` table. Proven by
  `CustomExerciseMigrationTests` (v9→v10). A true v9 store: WorkoutSet has the v9 fields but the store
  predates v10, so it exercises the real v9→v10 model-add migration.
- `store-v10.sqlite` (added Phase 5.1 Build A — 135,168 B). **DERIVED, not device-captured**: the
  committed `store-v9.sqlite` opened once under the v10 schema (the real v9→v10 `CustomExercise` model-add)
  then WAL-checkpointed via the SQLite `PRAGMA wal_checkpoint(TRUNCATE)`. It carries store-v9's rows
  (15 sessions / 135 sets / 16 notes / 1 bodyweight / 6 routines / 22 routine-exercises) PLUS an empty
  `CustomExercise` table, and predates v11 (no `AgentTurn` table). Inherits store-v8's coverage gap (no
  assisted, no nil loads, no active sessions). Proven by `AgentTurnMigrationTests` (v10→v11 model-add) —
  this migration's OWN fixture (each schema change gets one; the derived-fixture recipe matches store-v9).
- `store-v11.sqlite` (added Phase 5.2 Build 8 — 139,264 B). **DERIVED, not device-captured**: the committed
  `store-v10.sqlite` opened once under the v11 schema (the real v10→v11 `AgentTurn` model-add) then
  WAL-checkpointed via `PRAGMA wal_checkpoint(TRUNCATE)`. It carries store-v10's rows (15/135/16/1/6/22 +
  empty `CustomExercise`) PLUS an empty `AgentTurn` table, and predates v12 (no `AgentMemory` table).
  Inherits store-v8's coverage gap (no assisted, no nil loads, no active sessions). Proven by
  `AgentMemoryMigrationTests` (v11→v12 model-add) — this migration's OWN fixture; captured via a throwaway
  test that opened a copy under an explicit 8-model v11 `Schema` (so the derivation is correct even after
  `fitLogModels` moved to v12), then deleted.
- `store-v12.sqlite` (added Phase 5.2, the golden-set fixture capture — 151,552 B). **RESTORED — a NEW recipe,
  neither device-captured (store-v8) nor migrated-from-a-prior-store (store-v9/v10/v11).** Built by restoring
  the operator's **2026-08-29 4.0 backup** (`payload.json` + `VoiceNotes/`) through the REAL
  `BackupService.importContainer` into a FRESH empty v12 store, via a throwaway test (deleted before commit):
  `ModelConfiguration(schema: Schema(fitLogModels), url:)` → `importContainer(at:)` → `save()` → release the
  container → `sqlite3` `PRAGMA wal_checkpoint(TRUNCATE)` → drop the `-wal`/`-shm` sidecars. Audio was diverted
  to a scratch dir (`BackupService.audioDirectoryOverride`), so **no `.m4a` are committed** — the voice-note
  figures reproduce from the STORE alone (each owner row's `audioPath`; the agent tool reads `audioPath != nil`,
  never disk). MEASURED shape (sqlite3, sidecars removed → self-contained): **20 sessions (all finished), 180
  sets, 6 routines, 22 routine-exercises, 3 custom exercises, 1 agent memory, 1 bodyweight entry, 19 exercise
  notes; 18 notes carry audio (10 session + 8 exercise)**, plus an EMPTY `ZAGENTTURN` table (`AgentTurn` is
  excluded from backup). This is the fixture the golden set (`golden-set-4`) is pinned to — the **2026-08-29
  snapshot** — and the one the 11c harness runs against; it is the counterpart the case-vs-fixture
  reconciliation needed (`docs/testing-the-agent.md` §5). **NOT repo-reproducible** — the raw backup is the
  operator's real data + audio, kept OUT of git (same status as `store-v8`). It exists for the harness, and is also
  the v12→v13 migration's fixture: `ReadinessDayMigrationTests` (Phase 5.4, the `ReadinessDay` model-add) copies it to
  a temp folder, reads every existing row straight from the SQLite file, opens the copy under the v13 schema and
  compares — so this file is never opened, and the harness's frozen shape (`GoldenFixtureReset.referenceShape`) is
  unchanged. Its first migration consumer. Its own coverage gap (measured with `sqlite3`, 2026-11-01): no active
  session, no assisted (negative) or nil load, and no stack or band set. See `docs/decisions.md` 2026-08-29 (store-v12 fixture capture).
- `store-v13.sqlite` (added Phase 5.4, routines linked to weekdays — 159,744 B). **DERIVED, not device-captured**: the
  committed `store-v12.sqlite` copied and opened ONCE under the v13 schema — BEFORE `Routine` gained its v14 field (a
  field-add's fixture can't be captured after the model changes) — through a throwaway test (deleted before commit;
  `Schema(fitLogModels)` at v13 → the real v12 → v13 `ReadinessDay` model-add → `save()` → container released), then
  `sqlite3` `PRAGMA wal_checkpoint(TRUNCATE)` with the file kept in WAL mode like store-v12, and the `-wal`/`-shm`
  sidecars dropped. MEASURED shape (sqlite3): store-v12's rows exactly — **20 sessions, 180 sets, 19 exercise notes, 1
  bodyweight entry, 6 routines, 22 routine-exercises, 3 custom exercises, 1 agent memory, 0 agent turns** — plus an
  EMPTY `ZREADINESSDAY` table; `ZROUTINE` has no weekday column. Inherits store-v12's coverage gap (no active session,
  no assisted or nil load, no stack or band set). Proven by `RoutineWeekdaysMigrationTests` (v13→v14 field-add) —
  this migration's OWN fixture. Like store-v12, it holds the operator's real data (restored from a backup).

## Bundled catalog

**Moved (Phase 4 Build 2) → `docs/features/exercise-catalog.md`** (the owner doc). The catalog is now a
versioned JSON asset (`Resources/exercise-catalog.json`), NOT a hardcoded Swift array — still NOT
SwiftData (Architecture #1 upheld). `ExerciseDefinition` (id, name, category, ORDERED `dimensions`,
`loadType`, `loadKind`, `defaultIncrementKg`, `defaultRestSeconds`, `sortOrder`) and the six exercises,
their dimension lists, the zero-dimension `dip` rule, and `catalogVersion` all live in that doc.
`WorkoutSet.exerciseID` (String) keys into it; `variationKey` is built from the exercise's dimensions
(dip → bare `dip`).

## Load model (bodyweight lifts)

Single continuous signed scale; bodyweight is the zero point.
- `externalLoadKg == 0` → "BW"; `> 0` → "+N"; `< 0` → "−N" (assisted).
- Notation `BW × 8 · +25 × 5 · −20 × 6` everywhere sets appear (logger, Today, recap, History, Progress).

## Backup payload format (distinct from the store schema version)

The exported **backup payload format** is versioned SEPARATELY from the SwiftData store schema
(store is at v14). It is now **`"4.0"`** (Phase 3, Backup gate B1) — a CONTAINER (a directory:
`payload.json` + optional `VoiceNotes/*.m4a`) carrying all six models + optional audio + a
`{displayUnit, appearance, barWeightKg}` settings whitelist. 3.0 (single `.json`, history-only)
still imports (back-compat). Full detail lives in `docs/features/settings-export.md` (the owner
doc). Do NOT conflate `schemaVersion "4.0"` (payload) with the store schema `v14`.

**Store-schema stamp (Phase 4, Build 0).** The payload ALSO carries an optional, informational
`storeSchemaVersion: Int?` — the store schema version at export time, sourced from the single
constant `fitLogStoreSchemaVersion` (`Data/StoreSchemaVersion.swift`, currently 14; bump it in
lockstep with `fitLogModels`). It does NOT bump the payload format (still `"4.0"`) and restore
never gates on it (read + logged only). It exists so a future restore can tell which store schema
produced a backup. Separately, a test guard (`BackupCouplingGuardTests`) fails if any `@Model`
gains/loses a field without its backup DTO + the guard's expected list being updated — so a schema
change can no longer silently drop a field from backups. See `docs/features/settings-export.md`.

## Repository (WorkoutRepository)

All queries implemented and tested. Key methods: `previousWorkoutSets`, `smartDefault`, `loggedSets`, `progressSets`, `movedLoadKg`, `e1RM`, `variationVolume`, PR detection, progress metric series (e1RM/top-set/volume over time, range filter; bodyweight → added-load/reps not e1RM). `deleteSession` and `deleteVariation` handle explicit multi-table cleanup (no SwiftData cascade). Routine CRUD + entry methods added in v8 (see `docs/features/routines.md`). All repository methods are unit-tested (current test counts live in the `/gate` baseline, not here — a hardcoded count self-stales).
