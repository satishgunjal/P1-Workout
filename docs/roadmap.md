# Roadmap & status

Authoritative reference for current phase, v1 build status, scope, and the v2
phase sequence. CLAUDE.md's CURRENT PHASE line points here.

## Current phase

**CURRENT PHASE: v2 Phase 2 (HealthKit + Notifications).** (Phase 1 Analytics closed 2026-07-25 — see phase sequence below.)

## Scope

**v1:** full logging loop, all 6 exercises (generic dimensions), signed bodyweight load, volume/e1RM/PRs, rest timer, plate math, per-variation text notes, local JSON export/import.

**Deferred (v1.1 / v2):** voice notes; Apple Health / HealthKit (readiness data); Google Drive backup; Face ID / Touch ID; routines/templates; explicit load-type model.

**PLANNED (not shipped) — v2 architectural intent:**
- App is heading toward AGENT-NATIVE. Build every new capability with a CLEAN CALLABLE INTERFACE (a function the agent can invoke), not just UI wiring, so the Phase 5 agent layer orchestrates via tools rather than requiring a retrofit.
- Agent runtime = HYBRID (on-device simple parsing, cloud/Claude API for complex). Routing/fallback/privacy needs its own design pass before building.

## v1 Build status (complete)

**Phase 1 — data layer:** ✅ Done. Catalog updated, schema migrated to v4, VariationKeyGenerator tested, all repository methods built and tested (119 tests green).

**Phase 2 — UI:** ✅ Done. Logger, Today, History, Progress, Settings all built. Full logging loop, rest timer, plate math, per-variation notes, export/import live.

**Phase 3 (v2):** Deferred — voice notes, HealthKit, Google Drive, Face ID, routines. See v2 Phase sequence below.

## v2 Phase sequence & session names (use these session names)
- "FitLog v2 — Phase 0 (Foundations)": ✅ DONE (hardening applied 2026-07-18; the verify-fitlog `--full` end-to-end dry run PASSED on 2026-07-23 — HEALTHY-WITH-WARNINGS, 119/119 unit tests, UI smoke on 2 clones, gate certified on the re-run at commit `7010baa`; the ui-reviewer/verify-fitlog agent-pointer reconcile also landed). `verify-fitlog` and `ui-reviewer` read-only subagents + loop-harness doc live in `.claude/agents/` (see its README). Loop harness = local `/loop` driving verify-fitlog (cloud cron can't run `xcodebuild`). Both agents treat the v1 Locked Decisions as invariants and never edit code.
- "FitLog v2 — Phase 1 (Analytics)": ✅ DONE (2026-07-25). All five metrics shipped on the Analytics tab: bodyweight-over-time, rest time, duration & density, RIR trend, and note↔performance (simple pairing; the LLM version is a Phase 5 priority item below). Every metric read-only over existing data (no schema change) with LOCKED decisions in `docs/features/analytics.md` (#1–#28), 145 unit tests green. Gate certified fully green — verify-fitlog HEALTHY 145/145 + ui-reviewer CONSISTENT (PASS). This phase also made the gate REAL: the `/gate` command now spawns BOTH `verify-fitlog` and `ui-reviewer` as subagents BY NAME (previously verify-fitlog was run inline and ui-reviewer had never fired); see `.claude/commands/gate.md` and `.claude/agents/README.md`.
- "FitLog v2 — Phase 2 (HealthKit + Notifications)": populate readiness, rest-done + stale alerts.
  - **HealthKit Stage 1 shipped (2026-07-26):** capability + `com.apple.developer.healthkit`
    entitlement + `NSHealthShareUsageDescription` (read only, no update key); `HealthKitManager`
    (full read-set + authorization only — no reads/baseline yet); `HealthPrimerView` (primer →
    system Health sheet); Today card Connect rewired to the primer (old "Coming Soon" alert
    removed). Readiness = raw signals, NO score (Option A); read-only, nothing stored, no schema.
    LOCKED spec in `docs/features/healthkit.md`. Device/simulator sign-off (permission sheet fires,
    Allow/Deny/Cancel handled) is a MANUAL step the gate cannot prove.
  - **Stage 2 (next):** reads/queries + 60d/median/14d baseline; front-triad card + Readiness
    detail screen with the four missing-data states; Settings entry.
  - **Future — readiness score (composite):** blend sleep + HRV + resting-HR into ONE headline
    shown ABOVE the raw signals (never replacing them); publish the formula in-app (viewable under
    Show more). Layered principle: signals stay permanent, the score is a layer above.
  - **Future — LLM readiness verdict:** an agent that reads all pulled Health signals and gives a
    plain-language pre-training verdict (a Phase 5 agent-layer item); a placeholder card ships in
    Phase 2 where the verdict will land.
- "FitLog v2 — Phase 2b (Routines/Templates + Voice notes)".
- "FitLog v2 — Phase 3 (Security & Backup)": Face ID, Google Drive backup. (Parallelizable, low-UI.)
- "FitLog v2 — Phase 4 (Schema expansions)": explicit load-type, custom exercises. One at a time, full migration care.
- "FitLog v2 — Phase 5 (Agent layer)": tool-layer first, then logging skill, coaching skill, app-control skill, hybrid runtime. Split into 5.x sub-sessions as needed.
  - **PRIORITY — LLM note analysis (the real metric #5).** A dedicated note-analysis agent/skill that uses an LLM to read free-text session notes, perform genuine sentiment/theme analysis, and correlate notes with performance (volume, e1RM, density, RIR). This SUPERSEDES the interim shipped in Phase 1: Analytics metric #5 (note↔performance) currently ships as a **simple manual pairing** (finished noted sessions + their volume, user spots patterns — no computer judgment). The LLM version is the proper implementation and should be a priority item when Phase 5 begins. WHY interim-only now: real free-text analysis is an LLM job; an on-device keyword/sentiment pass would be crude and throwaway.

## Workflow hardening (candidate — Phase 2 close or a between-phase pass)

Not tied to a feature phase; action at Phase 2 close or in a between-phase pass.

- **Data-safety rule → deterministic HOOK.**
  - **What:** a Claude Code hook (`PreToolUse` or `Stop`) that **BLOCKS** edits/writes to
    SwiftData schema / `@Model` / migration files **unless a JSON data-export backup AND
    a migration simulation have been confirmed** for that change.
  - **Why:** the standing rule — *"no schema change to device without migration sim + JSON
    backup"* (CLAUDE.md Data safety) — currently lives only as an **advisory** instruction
    that must be re-added to each prompt by hand. Per Anthropic Claude Code guidance,
    prompt/CLAUDE.md instructions are advisory, but **hooks are DETERMINISTIC and
    guaranteed to fire**. This rule was born from an earlier data-loss incident, so it
    warrants a hook that makes the landmine impossible to forget.
  - **Caveats:** the hook is **CODE** — design it through its own design-gate and run it
    through `/gate`. **Scope it narrowly** to the specific schema/model/migration files
    (e.g. `Data/FitLogSchema.swift`, `Models/*.swift` that are `@Model`, any migration
    plan) so it does **NOT** false-positive on unrelated edits.

## Known bugs / to investigate — post Phase 2

Investigate after Phase 2. Do NOT bundle into Phase 2 cleanup or notifications.

- **(Unconfirmed) Screen does not auto-lock while the app is open.**
  - **Symptom:** reported that the iPhone screen sometimes stays awake / does not
    auto-lock while FitLog is open. **Inconsistent** — sometimes locks normally, sometimes
    stays on; observed both during workouts and on the Today screen. Not yet pinned to a
    specific screen or state.
  - **Likely-but-unconfirmed cause:** a `UIApplication.shared.isIdleTimerDisabled = true`
    (or a SwiftUI equivalent) that is set but not reliably reset — e.g. enabled for the
    rest timer / active workout but not re-enabled when the timer ends, the workout
    finishes, or the view disappears, so it **leaks for the session**.
  - **RULE OUT FIRST — debugger confound:** iOS keeps the screen awake whenever a debugger
    is attached (running from Xcode). Before treating this as an app bug, **reproduce on a
    NORMAL launch** (tapped from the home screen, NOT run via Xcode). If it only happens
    under Xcode, it is **not a bug**.
  - **Handling:** **investigate-only FIRST** — locate every idle-timer / keep-awake set and
    confirm each has a matching reset on end/disappear; establish root cause; THEN decide
    on a fix. Unrelated to Phase 2 cleanup and to notifications.
