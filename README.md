<p>
  <img src="FitLog/FitLog/Assets.xcassets/AppIcon.appiconset/AppIcon-dark-1024.png" width="96" alt="The app icon: a barbell">
</p>

# Priority One Workout

A workout tracker for iPhone, with a coach inside. Log a set in a few taps, or just tell Coach what you did.

It works offline and keeps your workouts on your phone. No ads, no account, no subscription.

[Why I built it](#why-i-built-it) · [What it does](#what-it-does) · [Coach](#coach) · [How it is built](#how-it-is-built) · [How I built it](#how-i-built-it) · [Run it](#build-and-run-it) · [Ask for a feature](https://github.com/satishgunjal/P1-Workout/issues/new?template=02-feature-request.yml)

<p>
  <img src="screenshots/home/home-06-readiness-connected-dark.png" width="170" alt="Today screen with the week, the readiness card and the last workout">
  <img src="screenshots/logger/logger-12-last-time-after-one-log-dark.png" width="170" alt="Logging a bench press set, with last time's sets on top">
  <img src="screenshots/readiness/readiness-15-detail-history-strip-dark.png" width="170" alt="Readiness screen with sleep, heart and activity data from Apple Health">
  <img src="screenshots/coach/coach-24-copy-card-dark.png" width="170" alt="Coach shows a card with a change and waits for Confirm">
</p>

The screenshots use test data.

**Where it stands today:** the app works, and I am still building it. It is not on the App Store yet, so you build it yourself in Xcode.

## Why I built it

When you train, logging a set should be easy. That is the most important thing.

Your data should also be safe. I want a backup on the phone and in the cloud, so my workouts are always there.

I looked for an app that does this. Many of them are full of ads, hard to use or not well designed. The paid ones keep features behind a subscription.

So I built Priority One Workout. It has no ads and no subscription.

## Who it is for

- **Anyone who lifts weights.** You want a good tool to log your workouts and see your progress.
- **Anyone who has questions about their training.** Coach answers them from your own workouts.
- **Developers.** You want to see how a full iPhone app with an AI agent is built. Start at [How it is built](#how-it-is-built). You can also read [how I built it](#how-i-built-it) with AI agents.

## What it does

- **Fast logging.** The app fills in the weight and reps from last time. Change what is different and tap Log Set. The data is on the phone, so you never wait for a server.
- **Coach.** Ask about your training, or tell Coach to log and change things. [See below](#coach).
- **Apple Health.** With your permission, the app reads your sleep, heart, recovery and activity data. The readiness card compares last night with what is usual for you.
- **Six exercises built in:** Bench Press, Squat, Deadlift, Overhead Press, Pull-up and Dip, with their variations. You can add your own.
- **Routines.** Save a list of exercises and start a workout from it.
- **Rest timer,** with an alert when the rest is over.
- **Notes and voice notes.** Your phone turns speech into text.
- **History and progress.** See a calendar, charts, records, volume and an estimated one-rep max.
- **Pounds or kilograms.**
- **Backup.** Export a file, or back up to your own iCloud. For now, iCloud backup works in debug builds only.
- **Secure.** Your data stays on your phone, and you can lock the app with Face ID. [See your data](#your-data).

## Coach

Coach is not an add-on. It is a main part of the app. It uses the same data and the same rules as the screens, so both show the same numbers.

You write the way you talk. "ohp" finds Overhead Press. "Last Friday" finds that day. The answer shows up as it is written.

<p>
  <img src="screenshots/coach/coach-09-thread-dark.png" width="170" alt="Coach answers a question about training">
  <img src="screenshots/coach/coach-28-sets-card-dark.png" width="170" alt="Coach shows a card with several sets before it saves them">
  <img src="screenshots/coach/coach-18-health-card-dark.png" width="170" alt="Coach asks for permission before it uses Health data">
</p>

**What Coach can do today**

- Answer questions about your workouts: "Is my bench press going up?", "What did I do last Friday?"
- Look up your records, your trends, your notes and your body weight.
- Talk about how ready you are today, if you allow it to use your Health data.
- Start and finish a workout.
- Log one set or many. Fix or delete a set.
- Copy a past workout, or delete one.
- Add a note to an exercise.
- Make and change routines and your own exercises.
- Log your body weight.

Coach never changes anything by itself. It first shows a card with the change. Nothing is saved until you tap Confirm.

**What Coach can't do yet**

- Turn the app lock on or off.
- Back up, export or restore your data.
- Change settings, such as units, the look of the app or its own spending limit.
- Connect Apple Health.
- Record a voice note.
- Set the days of a routine.
- Log a weigh-in for a past day, or edit an old one.
- Move a set to another exercise or variation. Delete the set and log it again.
- Change or delete what it remembers about you, or clear the chat.

For each of these, Coach tells you where to do it in the app. Some of them stay with you on purpose. For example, Coach can never turn off your app lock.

### Set up Coach

For now, Coach needs a debug build and your own API key. When you press Run in Xcode, you get a debug build.

1. Get an API key from [Anthropic](https://platform.claude.com/). Claude is the default. In a debug build you can choose OpenAI instead.
2. In the app, open Settings → Developer Tools.
3. Add the key under API Key.

The AI company charges you for use. The app has a monthly limit for this. It starts at $10, and you can change it in Settings → Coach. Coach stops when the app's own estimate reaches the limit. The bill from the AI company can be different.

The key stays in the Keychain on your phone. Never put a key in the code or in a commit.

Everything else in the app works without a key.

### Where Coach is going

When I add something new to the app, I want Coach to learn it too.

My goal is that one day you don't need the screens at all. You tell Coach what you did, and it is done. Later you may not even need to open the app. You could tell Claude or ChatGPT, and it would log your set here, with the same rules.

This is my goal. It is not built yet. Today Coach works only inside the app.

## Your data

- Your workouts are stored on your phone. There is no account, and the app has no server.
- The app sends data off the phone in three cases only: you export a file, you use iCloud backup, or you use Coach. iCloud backup can run by itself, but only if you turn that on.
- iOS also makes its own backup of your iPhone if you use that. It can include this app's data.
- Coach sends your question and the training data it needs to the AI company. The app asks you first. Health data has its own, separate question.
- The app only reads from Apple Health. It never writes to it.
- You can lock the app with Face ID.
- Your phone turns voice notes into text itself. The recordings can't be opened while the phone is locked.

More detail, with what is still open: [docs/security.md](docs/security.md).

Coach is not a doctor, and neither is the readiness card. Please do not use this app for medical decisions.

## How it is built

This part is for developers.

The app is native, written in Swift. It uses SwiftUI, SwiftData, HealthKit and Swift Charts. It has no third-party code.

The main idea is simple. **You can use the app in two ways, but there is only one app behind them.** You can tap the screens, or you can talk to Coach. Both work on one shared core and one database. So both show the same numbers, and both save in the same way.

<p>
  <img src="docs/images/architecture.svg" width="720" alt="Diagram. You tap the screens or ask Coach. Both use one shared core with a command layer, a metrics layer, a domain catalog and readiness. The core works on the data on the phone and reads Apple Health. The data can be backed up to a file or to iCloud Drive.">
</p>

### The parts

| Part | What it does | Where |
| --- | --- | --- |
| Screens | What you see and tap | [`Views`](FitLog/FitLog/Views) |
| Coach | Sends your question to the AI, runs the tools it asks for, shows the answer or a card | [`AgentLoop`](FitLog/FitLog/Agent/AgentLoop.swift), [`CoachModel`](FitLog/FitLog/Agent/CoachModel.swift) |
| Command layer | The one door for changes to your training log. Each change is a named command, such as "log a set" | [`WriteCommand`](FitLog/FitLog/Agent/WriteCommand.swift), [`WriteCommandExecutor`](FitLog/FitLog/Agent/WriteCommandExecutor.swift) |
| Metrics layer | Works out volume, records, one-rep max and trends. Each rule is written once | [`WorkoutRepository`](FitLog/FitLog/Repository/WorkoutRepository.swift), [`docs/metrics.md`](docs/metrics.md) |
| Domain catalog | Says what an exercise is, how it can vary and what its weight means | [`ExerciseCatalog`](FitLog/FitLog/Data/ExerciseCatalog.swift), [`LoadMode`](FitLog/FitLog/Utilities/LoadMode.swift) |
| Readiness | Compares last night's Health data with your usual | [`HealthKitManager`](FitLog/FitLog/Utilities/HealthKitManager.swift) |
| Data | Ten SwiftData models in one database on the phone | [`Models`](FitLog/FitLog/Models), [`docs/data-model.md`](docs/data-model.md) |

If you know these terms: the metrics layer does the job of a semantic layer, and the domain catalog does part of the job of an ontology. The code does not use those two names.

### What happens when you log a set

<p>
  <img src="docs/images/one-change.svg" width="720" alt="Diagram. On one side you tap Log Set. On the other side you tell Coach, the AI picks a tool, the app checks it, a card shows the change and you tap Confirm. Both ways end in the same command layer, which saves to one database.">
</p>

The AI never touches the database. It can only ask for a command. The app checks the names and the numbers, shows you the card, and saves only after your tap. This is a rule in the code, not a line in a prompt.

### The data

| Data | What it holds |
| --- | --- |
| Workout | When it started and ended, your note, your body weight that day |
| Set | Exercise, variation, weight, reps and how hard it was |
| Exercise note | Text or voice, for one exercise in one workout |
| Weigh-in | Your body weight on a day |
| Routine and its exercises | Your saved plan |
| Your own exercises | The ones you add to the six |
| Coach turns and memories | The chat, and what you asked Coach to remember |
| Readiness day | One short record a day |

Two details matter:

- **Every variation has its own key,** for example `bench_press|angle=flat|equipment=barbell`. The app compares a flat barbell bench only with a flat barbell bench.
- **Records and totals are not stored.** The app works them out from your sets each time. So when you fix an old set, everything else is right again.

### The decisions that matter

Each one has a cost. I write that down too.

**1. One door for changes.** The screens and Coach save through the same code. If each had its own, they would slowly start to behave differently.<br>
*Cost:* every new kind of change needs its own command first. Voice notes and the rest timer still save on their own.<br>
*Code:* [`WriteCommandExecutor.swift`](FitLog/FitLog/Agent/WriteCommandExecutor.swift)

**2. Coach suggests, you confirm.** An AI can misunderstand you. So every change waits on a card. Without your tap, the code refuses to save it.<br>
*Cost:* one more tap for you, and Coach can't work while you are away.<br>
*Code:* [`ConfirmedAgentWrite.swift`](FitLog/FitLog/Agent/ConfirmedAgentWrite.swift)

**3. The app does the math, not the AI.** In a test, the model on the iPhone said a workout far below the average was "slightly above" it. So Swift code works out every record, volume and one-rep max, and the AI gets the finished numbers.<br>
*Cost:* a new kind of question often needs a new tool.<br>
*Rules:* [`agent-layer.md`](docs/features/agent-layer.md)

**4. The app finds the exercise, not the AI.** The AI passes on the words you said. Swift code finds the exercise, the routine or the day. The same words always give the same result, and I can test it.<br>
*Cost:* I have to write and keep the matching rules.<br>
*Code:* [`ExerciseMatcher.swift`](FitLog/FitLog/Agent/ExerciseMatcher.swift)

**5. Exercises are data, not code.** The built-in exercises and their variations are in one JSON file. A new variation does not change the database.<br>
*Cost:* a key is only text, so the app has to check each one with care.<br>
*Code:* [`exercise-catalog.json`](FitLog/FitLog/Resources/exercise-catalog.json)

**6. Kilograms inside, your unit outside.** Every weight is saved in kilograms. The app converts it only when you see it or type it. So changing the unit never changes your data.<br>
*Cost:* each screen and each Coach tool has to convert.<br>
*Code:* [`UnitConversion.swift`](FitLog/FitLog/Utilities/UnitConversion.swift)

**7. No server.** Your workouts are yours, and the gym often has a bad signal. The backup is a file in your own iCloud Drive.<br>
*Cost:* no sync between two devices, and for now you bring your own API key.<br>
*Code:* [`ICloudBackup.swift`](FitLog/FitLog/Repository/ICloudBackup.swift)

**8. The AI company can be changed.** Coach talks to the AI through one small interface. Claude is the default, and a debug build can use OpenAI.<br>
*Cost:* two connections to keep working, and each one behaves a little differently.<br>
*Code:* [`LLMProvider.swift`](FitLog/FitLog/Agent/LLMProvider.swift)

**9. Never delete a database that won't open.** The app sets the broken file aside, starts with an empty one and tells you.<br>
*Cost:* the app looks empty until you restore a backup.<br>
*Code:* [`FitLogApp.swift`](FitLog/FitLog/FitLogApp.swift)

### Tests

The repo has about 2,500 unit tests and 200 screen tests. They never call an AI company, unless you give them an API key yourself. To check Coach's answers, there is a fixed list of 18 questions with good answers. A person reads and compares them.

**Want to go deeper?** [docs/architecture.md](docs/architecture.md) has the full picture: every layer with its files, one Coach question step by step, the data model as a diagram, and the places where the code breaks its own rules.

## How I built it

I don't write the code of this app by hand. AI agents write it, and I built the workflow that they work in. I call it P1 Agent Factory. I decide what to build, how the app is put together and how the work gets checked.

It did not start like that. It took many tries, and every change came from a real failure.

<p>
  <img src="docs/images/how-i-built-it.svg" width="720" alt="Diagram with four stages: by hand from April, Runner 1 from 15 November, Runner 2 from 18 November and Runner 3 from 28 November. Each stage shows my part.">
</p>

### The journey

**1. By hand.** The first commit is from 12 April 2026. At first I wrote the prompts by myself. I looked at the result and wrote the next prompt. Later I explained the feature to one AI chat, and it wrote the prompt for me. I pasted that into Claude Code and pasted the result back. It worked, but I was the copy and paste machine.

The checks started here. In July I added a full test run that must pass before a commit. I also added an agent that compares the screens with the design rules.

**2. Runner 1.** On 15 November a script took over the copying. It went through the steps: decide, build, review and test. I approved the plan, answered when it stopped, and merged. To be safe, it was only allowed to add tests, not to change the app.

**3. Runner 2.** On 18 November it was allowed to change the app too. Its first job was small: a spinner on a Refresh button. It worked, but it broke too easily. It had too many fixed checks in the code, and I had to babysit it.

**4. Runner 3.** This is what I use today. One agent leads the whole feature. The hard checks are in scripts, so no agent can skip them. The old Runner was switched off on 28 November. Since the middle of December, small questions go to another agent, not to me. By the end of December, Runner 3 had built 12 app features, and 3 more builds that only improved the tests.

### Who does what

There are four AI sessions. Each one has one job.

| Session | Its job |
| --- | --- |
| Feature Design | Talks with me about the idea and writes the feature file |
| Feature Build | Builds the feature, one small slice at a time |
| Workshop | Looks after the workflow and checks each change to it |
| Builder | Builds those changes |

The first two work on the app. The other two work on the workflow.

### How a feature gets built

1. I talk about the idea with Feature Design. We agree on what to build.
2. It writes a feature file. I read it and say "approve". No code is written before that.
3. Feature Build splits the work into small slices. Each slice goes through the same steps:
   - One agent writes the code, and it must compile.
   - Another agent reviews it.
   - The app takes new screenshots, and an agent checks them.
   - All the tests run.
   - Agents put small bugs in the code on purpose. A test must catch each one.
4. I test the feature on my own iPhone.
5. I say "merge".

The planted bugs matter most to me. A test that never fails proves nothing. In one feature in December, the agents planted 132 bugs, and the tests caught all 132.

### My rules

- **Put the rule in code.** An agent can skip a rule in a prompt. It can't skip a script.
- **The report is not the proof.** An agent can say that it is done. The scripts and Git show if it is true.
- **Small slices.** They are easy to check and easy to fix.
- **Write down each decision.** A new session knows nothing. The [decision log](docs/decisions.md) tells it what we tried and why.

### What still needs me

The idea, the architecture, the tech stack and the workflow itself. And a real user with an opinion. For this app, that is me.

### See for yourself

The whole history of the main branch is here: the commits, the decisions, and the ideas that did not work. You can also read the [rules for the agents](CLAUDE.md), the [checks before a commit](.claude/commands/gate.md) and [how a bug is planted](.claude/commands/plant.md).

P1 Agent Factory has its own repo, and that one is still private. When it is fully tested, I want to make it open source too.

**About this public copy:** I changed some things before the repo became public. Private details were removed. The test databases, sample answers and a few screenshots now hold invented data. An older note or commit message may still call that data real. Commit IDs changed too, and the IDs in the docs were updated to match. A few IDs still point to test work that was never merged.

## Build and run it

You need:

- A Mac with Xcode 27.
- An iPhone simulator, or an iPhone with iOS 26.4 or later. The screens are made for iPhone.

Then:

1. Clone the repo:

   ```sh
   git clone https://github.com/satishgunjal/P1-Workout.git
   ```

2. Open `FitLog/FitLog.xcodeproj` in Xcode.
3. Choose the `FitLog` scheme and an iPhone simulator.
4. Press Run.

To run it on your own iPhone, also do this in Xcode, under Signing & Capabilities:

- Choose your own team.
- Change the bundle ID `com.satish.FitLog` to your own.
- Change the iCloud container to your own, there and in `FitLog/FitLog/Repository/ICloudBackup.swift`. One test, `ICloudBackupTests`, checks the old ID, so change it there too.
- Is your Apple account a free one? Then remove iCloud and Push Notifications instead. A free account can't use them.

### Run the tests

Press Command-U in Xcode, or run this from the `FitLog` folder:

```sh
xcodebuild test -project FitLog.xcodeproj -scheme FitLog \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

Use the name of a simulator you have. The full run includes screen tests, so it takes a while.

## Find your way

**About the names:** the app is called Priority One Workout, or P1 Workout under the icon. Its first name was FitLog. The code, the folders and the docs still use that name. Some of those names are tied to data that is already saved, so I kept the old name inside.

| Folder | What is in it |
| --- | --- |
| `FitLog/FitLog/Views` | The screens |
| `FitLog/FitLog/Models`, `Data`, `Repository` | The stored data and the code that reads and writes it |
| `FitLog/FitLog/Agent` | Coach and the command layer |
| `FitLog/FitLog/Utilities` | Apple Health, readiness, app lock, units and other helpers |
| `FitLog/FitLogTests`, `FitLog/FitLogUITests` | The tests |
| `scripts`, `tools` | Checks and helper programs |
| `screenshots` | Pictures of each screen, made by the tests |
| [`docs/architecture.md`](docs/architecture.md) | How the app is built, in detail |
| [`docs/features`](docs/features) | How each feature works today |
| [`docs/decisions.md`](docs/decisions.md) | Why things are the way they are. It is a long file |
| [`docs/roadmap.md`](docs/roadmap.md) | The working log: what is done, what is next and the known problems |
| [`CLAUDE.md`](CLAUDE.md), `.claude` | The rules and commands for Claude Code, the AI tool used to build this app |

## Ask for a feature or report a bug

- **Feature:** fill in the [feature request form](https://github.com/satishgunjal/P1-Workout/issues/new?template=02-feature-request.yml). Say what you want to do and what gets in the way.
- **Bug:** fill in the [bug form](https://github.com/satishgunjal/P1-Workout/issues/new?template=01-bug.yml). Say how to repeat it.
- **Security problem:** read [SECURITY.md](SECURITY.md). Please do not open an issue for it.
- **Want to write code?** Read [CONTRIBUTING.md](CONTRIBUTING.md) first.

You need a free GitHub account. Please do not share your real workout or health data. Everyone can read an issue.

## License

MIT. See [LICENSE](LICENSE). The name "Priority One Workout" and the app icon are not part of the license.
