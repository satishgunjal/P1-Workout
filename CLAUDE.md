# FitLog — iOS Workout Tracker

## Project overview

FitLog is a native iOS app that tracks 6 weighted gym exercises. Offline-first, no backend server. SwiftUI + SwiftData. Single user, single device.

The 6 exercises: Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip.
Push-ups are excluded (warmup only).

## Architecture decisions (frozen — do not deviate)

1. **Bundled catalog, not SwiftData.** `ExerciseDefinition` is a `Codable` struct. It lives in `Data/ExerciseCatalog.swift` as static data. It is NOT a SwiftData `@Model`. It does not participate in backup, restore, or migration.

2. **exerciseID string, not relationship.** `WorkoutSet.exerciseID` is a `String` that keys into the bundled catalog. No SwiftData relationship to an Exercise entity.

3. **Canonical variation key.** Every `WorkoutSet` stores a `variationKey` string computed at log time: `bench_press|angle=flat|equipment=barbell` (sorted, lowercased, pipe-separated). All queries match on this key.

4. **Internal unit is kg.** `externalLoadKg: Double?` stores weight in kilograms always. Display conversion to lbs happens at the view layer only. Never store lbs in the database.

5. **Smart defaults from history.** No cached weights or attribute combos in UserDefaults. Query the last working set matching the variationKey. Last performed set wins.

6. **v1 = open workout only.** No routines, no templates, no workout planner. User taps Start, picks exercises freely, logs sets, finishes.

7. **One active session max.** Enforced at the app layer (UI prevents starting a new session if one exists with status == "active"). Not a DB constraint. Multiple finished sessions on the same day are allowed.

## Tech stack

- Swift 5.9+, SwiftUI, SwiftData, Swift Charts
- iOS 18+ target
- No third-party dependencies in v1
- Xcode 16+

## SwiftData models (2 entities only)

### WorkoutSession
```
id: UUID
startedAt: Date
finishedAt: Date?
dayKey: String              // "2026-03-31" local date
status: String              // "active", "finished", "discarded"
lastInteractionAt: Date     // updated on each logged set
note: String?
bodyweightKg: Double?       // optional, from Settings
```

### WorkoutSet
```
id: UUID
sessionID: UUID
exerciseID: String          // key into ExerciseCatalog
variationKey: String        // canonical: bench_press|angle=flat|equipment=barbell
angle: String?              // bench press only
equipment: String?          // bench/squat/deadlift/OHP
variation: String?          // squat/deadlift/dip
grip: String?               // pull-up only
position: String?           // OHP only
externalLoadKg: Double?     // always kg internally
reps: Int
orderIndex: Int             // ordinal within session (1, 2, 3...)
setKind: String             // "warmup" or "working"
loggedAt: Date
```

## Bundled catalog struct

### ExerciseDefinition
```
id: String
name: String
category: String            // upper_push, upper_pull, lower
attributes: [String: AttributeDefinition]
inputMode: String           // "loadAndReps" (all 6 in v1)
loadKind: String            // "external" (bar weight) or "externalAdded" (belt weight)
defaultIncrement: Double    // 2.5 for barbell, 1.0 for dumbbell
sortOrder: Int              // display order 1-6
```

## 4 core queries (WorkoutRepository)

These define the behavioral contract. They must have unit tests.

1. **Previous workout context card:** Most recent finished session with working sets matching variationKey. Return sets ordered by orderIndex. Display: `70x7, 80x6, 90x5`.

2. **Smart default (auto-fill):** Last working set matching variationKey. Within current session: most recent match. Across sessions: last set from most recent session. Last performed set wins (not first set).

3. **Filtered logged sets:** All sets in current session where exerciseID matches. Includes all variations. Each card shows variation shorthand.

4. **Progress chart:** All working sets matching a specific variationKey across finished sessions. Grouped by dayKey. Warmup sets excluded.

## UserDefaults (preferences only)

- `displayUnit`: "lbs" or "kg"
- `lastSelectedExerciseID`: for session continuity
- `defaultBodyweightKg`: optional, auto-populates into new sessions
- `backupEnabled`, `backupFrequency`, `lastBackupDate` (v1.1)
- `faceIDEnabled` (v1.1)

NO cached weights, NO cached attribute combos. History is the source of truth.

## Project structure

```
FitLog/
├── FitLogApp.swift
├── Models/
│   ├── WorkoutSession.swift       # SwiftData @Model
│   └── WorkoutSet.swift           # SwiftData @Model
├── Data/
│   ├── ExerciseDefinition.swift   # Codable struct
│   └── ExerciseCatalog.swift      # Static catalog (6 exercises)
├── Repository/
│   ├── WorkoutRepository.swift    # 4 core queries
│   ├── VariationKeyGenerator.swift
│   └── BackupService.swift        # JSON export/import
├── Views/
│   ├── TodayView.swift            # Home (idle + active states)
│   ├── ActiveWorkoutView.swift    # Core logging screen
│   ├── FinishWorkoutSheet.swift   # Summary bottom sheet
│   ├── HistoryView.swift          # Past sessions
│   ├── ProgressView.swift         # Per-variation charts
│   └── SettingsView.swift         # Preferences, export/import
├── Tests/
│   └── WorkoutRepositoryTests.swift
└── docs/
    └── SYSTEM_DESIGN.md           # Full system design reference
```

## Implementation phases

### Phase 1: Data layer (current)
- ExerciseDefinition + ExerciseCatalog
- WorkoutSession and WorkoutSet SwiftData models
- VariationKeyGenerator utility
- WorkoutRepository with 4 core queries
- Unit tests for all 4 queries

### Phase 2: Core UI
- TodayView (idle + active states)
- ActiveWorkoutView (inline picker, segmented controls, context card, input, logged sets)
- FinishWorkoutSheet (save/discard)
- HistoryView + ProgressView + SettingsView
- Empty states for all screens

### Phase 3: Polish + v1.1
- Google Drive backup/restore (appDataFolder scope)
- Face ID / Touch ID
- Stale session local notifications (2h idle)
- Background backup (BGTaskScheduler)

## Code style

- Swift naming conventions: camelCase properties, PascalCase types
- One model or view per file
- Use @Query for data-bound views, @State for local view state
- Prefer computed properties over stored duplicates
- Keep functions short and testable
- No force unwraps in production code
