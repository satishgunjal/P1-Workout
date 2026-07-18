# FitLog — iOS Workout Tracker

## Project overview

FitLog is a native iOS app that tracks 6 weighted gym exercises. Offline-first, no backend server. SwiftUI + SwiftData. Single user, single device.

The 6 exercises: Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip. Push-ups excluded (warmup only).

> This file supersedes the original v2.0 CLAUDE.md. It reflects the reconciled design (post-redesign). Where it differs from `docs/SYSTEM_DESIGN.md`, this file wins until that doc is updated to match.

## Architecture decisions (frozen — do not deviate)

1. **Bundled catalog, not SwiftData.** `ExerciseDefinition` is a `Codable` struct in `Data/ExerciseCatalog.swift`. Not a `@Model`. Not in backup/migration.
2. **exerciseID string, not relationship.** `WorkoutSet.exerciseID: String` keys into the catalog.
3. **Canonical variation key is the source of truth for matching.** Every set stores `variationKey` (e.g. `bench_press|angle=flat|equipment=barbell`): all attributes expanded, sorted, lowercased, pipe-separated. All history/defaults/progress queries match on this key.
4. **Internal unit is kg.** `externalLoadKg: Double?` always kg. Display→lbs at the view layer only.
5. **Smart defaults from history.** No cached weights/combos in UserDefaults. Last performed working set matching the key wins.
6. **v1 = open workout only.** No routines/templates/planner.
7. **One active session max** (app-layer enforced). Multiple finished sessions per day allowed.

## Extensibility principles (build to these)

- **Catalog vs schema rule:** what *varies* between exercises/variations lives in the **catalog (data)**; what is *universal to a logged set* lives in the **schema (columns)**. Adding an exercise or a variation must be a **catalog change, not a schema migration**.
- **Attributes are data, not columns.** Variation dimensions live in a generic per-set attribute store (see model) keyed by the catalog's dimension list — never hardcoded columns. This is why squat/OHP/pull-up dimensions are "just data."
- **Schema versioning is deliberate.** Schema is versioned and migrated intentionally via SwiftData lightweight migration. Currently at v4 (v1→v2: columns→attributes + rir; v3: restEndsAt; v4: ExerciseNote.variationKey). All future schema changes follow the same pattern — stamp, migrate, test against real data.
- **Do NOT model these yet** (speculative weight): routines/templates/supersets, iCloud/multi-device sync fields, a generic "any input type" engine. The session-as-container model extends to them later without cornering us.
- **Noted future consideration (not v1):** make load *type* explicit (e.g. external / added / assisted / banded / stack) instead of an overloaded signed Double. For v1 the single signed `externalLoadKg` is sufficient; record this flag so it isn't forgotten.

## Tech stack

Swift 5.9+, SwiftUI, SwiftData, Swift Charts. iOS 18+, Xcode 16+. No third-party deps in v1.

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
```

### WorkoutSet (@Model)
```
id: UUID; sessionID: UUID; exerciseID: String
variationKey: String            // canonical match key (source of truth)
attributes: [String: String]    // resolved dimensions (replaces the old 5 hardcoded columns)
externalLoadKg: Double?         // SIGNED for bodyweight lifts: 0 = BW, >0 = added, <0 = assisted.
                                //   For barbell lifts = total bar weight. nil reserved for future repsOnly.
reps: Int
rir: Int?                       // reps in reserve, per set
orderIndex: Int
setKind: String                 // "warmup" | "working"
loggedAt: Date
```

### ExerciseNote (@Model)
```
id: UUID; sessionID: UUID; exerciseID: String; variationKey: String
                                // a note attaches to a (session, exercise, variation) triple
text: String
createdAt: Date
// v2 (do not build now): audioPath: String?, durationSec: Double?, transcript: String?
```

## Bundled catalog

### ExerciseDefinition
```
id, name, category
dimensions: [Dimension]         // ORDERED list (replaces the old attributes dict semantics)
loadType: String                // "barbell" | "dumbbell-capable" | "bodyweight"
loadKind: String                // "external" (total bar wt) | "externalAdded" (BW±)
defaultIncrementKg: Double       // equipment-aware (barbell 2.5; dumbbell/bodyweight ~2.5kg ≈ 5lb)
defaultRestSeconds: Int          // bench ~120; squat/deadlift ~180; adjustable in UI
sortOrder: Int
```
`Dimension { key: String; label: String; options: [String]; defaultValue: String }`

### The 6 exercises (dimension lists)
```
bench_press   : [angle (Flat/Incline/Decline), equipment (Barbell/Dumbbell)]
squat         : [bar_position (Low bar/High bar/Front)]
deadlift      : [bar_type (Standard/Trap bar)]
overhead_press: [position (Standing/Seated), equipment (Barbell/Dumbbell)]
pull_up       : [grip_width (Wide/Standard/Narrow), grip_direction (Overhand/Neutral/Underhand)]
dip           : []                                  // no dimensions → no chip, no variation sheet
```
- A zero-dimension exercise (dip) renders no variation chip and no sheet; show the last-time recap inline on the logger.
- `variationKey` is built from whatever dimensions the exercise declares (dip → bare `dip`).

## Load model (bodyweight lifts)

Single continuous signed scale; bodyweight is the zero point.
- `externalLoadKg == 0` → "BW"; `> 0` → "+N"; `< 0` → "−N" (assisted).
- Notation `BW × 8 · +25 × 5 · −20 × 6` everywhere sets appear (logger, Today, recap, History, Progress).

## Metrics (v1)

- **Volume:** one convention — `Σ (load moved × reps)`. Bodyweight lifts count `(bodyweightKg + externalLoadKg) × reps`. **Dumbbell volume counts both dumbbells** (per-hand × reps × 2). If `bodyweightKg` is nil, flag/fall back to reps-only; never compute against 0.
- **e1RM:** Epley `weight × (1 + reps/30)`, **loaded lifts only**, per `variationKey`, never compared across variations. **Not shown for pull-up/dip** — use top added-load set / reps progression instead.
- **PRs:** best e1RM, heaviest, best volume, most reps — per variation. (Promoted from v2 → v1.)
- **Plateau/stall** (optional): "flat N weeks," reused on logger nudge + Progress chart.

## Repository (WorkoutRepository)

All queries implemented and tested. Key methods: `previousWorkoutSets`, `smartDefault`, `loggedSets`, `progressSets`, `movedLoadKg`, `e1RM`, `variationVolume`, PR detection, progress metric series (e1RM/top-set/volume over time, range filter; bodyweight → added-load/reps not e1RM). `deleteSession` and `deleteVariation` handle explicit multi-table cleanup (no SwiftData cascade). 119 unit tests green.

## UI notes (v1)

- 3 tabs (Today/History/Progress) + gear (Settings).
- Rest timer auto-starts on log (`defaultRestSeconds`), adjustable.
- Plate-math hint from a **`barWeightKg`** setting (US default 45 lb ≈ 20.41 kg): per side = (total − bar) / 2. Bar weight is never auto-added to what the user enters; user logs the **total** for barbell lifts.
- Session title is **derived** at display time from contents + day ("Bench, Deadlift · Wed", cap 2 names + "+N more"). Not stored, not a routine name.
- Readiness card stays in v1 as a **"Connect Apple Health"** prompt placeholder (no data until v2).
- Per-variation **text** note in v1 (voice deferred). Each variation holds its own note; switching the variation chip loads that variation's note. Logger Logged Sets list groups BY VARIATION (matches History's cards); session volume is per-variation.

## Scope

**v1:** full logging loop, all 6 exercises (generic dimensions), signed bodyweight load, volume/e1RM/PRs, rest timer, plate math, per-variation text notes, local JSON export/import.

**Deferred (v1.1 / v2):** voice notes; Apple Health / HealthKit (readiness data); Google Drive backup; Face ID / Touch ID; routines/templates; explicit load-type model.

## v1 Build status (complete)

**Phase 1 — data layer:** ✅ Done. Catalog updated, schema migrated to v4, VariationKeyGenerator tested, all repository methods built and tested (119 tests green).

**Phase 2 — UI:** ✅ Done. Logger, Today, History, Progress, Settings all built. Full logging loop, rest timer, plate math, per-variation notes, export/import live.

**Phase 3 (v2):** Deferred — voice notes, HealthKit, Google Drive, Face ID, routines. See v2 Phase sequence below.

## Code style

camelCase props / PascalCase types; one model/view per file; `@Query` for data-bound views, `@State` for local; computed over stored duplicates; short testable functions; no force-unwraps in production.

## v1 Locked Decisions & Intentional Divergences
(Do NOT "fix" these — they are deliberate. Recorded to survive session/agent boundaries.)

### Ordering (three independent levels — never conflate)
- Logger CARD order = recency-first, driven by most recent set of ANY kind (working or warmup), via max(orderIndex).
- History CARD order = first-appearance / chronological. Intentionally DIFFERENT from logger (live workspace vs. record).
- SET order within a card = oldest-first everywhere; logging appends to bottom; never reorder.
- Metrics (volume/e1RM) = WORKING sets only, everywhere. "Any kind" governs card ordering ONLY, never metrics.

### Set numbering (two-level principle)
- DISPLAYED set number = 1-based POSITION within the variation's set list (each card restarts at 1).
- STORED orderIndex = stable sort key with gaps after deletion. NEVER renumber stored orderIndex.

### RIR
- Two capture paths, both intentional: pre-log chips in the input card + post-log inline tag on each set row.
- After each Log Set, input RIR RESETS to nil (each new set starts blank; no carry-forward).
- Toggle-to-clear: tapping the selected RIR chip clears to nil (nil ≠ 0; never display nil as 0).
- Row RIR pill: amber for 0–1, neutral for 2+, dashed "+ RIR" when unset.

### Delete & Discard
- Discard DELETES outright (session + sets + notes via repo.deleteSession). No "discarded" status retained.
- Whole-session delete lives ONLY in History detail via last-variation cascade. No delete control on History list rows.
- Variation delete removes that variation's sets AND its ExerciseNote (no orphan notes).
- No SwiftData cascade — sessions/sets/notes are flat tables linked by sessionID. Every delete must be EXPLICIT (sets, notes, then session).
- Export (BackupService) filters to status=="finished" and scopes sets/notes to finished session IDs.

### Logger layout
- Lower section = thin totals strip (exercise · N working sets · total volume; NO e1RM) + one self-contained card per variation (own sets/volume/e1RM/editable note).
- Logger has NO exercise-count in strip; History DOES ("N exercises"). Intentional.
- Variation chip = pure input selector; all cards always visible.
- Rest card = one line, pinned outside ScrollView, timestamp-derived (restEndsAt persisted). No auto-scroll after logging.
- Edit + normal logging both wrapped in a card; edit buttons = 3 equal (Cancel · Delete · Update), Update filled blue, Delete red text, delete confirmation required.

### Data safety (STANDING RULE)
- No schema-change build to device until: (1) migration simulated safe against real data, (2) JSON backup exported first.
- Store-load failure PRESERVES files (renames to .corrupt-<timestamp>), never deletes; one-time recovery alert shown.

### Analytics substrate (already captured — no schema work needed for v2 analytics)
- Per-set loggedAt (inter-set rest), session startedAt/finishedAt (duration), status (filter "finished" to exclude abandoned), plus captured-but-unused: rir, setKind, bodyweightKg, session note.
- v2 analytics = queries + UI over existing data.

### Terminology
- User-facing count word = "exercise"/"exercises" (not "lift"). "barbell lifts" in Settings intentionally kept (domain term).

### v2 architectural intent
- App is heading toward AGENT-NATIVE. Build every new capability with a CLEAN CALLABLE INTERFACE (a function the agent can invoke), not just UI wiring, so the Phase 5 agent layer orchestrates via tools rather than requiring a retrofit.
- Agent runtime = HYBRID (on-device simple parsing, cloud/Claude API for complex). Routing/fallback/privacy needs its own design pass before building.

## Session Working Pattern (IMPORTANT — enforce this)
- Development proceeds in PHASES. Each phase = its own fresh chat session (both the Claude web design session AND the Claude Code session). Do NOT let a single session span multiple phases — long sessions degrade retrieval quality and trigger lossy compression.
- SIGNAL TO START FRESH: when a Claude Code session compresses/summarizes the conversation, that is the cue to wrap up — commit, update CLAUDE.md, and start a fresh session for the next chunk.
- At each session close: update CLAUDE.md with decisions made, and write a short handoff note for the next session.
- Claude Code: when you notice the current session has grown long or has compressed, PROACTIVELY REMIND the user to commit, update CLAUDE.md, and start a fresh session for the next phase/feature.

### v2 Phase sequence & session names (use these session names)
- "FitLog v2 — Phase 0 (Foundations)": ✅ DONE (2026-07-18). `verify-fitlog` and `ui-reviewer` read-only subagents + loop-harness doc live in `.claude/agents/` (see its README). Loop harness = local `/loop` driving verify-fitlog (cloud cron can't run `xcodebuild`). Both agents treat the v1 Locked Decisions as invariants and never edit code.
- "FitLog v2 — Phase 1 (Analytics)": rest-time, duration/density, RIR trends, note↔performance, bodyweight-over-time.
- "FitLog v2 — Phase 2 (HealthKit + Notifications)": populate readiness, rest-done + stale alerts.
- "FitLog v2 — Phase 2b (Routines/Templates + Voice notes)".
- "FitLog v2 — Phase 3 (Security & Backup)": Face ID, Google Drive backup. (Parallelizable, low-UI.)
- "FitLog v2 — Phase 4 (Schema expansions)": explicit load-type, custom exercises. One at a time, full migration care.
- "FitLog v2 — Phase 5 (Agent layer)": tool-layer first, then logging skill, coaching skill, app-control skill, hybrid runtime. Split into 5.x sub-sessions as needed.
