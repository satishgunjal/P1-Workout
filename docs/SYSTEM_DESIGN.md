# FitLog System Design v2.0

> Schema frozen — ready for implementation. March 31, 2026.

---

## 1. Overview

FitLog is a native iOS workout tracker for 6 weighted exercises. Offline-first, no backend. SwiftUI + SwiftData. Single user, single device.

### 1.1 Core principles

- **Offline-first:** SwiftData local persistence, zero server dependencies.
- **Speed of logging:** Smart defaults from history. Repeat sets = one tap.
- **Minimal UI:** 3 tabs + gear icon. Open workout only (no routines in v1).
- **Bundled catalog:** Exercise definitions are app logic, not user data.
- **Cloud-optional:** Google Drive backup deferred to v1.1.

### 1.2 Exercise list

| Exercise | Category | Attributes | Equipment | Load kind |
|----------|----------|-----------|-----------|-----------|
| Bench Press | upper_push | angle, equipment | Barbell / Dumbbell | external (bar weight) |
| Squat | lower | variation, equipment | Barbell | external (bar weight) |
| Deadlift | lower | variation, equipment | Barbell | external (bar weight) |
| Overhead Press | upper_push | position, equipment | Barbell | external (bar weight) |
| Pull-up | upper_pull | grip | BW + Belt | externalAdded (belt weight) |
| Dip | upper_push | variation | BW + Belt | externalAdded (belt weight) |

Push-ups excluded (warmup only).

### 1.3 v1 scope

**v1 core (ship first):**
- Bundled catalog, one active session, set logging with canonical variation keys
- History list, simple progress charts, local JSON export/import

**v1.1 (after core loop is solid):**
- Google Drive backup/restore, Face ID, stale-session notifications, background backup

**v2+ future:**
- Workout templates/routines, Apple Watch, iCloud sync, HealthKit, PR tracking, CSV/PDF export, custom exercises

---

## 2. Tech stack

| Layer | Technology |
|-------|-----------|
| Language | Swift 5.9+ |
| UI | SwiftUI (declarative, state-driven) |
| Persistence | SwiftData (user data: sessions + sets only) |
| Catalog | Bundled Swift structs (not in SwiftData) |
| Charts | Swift Charts (iOS 16+) |
| Target | iOS 18+, Xcode 16+ |
| Backup (v1.1) | Google Drive REST API v3 (appDataFolder) |
| Auth (v1.1) | Google Sign-In SDK + LocalAuthentication |

No third-party dependencies in v1.

---

## 3. Architecture

Local-first, no backend server. The phone is the single source of truth.

### 3.1 Key decisions

1. **Bundled catalog, not SwiftData entity.** ExerciseDefinition is a Codable struct. Does not participate in migrations, backup, or restore. Seeding is trivial.

2. **exerciseID string, not relationship.** WorkoutSet carries `exerciseID: String` and looks up display metadata from the catalog at runtime. Backup model = runtime model.

3. **Canonical variation key.** Every WorkoutSet stores a deterministic `variationKey`. Example: `bench_press|angle=flat|equipment=barbell`. All attributes expanded, sorted alphabetically, lowercased. This is the single key for smart defaults, previous workout, progress charts.

4. **Smart defaults from history.** No cached values in UserDefaults. Query: last working set matching variationKey. Last performed set wins.

5. **Canonical internal unit.** All weights stored as kg (`externalLoadKg`). Display conversion at the view layer.

### 3.2 State management

Native SwiftUI: `@State` for local view state, `@Query` for data-bound views, `@Environment` for shared context. No third-party state management.

---

## 4. Data model

Two layers of persisted data (SwiftData) plus a bundled catalog (Swift structs).

### 4.1 ExerciseDefinition (bundled catalog)

Not a SwiftData model. A Codable struct. Loaded once, never written by the user.

```swift
struct ExerciseDefinition: Codable, Identifiable {
    let id: String                              // "bench_press"
    let name: String                            // "Bench press"
    let category: String                        // "upper_push"
    let attributes: [String: AttributeDefinition]
    let inputMode: String                       // "loadAndReps" or "repsOnly"
    let loadKind: String                        // "external" or "externalAdded"
    let defaultIncrement: Double                // 2.5 for barbell, 1.0 for dumbbell
    let sortOrder: Int                          // display order 1-6
}

struct AttributeDefinition: Codable {
    let label: String                           // "Angle"
    let options: [String]                       // ["Flat", "Incline", "Decline"]
    let defaultValue: String                    // "Flat"
}
```

**loadKind semantics:**
- `"external"`: weight field = total bar weight. Bench at 80 kg = bar loaded to 80 kg.
- `"externalAdded"`: weight field = added load only. Dip at 25 lbs = 25 lbs on belt.

### 4.2 The 6 exercise definitions

```
Bench Press:
  id: "bench_press", category: "upper_push", loadKind: "external"
  attributes:
    angle: Flat (default), Incline, Decline
    equipment: Barbell (default), Dumbbell
  defaultIncrement: 2.5 (barbell selected) or 1.0 (dumbbell selected)
  sortOrder: 1

Squat:
  id: "squat", category: "lower", loadKind: "external"
  attributes:
    variation: Back squat (default) — single option, hide segmented control
    equipment: Barbell (default) — single option, hide segmented control
  defaultIncrement: 2.5
  sortOrder: 2

Deadlift:
  id: "deadlift", category: "lower", loadKind: "external"
  attributes:
    variation: Conventional (default) — single option
    equipment: Barbell (default) — single option
  defaultIncrement: 2.5
  sortOrder: 3

Overhead Press:
  id: "overhead_press", category: "upper_push", loadKind: "external"
  attributes:
    position: Standing (default) — single option
    equipment: Barbell (default) — single option
  defaultIncrement: 2.5
  sortOrder: 4

Pull-up:
  id: "pull_up", category: "upper_pull", loadKind: "externalAdded"
  attributes:
    grip: Neutral (default) — single option
  defaultIncrement: 2.5
  sortOrder: 5

Dip:
  id: "dip", category: "upper_push", loadKind: "externalAdded"
  attributes:
    variation: Parallel bar (default) — single option
  defaultIncrement: 2.5
  sortOrder: 6
```

### 4.3 WorkoutSession (SwiftData @Model)

One record per gym visit. At most one active session at any time (app-layer enforcement).

```swift
@Model
final class WorkoutSession {
    var id: UUID = UUID()
    var startedAt: Date
    var finishedAt: Date?
    var dayKey: String                  // local "yyyy-MM-dd" for day-bucketed queries
    var status: String                  // "active", "finished", "discarded"
    var lastInteractionAt: Date         // updated on each logged set
    var note: String?
    var bodyweightKg: Double?           // optional, from Settings
}
```

Notes:
- `dayKey` avoids timezone math at query time. Generated from local calendar on session start.
- `status` enum values: `active` (in progress), `finished` (saved normally), `discarded` (user chose discard — data preserved but excluded from queries).
- `lastInteractionAt` drives stale-session detection (v1.1) without scanning all sets.
- `bodyweightKg` auto-populates from Settings if user has set a default. Optional in v1.
- Multiple finished sessions on the same dayKey are allowed.

### 4.4 WorkoutSet (SwiftData @Model)

One record per logged set. This is where all training data lives.

```swift
@Model
final class WorkoutSet {
    var id: UUID = UUID()
    var sessionID: UUID                 // foreign key to WorkoutSession
    var exerciseID: String              // key into ExerciseCatalog
    var variationKey: String            // canonical: "bench_press|angle=flat|equipment=barbell"
    var angle: String?                  // "Flat", "Incline", "Decline" (bench only)
    var equipment: String?              // "Barbell", "Dumbbell"
    var variation: String?              // "Back squat", "Conventional", "Parallel bar"
    var grip: String?                   // "Neutral" (pull-up only)
    var position: String?               // "Standing" (OHP only)
    var externalLoadKg: Double?         // always kg. nil if repsOnly (future).
    var reps: Int
    var orderIndex: Int                 // ordinal within session (1, 2, 3...)
    var setKind: String                 // "warmup" or "working"
    var loggedAt: Date
}
```

Notes:
- Flat attribute fields (angle, equipment, variation, grip, position) for SwiftData query convenience. Adding a new attribute type requires a model migration — acceptable for v1 with 6 fixed exercises.
- `variationKey` is the canonical matching key. All queries use this field.
- `externalLoadKg` is always in kg internally. View layer converts to lbs for display.
- `setKind`: warmup sets are excluded from smart defaults and progress charts.
- `orderIndex`: sequential within the session, across all exercises. Set 1, 2, 3... regardless of exercise switches.

### 4.5 Canonical variation key

The variationKey is generated at log time by combining exerciseID with ALL resolved attributes (including fixed single-option attributes), sorted alphabetically, lowercased:

```
bench_press|angle=flat|equipment=barbell
bench_press|angle=incline|equipment=barbell
bench_press|angle=incline|equipment=dumbbell
squat|equipment=barbell|variation=back_squat
deadlift|equipment=barbell|variation=conventional
overhead_press|equipment=barbell|position=standing
pull_up|grip=neutral
dip|variation=parallel_bar
```

Rules:
1. All attributes expanded — even single-option ones.
2. Sorted alphabetically by attribute key.
3. All values lowercased.
4. Pipe separates exerciseID from attributes, and attributes from each other.
5. No spaces.

Implementation: `VariationKeyGenerator.swift` — a pure function that takes exerciseID + attribute dictionary and returns the canonical key.

### 4.6 Realistic data example

Push day: flat bench (3 sets pyramiding), incline bench (3 sets), weighted dips (3 sets).

**Session record:**
```
id: session_20260330_1
startedAt: 2026-03-30 10:05 AM
finishedAt: 2026-03-30 11:12 AM
dayKey: "2026-03-30"
status: "finished"
lastInteractionAt: 2026-03-30 11:05 AM
note: "Felt strong, bumped flat bench by 5 lbs"
```

**Sets (all working, weights in kg internally, displayed as lbs):**

| # | exerciseID | variationKey | Load (kg) | Display (lbs) | Reps | Kind |
|---|-----------|-------------|-----------|---------------|------|------|
| 1 | bench_press | bench_press\|angle=flat\|equipment=barbell | 31.75 | 70 | 7 | working |
| 2 | bench_press | bench_press\|angle=flat\|equipment=barbell | 36.29 | 80 | 6 | working |
| 3 | bench_press | bench_press\|angle=flat\|equipment=barbell | 40.82 | 90 | 5 | working |
| 4 | bench_press | bench_press\|angle=incline\|equipment=barbell | 27.22 | 60 | 8 | working |
| 5 | bench_press | bench_press\|angle=incline\|equipment=barbell | 29.48 | 65 | 7 | working |
| 6 | bench_press | bench_press\|angle=incline\|equipment=barbell | 31.75 | 70 | 6 | working |
| 7 | dip | dip\|variation=parallel_bar | 11.34 | 25 | 10 | working |
| 8 | dip | dip\|variation=parallel_bar | 15.88 | 35 | 8 | working |
| 9 | dip | dip\|variation=parallel_bar | 20.41 | 45 | 6 | working |

### 4.7 Core queries (WorkoutRepository)

These 4 queries define the behavioral contract. They should be unit tests BEFORE building UI.

**Query 1: Previous workout context card**
- Input: variationKey, current session date
- Logic: Find the most recent finished session (before today's dayKey) with working sets matching the variationKey. Return those sets ordered by orderIndex.
- Output: Compact inline notation: `70x7, 80x6, 90x5`
- Edge case: No previous data → "First time — no previous data"

**Query 2: Smart default (auto-fill weight and reps)**
- Input: variationKey, current sessionID
- Logic: Find the last working set matching variationKey. Within current session: most recent match. If no match in current session: last set from the most recent finished session.
- Rule: **Last performed set wins.** If previous session had sets at 60, 65, 70 — default is 70 (last performed), not 60 (first set).
- Output: (weight: Double, reps: Int)
- Edge case: No history → nil (show empty fields)

**Query 3: Filtered logged sets (active workout screen)**
- Input: exerciseID, current sessionID
- Logic: All sets in current session where exerciseID matches. Includes ALL variations (Flat + Incline + Decline for bench press).
- Output: Array of WorkoutSet, ordered by orderIndex
- Display: Each card shows variation shorthand (Flat/BB, Inc/DB, etc.)

**Query 4: Progress chart**
- Input: variationKey, date range (optional)
- Logic: All working sets matching variationKey across all finished sessions. Grouped by dayKey. Warmup sets excluded. Discarded sessions excluded.
- Output: Array of (dayKey, [WorkoutSet]) for charting

### 4.8 UserDefaults (preferences only)

No cached workout data. History is the source of truth.

- `displayUnit`: "lbs" or "kg" (display only, not storage)
- `lastSelectedExerciseID`: for session continuity
- `defaultBodyweightKg`: optional, auto-populates into new sessions
- `backupEnabled`, `backupFrequency`, `lastBackupDate` (v1.1)
- `faceIDEnabled` (v1.1)

---

## 5. UI/UX Design

3-tab navigation (Today, History, Progress) + gear icon for Settings. Open workout only in v1.

### 5.1 Navigation

- **Today tab:** Home screen with stats, recent sessions, Start/Resume button.
- **History tab:** Past sessions by date. Tap to expand, swipe to delete.
- **Progress tab:** Per-variation charts (filtered by variationKey).
- **Settings (gear icon):** Unit preference, local export/import. Backup + Face ID in v1.1.

### 5.2 Home screen — idle state

No active workout: "Start workout" button, three metric cards (Streak, Working sets, Last workout), recent sessions list.

Metric cards:
- **Streak:** Consecutive days with at least one finished workout.
- **Working sets:** Total working sets logged this week (Mon-Sun).
- **Last workout:** Relative date ("Yesterday", "2 days ago", "None yet").

### 5.3 Home screen — active session state

Active workout: blue session banner with elapsed time, sets logged, exercises performed, "Resume workout" button. Recent sessions list hidden or collapsed.

Stale session reminder (v1.1): amber warning after 2+ hours since lastInteractionAt. Options: "Finish now" or "Discard". Local notification also fires.

### 5.4 Active workout screen

**Exercise selector:** Inline picker row (tappable, opens iOS action sheet). Exercises listed by sortOrder. Segmented controls for attributes render below the picker. For single-option attributes, the segment is hidden entirely.

**Previous workout context card:** Shows two data points side by side:
- Left: "Last set (this session)" — most recent set with matching exerciseID in current session.
- Right: "Previous workout (N sets)" — compact inline notation from Query 1. Example: `70x7, 80x6, 90x5`. When all sets used the same weight: `80 x 8, 7, 6`.

**Weight and reps input:** Hybrid +/- steppers plus tappable number fields (open numeric keyboard). Increment from ExerciseDefinition.defaultIncrement. Smart defaults from Query 2 auto-fill on exercise/variation selection.

**Logged sets:** Card-style list filtered by exerciseID (Query 3). Each card: orderIndex number, weight × reps, variation shorthand, timestamp. Swipe left to delete (with confirmation). Tap to edit (pre-fills input fields). "View all N sets" link expands full session log across all exercises.

### 5.5 Finish workout flow

Neutral "Finish" button (not red). Opens summary bottom sheet:
- Duration (startedAt to now)
- Total sets (working + warmup counts shown separately)
- Exercises performed with set counts as chips
- Optional PR badge (if any personal records detected)
- Notes text field (optional)
- "Save workout" — primary action. Sets status to "finished".
- "Discard workout" — destructive (red text). Sets status to "discarded". Data preserved but excluded from history/progress queries.

### 5.6 Empty and error states

- **First launch / no history:** Home shows "Start your first workout" prompt. Streak = 0, Working sets = 0, Last workout = "None yet."
- **No progress data for variation:** Chart shows "Log some sets to see progress here."
- **Delete set:** Swipe-to-delete shows red "Delete" button. Confirmation required.
- **Discard session:** Destructive action sheet: "Your sets won't appear in history or progress."
- **Google Drive sign-in failure (v1.1):** Alert with retry. Settings shows "Not connected."
- **Backup failure (v1.1):** Toast: "Backup failed. Will retry next workout."
- **Restore flow (v1.1):** Pre-restore safety snapshot auto-exported first. Success/failure messages.

---

## 6. Backup (v1.1)

Deferred to v1.1. Local JSON export/import ships in v1 core.

### 6.1 Production backup schema

Clean data envelope. No documentation or comment fields.

```json
{
  "schemaVersion": "2.0",
  "catalogVersion": "1.0",
  "exportedAt": "2026-03-31T10:00:00Z",
  "sessions": [ ... ],
  "preferences": {
    "displayUnit": "lbs",
    "defaultBodyweightKg": 82.0
  }
}
```

Sessions contain nested sets with all WorkoutSet fields. Exercise definitions are NOT included (bundled with app).

### 6.2 Pre-restore safety snapshot

Before any restore, auto-export current local data to a timestamped backup. If restore fails or user made a mistake, they can recover.

### 6.3 Google Drive (v1.1)

- appDataFolder scope (hidden, app-only)
- Triggers: manual, post-workout (auto), daily (BGTaskScheduler)
- Last 10 backups retained
- Token in iOS Keychain
- Google Sign-In SDK for OAuth 2.0

---

## 7. Project structure

```
FitLog/
├── FitLogApp.swift                    # Entry point, ModelContainer, tab navigation
├── Models/
│   ├── WorkoutSession.swift           # SwiftData @Model
│   └── WorkoutSet.swift               # SwiftData @Model
├── Data/
│   ├── ExerciseDefinition.swift       # Codable struct + AttributeDefinition
│   └── ExerciseCatalog.swift          # Static array of 6 ExerciseDefinitions
├── Repository/
│   ├── WorkoutRepository.swift        # 4 core queries
│   ├── VariationKeyGenerator.swift    # Pure function: exerciseID + attrs → key
│   └── BackupService.swift            # JSON export/import
├── Views/
│   ├── TodayView.swift                # Home (idle + active states)
│   ├── ActiveWorkoutView.swift        # Core logging screen
│   ├── FinishWorkoutSheet.swift       # Summary bottom sheet
│   ├── HistoryView.swift              # Past sessions list + detail
│   ├── ProgressView.swift             # Per-variation charts
│   └── SettingsView.swift             # Preferences, export/import
├── Utilities/
│   └── UnitConversion.swift           # kg ↔ lbs display conversion
└── Tests/
    └── WorkoutRepositoryTests.swift   # Unit tests for 4 core queries
```

---

## 8. Implementation order

Build data layer first (validated by tests) before UI.

### Phase 1: Data layer
1. `ExerciseDefinition` struct + `ExerciseCatalog` with all 6 exercises
2. `WorkoutSession` and `WorkoutSet` SwiftData models
3. `VariationKeyGenerator` utility
4. `WorkoutRepository` with 4 core queries
5. Unit tests for all 4 queries using realistic test data (the push day example)

### Phase 2: Core UI
1. `TodayView` (idle + active states)
2. `ActiveWorkoutView` (inline picker, segmented controls, context card, input, logged sets)
3. `FinishWorkoutSheet` (save/discard)
4. `HistoryView` (session list + detail)
5. `ProgressView` (per-variation charts)
6. `SettingsView` (unit preference, local export/import)
7. Empty and error states for all screens

### Phase 3: Polish + v1.1
1. Google Drive backup/restore with pre-restore snapshot
2. Face ID / Touch ID
3. Stale session local notifications (2h idle)
4. Background backup (BGTaskScheduler)
