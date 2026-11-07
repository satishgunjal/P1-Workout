# FitLog — iOS Workout Tracker

## Precedence & Autonomous-Agent Guardrails (LOCKED — read first)

**Precedence.** CLAUDE.md is the source of truth. Agents defer to it over inferred best-practice. Where this file marks a decision **LOCKED**, no autonomous process may modify that decision — it may only escalate to the human.

**docs/ precedence.** LOCKED decisions in `docs/**.md` carry the same precedence as this file; the fix-loop and agents must treat them identically.

**docs/ authority.** `docs/` is AUTHORITATIVE (except `docs/archive/`, which is historical only). CLAUDE.md wins on any direct conflict.

**Fix-loop guardrail.** The build-test-fix `/loop` may modify code ONLY to satisfy failing tests or stated invariants. It may NEVER (a) alter a LOCKED decision, (b) edit this file's LOCKED sections, or (c) "reconcile" an intentional divergence. **On any conflict between a test and a LOCKED decision, STOP and escalate to the human — do not change the decision to make a test pass.**

**UI reviewer.** The adversarial UI reviewer reports departures FROM these Locked Decisions; it must not flag a Locked Decision itself as a bug.

**Gate-subagent independence (LOCKED, adopted 2026-08-20).** A prompt invoking `verify-fitlog` or `ui-reviewer` must NOT tell it what is out of scope, expected, intentional, already known, or not-drift. Give it the tree and let it report everything; triage happens AFTER, in the design session. **WHY:** at the Phase 5.2 Build 2a gate, `ui-reviewer` DID notice that every committed non-Coach screenshot still showed the old four-slot tab bar — and set it aside because the invoking prompt's "calibration note" had declared non-Coach screenshots out of scope. The gate returned CONSISTENT while a real staleness defect sat in the tree. A reviewer told what to ignore returns a verdict shaped by the prompt, not an independent one, and a verdict is only worth its independence. Supplying neutral FACTS (what changed, where the new files are) is fine and useful; supplying CONCLUSIONS ("this is intentional", "ignore that") is not.

**BUILD SLICES MAY COMPILE-CHECK (adopted 2026-10-01, operator-approved).** During a build slice, `xcodebuild build-for-testing` may be run to confirm the slice compiles. Never run tests, never observe a RED. The ONE exception is `/capture`: it runs the named screenshot tests before the single gate, so one gate covers code, tests and pictures. Filter output to errors and warnings; keep the full log outside the tested tree. A compile check is not a gate result and authorizes nothing — /gate remains the only verdict. Run it from a clean build, so no warning hides in an incremental one. Count every warning line rather than matching a file-name pattern, and report the total. The three expected App Intents warnings are a built-in check: a filter that reports zero warnings is broken, not clean.

**UI-review checklist ownership.** CLAUDE.md holds DECISIONS about app behavior (short — the builder and fix-loop follow these). The UI-review agent's granular checklist and review MECHANICS live in `.claude/agents/ui-reviewer.md` and are owned there. Rule: any change to HOW the UI is reviewed is made in `ui-reviewer.md`, NOT here. Any change to a LOCKED app-behavior decision here must be followed by updating the agent's checklist to match — CLAUDE.md wins on any conflict. A builder must never need to read the agent file to know a rule it must follow: if a rule constrains how code is WRITTEN, it is a DECISION and belongs here; if it only governs how the reviewer CHECKS, it belongs in the agent.

## CURRENT PHASE

See `docs/roadmap.md` for the current phase, the NEXT list, open follow-ups, deferred and feature entries, release readiness, and a one-line-per-phase history; the full history is in `docs/archive/`.

## Project overview

FitLog is a native iOS app that tracks weighted gym exercises — six built in, plus the user's own custom exercises. Offline-first, no backend server. SwiftUI + SwiftData. Single user, single device.

The six built-in exercises: Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip. Push-ups excluded (warmup only).

> This file is the lean INDEX + RULES for FitLog; `docs/` holds the authoritative design detail (see the routing table). It reflects the shipped design.

## Tech stack

Swift (Swift 5 language mode, built with the Swift 6.4 compiler), SwiftUI, SwiftData, Swift Charts. iOS 26.4+ (the deployment target); built with Xcode 27. No third-party dependencies.

## Architecture decisions (frozen — do not deviate)

1. **Bundled catalog, not SwiftData.** `ExerciseDefinition` is a `Codable` struct in `Data/ExerciseDefinition.swift`. Not a `@Model`. Not in backup/migration. (Amended 2026-10-05, operator-approved; original in docs/decisions.md.)
2. **exerciseID string, not relationship.** `WorkoutSet.exerciseID: String` keys into the catalog.
3. **Canonical variation key is the source of truth for matching.** Every set stores `variationKey` (e.g. `bench_press|angle=flat|equipment=barbell`): all attributes expanded, sorted, lowercased, pipe-separated. All history/defaults/progress queries match on this key.
4. **Internal units are kg and °C.** Weights are stored and computed in kg, temperatures in °C; convert only at the view layer and in the agent tool layer — nothing else converts. (Amended 2026-10-29, operator-approved — temperatures added; the previous wording in docs/decisions.md.) `externalLoadKg: Double?` always kg. **Display conversion (kg→user unit) happens at the view layer AND in the agent tool layer** (amended 2026-08-18, Phase 5.1 Build I): agent tool output is copied verbatim by the model into text the user reads, so it is a DISPLAY surface and must be in the user's unit — the registry reads the display-unit preference through an injectable seam and returns every weight figure in that unit (unit-named fields + a unit token in notation). Internal STORAGE stays kg; nothing else converts. This rule is the owner; the tool-layer implementation is in docs/features/agent-layer.md ("Read tools"). See docs/decisions.md 2026-08-18.
5. **Smart defaults from history, AT QUERY TIME.** No cached weights/combos in UserDefaults. The next working set pre-fills last time's matching set — the (N+1)th working set of the last finished session of this variation; past its count, or with no history, the last performed working set wins. (Amended 2026-11-05, operator-approved — the previous wording in docs/decisions.md.)
6. **Routines are templates.** They carry no targets or progression. A routine may name the weekdays it's usually done on; FitLog uses them only to offer today's routine — it never enforces a schedule. (Amended 2026-11-01, operator-approved — the previous wording in docs/decisions.md.)
7. **One active session max** (app-layer enforced). Multiple finished sessions per day allowed.

## Extensibility principles (build to these)

- **Catalog vs schema rule:** what *varies* between exercises/variations lives in the **catalog (data)**; what is *universal to a logged set* lives in the **schema (columns)**. Adding an exercise or a variation must be a **catalog change, not a schema migration**.
- **Attributes are data, not columns.** Variation dimensions live in a generic per-set attribute store (see model) keyed by the catalog's dimension list — never hardcoded columns. This is why squat/OHP/pull-up dimensions are "just data."
- **Schema versioning is deliberate.** Schema is versioned and migrated intentionally via SwiftData lightweight migration. Currently at v14 — the single source of truth in code is `fitLogStoreSchemaVersion` (`Data/StoreSchemaVersion.swift`). History: v1→v2: columns→attributes + rir; v3: restEndsAt; v4: ExerciseNote.variationKey; v5: BodyweightEntry — Phase 1; v6: ExerciseNote.audioPath + durationSec — Phase 2b; v7: WorkoutSession.audioPath + durationSec — Phase 2b; v8: Routine + RoutineExercise — Phase 2b; v9: WorkoutSet.loadMode/stackPosition/bandLabel — Phase 4; v10: CustomExercise — Phase 4; v11: AgentTurn — Phase 5.1; v12: AgentMemory — Phase 5.2; v13: ReadinessDay — Phase 5.4; v14: Routine.weekdayMask — Phase 5.4 (full per-version detail lives in docs/data-model.md). All future schema changes follow the same pattern — stamp, migrate, test against real data (each field-add needs its OWN captured store fixture + test — the exclude-a-model sim trick does not generalize to field-adds).
- **Do NOT model these yet** (speculative weight): supersets, iCloud/multi-device sync fields, a generic "any input type" engine. The session-as-container model extends to them later without cornering us. (Amended 2026-10-04, operator-approved; original in docs/decisions.md.)

## Code style

camelCase props / PascalCase types; one model/view per file; `@Query` for data-bound views, `@State` for local; computed over stored duplicates; short testable functions; no force-unwraps in production.
- **File-size limits (LOCKED, operator, 2026-11-07).** Every Swift file is measured in all lines. App files — every Swift file outside `FitLog/FitLogTests/` and `FitLog/FitLogUITests/` — have a soft limit of 500 lines, reported by the gate for information, and a hard limit of 1,000, where the gate fails; past 500, prefer a new focused file over growing the old one. Test files have a hard limit of 2,000. The app files already over 1,000 are listed in `scripts/file-size-ceilings.txt` at their exact size: they may only shrink, and a build that shortens one lowers its ceiling to the new size, or removes the entry once the file is at or under 1,000. Raising or adding a ceiling is the operator's decision alone, recorded in docs/decisions.md and committed on its own — the gate fails any ceiling above HEAD's. Enforced by `scripts/check-file-sizes.sh`, gate step 4g.

## Conventions (LOCKED)
- **Separator** is the middle dot `·` (U+00B7) with surrounding spaces everywhere (`BW × 8 · +25 × 5`, `Bench, Deadlift · Wed`). Not a hyphen, comma, or period.
- **Two separators, two jobs (codified 2026-09-30).** The middle dot `·` (U+00B7) separates ELEMENTS within a line — a set's fields, a variation's parts (`Pull-up · Wide · Overhand`, `BW × 7 · warmup · RIR 0`). The spaced em-dash ` — ` (U+2014) separates CLAUSES — a confirmed row's verb from its summary, and a summary's internal clauses (`Logged — Dip: BW × 7 · warmup`, `Copy of Mon · Sep 20 — 3 × Dip warmup`). Both are locked; never use one in the other's job (an em-dash between set fields, or a middle dot between a verb and its summary, which would read as one more field). See docs/decisions.md 2026-09-25 (confirmed-row em-dash) and 2026-09-30.
- **Bodyweight-notation minus:** the `−` in `BW / +N / −N` is the real minus sign `−` (U+2212), NOT a hyphen-minus `-` (U+002D). (`0` → `BW`, `> 0` → `+N`, `< 0` → `−N`.)
- **iPhone is portrait-only (LOCKED, operator, 2026-10-12).** `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone` is `UIInterfaceOrientationPortrait` alone, in Debug and Release; iPad's orientations are unchanged. Enforced by the UI test `OrientationLockUITests`. **WHY:** the template launch test (`FitLogUITestsLaunchTests`, `runsForEachTargetApplicationUIConfiguration = true`) runs once per supported orientation and leaves its parallel test copy in landscape, so supporting landscape on iPhone again brings back the "frozen safe area" UI-test flake — a landscape window (874 × 338 on iPhone 17) that every screenshot helper, written for portrait, rejects.
- Icons: never use an SF Symbol that implies a feature the app lacks; max two visual elements per icon.
- Asset catalog: an icon is only registered when mapped in its `Contents.json` — adding the file alone does NOT register it.
- **Terminology:** User-facing count word = "exercise"/"exercises" (never "lift"). ("lift" as an internal variable/type name — `LiftOverviewRow`, `lift.name` — is fine; the rule is about displayed text only.)
- **Agent tool strings — RESULTS are displayed copy, DESCRIPTIONS are not (LOCKED, 2026-08-20).** A tool RESULT follows every user-facing rule here (terminology, separator, notation, display units) because the model copies result text into the answer the user reads — the same reasoning that put display-unit conversion in the tool layer under rule #4 at Phase 5.1 Build I. A tool DESCRIPTION is model-facing, never rendered, and may use whatever vocabulary the model chooses tools best in (e.g. "loaded lifts"). `verify-fitlog` step 4b encodes the split. (Amended 2026-10-05, operator-approved; original in docs/decisions.md.)
- **AGENT GUIDANCE IS LAYERED (2026-09-29).** Every instruction added for the Coach agent must be classified before it is placed:
  - **UNIVERSAL** — true on every turn regardless of task (identity, tone, safety, formatting) → the base system prompt.
  - **TOOL-LEVEL** — a property of a specific tool: what an argument means, what omitting it means, which tool to prefer → that tool's description or schema.
  - **TASK-SPECIFIC** — only relevant while a particular workflow is active → a task-scoped injected block (the continuation signal).
  A rule in the wrong layer is a latent conflict. Never restate a code-held fact as an always-on "ask the user" rule — if code knows the answer, an always-on ambiguity rule will eventually fire against it. The limiter on this architecture is NOT the token budget (the fixed floor is ~9.5k against 100k); it is the number of always-on rules that can contradict task-scoped or code-held truth. The first symptom is the model asking about something the code already holds. See docs/decisions.md 2026-09-29 (architecture review) for the audit this came from.
- **CRUD-failure surfacing (LOCKED):** a create/save/rename/delete/reorder that throws is NEVER silently `try?`-swallowed. Classify per site: **USER DATA** (sets, notes, session start/finish/delete/discard, bodyweight) → `catch` it and `ErrorReporter.shared.report("Couldn't save — please try again")` (or "Couldn't delete/discard …" for deletes) — the app-wide passive toast — while keeping the `[FitLog] ⚠️` log for the raw error. **TRANSIENT/recomputable** (e.g. rest-timer `restEndsAt`) → stay QUIET: `do/catch` that LOGS only (no toast). User-ACTIONABLE failures (import/restore) stay as blocking `.alert`s. The passive toast is hosted in a UIWindow-level passthrough overlay (`ToastWindowManager`) — the app's standard top-level transient surface — so it renders over sheets/covers; it self-gates off the Face ID lock/privacy cover. See docs/features/settings-export.md "Error surfacing".
- File locations: CLAUDE.md lives at repo ROOT (lean index + rules). `docs/` is AUTHORITATIVE; only `docs/archive/` is historical/reference — never authoritative.
- **Screenshots (STANDING RULE):** UI-producing work saves screenshots to `screenshots/<feature>/` named `<feature>-NN-description-STATE.png` — lowercase `<feature>` prefix on every file in the folder; two-digit `NN` order (a variant of a shot uses a letter suffix, e.g. `04b`); hyphenated-lowercase `description`; optional `-dark`/`-light` STATE suffix when theme matters, **defaulting to `-dark`** (the app is dark-mode-first).
- **Device sign-off before phase-close (STANDING RULE):** the `/gate` cannot prove device-only behavior (permission sheets, haptics, notification delivery, tap routing, real HealthKit values, visual navigation results). Each such item is recorded in `docs/device-signoff.md` under its phase. **A phase is NOT marked DONE at phase-close until its `docs/device-signoff.md` section is fully ticked.** Sign-off is TWO-TIER (adopted 2026-08-06): Tier 1 (visual/layout/modal-layering/window-levels/navigation/screenshots) is simulator-clearable by Claude Code; Tier 2 (real biometrics, file-protection class, app-switcher snapshot, HealthKit/Watch values, haptics, push delivery, model behaviour — how Coach acts on a real phone against real data) requires a real device and still blocks phase close — see the two-tier model in `docs/device-signoff.md`. (Amended 2026-10-06, operator-approved; original in docs/decisions.md.) A green gate is necessary but not sufficient.

## Data safety (STANDING RULE)
- No schema-change build to device until: (1) migration simulated safe against real data, (2) JSON backup exported first.
- **Personal data never goes to a synced folder (2026-10-11).** App-container copies, Health exports and backups are NEVER saved to `~/Desktop` or `~/Documents`, nor anywhere synced to the cloud; use an unsynced folder directly in the home folder, e.g. `~/FitLog-Private/`. Scratch output still goes to the session scratchpad or `$TMPDIR`. Detail: `.claude/agents/README.md` "Shared procedure facts".
- Store-load failure PRESERVES files (renames the SQLite store to `.corrupt-<timestamp>`), NEVER deletes; one-time recovery alert shown. **WHY (LOCKED): a user's workout history is irreplaceable and offline-only.** A transient load failure must never destroy data — rename preserves it for recovery. Do NOT "clean up" or delete a corrupt store to recover app launch.
- **Guard enforcement — git's pre-commit hook (tooling, 2026-10-08).** The commit guard and the schema guard are ENFORCED by git's own pre-commit hook, `.githooks/pre-commit`, which runs on every `git commit` whatever app makes it. Both guards' rules and messages live in ONE place, `.claude/hooks/guard-core.sh`. **One-time setup in every fresh clone** (git does not version it): `git config core.hooksPath .githooks` — until then NO guard runs, and the gate's `verify-fitlog` step 4e FAILS. The Claude Code `PreToolUse` hooks in `.claude/settings.json` stay as a SECOND layer: they fire only in terminal (CLI) sessions, never in the Claude desktop app. `GATE_OVERRIDE=1` gets a commit past the commit guard (with a loud warning) but NEVER past the schema guard. **Never `export GATE_OVERRIDE`** — use it only as a single-command prefix (`GATE_OVERRIDE=1 git commit …`): the git hook reads it from the environment, so an exported value would apply to every later commit in that shell. **Never use `git commit --no-verify`** — it skips git's hooks entirely. Not gated: `--no-verify`, and the commits rebase / merge / cherry-pick create.
- **Schema-guard interlock (tooling).** A COMMIT that stages any file of the core schema set (`Data/FitLogSchema.swift`, `Models/*.swift` — added, modified, renamed or deleted) is BLOCKED by the git pre-commit hook unless `./.claude/hooks/schema-guard-clear.sh` ran in the last 24h (migration-sim test + operator-confirmed JSON backup); in a CLI session the Claude Code hook (`.claude/hooks/schema-guard.sh`) also blocks the EDIT itself. It is an ANTI-FORGETTING interlock, **not** proof-of-work. **`Repository/BackupService.swift` and `Utilities/BodyweightBackfill.swift` are schema-COUPLED** — when a schema change touches them, the SAME backup+sim ritual applies even though the guard does NOT fire on them. Known residual gaps: the edit itself is unguarded outside CLI sessions (only its commit is), and the actual Xcode device build is invisible to the guard — both are on you.

## Routing table (read-before-touch — MANDATORY)

| Area / files | Read first |
| --- | --- |
| Logger, ActiveWorkoutView, rest timer, RIR, notes | docs/features/logger.md |
| Voice notes / audio note capture, ExerciseNote audio fields, VoiceNoteStore/Recorder, transcription | docs/features/voice-notes.md |
| Routines/templates, Routine + RoutineExercise, routine repository methods, RoutinesView | docs/features/routines.md |
| History views, delete/discard, export | docs/features/history.md |
| Settings, backup/import, units | docs/features/settings-export.md |
| Exercise catalog, ExerciseDefinition, the JSON asset (`exercise-catalog.json`), catalogVersion, adding an exercise, dimension order, custom exercises (CustomExercise, merged catalog, dimension-freeze, archive) | docs/features/exercise-catalog.md |
| Any schema/model/repository change | docs/data-model.md |
| Load mode (external/bodyweight/added/assisted/stack/band), `WorkoutSet.loadMode`/`stackPosition`/`bandLabel`, `resolveLoadMode`, load-mode backfill, per-mode volume/e1RM/PR rules | docs/features/load-model.md |
| Volume/e1RM/PR/analytics code | docs/metrics.md |
| Analytics tab, weigh-in log, BodyweightEntry, bodyweight backfill | docs/features/analytics.md |
| Progress tab — the overview rows, which variation each row charts, the detail view, the range control (ProgressChartView, ProgressUI, ProgressRange) | docs/features/progress.md |
| HealthKit, readiness, HealthKitManager, Health primer, readiness card/detail | docs/features/healthkit.md |
| Notifications, NotificationService, rest-done/stale alerts, willPresent, rest-timer scheduling seams | docs/features/notifications.md |
| App lock / Face ID / lock gate / LocalAuthentication, AppLock, LockScreenView, privacy cover, root scenePhase seam | docs/features/app-lock.md |
| Agent layer — owns HOW COACH WORKS UNDERNEATH (conversation loop, AI provider, tools + schemas, write safety + validation, evaluation; a LOCKED decision lives here or in coach.md, never both): LLM provider/loop/tools, agent memory, turn log, note analysis, command layer, rollups (Phase 5) | docs/features/agent-layer.md |
| Coach surface — owns WHAT THE USER SEES AND DOES (Coach screen, conversation, cards + buttons, the copy flow from the user's side, error messages; a LOCKED decision lives here or in agent-layer.md, never both): the agent tab slot/cover, CoachView, CoachModel, starters, AppShellModel/AppTab (Phase 5.2) | docs/features/coach.md |
| Golden set, evaluating/comparing the agent's model, the off-device harness, adding a golden case, the data-refresh procedure | docs/testing-the-agent.md |
| Any architectural proposal | docs/decisions.md (check Rejected/Reverted first) |
| Device sign-off, phase-close verification, gate-can't-prove items | docs/device-signoff.md |
| Security reviews, threat model, deferred hardening, file-protection classes | docs/security.md |
| Schema-guard hook, schema-edit interlock, clear-script, the commit guard, the git pre-commit hook | `.githooks/pre-commit` + `.claude/hooks/guard-core.sh` + `.claude/hooks/schema-guard*.sh` + docs/decisions.md 2026-07-30 |
| File-size limits, the ceiling file, gate step 4g | `scripts/check-file-sizes.sh` + `scripts/file-size-ceilings.txt` + `.claude/agents/verify-fitlog.md` step 4g + docs/decisions.md 2026-11-05 |

Before modifying any listed area, READ its docs file. If a task spans areas, read all matching files.

## Communication style

Reports and explanations to the user: clear, concise, plain language. No jargon, no long compound phrases. Lead with the result. Keep reports short; the user asks for detail when he wants it. (Code comments and docs/ files are exempt — those stay precise and complete.)

## Feature-doc lifecycle (MANDATORY)

When building a NEW capability (HealthKit, notifications, routines, voice notes, agent layer, ...): create `docs/features/<name>.md` from `_template.md` IN THE SAME session as the first build work, add a row to the routing table, and update the file IN THE BUILD whenever the feature changes, so the gate checks it. A feature without a docs file is not done.

**Feature docs hold CURRENT TRUTH only (operator decisions, 2026-10-05).** Every feature doc takes `_template.md`'s shape: scope, locked decisions, current behaviour, rules for changing it, known issues, history.
- **No changelog and no as-built narrative, ever.** Never add a changelog entry or a build-by-build ("AS BUILT (Build N)") section. The why behind a change goes in `docs/decisions.md`, written at commit time.
- **A change updates the current-rules sections, IN THE BUILD.** When a feature changes, edit what the doc says is true now (locked decisions, current behaviour, rules for changing it, known issues) during the build, so the gate checks it.
- **This applies NOW, to every feature doc** — including docs not yet restructured into the template's shape: no new changelog entries anywhere.
- **Restructuring archives first.** Before a feature doc is restructured, its ENTIRE original is copied VERBATIM to `docs/archive/features/<name>-<YYYY-MM-DD>.md`. `docs/archive/` is historical only, so nothing there can be mistaken for a current rule; the current version is always `docs/features/<name>.md`.
- **One LOCKED numbering per doc.** A doc's locked decisions are numbered with a short prefix plus a sequence — A1, A2… in agent-layer.md; C1, C2… in coach.md; other docs get their prefix when they are restructured. A renumbered entry notes its OLD label ("formerly L15", "formerly #12"), so old references in decisions.md still lead somewhere. A number is never reused: a retired decision stays, marked superseded, with a pointer to what replaced it.

## Session Working Pattern
- Development proceeds in PHASES. Each phase = its own fresh chat session (both the Claude web design session AND the Claude Code session).
- Fresh session per phase is the default. Suggest wrapping up mid-phase ONLY on real degradation signs: vague answers, forgotten decisions, or needing things re-explained. Do not push session splits on length alone (1M-token context on both environments).
- Update the relevant `docs/features` files IN THE BUILD, so the gate checks them (and CLAUDE.md, ONLY if a universal rule or the routing table changed — also in the build). After the gate, only the docs the commit prompt names change — usually `docs/decisions.md` (including reverted decisions) and `docs/roadmap.md`. At session close, write a short handoff note for the next session.
- **Every CODE slice is reviewed before its gate (2026-10-16):** after the build and before `/gate`, the Reader runs `/code-review` on the uncommitted changes — and `/security-review` for security work; real findings are fixed and reviewed again before the gate (detail: `.claude/agents/README.md` "Shared procedure facts").
- **THE REVIEW BRAKE (operator, 2026-10-24):** once a review finds no way to lose data, its remaining low findings become follow-ups — they don't block the gate. A slice gets at most two fix-up rounds; if a third would be needed, stop and rethink the slice's scope with the operator.
- **THE FINDING SCORE (operator, 2026-10-28):** every review finding carries two scores from 1 to 10. HOW OFTEN: 1 = needs a crash at an exact moment, a clock change or a crafted file; 5 = some users, some weeks; 10 = every user, every day. HOW BAD: 1 = cosmetic; 5 = a wrong or misleading figure; 10 = permanent loss or leak of the user's data. Multiply them. A score of 8 or more is fixed before the gate; below 8 becomes a follow-up, and the code is left alone. A finding the reviewer can't score is reported as unscored, for the operator.
- **DON'T BUILD THE UNASKED (operator, 2026-10-28):** do not add handling for rare or future cases nobody asked for. If you see one, report it with its score — don't build it.
- **Procedures live in `.claude/commands/`:** /gate, /plant, /capture, /stage, /context-check, /split-concerns and /brief. All except /stage are operator-only — Claude never starts them; the operator types them (shared facts such as the pinned simulator: `.claude/agents/README.md`).
