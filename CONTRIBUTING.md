# Contributing to Priority One Workout

Thank you for your help. Small changes are the easiest to review.

The code and the folders use the first name of the project, FitLog.

## Before you start

- For a bug, open an issue and say how to repeat it.
- For a new feature, send a [feature request](https://github.com/satishgunjal/P1-Workout/issues/new?template=02-feature-request.yml) first. Let us agree on the idea before you write code.
- Read the page in `docs/features` for the part you want to change. [CLAUDE.md](CLAUDE.md) has a table that shows which page to read.
- Some decisions are marked LOCKED. Please do not change them in a pull request. Open an issue to discuss them.

## Set up

1. Fork the repo and clone your fork.
2. Open `FitLog/FitLog.xcodeproj` in Xcode 27.
3. Run the tests before you send a change.

That is all most people need.

A change to the stored data (`Models` or `Data/FitLogSchema.swift`) can break people's saved workouts. Open an issue before you start on one.

### Only if you work with Claude Code

The project has a Git check. It stops a commit that has not passed the full gate, unless the commit changes only files in `docs`. Turn it on like this:

```sh
git config core.hooksPath .githooks
```

The scripts use one fixed simulator. To use them, put the ID of your own simulator in `.claude/pinned-simulator.sh`, but do not commit it.

## Make your change

- Make one change per pull request.
- Add or update a test.
- Update the page in `docs/features` if the app now works in a different way.
- Do not add a third-party library.
- Keep app files under 1,000 lines and test files under 2,000. A few old files are longer. They may only get shorter.
- If a screen changed, add a picture to the pull request.

## Keep private data out

- Use invented workouts and invented health data. Never use your own.
- Never commit an API key, a backup file or a copy of the app's database.
- Look at every screenshot before you add it.

## AI tools

You can use AI tools. You are still responsible for the change. Read it and test it before you send it.

## License

When you send a change, you agree that it is shared under the license of this repo.
