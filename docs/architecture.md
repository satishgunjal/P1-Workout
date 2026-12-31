# Architecture

This page explains how Priority One Workout is built. It is for developers. The [README](../README.md) has the short version.

The first name of the app was FitLog, so the code still says FitLog. Paths on this page start at `FitLog/FitLog/`, unless they start with `docs/`.

- [The picture](#the-picture)
- [The layers and their files](#the-layers-and-their-files)
- [A tap, step by step](#a-tap-step-by-step)
- [A Coach question, step by step](#a-coach-question-step-by-step)
- [The data model](#the-data-model)
- [Where the rules have holes](#where-the-rules-have-holes)
- [What leaves the phone](#what-leaves-the-phone)
- [Decisions](#decisions)
- [What could come next](#what-could-come-next)

## The picture

<p>
  <img src="images/architecture.svg" width="720" alt="Diagram. You tap the screens or ask Coach. Both use one shared core with a command layer, a metrics layer, a domain catalog and readiness. The core works on the data on the phone and reads Apple Health. The data can be backed up to a file or to iCloud Drive.">
</p>

Everything in the picture runs in one app on one phone. Only the AI company and iCloud are outside. There is no server and no second copy of your workouts to keep in sync.

## The layers and their files

### Screens

`ContentView.swift` holds the tabs: Today, History, Progress and Stats. Coach is the fifth tab and opens over the full screen. The screens are SwiftUI and live in `Views`.

There is no view model for every screen. A screen reads lists with SwiftData's `@Query`, so it updates by itself when the data changes. It asks the metrics layer for figures, and it saves through the command layer.

### Coach

| File | Job |
| --- | --- |
| `Agent/CoachModel.swift` | Holds the chat, the cards and what happens on Confirm |
| `Agent/AgentLoop.swift` | Runs one question: checks your consent and the monthly limit, talks to the AI, runs the tools. It makes 10 rounds at most |
| `Agent/LLMProvider.swift` | The small interface to an AI company |
| `Agent/ClaudeMessagesProvider.swift`, `Agent/OpenAIResponsesProvider.swift` | The two companies behind it |
| `Agent/AgentToolRegistry.swift` | 14 tools that read |
| `Agent/WriteToolExecutor.swift` | 30 tools that suggest a change. None of them saves |
| `Agent/AgentHealthToolExecutor.swift` | 3 tools for Health data, behind their own consent |
| `Agent/AgentThings.swift` | Tells the AI what the things in the app are, such as a workout, a set or a record |
| `Agent/CoachLimits.swift` | What Coach can't do, in one list |

### Command layer

`Agent/WriteCommand.swift` lists every change by name: 41 commands. Coach can suggest 36 of them, though not all have a Coach tool yet. The other 5 are blocked for Coach: turn off the app lock, restore a backup over your data, undo that restore, erase Coach's data, and raise its own spending limit.

`Agent/WriteCommandExecutor.swift` carries out the other 36, for the screens and for Coach. Each call has to say who asks: the user, Coach or the system. A call from Coach also needs a `ConfirmedAgentWrite`. Only the code behind the Confirm button can make one. So a Coach change without a Confirm does not save. It throws an error.

### Metrics layer

`Repository/WorkoutRepository*.swift` works out volume, records, estimated one-rep max, trends and durations. The rules are in [`metrics.md`](metrics.md). Some of them are easy to get wrong. For example, dumbbell volume counts both dumbbells, and a one-rep max is never compared between two variations. Today, History, Progress, Stats and Coach all use this code.

Records are not stored. They are worked out when they are read, so an edit to an old set can't leave a wrong record behind.

### Domain catalog

This is what the app knows about training. Four things hold it together:

- **The exercises:** `Resources/exercise-catalog.json` has the six built-in exercises, their variations and their other names. `Data/ExerciseCatalog.swift` adds your own exercises to them.
- **The variation key:** `Repository/VariationKeyGenerator.swift` makes one exact text key for each variation, such as `bench_press|angle=flat|equipment=barbell`. `Agent/VariationKeyValidator.swift` checks each key that Coach sends.
- **What a weight means:** `Utilities/LoadMode.swift` knows six kinds: a normal weight, body weight, added weight, assisted, a machine stack and a band.
- **The names people use:** `Agent/ExerciseMatcher.swift` finds the exercise from what you wrote. It also handles short names, spelling mistakes and words that sound the same.

### A note on two words

You may know the words ontology and semantic layer. The code does not use them, but parts of it do that work.

- The **metrics layer** does the job of a semantic layer: one place says what each figure means, and everything uses it.
- The **domain catalog** does part of the job of an ontology: it says which things exist and how they can vary. A full ontology, with all the relations between things, was an idea on 2026-08-30. It is in the [decision log](decisions.md) as a candidate. It is not built.

### Readiness

`Utilities/HealthKitManager.swift` reads sleep, heart, breathing, temperature, oxygen and activity data from Apple Health. The `Readiness*.swift` files next to it compare last night with your own usual. The screens and Coach use the same result. The app asks Apple Health for read access only.

### Data and backup

`FitLogApp.swift` opens one SwiftData database. The models are in `Models`, and `Data/FitLogSchema.swift` lists them. `Repository/BackupService.swift` writes a backup into one file. `Repository/ICloudBackup.swift` copies that file to your own iCloud Drive.

## A tap, step by step

<p>
  <img src="images/one-change.svg" width="720" alt="Diagram. On one side you tap Log Set. On the other side you tell Coach, the AI picks a tool, the app checks it, a card shows the change and you tap Confirm. Both ways end in the same command layer, which saves to one database.">
</p>

1. You tap Log Set in `Views/ActiveWorkoutView.swift`. The screen builds the set, with the weight in kilograms.
2. `WriteCommandExecutor` puts it in the database and saves. If the save fails, it takes the set out again and you see an error.
3. Coach can see the set right away, because the workout in progress goes with every question.
4. You finish the workout. Now it counts for History, Progress, Stats and your records.
5. The next backup includes it. The set never goes to Apple Health.

## A Coach question, step by step

You are in a workout. You ask: "Log 3 sets of 8 at 60 kg on bench."

```mermaid
sequenceDiagram
    actor You
    participant App as Coach in the app
    participant AI as AI company
    participant Core as Shared core
    You->>App: Your question
    Note over App: Consent given?<br/>Under the monthly limit?
    App->>AI: Question and tool list
    AI->>App: Find "bench"
    App->>Core: Match the name
    Core-->>App: Bench Press and its variations
    App->>AI: The match
    AI->>App: Suggest 3 sets
    Note over App: Checks the variation,<br/>the weight and the reps
    App->>You: Card. Nothing is saved
    You->>App: Confirm
    App->>Core: Check again and save
    App->>You: Saved
```

If you did not say which bench press you mean, Coach asks you. It should not guess.

After you tap Confirm, the save does not need the AI any more.

## The data model

```mermaid
erDiagram
    WorkoutSession ||--o{ WorkoutSet : has
    WorkoutSession ||--o{ ExerciseNote : has
    Routine ||--o{ RoutineExercise : has
    WorkoutSession {
        string status
        date startedAt
        double bodyweightKg
    }
    WorkoutSet {
        string exerciseID
        string variationKey
        string loadMode
        double externalLoadKg
        int reps
        int rir
    }
    ExerciseNote {
        string text
        string audioPath
    }
    Routine {
        string name
        int weekdayMask
    }
    RoutineExercise {
        string exerciseID
        string variationKey
    }
```

Five more models stand on their own: `BodyweightEntry`, `CustomExercise`, `ReadinessDay`, `AgentTurn` and `AgentMemory`. That makes ten.

- Models point to each other by ID. They do not use SwiftData relationships.
- A set keeps its exercise and its variation key. That key is how the app finds "the same lift" in the past.
- A routine is only a plan. A workout does not remember which routine it came from.

Every field is in [`data-model.md`](data-model.md).

## Where the rules have holes

The rule is one door for changes and one place for figures. These are the places where the code does not follow it.

**Changes that do not use the command layer**

- Voice notes and the end time of the rest timer. Both save in `Views/ActiveWorkoutView.swift`.
- Import and restore of a backup.
- The daily readiness record.
- Coach's own chat log.
- Two small one-time fixes to old data when the app starts.

App settings are not in the database at all. They are in `UserDefaults`, and API keys are in the Keychain.

**Reads that do not use the metrics layer**

- Screens read plain lists straight from the database. Some Coach tools do the same.
- A few small figures exist only in Coach, such as the change between two weigh-ins.

## What leaves the phone

| What | When | Where it goes |
| --- | --- | --- |
| A backup or export file | You make one | Where you save it |
| The same backup file | You use iCloud backup | Your own iCloud Drive |
| Your question, the recent chat, the workout in progress, what Coach remembers and the training data it looks up | You use Coach and allowed it | The AI company |
| Readiness figures | You use Coach and also allowed Health data | The AI company |

Raw Health samples never leave the phone. Voice recordings leave it only if you put them in a backup.

The iPhone's own backup can also include the app's data. [`security.md`](security.md) has the details and the open points. The known problems are in the [roadmap](roadmap.md).

## Decisions

The README has the nine that matter most. These also shape the code. The full log, with dates and the ideas I turned down, is [`decisions.md`](decisions.md). It is a very long file.

| Decision | Why | Cost |
| --- | --- | --- |
| Everything except Coach works offline | You should never lose a set because of a bad signal | Coach can't be the only way to do something |
| A cloud AI, not the model on the iPhone | In tests the model on the iPhone got simple comparisons of numbers wrong | Coach needs a connection and a key, and each question costs money |
| Workout data and Health data have separate consents, kept for each AI company | You can use Coach without sharing Health data | One more question to answer |
| An iCloud Drive file, not CloudKit | With CloudKit on, the database did not load as it is built | No sync between devices |
| No readiness score | One number hides why it is low | You get a short verdict and the signals, so there is more to read |
| Coach sends the last 10 exchanges, and looks facts up again | Old answers can be out of date | Coach forgets the start of a long chat |
| A person checks Coach's answers against 18 sample questions | A second AI as a judge was turned down | It takes time to read them |

## What could come next

Nothing in this part is built.

Each new feature should also get a way in through Coach. The command layer makes this easier: a new command already has its checks and its rule for Confirm, and a Coach tool only has to suggest it.

The same idea could work for an assistant outside the app, such as Claude or ChatGPT. It could suggest the same commands, and the same rules would decide. This needs new parts: a safe way in from outside, a sign-in, and a way to confirm without the app's own card.

One earlier decision fits here. On 2026-08-10 the log says no to MCP, a common way to connect tools to an AI. The reason was that Coach's tools and the app are one program, so nothing had to cross a border. An assistant outside the app would change that.
