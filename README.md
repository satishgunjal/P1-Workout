# Priority One Workout

A workout tracker for iPhone, for people who lift weights. It is fast to use in the gym, logging works offline, and your workouts are stored on your phone.

It is a native app, written in Swift and SwiftUI. It uses no third-party code. There is no account, and the app has no server.

[Report a bug](https://github.com/satishgunjal/P1-Workout/issues/new?template=01-bug.yml) · [Request a feature](https://github.com/satishgunjal/P1-Workout/issues/new?template=02-feature-request.yml) · [See the working notes and plans](docs/roadmap.md)

<p>
  <img src="screenshots/home/home-06-readiness-connected-dark.png" width="200" alt="Today screen with the week, the readiness card and the last workout">
  <img src="screenshots/logger/logger-12-last-time-after-one-log-dark.png" width="200" alt="Logging a bench press set, with last time's sets on top">
  <img src="screenshots/progress/progress-03-bench-deep-e1rm.png" width="200" alt="Progress chart for the bench press">
  <img src="screenshots/coach/coach-24-copy-card-dark.png" width="200" alt="Coach shows a card and waits for Confirm">
</p>

The screenshots use test data.

**Where it stands today:** the app works and is still being built. It is not on the App Store, so you build it yourself in Xcode.

**About the names:** "Priority One Workout" is the app's name, and "P1 Workout" is the short name under the icon. The project's first name was FitLog. The code, the folders and the docs still use that name. Some of those names are tied to data that is already saved, so we kept the old name inside.

## Who it is for

- **People who lift.** You want to log a set in a few taps and see if you get stronger.
- **People who care about their data.** You want your workouts on your own phone.
- **Developers.** You want to see a full SwiftUI app with SwiftData, HealthKit, Swift Charts and an AI coach, with its tests and its history.

## What it does

- **Log sets fast.** The app fills in the weight and reps from last time. You change what is different and tap Log Set.
- **Six exercises built in:** Bench Press, Squat, Deadlift, Overhead Press, Pull-up and Dip, with their variations. You can add your own.
- **Pounds or kilograms.**
- **Rest timer,** with an alert when the rest is over.
- **Routines.** Save a list of exercises and start a workout from it.
- **Notes and voice notes.** Your phone turns speech into text.
- **History and progress.** See a calendar, charts, records, volume and an estimated one-rep max.
- **Readiness.** With your permission, the app reads sleep, heart, recovery and activity data from Apple Health. It compares last night with what is usual for you.
- **Coach.** Ask questions about your training in plain words. See below.
- **Backup.** Export a file, or back up to your own iCloud. For now, iCloud backup works in debug builds only.
- **App lock** with Face ID.

## Coach

Coach is an AI chat inside the app. It reads your logged workouts to answer questions such as "Is my bench press going up?"

Coach can also log a set, change a workout or copy one. It first shows a card with the change. Nothing is saved until you tap Confirm.

**What it needs today:** a debug build and your own API key. When you press Run in Xcode, you get a debug build.

1. Get an API key from [Anthropic](https://platform.claude.com/). Claude is the default. In a debug build you can choose OpenAI instead.
2. In the app, open Settings → Developer Tools.
3. Add the key under API Key.

The AI company charges you for use. The app has a monthly limit for this. It starts at $10, and you can change it in Settings → Coach. Coach stops when the app's own estimate reaches the limit. The bill from the AI company can be different.

The key stays in the Keychain on your phone. Never put a key in the code or in a commit.

Everything else in the app works without a key.

## Your data

- Your workouts are stored on your phone.
- The app sends data off the phone in three cases only: you export a file, you use iCloud backup, or you use Coach. iCloud backup can run by itself, but only if you turn that on.
- iOS also makes its own backup of your iPhone if you use that. It can include this app's data.
- Coach sends your question and the training data it needs to the AI company. The app asks for your consent first. Health data has its own, separate consent.
- The app never writes to Apple Health.

More detail: [docs/security.md](docs/security.md).

Coach is not a doctor, and neither is the readiness card. Please do not use this app for medical decisions.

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

Use the name of a simulator you have. The tests do not call an AI company, unless you give them an API key yourself. The full run includes screen tests, so it takes a while.

## Find your way

| Folder | What is in it |
| --- | --- |
| `FitLog/FitLog/Views` | The screens |
| `FitLog/FitLog/Models`, `Data`, `Repository` | The stored data and the code that reads and writes it |
| `FitLog/FitLog/Agent` | Coach |
| `FitLog/FitLog/Utilities` | Apple Health, readiness, app lock, units and other helpers |
| `FitLog/FitLogTests`, `FitLog/FitLogUITests` | The tests |
| `scripts`, `tools` | Checks and helper programs |
| `screenshots` | Pictures of each screen, made by the tests |
| [`docs/features`](docs/features) | How each feature works today |
| [`docs/decisions.md`](docs/decisions.md) | Why things are the way they are |
| [`docs/roadmap.md`](docs/roadmap.md) | The working log: what is done, what is next and the known problems |
| [`CLAUDE.md`](CLAUDE.md), `.claude` | The rules and commands for Claude Code, the AI tool used to build this app |

## Ask for a feature or report a bug

- **Feature:** fill in the [feature request form](https://github.com/satishgunjal/P1-Workout/issues/new?template=02-feature-request.yml). Say what you want to do and what gets in the way.
- **Bug:** fill in the [bug form](https://github.com/satishgunjal/P1-Workout/issues/new?template=01-bug.yml). Say how to repeat it.
- **Security problem:** read [SECURITY.md](SECURITY.md). Please do not open an issue for it.
- **Want to write code?** Read [CONTRIBUTING.md](CONTRIBUTING.md) first.

You need a free GitHub account. Please do not share your real workout or health data. Everyone can read an issue.

## How it was built

This app was built with Claude Code. The whole history of the main branch is here: the commits, the decisions, and the ideas that did not work. We hope it helps you if you want to build in the same way.

Some things in this repo were changed before it became public. Private details were removed. The test databases, sample answers and a few screenshots now hold invented data. An older note or commit message may still call that data real. Commit IDs changed too, and the IDs in the docs were updated to match. A few IDs still point to test work that was never merged.

## License

MIT. See [LICENSE](LICENSE). The name "Priority One Workout" and the app icon are not part of the license.
