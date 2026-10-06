# Roadmap & status

Authoritative reference for current phase, v1 build status, scope, and the v2
phase sequence. CLAUDE.md's CURRENT PHASE line points here.

## Current phase

**CURRENT PHASE: v2 Phase 5 (Agent layer) — sub-phase 5.3 (Command layer + write tools) is ✅ CLOSED (2026-09-19); Family 4 (routines + custom-exercise agent writes — the RoutineFormatting→VariationFormatting rehome then B1–B4) is now COMPLETE (2026-09-19, HEAD 3b57617, 869/60), tracked as sub-phase 5.3b. **NEXT — the operator's sequence (set 2026-09-30, supersedes the earlier "5.4 is next"):** unique routine names (LOCKED #13) ✅ BUILT + gated + DEVICE-VERIFIED 2026-10-02 → unique custom-exercise names + one shared name rule (LOCKED #13 matching amended) ✅ BUILT + gated + DEVICE-VERIFIED 2026-10-02 → Issue 1 steps 2–3 ✅ BUILT + gated + DEVICE-VERIFIED 2026-10-04 (Issue 1 complete) → Slice 1 Coach error experience ✅ BUILT + gated + DEVICE-VERIFIED 2026-10-04 → Slice 2 copy resume (Continue copy + Skip this set) ✅ BUILT + gated 2026-10-04 + DEVICE-VERIFIED 2026-10-05 → UI-test isolation ✅ BUILT + gated 2026-10-04 → Slice 3 copy status ✅ BUILT + gated 2026-10-04 + DEVICE-VERIFIED 2026-10-05 (known issue: a stale copy card can double a set — HIGH follow-up (y)) → the simulator-only rule for UI-test launch arguments ✅ BUILT + gated + DEVICE-VERIFIED 2026-10-05 → docs restructure R1 ✅ DONE 2026-10-05 (the instruction files made true; ui-reviewer learned the load-model exception) → the design session's procedures moved into repo commands ✅ DONE 2026-10-05 (/plant, /capture, extended /stage, /context-check, /split-concerns) → the Writer moved to a fresh session ✅ 2026-10-05 → the new design-session instructions ✅ 2026-10-05 → the "gate tidy" slice ✅ DONE 2026-10-05 (the gate's instructions and scripts made true; the schema safety check now runs every migration test) → the gate-speed slice ✅ BUILT + PROVEN 2026-10-05 (checkers side by side; text checks during the UI tests; the proving gate PASSED in 16 min 43 s against the 23 min 15 s baseline) → docs restructure R2a ✅ DONE 2026-10-05 (one shape for every feature doc, current truth only) → docs restructure R2b ✅ DONE 2026-10-05 (agent-layer.md current truth only, locks A1–A48) → the finished-workout gap closed ✅ BUILT + gated 2026-10-05 (set writes target only the active workout; follow-up (aj)) → its Tier-2 device check ✅ DONE 2026-10-05 → docs restructure R3 ✅ DONE 2026-10-05 (coach.md current truth only, locks C1–C19) → R4 part 1 ✅ DONE 2026-10-05 (stale doc lines corrected) → **R4 part 2 — slim the roadmap and device-signoff records — NEXT** → R4 part 3 — /brief and the /stage two-commit pattern → a batch of user-visible bugs → R4 parts 4–5 — the remaining docs' locked decisions, drift checks → investigate making confirmed actions visible to Coach (promoted) → exercise aliases → the destructive-red discard card + the HistoryView RIR placeholder → the cancelled-row summary → edit finished sessions → copy-time overrides → the load-model screenshot suite → bodyweight read + delete → THEN Phase 5.4 (Apple Health tools), pending a fresh design + Claude Code session pair. 5.3 close baseline: 807 unit / 60 UI, gate reliably green. (History of the sub-phase, for the record: write tools Slices 1–2 done; Slice 3 Families 1–2 (set writes + session lifecycle) done; Family 3 (notes + bodyweight) COMPLETE; the Family-1 set-id blocker + bodyweight soft caution shipped (2026-09-13), and two on-device bug fixes shipped (2026-09-14: logger resume-seed from the store; bodyweight-added same-family edit) — both RE-TESTED PASS on device; Bug C (an agent-just-logged set not targetable) and Bug D (an agent-written note saved under a mismatched variationKey, so invisible in the logger) are both CLOSED and VERIFIED ON-DEVICE (2026-09-15: the set tools + block header + system prompt now name the active-session block as the set-id source, coach-scope-9; write_exercise_note's variationKey now sourced from the block's bracketed [variationKey], not the finished-only get_session_detail), and the throwaway PROBE-C diagnostic is REMOVED — all agent write-path bugs surfaced by on-device testing (A, B, C, D) are fixed and verified; the Bug-C/D root class (a model-supplied key → failed/invisible write) is now CLOSED by server-side variationKey resolve-and-snap for notes (2026-09-16, notes-only — the set-id verify half was already satisfied); the agent DISCARD capability shipped (2026-09-16: `discard_session`, confirmable ACTIVE-only hard delete with an irreversible card), and the SOFT empty-workout-finish rule shipped (2026-09-16: a zero-set finish offers finish-anyway or discard on the agent + both UI finish paths, shared isSessionEmpty), and its Tier-1 dark sim sign-off is DONE (5 captures) — the discard + empty-finish item is now FULLY CLOSED; and the agent session-card date copy bug (raw ISO → SessionFormatting.dateLabel) surfaced by that capture is fixed, with its Tier-1 screenshots re-captured (date-fix loop fully closed); the "dead lift" resolver papercut is fixed (2026-09-16: a joined-exact match layer so spaced/cased names resolve, + the stale-comment tidy); and finish_session gained an optional text-only session note (2026-09-16, shape b — reuses the bundled overload) — the session-lifecycle agent story (start/finish/finish-with-note/discard/empty-finish) is now COMPLETE (802/58, finish-with-note Tier-1 capture pending); the dev toolchain bumped to Xcode 27, whose stricter Swift concurrency broke the test target — fixed (2026-09-17: the 10 LLMProvider mock actors → @MainActor final classes, test-target only, committed alone); and the variation-sync build (Issues 2+3: populate attributes on agent sets + seed the logger variation) is DONE (2026-09-17, committed with its live plant-and-catch finally observed on the fixed toolchain) — the Xcode-update detour is fully resolved (807/58); and the finish-with-note Tier-1 capture is DONE (2026-09-18: seam -uitestCoachFinishNoteProposal + dark screenshot coach-proposal-05, the one owed shot cleared) together with a de-flake of the 2 Xcode-27 UI-smoke tests that BROKEN'd that capture's first gate (test-only: hittable-based scroll + raised waits, verified 3x full-suite green) — anchor now 807/59; and the -uitestClean state-bleed is FIXED (2026-09-18: the clean handler now purges Routine + RoutineExercise so DiscardWorkoutUITests no longer reds on a back-to-back non-erased run — proven by a live plant-and-catch + both back-to-back runs green; anchor 807/60) — BUT that work surfaced that the Xcode-27 full-suite load flakiness is a PATTERN across the Coach screenshot suite (more tests intermittently red, all flaky/non-deterministic), so a gate can still randomly red. the one-pass Coach/screenshot UI-test hardening is DONE (2026-09-18: shared stableWindowFrame guard + promoted scrollUntilHittable + UITestWait timeout constants, test-target only; the gate is now reliably green under load — proven by 3 consecutive back-to-back full-suite runs, 0 failures, anchor 807/60). the Phase 5.3 Tier-2 device sign-off is now COMPLETE (2026-09-18: the device-signoff.md "## Phase 5.3" section is FULLY TICKED — the 7 by-reference ticks + the 4 remaining 5.3 checks (delete_set, finish-with-note, discard_session, variation-sync subtitle strand) + the carried Phase-5.2 Build 8a trio all verified on a physical iPhone 16 Pro Max, iOS 26.6). The HARD Tier-2 close blocker is CLEARED. The Xcode-27 UI-smoke gate flakiness is now FIXED at its root and CLOSED (2026-09-19: `-collect-test-diagnostics never` disables the post-failure simctl-diagnose 600s stall that starved the sibling worker into a cascade; plus a central safe-area guard-gap fix (isPlausibleArea), the testAllExerciseStates skip-list, the -uitestClean AgentTurn/AgentMemory purge, and a case-insensitive AppIntents matcher — verified under the gate's EXACT 2-worker config with zero 600s stalls, then the gate itself HEALTHY/CONSISTENT 807/60). 5.3 CLOSE-OUT remaining: only the phase-close ceremony (final docs sweep + the fresh session-pair swap for Family 4, the next phase); Issue 1 (ask variation dimensions up front) is carried to the next phase; Family 4 (routines + custom-exercise) shipped as sub-phase 5.3b (2026-09-19); the NEXT PHASE is 5.4 (Apple Health tools) [superseded 2026-09-30 by the operator sequence above].) CARRY-FORWARD (locked at 5.3 close): Family 4 (routines + custom-exercise agent writes; first build = entryLabel rehome). Design/UX: Issue 1 (agent asks required variation dimensions up front); destructive-red discard card visual; exercise aliases/nicknames; delete_bodyweight_entry (needs a bodyweight read tool first). Maintainability/cleanup: activeExerciseNames cap-at-2 drift; AgentToolRegistry hand-rolled notation → SetFormatting; load-model-04d stale screenshot (accepted exception, reopen condition recorded); GoldenSetScreenshotTests:34 latent scroll site. Plus the Xcode-27 watch-list (next-phase pre-flight, logged in the detailed block below).** Sub-phase 5.1 (Foundations + note analysis) is done; **5.2 (Conversational read + learning loop) is feature-and-docs COMPLETE (2026-08-30) but NOT fully DONE — ONE Tier-2 device sign-off is outstanding: Build 8a (input-field-clear on the on-screen keyboard, `docs/device-signoff.md`), which only a physical device can prove.** 5.3 design may proceed in parallel, but 5.2 is not ticked fully DONE until the operator verifies 8a. The 5.3 design session opens against the seed under the Phase-5 entry below (the two open prompt-adherence findings, the ontology candidate, the Agent/ force-unwrap-coverage question, and write-cases needing fixture reset). (Phase 4 Schema expansions closed 2026-08-10 — see the phase sequence below; its CLOSE SUMMARY + carried-forward items are indexed under the Phase 4 entry + "Known bugs / to investigate". Phase 3 Security & Backup closed 2026-08-08; Phase 2's own carried-forward items remain indexed in their section further down.)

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
- "FitLog v2 — Phase 2 (HealthKit + Notifications)": ✅ DONE (2026-07-28). **HealthKit
  readiness** (Stages 1–5: plumbing/entitlement/auth/primer → reads + 60d/median/14d baseline
  → front-triad Today card → Readiness detail screen → Settings "Apple Health" entry;
  raw-signals/no-score Option A, read-only, nothing stored, no schema). **Notifications**
  (rest-done alert with foreground Option A suppression, permission moved to workout-start,
  `didReceive` tap routing to the active workout, and a foreground haptic + rest-card pulse at
  the countdown zero-crossing). Also fixed a black-screen-after-discard navigation bug and
  refreshed the committed screenshots. LOCKED decisions in `docs/features/healthkit.md` (#1–9)
  and `docs/features/notifications.md` (#1–8). Final baselines: **176 unit tests, 18 UI smoke**;
  gate **verify-fitlog HEALTHY + ui-reviewer CONSISTENT (PASS)**. Carried-forward/open items are
  indexed in the "Phase 2 carried-forward / open items" section below.
  - **Future — readiness score (composite):** blend sleep + HRV + resting-HR into ONE headline
    shown ABOVE the raw signals (never replacing them); publish the formula in-app (viewable under
    Show more). Layered principle: signals stay permanent, the score is a layer above.
  - **Future — LLM readiness verdict:** an agent that reads all pulled Health signals and gives a
    plain-language pre-training verdict (a Phase 5 agent-layer item); a placeholder card already
    ships (Stage 4 detail screen) where the verdict will land.
- "FitLog v2 — Phase 2b (Routines/Templates + Voice notes)": ✅ DONE (2026-08-03). **Voice notes**
  shipped — per-variation (schema v6) + session-level (schema v7) capture, on-device transcription,
  and inline playback (`docs/features/voice-notes.md`). **Routines** shipped — schema v8
  (`Routine` + `RoutineExercise`, lightweight migration + committed `store-v7.sqlite` fixture +
  `RoutineMigrationTests`); Build 1 = CRUD screen pushed from Settings; Build 2 = start-from-routine
  via a transient `RoutineQueueEntry` queue through the `selectExercise` choke point (not persisted,
  guide-not-lock) with a variation-aware "Next in routine" advance cue; LOCKED decisions in
  `docs/features/routines.md` (#1–#12). Both device-signed (`docs/device-signoff.md` Phase 2b).
  **Final baselines: 205 unit tests, 24 UI smoke, 0 build warnings, gate green** (verify-fitlog HEALTHY
  + ui-reviewer CONSISTENT). The session also cleared, beyond the two features: the gate-commit-guard
  **docs-only auto-exemption** (`.claude/hooks/gate-commit-guard.sh`), **security review #5**
  (voice-note file-handling, recorded in `docs/security.md`), and **four cleanup fixes** — the
  `VoiceNoteStore` filename-safety guard (review #5 finding #2), the Swift-6 capture warning at
  `VoiceNoteRecorder.swift:114`, the `analytics-04` screenshot recapture, and routing the
  `HistoryView` session-detail header through `SessionFormatting`. Three items carried into Phase 3
  (seeded below).
- "FitLog v2 — Phase 3 (Security & Backup)": ✅ DONE (2026-08-08). Face ID, cloud backup.
  **CLOSE SUMMARY (2026-08-08):**
  - **Security gate:** opt-in Face ID app-lock — restructured in C1 onto an opaque, touch-capturing
    `UIWindow` above the still-mounted app (superseding the original `ContentView` replacement gate; this
    also fixed the lock→unlock state loss and subsumed the privacy-cover→UIWindow migration) — plus
    `.complete` file-protection on `VoiceNotes/*.m4a`.
  - **Backup gate:** full LOCAL backup + restore (4.0 container package; restore-replace + mandatory
    pre-restore seatbelt; undo-from-snapshot with strictly-older pruning; audio playback) AND iCloud backup +
    restore (iCloud Documents, single-latest `.fitlogbackup`, download-gated restore (IC3), IC2
    upload-while-locked). Google Drive was investigated and REJECTED (OAuth verification burden); iCloud Drive
    is the cloud transport.
  - **CRUD-UX gate:** app-wide `ErrorReporter` + a passive toast hosted in a UIWindow passthrough overlay (so
    it renders over sheets/covers); ~24 CRUD sites classified and swept onto catch-and-report (USER-DATA toast
    vs TRANSIENT quiet-log) — now the LOCKED CRUD-failure-surfacing convention in CLAUDE.md.
  - **Reported issues fixed:** C1 UIWindow lock (lock→unlock state loss + privacy-cover migration);
    bodyweight direct-edit signed-load; delete-set-in-logger; the "Import Workout Data does nothing"
    file-importer bug (two `.fileImporter`s on one view → one mode-keyed importer); local-vs-iCloud Settings
    wording (On-This-Device / iCloud subheaders + "Restore from a File" rename).
  - **Gate harness repaired:** verify-fitlog long steps carry 600000ms timeouts; a stalled subagent =
    INCOMPLETE (never a silent inline PASS). **Two-tier sign-off (Tier-1 simulator / Tier-2 device) ADOPTED.**
  - **Final baselines:** 285 unit tests, 26 UI smoke, 0 build warnings, gate green (verify-fitlog HEALTHY +
    ui-reviewer CONSISTENT). ALL Phase 3 device sign-offs (C1, Backup B2, iCloud A+B) operator-confirmed on a
    physical device (`docs/device-signoff.md` → Phase 3; `docs/decisions.md` 2026-08-08).
  - **CARRIED FORWARD to Phase 4+ (NOT Phase 3 blockers — logged, kept visible in "Known bugs / to
    investigate" + below):** (a) History overscroll flicker (calendar open) — OPEN/unresolved, THREE
    root-cause theories disproven; next attempt MUST start from an empirical repro (instrumented sim /
    operator device), candidate = nav large-title collapse × calendar (UNCONFIRMED; not reproducible in the
    sim panel — sub-second bounce, non-ProMotion) — `docs/decisions.md` 2026-08-08. (b) Release-entitlement
    reconcile (Release config lacks the iCloud keys Debug has — Phase-5 release-prep, operator Xcode-GUI task).
    (c) Transcription streaming fix (`SFSpeechAudioBufferRecognitionRequest` during recording; parked proper
    fix; on-device-only #8 stays LOCKED). (d) analytics-07/08 shared-frame (the distinct committed
    analytics-08 re-converges on a full regen without an app-layout/seed change — optional, low-stakes).
    (e) Minor untested [T1]/edge sign-off items in `docs/device-signoff.md` (audio-off restore, storage-full,
    etc.) — non-blocking.

  **HISTORICAL (during-phase detail, retained):** the SECURITY gate was ✅ COMPLETE (device-signed 2026-08-04, build `0a5b633`) and the
  CRUD-failure UX gate is ✅ COMPLETE (device-signed 2026-08-06, debug scaffold removed — see item 3 +
  `docs/decisions.md` 2026-08-06 CRUD-UX CLOSE). The iCloud cloud-backup layer is now BUILT — iCloud Build A
  (backup, `2f12142`) + Build B (restore, 2026-08-07) ship "Back up to iCloud" + "Restore from iCloud" over
  iCloud Documents (the paid Apple Developer account + container are now provisioned). LOCAL backup+restore
  was already complete/device-signed; Google Drive was REJECTED (OAuth burden); iCloud Drive is the cloud
  transport. **The Phase 3 [T2] device sign-offs are now ✅ COMPLETE (operator-confirmed on a physical
  device, 2026-08-08):** C1 (Face ID UIWindow lock — all 6 items), Backup B2 local restore-replace, and
  iCloud A+B (combined back-up→restore round-trip incl. audio round-trip, seatbelt, IC2 upload-while-locked,
  unavailable + no-backup-found) — see `docs/device-signoff.md` and `docs/decisions.md` 2026-08-08. **Phase 3
  close is no longer gated on device sign-offs.** The only remaining pre-Release item is the logged
  Release-entitlement reconcile (Debug has the iCloud entitlement; the Release config's entitlements file does
  not — a Phase-5 release-prep operator task, `docs/decisions.md` 2026-08-07), which does NOT block the Phase 3
  close. Code + Tier-1 + the [T2] device pass are all done; the Backup gate is feature-complete.
  **Security gate shipped + device-signed:** (Build 1) `.complete` file protection on `VoiceNotes/*.m4a`;
  (Build 2a) the notification-route compare-and-consume fix; (Build 2b) the opt-in Face ID app-lock —
  LocalAuthentication (`.deviceOwnerAuthentication`) gating the whole app (cold launch + background-return
  past a 60s in-memory grace), replacement gate at the `ContentView` root seam, app-switcher privacy cover,
  Settings Security toggle (auth-gated enable/disable), `NSFaceIDUsageDescription`. LOCKED spec in
  `docs/features/app-lock.md`; all Phase 3 Security sign-off items ticked in `docs/device-signoff.md`.
  **Two Security deferrals (follow-ups, NOT Phase 3 carries):** (i) the SwiftData **store-at-rest**
  protection class stays at container-default `CompleteUntilFirstUserAuthentication` — raising it is
  deferred (store held open; write-while-locked paths); (ii) the **app-switcher privacy cover** (a
  `ContentView` ZStack) cannot cover a presented `.fullScreenCover`/`.sheet` in the snapshot during the
  60s grace — moot while locked; fully closing needs a separate high-level `UIWindow` privacy screen.
  **(ii) is now ✅ RESOLVED by C1 (2026-08-07): the cover moved into a high-level opaque `UIWindow`; see
  `docs/features/app-lock.md`.** (i) remains deferred; see `docs/security.md` → "Deferred hardening". Remaining Phase 3 work: **Google Drive backup** + the 3
  carried items below.
  - **1. File-protection hardening (from security review #5, finding #3, Med) — ✅ RESOLVED
    (2026-08-03).** `VoiceNotes/*.m4a` are now written with `.complete` file protection
    (unreadable/unwritable while the device is locked), via the centralized `VoiceNoteStore` write
    funnel + an idempotent launch re-protect pass; device sign-off pending (`docs/device-signoff.md`
    → Phase 3). This was the app-gate-independent FS-class part (the Face ID app-gate does NOT raise
    the FS protection class). See `docs/security.md` → review #5, #3a + decisions.md 2026-08-03.
    **NEW deferred (raised at this gate):** the **SwiftData store file** stays at the container-default
    `CompleteUntilFirstUserAuthentication` — raising it is riskier (store held open; write-while-locked
    paths) and is DEFERRED, not dropped (this gate was `.m4a`-only). See `docs/security.md` → "Deferred
    hardening — SwiftData store file protection".
  - **2. Backup-inclusion decisions (OPEN design gate — one gate, three payloads):** decide at the
    Phase 3 backup gate whether each of **(a) voice audio `.m4a`**, **(b) Routines**
    (`Routine`/`RoutineExercise`), and **(c) Settings values** belongs in the backup. All three are
    currently **OUT** (backup scope = finished-log history only: `status == "finished"` sessions +
    their sets/notes). For audio: include = survives restore, exclude = device-local by design (set
    `isExcludedFromBackup` for the iCloud/Finder device-backup channel). Pairs with the cloud-backup
    format work — and note `BackupService`'s payload format `schemaVersion "3.0"` is being
    reconsidered in this phase. **Backup-gate status (2026-08-07):** LOCAL backup+restore complete +
    device-signed; Google Drive REJECTED; the iCloud cloud layer is BUILT — Build A (backup, `2f12142`) +
    Build B (restore) over iCloud Documents (`.fitlogbackup` package, single-latest, IC3 download-gate,
    reuses exportContainer/restoreReplace verbatim). Remaining: the combined iCloud device round-trip
    (Tier-2, `docs/device-signoff.md` → iCloud A & B) + the Release-entitlement reconcile. See
    `docs/decisions.md` 2026-08-07 (iCloud Build A & B) and `docs/security.md` → review #5, #3.
  - **3. App-wide CRUD-failure UX — ✅ COMPLETE (gate CLOSED 2026-08-06, device-signed).** Shipped:
    `ErrorReporter` + a passive toast (Build 1, `ed42656`); every silent-`try?` CRUD site swept onto it per
    the USER-DATA-vs-TRANSIENT classification rule (Build 2, `84d50e1`); the toast re-hosted in its own
    UIWindow passthrough host so it renders OVER `.sheet`/`.fullScreenCover`s (Build 3, `b8e4796`). Device
    sign-off complete (toast over cover + sheet + bare tab, ~3s auto-dismiss, tap-through, NOT over the Face
    ID lock/privacy cover — `docs/device-signoff.md` Phase 3 CRUD Build-3, all items ticked). The `#if DEBUG`
    eyeball scaffold (`78a1d45` + `0eb0b65`) has been REMOVED in the cleanup build. The classification rule
    is now the LOCKED CRUD-failure-surfacing convention in CLAUDE.md. See `docs/decisions.md` 2026-08-06
    (CRUD-UX CLOSE + Builds 1–3) and `docs/features/settings-export.md` "Error surfacing".
  - **RESOLVED this session (not a carry):** the `url(forFilename:)` UUID-shape filename guard
    (review #5, finding #2, Low) — added 2026-08-02, `VoiceNoteStore.isValidAudioFilename`. See
    `docs/security.md` → review #5, #2 (marked RESOLVED).
  - **Hygiene candidate (unscheduled — NOT one of the 3 carries): docs staleness/consistency audit.**
    A read-only, investigation-style pass over the docs tree. **GOAL: find DRIFT, not trim length.**
    Check specifically: (a) does any `docs/features/*.md` claim behavior the code no longer has;
    (b) do any two docs (or a doc vs CLAUDE.md) contradict each other; (c) is CLAUDE.md's routing
    table complete and correct (every feature doc mapped, no dead rows). **Explicitly NOT a goal:**
    shortening `docs/decisions.md` or any file for size. `decisions.md` is an **append-only
    chronological log**; its completeness — including reverted/rejected approaches WITH reasons — is
    load-bearing and MUST stay intact (trimming it would cause re-litigation of settled calls). The
    docs tree (~290 KB) is well within context budget; **SIZE IS NOT A PROBLEM and is NOT the trigger**
    — staleness / time-since-last-review is. Optional ADDITIVE-only nicety, only if `decisions.md` ever
    becomes hard to NAVIGATE (not "too big"): a top-of-file index (date → one-line title → anchor) that
    touches no existing entry. Slot when convenient in Phase 3/4; unscheduled.
  - **Candidate track (unscheduled — NOT a Phase 3 carry): voice-notes touch-up.** Two device-surfaced
    voice-notes items logged during Phase 3 (Phase 2b / voice-notes items): (a) **transcription
    completeness — ✅ INVESTIGATED + RESOLVED-as-understood 2026-08-05.** Confirmed root cause: on-device
    `SFSpeechURLRecognitionRequest` segments the saved file on silence and returns a last-segment-only
    final → long/paused notes transcribe truncated/empty. Accepted as best-effort (audio is the reliable
    artifact); the proper fix is PARKED below. (b) **playback for logged notes — ✅ SHIPPED 2026-08-05**
    (read-only playback in the shared `SessionDetailView`, commit `ef61956`). See
    `docs/features/voice-notes.md` + `docs/decisions.md` 2026-08-05.
  - **PARKED future item (unscheduled — its own focused effort): streaming voice-note transcription.**
    Replace the after-the-fact file recognition with LIVE transcription via
    `SFSpeechAudioBufferRecognitionRequest` fed from an `AVAudioEngine` tap DURING recording (accumulate
    the transcript live) — Apple's supported path for continuous/long-form dictation, which avoids the
    file-segmentation truncation that makes long/paused notes transcribe incompletely today. Scope:
    a real recorder rework (recording + recognition become coupled — engine-tap / lifecycle /
    interruption / permission handling); build deliberately, not as a quick patch. Stays ON-DEVICE
    (LOCKED decision #8 — server recognition is NOT adopted). See `docs/features/voice-notes.md`
    ("Transcription behavior & limitation") + `docs/decisions.md` 2026-08-05.
  - **Entering Phase 3 (next-session seed):** Phase 3 = Security & Backup (Face ID, Google Drive
    backup). Starts CLEAN — no incidental cleanup tax carried in. First decisions likely: the
    **backup-inclusion gate** (audio / routines / settings — item 2) and **file-protection
    hardening** (item 1, pairs with the Face ID gate). Parked pre-Phase-3 fact: `BackupService`'s
    payload format `schemaVersion "3.0"` is being reconsidered in this phase, so treat the JSON
    payload shape as in-flux, not fixed.
- "FitLog v2 — Phase 4 (Schema expansions)": ✅ DONE (2026-08-10). Explicit load-type + custom exercises, one concern per build, full migration care.
  **CLOSE SUMMARY (2026-08-10):**
  - **Build 0** — backup coupling guard (a test fails when a `@Model` gains a field its backup DTO lacks) + an informational `fitLogStoreSchemaVersion` stamp. No schema change. This guard then correctly forced DTO updates in every later schema-touching build.
  - **Real-device v8 fixture capture** — the operator's actual training history checkpointed via the sqlite3 CLI (never opened through SwiftData) and staged as `store-v8.sqlite`; the only realistic v8 fixture.
  - **Build 1** — explicit load mode, **schema v9**: `WorkoutSet.loadMode`/`stackPosition`/`bandLabel`, the `LoadMode` enum + `resolveLoadMode`, a guarded v8→v9 backfill, `SetBackup` extended (restore-resolves), and metrics per mode. Model-only. Proven against the real `store-v8.sqlite` (67 external / 56 bodyweight / 12 added).
  - **Build 2** — bundled catalog moved from a hardcoded Swift array to a versioned JSON asset (`Resources/exercise-catalog.json`, `catalogVersion`). Lossless; fold-ins = catalog-derived bench default + `LoadMode`→`LoadEntryStyle` rename.
  - **Build 3a** — custom exercises: `CustomExercise` `@Model` (**schema v10**) + merged catalog, dimension-freeze, delete-vs-archive, `custom_<uuid>` ids, backup DTO, derived `store-v9.sqlite` fixture. No UI.
  - **Build 3b** — stack/band load kinds reachable: the four-value `LoadKind` vocabulary, `resolveLoadMode` branches, the write-path normalizer, loadKind-freeze. No schema change, no UI.
  - **Build 3c** — custom-exercise CRUD UI (Settings → Exercises): management list + add/edit with plain-language load kinds, frozen fields shown-disabled, delete-vs-archive.
  - **Build 3d** — stack/band ENTRY in the logger, closing a reachable DATA-LOSS path from 3c (a stack/band exercise fell into the bodyweight control and its input was discarded on save). Entry style keys off `loadKind`; stack stepper + band free-text with quick-pick chips; notation for all six modes; the excluded-volume note surfaces at every session-total site.
  - **Build 3e** — loadType/loadKind audit sweep: enumerated every `loadType` read, re-keyed the load-semantics ones onto `loadKind` (incl. two in the METRICS layer), added the loadType-vs-loadKind STANDING RULE + `LoadKindAuditTests`.
  - **Final baselines: 374 unit tests, 28 UI smoke, 0 build warnings, gate green** (verify-fitlog HEALTHY + ui-reviewer CONSISTENT). Schema at **v10**. The **v8→v10 device migration is operator-confirmed on a physical iPhone** (`docs/device-signoff.md` → Phase 4). LOCKED decisions in `docs/features/load-model.md` + `docs/features/exercise-catalog.md`; full per-build detail in `docs/decisions.md`.
  - **CARRIED FORWARD to Phase 5+ (NOT blockers — kept visible in "Known bugs / to investigate"):** (a) History calendar flicker (PARKED 2026-08-10 — four theories disproven, mechanism measured as a one-row height squeeze proposed by the parent scroll layout; reopen condition + front-runner in `docs/decisions.md` 2026-08-10); (b) Release-entitlement reconcile (Release config lacks the iCloud keys Debug has — release-prep, operator Xcode-GUI task); (c) transcription streaming fix (`SFSpeechAudioBufferRecognitionRequest` during recording; on-device-only #8 stays LOCKED); (d) analytics-07/08 shared-frame; (e) minor untested [T1]/edge device-signoff items.
  - **NEW carried items (Phase 4):** (f) **exercise-library expansion** — growing the bundled catalog past six is now a **DATA task** (edit `Resources/exercise-catalog.json`, bump `catalogVersion`); NO code change and NO migration. Needed before public release. (g) **store-v8/v9 fixture re-decision** — the committed `store-v8.sqlite`/`store-v9.sqlite` fixtures contain the operator's REAL personal training data; if the repo is ever made public this is a deliberate re-decision point (scrub / synthesize / exclude).
- "FitLog v2 — Phase 5 (Agent layer)": **IN PROGRESS — 5.1 done; 5.2 feature/docs COMPLETE (one Tier-2
  outstanding); 5.3 (command layer + write tools) ✅ CLOSED 2026-09-19; 5.3b (Family 4 — routines + custom-exercise agent writes) COMPLETE 2026-09-19, Tier-2 device sign-off COMPLETE 2026-09-19 → 5.3b DONE; 5.3c (Coach multi-step continuation + faithful copy + orchestration, Issue A) ✅ CLOSED 2026-09-24, Tier-2 device sign-off COMPLETE — Coach self-drove a multi-step copy end to end on device with no nudges, across exercise boundaries and shared-reps sets, faithful (grips/warmup/RIR), consent invariant verified intact; shipped across d57a055 (continuation) / 59c98e3 (ACT-starter fix + L15) / 3a14736 (code-built ledger + read-parity) / 5a07b10 (orchestration — settle render-gap + coach-scope-11 defer). Three device follow-ups carried (not defects, not blocking): (a) relative-date anchor for 'yesterday' — ✅ BUILT + gated 2026-09-24, ✅ DEVICE-VERIFIED 2026-09-25, (b) write-card variation/setKind/RIR detail + (d) copy start-card summary — ✅ BUILT + gated 2026-09-25, ✅ DEVICE-VERIFIED 2026-09-25 (orphaned coach-14 screenshot removed), (c) confirmed-card legibility — ✅ BUILT + gated 2026-09-25 (confirmed half only: the confirmed row now carries its summary inline; CANCELLED half DEFERRED — needs the removal-semantics invariant its own investigation; device-verification pending). Copy-target validation (the ledger corrects a copy continuation's diverging log_set args; device sent RIR 0 for a no-RIR warmup) — ✅ BUILT + gated 2026-09-26, device-verification pending (pre-existing data caveat: earlier copies may have written RIR 0 onto nil-RIR sets; finished sessions can't be edited). One write proposal per copy turn (cap; device batched 6 dips → 7 dips/0 squats) — ✅ BUILT + gated 2026-09-27, device-verification pending (residual: a copy step may still end `.degraded` after burning rounds; the model's stale "don't confirm" prose is a known unreconciled artifact). log_set rir schema made nullable + omit-guidance (the ROOT cause of the model sending RIR 0 for nil-RIR sets; applies to all log_set calls) — ✅ BUILT + gated 2026-09-27, device-verification pending (copy signal's omit instruction retained pending device proof, to be removed after; stale-prose-vs-correction ordering still unreconciled). 5.4 (Apple Health tools) is NEXT (← CURRENT).** Design AGREED at the 2026-08-10 design gate; **sub-phase 5.1 CORE
  COMPLETE (2026-08-18)** and **sub-phase 5.2 feature-and-docs COMPLETE (2026-08-30)** — Coach (read), the golden
  set + off-device harness + cost report, memory, and the gate/harness hardening all shipped (full item list in
  the 5.2 "Build order" below). **5.2 is NOT fully DONE: one Tier-2 device sign-off remains — Build 8a
  input-field-clear (`docs/device-signoff.md`).** The two open prompt-adherence findings + the ontology candidate
  are carried into the 5.3 seed. (`docs/features/agent-layer.md` = owner doc; the seven Phase 5 gate
  decisions are now its A7–A9, A28 and A43–A45; rejected approaches in `docs/decisions.md` 2026-08-10.) The agent is a SECOND CLIENT
  of the app (Ask = analyse data; Act = any app capability by instruction), cloud-only behind an
  `LLMProvider` protocol. Build proceeds in five sub-phases, ordered so each is independently useful
  and testable with the risky (write) work as late as possible:
  - **5.1 — Foundations + note analysis → CORE COMPLETE (2026-08-18); hardening deferred to 5.2. NOT
    DONE — six components remain.** BUILT: provider adapter (#1), agent loop (#2), tool registry + five
    read-only tools (#3), consent gate (#7), the embedded note-analysis surface on Analytics (#10,
    partial — one exercise at a time, promptVersion v2, markdown-rendered), degradation states (#13),
    turn log (#16); plus the debug Keychain key path and display-unit handling in the tool layer. Device
    sign-off COMPLETE for the shipped surface (real API turn on an iPhone 16 Pro Max: Keychain key
    survived restart, consent once, streaming, markdown, display units). CARRIED TO 5.2 (hardening):
    domain model (#4), vocabulary primer (#5 — value UNPROVEN: two live runs succeeded without it,
    one catching both planted mismatches; MEASURE, don't assume), remaining token-budget caps (#12),
    cost/quota control (#14), provider-capability declaration (#20), the rating control, and oversized-
    tool-result truncation in the loop. WHY 5.1 FIRST: it is the stated priority, it is read-only
    (nothing can be corrupted), and it proves the whole stack end-to-end before anything writes. WHY the
    turn log ships here: trace data cannot be collected retroactively. **Schema v11** — one new model
    (`AgentTurn`), model-add lightweight migration (v5/v8/v10 pattern). Full close: `docs/decisions.md`
    2026-08-18 (Phase 5.1 close) + `docs/archive/features/agent-layer-2026-10-05.md` "Phase 5.1 close".
  - **5.2 — Conversational read + learning loop.**
    - **Agent-first shell DESIGN GATE — ✅ LOCKED 2026-08-19.** FitLog **stays a tabbed app** (agent-first
      REJECTED): the agent gets ONE dedicated full-screen surface, **Coach**, presented as a full-screen
      COVER from a fifth tab slot (Today · History · Progress · **Stats** · Coach — Analytics renamed
      Stats), with **NO persistent agent bar** anywhere. **Start/stop workout stays on Today, unmoved**,
      and Coach is unreachable mid-workout in 5.2. **ONE permanent thread** (no new-conversation button;
      context is windowed-and-promoted, never summarised); the **AI note-analysis card moves off
      Analytics into Coach** in the SAME build that ships Coach's answered state, while Analytics metric
      #5 stays (LOCKED #3 unaffected). Full lock — L1–L20, the WHYs, and the rejected alternatives — in
      `docs/decisions.md` 2026-08-19; design of record in `docs/archive/features/agent-layer-2026-10-05.md` ("Agent surface
      (#10) — AS DESIGNED"); current rules in `docs/features/coach.md` C1–C6.
    - **Build order — ✅ SETTLED 2026-08-19** (the hardening-SCHEDULING half of the shell gate, which
      L1–L20 left open). This order was settled in the design session **before Build 1** and has driven
      every build since; it is recorded here because until now it lived only in chat — nine builds shipped
      against an order the repo did not hold. **Refreshed 2026-08-29 (Build D2)** to list every shipped
      build with its status, remove a duplicated item number and a second NEXT marker, and add the eight
      builds that were missing (7d, 7e, 8a, 8b, 9c, 9d, 9d-fix, 11d). Build NUMBERS are the original
      component-schedule labels, not strictly chronological.

      ✅ **Shipped:**
      1. **Loop bounds** — conversation window, tool-result truncation, history backstop (L20; #12 caps). ✅
      2a. **Coach shell** — fifth slot, full-screen cover, four starter categories. ✅
      2b. **Coach turn execution** — `live()` loop, ownership above the cover, consent. ✅
      2c. **Thread rendering + note-analysis card retirement** (L7). ✅
      3. **Rating control.** ✅
      4. **Cost and quota, client half** — computed spend, monthly allowance, hard local cap (#14). ✅
      5. **Domain model** (#4). ✅
      6. **Provider capabilities** (#20). ✅
      7a. **Note audio + ordering sweep.** ✅
      7b. **Tool breadth — routines and custom exercises.** ✅
      7c. **Tool breadth — PRs and settings inspection.** ✅
      7d. **Session dates in `get_training_summary`.** ✅
      7e. **Phonetic exercise matching** (LOCKED #6 — `ExerciseMatcher` + `resolve_exercise`). ✅
      8. **AgentMemory** (#17) — schema v12 (model + injection). ✅
      8a. **Input field resigned on send.** ✅
      8b. **Markdown tables in Coach.** ✅
      9a. **Memory UI** — Settings memory list + L14 (now coach.md C13) clear-conversation cutoff. ✅
      9b. **Memory proposal card** (L13, now coach.md C16 — the “Remember this?” card). ✅
      9c. **System prompt rewritten as one voice** (`coach-scope-6`). ✅
      9d. **Delete all agent data + retention pruning** (LOCKED #4). ✅
      9d-fix. **Memory survives delete-all** (reversal); spend-reset disclosed. ✅
      10a. **Coach scope prompt** (S1–S10, `coach-scope-1`). ✅
      10b. **Scope prompt revised** — health/injury answered, retrieve-first (P1/P2). ✅
      10c. **Answer-first ordering.** ✅
      10. **Feedback export** (#18) — rated turns leave the device as a readable file. ✅
      11. **Golden set** (#19) — the STRUCTURE, `#if DEBUG` on-demand runner. ✅
      11b. **Golden-set POPULATION** — 10 cases promoted from the 2026-08-27 export (`golden-set-2`). ✅
      11d. **Golden-set known-good describes the answer, not the process** (`golden-set-3`). ✅
      T1. **`docs/testing-the-agent.md`** — the golden-set test + model-comparison procedure (doc). ✅
      D1. **Docs** — corrected the store-schema version + stale status lines; indexed the decision log. ✅
      D2. **Docs** — moved duplicated sections to their owner docs; refreshed this build-order list. (this build) ✅

      ✅ **Completed (the former "remaining" tail — all shipped 2026-08-27→30):**
      11e. **Golden-set extension** — 18 cases, re-pinned to the 2026-08-29 device snapshot. ✅ SHIPPED (Build 11e).
      **Fixture reconciliation** — `store-v12.sqlite` captured from the held 2026-08-29 backup via the real
         `BackupService` restore-into-fresh, then checkpointed; cases + fixture now share ONE snapshot. ✅ SHIPPED.
      11c. **Model-swap harness** — off-device `#if DEBUG` XCTest over the REAL tools + a temp copy of store-v12,
         key-gated (skips without `OPENAI_API_KEY`). First live run 2026-08-30 (18/18 completed; 16 match / 2
         LOCKED-guard findings). ✅ SHIPPED (Build 11c).
      11c-report. **Model-swap comparison report** (`tools/agent-report`) — per-case tools/tokens/cost/duration +
         totals; per-model price table lives in the report (Build 6 untouched); Q10 stays a human read. ✅ SHIPPED.
      12. **Vocabulary primer** (#5) — **MEASURED don't-build.** The shipped phonetic matcher (Build 7e) already
         resolves all three dictation cases in the 2026-08-30 run, so a primer is redundant for the read scope. ✅
         DECIDED: do NOT build (reopen if 5.3 adds new vocabulary). See `docs/decisions.md` 2026-08-30 (item 5).
      **Harness cluster** — ✅ SHIPPED (Build 11f, 2026-08-30): `AgentMemoryProposal.firstFact` END-position;
         verify-fitlog 4a `Agent/` exclusion made explicit; VoiceNotesScreenshotTests hardening; `AnalyticsView` L2 comment.
      **Warm-cache warning decision** — ✅ RESOLVED (Build 11g, 2026-08-30): ENFORCE. verify-fitlog now runs a dedicated
         CLEAN `build-for-testing` warning-check (all targets, dedicated derivedDataPath, no test run) every gate —
         measured ~17s (~1.4% of gate) — and FAILS on any source warning; the warm "NOT MEASURED — nothing recompiled"
         concession is retired. The 0-warning rule is enforced, not aspirational. See `docs/decisions.md` 2026-08-30.
      **Phase close** — ✅ this build (2026-08-30): item 5 recorded, ontology logged as a 5.3 CANDIDATE, roadmap
         status set, and the 5.3 handoff seeded. **Phase 5.2 feature + docs work is COMPLETE.**
         **DEVICE SIGN-OFF (LOCKED phase-close rule): ONE Tier-2 item is OUTSTANDING and BLOCKS a full 5.2 DONE —
         Build 8a input-field-clear on the on-screen keyboard (`docs/device-signoff.md` → Phase 5.2 → Build 8a,
         still `[ ]`; the simulator clears the field correctly, so only a physical device proves the reported
         symptom). The Phase 5.2 device-signoff section is Build 8a ONLY (3 unticked [T2] checks — the field-clear,
         the cap-blocked re-focus, and the reopen-if-not-fixed condition); other 5.2 surfaces were Tier-1
         simulator-clearable or covered by the device-signed 5.1 surface. 8a is the sole outstanding blocker; 5.2
         is marked fully DONE only when the operator ticks it.** (Not "no Tier-2 items this phase" — there is one.)
      **Phase close** — docs, roadmap status, 5.3 handoff note.

      - **S9 (ordering fact, preserved):** the scope prompt (10a–10c) shipped BEFORE the golden set (11);
        changing the system prompt after storing known-good answers would stale every stored answer.
      - **BUILD-ORDER REVISION (2026-08-24, Build 9a): golden set (11) before feedback export (10).** The
        original order (settled at `245b3c0`) put feedback export first. Revised because three system-prompt
        revisions (10a/10b/10c) shipped with device confirmation but NO repeatable measurement, and Build 12's
        primer comparison has nowhere to run until the golden set exists — so the golden set is overdue. It
        does NOT depend on feedback export: its seed cases are already recorded in the archived coach.md (`docs/archive/features/coach-2026-10-05.md`) and it promotes
        rated turns that live on the device. Feedback export delivers the corpus to the design session, which
        is useful but not a prerequisite. Recorded as a revision with its reason (not a silent edit). See
        `docs/decisions.md` 2026-08-24 (Build 9a).
      - **BUILD-ORDER REVISION (2026-08-26, Build 10): feedback export ahead of golden-set POPULATION (11b).**
        The 9a revision put the golden-set STRUCTURE (Build 11) before feedback export — correct then, because
        the structure had to exist before export could populate it, and the structure could ship with six
        hand-carried cases needing no export. Build 11 shipped that structure (2026-08-25). Now feedback
        export (Build 10, 2026-08-26) comes BEFORE **11b (golden-set population)**, because 11b CONSUMES the
        export: the operator's other rated turns are device-only and `AgentTurn` is excluded from backup, so
        the export is the only path off the device to feed 11b. Not a reversal of 9a — 9a ordered structure
        vs export; this orders export vs POPULATION. Recorded as a revision with its reason (not a silent
        edit). See `docs/decisions.md` 2026-08-26 (Build 10).
      - **ORDERING CONSTRAINTS** (the sequence is not arbitrary; do not reshuffle):
        - **The rating control ships early (3) because rated turns need CALENDAR TIME to accumulate.**
          The golden set (11) is built from them and the primer measurement (12) is read against them.
          Every build before 3 was a build where nothing accumulated.
        - **The primer is LAST and may not be built.** Its value is UNPROVEN — two live runs succeeded
          without it. It cannot be measured before the golden set exists, and the golden set cannot be
          built before rated turns exist. The order is forced. Building it earlier means building it on
          assumption, which is what the 5.1 close warned against.
        - **The domain model (5) precedes tool breadth (7)** so the new tools are written ONCE against
          value types rather than ad-hoc JSON to be migrated later.
        - **Cost control (4) precedes real device use** — a permanent thread with free-text input has a
          completely different spend profile from one fixed card per visit.
      - **The primer measurement will be UNDERPOWERED, and that is recorded so a thin result reads as an
        honest verdict, not a failed measurement.** The operator expects roughly 24 rated turns, of which
        one is currently negative. Split across with-primer and without, that is about twelve comparisons
        — enough to see an obvious difference, not a subtle one. The measurement therefore has two
        available verdicts: obviously better, or no visible difference → do not build it. **Default is do
        not build.**
    - Then: agent surface (Q1, resolved by the gate above — Coach), session context, full breadth of
      read-only tools (history, PRs, trends, routines, custom exercises, settings inspection), multi-step
      tool calling exercised properly; agent memory, feedback export, golden set. **Q2 and Q9 are also now
      resolved** by the same gate (the conversation persists across restart with NO schema change, since
      one permanent thread needs no conversation id; and the agent MAY PROPOSE a memory that the user
      confirms). **Q3 (voice input) has LEFT 5.2** — L18 (now coach.md C10) put no microphone in Coach, so no live
      transcription is needed. **Now in REQUIRED scope (L20), no longer deferred hardening: the
      history-length cap (#12) and oversized-tool-result truncation in the loop** — a permanent thread
      resent every turn is unbounded without them. WHY SECOND: this is where "deep answers" is proven,
      still read-only so mistakes are harmless; memory + golden set need a body of rated turns from 5.1 to
      draw on. **Schema v12** — one new model (`AgentMemory`), same model-add pattern.
  - **5.3 — Command layer + write tools.** Extract app capabilities into the shared command layer;
    add write tools with confirmation, undo, the action log, and the never-allowed list (Q6). WHY
    THIRD AND ALONE: it touches working UI code and is the only part that can damage data — its own
    sub-phase, its own device sign-off, a narrow one-concern-per-build split like Phase 4's 3a–3e.
    **No schema change** — the action log rides the existing turn log (LOCKED #7).
    - **STATUS (2026-08-31, design-session wrap):**
      - **Job 1 (prompt-adherence findings) — ✅ DONE.** `ambiguity-ask-day` (#6) FIXED — day/date ambiguity
        line + reconciled retrievability line, `coach-scope-8`; post-fix 0 picks / 20 (5953eed). `routine-
        volume-refusal` (#9) CLOSED no-fix — the 5.2 failure was coupled to the dirty "dead lift" input; on the
        cleaned "Deadlift" input 0 fail / 20, and routines.md #9 is a data invariant not a phrasing rule. See
        `docs/decisions.md` 2026-08-31 (#6 FIXED, #9 CLOSED, post-fix result, baselines).
      - **Job 2 (Agent/ force-unwrap coverage) — ✅ DONE.** `Agent/` added to the verify-fitlog FU scan list;
        the one SAFE-URL literal (`AgentConfiguration.swift:60`) exempted narrowly; plant-and-catch proved the
        check flags a real Agent/ force-unwrap (04ef607). Resolves SEED item (c).
      - **Job 3 (command layer + write tools) — DESIGN LOCKED, BUILD IN PROGRESS (Slices 1–2 done; Slice 3 Family 1 (set writes) done; Families 2–4 next).** Locked this session: **Q6
        never-allowed list** + the **safe/confirmable/blocked classification** (every write confirms — no SAFE
        class in v1; `docs/decisions.md` + agent-layer.md A34–A39); the **command-
        layer API shape** — a `WriteCommand` value + its class (safe/confirmable/blocked) dispatched through a
        single `WriteCommandExecutor` R6 chokepoint that wraps `WorkoutRepository`, with a single-sourced command
        list (executor enforces confirmation, does NOT render it); and the **confirm UX** — in-chat `[Confirm]`/
        `[Cancel]` tap buttons, each caller owns its confirm surface, blocked-write refusals stay plain-text
        redirects. **Build sequence:** (1) command-layer extraction in slices — repository-backed writes first
        [routines / custom-exercise / memory / session+variation deletes — seam already exists], then inline
        view-writes [set / session / note / bodyweight — needs a call-site move out of the views]; (2) per-case
        fixture-reset infra (SEED item (d) — a write case mutates the fixture, so restore a clean `store-v12`
        copy per case); (3) write tools + the in-chat confirm buttons (Job 3 step 3). SEED item (b) ontology
        layer — NOT needed: the cheaper prompt fix closed #6, measured.
      - **Build progress (2026-09-02):** command-layer extraction ✅ DONE (Slice 1 repo-backed writes `fbf7beb`;
        Slice 2 inline view-writes + `WriteOrigin{agent|userUI|system}` `a0841aa`); per-case fixture-reset infra
        ✅ DONE (shared `GoldenFixtureReset`, frozen reference single-sourced, plant-and-catch proof; `2b24e6c`);
        agent write tools **Slice 1** ✅ DONE (confirmable `log_set` end to end — unforgeable `ConfirmedAgentWrite`
        token with a sole private mint site, bail-and-restart `[Confirm]`/`[Cancel]` confirmCard, load through
        `SetFormatting`; `a536e97`); agent write tools **Slice 2** ✅ DONE (the five Q6 ops classified `.blocked`
        with real `uiRedirect`; `run()` `.agent`+`.blocked` throws `WriteGateError.blocked` + names the general
        Settings destination + never writes; blocked ops not yet exposed as tools — defense-in-depth; `2faba22`).
      - **Slice 3 progress (2026-09-03) — Family 1 (set writes) COMPLETE:** **3a** session-context #11 ✅ DONE
        (ambient active-session block at index 1, per-turn, never persisted; `AgentLoop.live` wires it; `346f047`);
        **3b-1a** existing-set targeting ✅ DONE (id-only `SetTargetArgs` + fresh `resolveSet` → set-gone = graceful
        no-write; first tool `change_set_rir`, confirmed via the unforgeable token; + force-unwrap fix; `00c3f6e`);
        **3b-1b** set edit + delete ✅ DONE (`edit_set` subset-of-{load,reps,setKind} same-mode-only + cross-mode
        reject; `delete_set` names the full target; unified set-card notation `SetFormatting.notationWithUnit`;
        `f849153`); **3b-1c** multi-card carry ✅ DONE (N proposals/turn, each a card with a stable id + own
        lifecycle state, confirm/cancel by `(exchangeID, proposalID)`; sink appends; scalar exchange fields removed;
        + concurrency fix; `34423eb`); **3b-0** golden harness aligned to production message shape ✅ DONE (harness
        now injects the active-session block like `.live`; free static check; one keyed paid run confirmed the block
        shifts NO graded golden field, so no re-baseline; `2eb7906`). **Family 1 (RIR/edit/delete, single- + multi-
        card) is COMPLETE.** **Family 2 (session lifecycle) COMPLETE:** Build 2a `start_session` ✅ DONE (confirmable
        no-args tool starts today; shared `SessionFactory` builds the session for BOTH the UI start and the agent;
        one-active-max guard in the tool at propose+confirm; already-active → resolved-no-write `.rejected` card;
        block-flip proven by plant-and-catch; `e5cbd99`); Build 2b `finish_session` ✅ DONE (id-only + fresh
        `resolveSession`; gone / already-finished → `.rejected` no-write cards; confirm card names dayKey + ALL-sets
        count; PLAIN executor overload via the token; full none→start→active→finish→none round-trip test,
        plant-and-catch on BOTH halves; code-built active-session golden fixture, input-only, v12 untouched).
        **Family 3 (notes + bodyweight) IN PROGRESS:** Build 3a-1 `note-clear rule moved to executor` ✅ DONE
        (the LOCKED audio-aware clear rule — delete only when text empty AND audioPath == nil; voice-only note KEPT
        — moved from the view into `WriteCommandExecutor.applyNoteText` so both the logger view and Family 3's agent
        note-write inherit it; pure refactor, no new WriteCommand case, audio file-I/O carve-out intact; live
        plant-and-catch on the voice-only branch). Build 3a-2 `write_exercise_note` ✅ DONE (confirmable agent
        tool; targets an ExerciseNote by the (session, exercise, variation) TRIPLE + fresh re-resolve; upsert via
        `applyNoteText` so a clear inherits the audio-aware rule; ACTIVE-session-only writable target; confirm card
        shows verbatim text; sole mint `ConfirmedAgentWrite.confirmWriteExerciseNote`; note executor methods gained a
        threaded `confirmed:` token; live plant-and-catch on the voice-only clear via the agent path). Build 3b
        `log_bodyweight` ✅ DONE (confirmable agent tool; value-only arg, logs at NOW — no backdating, symmetry #6;
        stores kg via `UnitConversion.fromDisplay`; agent-only sanity ceiling `0 < kg ≤ 500`; only `.rejected`
        path is invalid input; sole mint `ConfirmedAgentWrite.confirmLogBodyweight`; live plant-and-catch on the
        KG-store invariant). **FAMILY 3 (notes + bodyweight) COMPLETE.**
        **SET-ID BLOCKER FIX ✅ DONE (2026-09-13):** on-device testing found every Family-1 set write no-opped on a
        LIVE session ("can't access an active-session set ID") — the 3a block carried set COUNTS but no set ids. The
        block now carries each variation's `variationKey` + ORDERED set ids (with a load×reps hint) so the model
        targets the UNCHANGED id-only set tools; store-backed integration test + ordered-id plant-and-catch. **This
        closes the LAST carried Family-1 item (active-session set ids) — that loop is shut.** See `docs/decisions.md`
        2026-09-13. **BODYWEIGHT SOFT CAUTION ✅ DONE (2026-09-13):** log_bodyweight's hard ceiling is REMOVED
        (magnitude never rejects; only ≤0/non-finite rejects); an unusually low (<20 kg) / high (>120 kg) value adds
        one caution line to the same confirm card and still logs — the on-device 900 lb case now logs with a warning.
        See `docs/decisions.md` 2026-09-13 (caution supersedes ceiling). Anchor: main @ `e90145d`+caution, 768 unit / 53 UI.
        **ON-DEVICE TEST (2026-09-13) — results:** Families 2 (start/finish/cancel-then-finish), 3-notes (write +
        audio-aware clear, recording survived), and 3-bodyweight (log) PASS on iPhone 16 Pro Max. Family 1 set writes
        were BLOCKED (set-id gap), now fixed.
        **TWO ON-DEVICE BUG FIXES ✅ DONE (2026-09-14):** (Bug A) the logger opened on the wrong exercise after an
        agent write — it now seeds the current exercise from the session's MOST-RECENT logged set on resume (the store
        is the source of truth), so an agent-logged set shows. (Bug B) the agent wrongly rejected editing a Dip's added
        weight — `edit_set` now derives the mode from the set's load FAMILY + new signed kg (mirrors the UI), so a
        bodyweight-added added-weight change is same-family, never a cross-mode reject; the description names Dip/Pull-up
        added weight as an editable kg load. Both proven with live plant-and-catch. See `docs/decisions.md` 2026-09-14
        (Bug A / Bug B). Anchor: main @ `b4f2bbe`+bugfixes, 776 unit / 53 UI.
        **ON-DEVICE RE-TEST (2026-09-14) — results:** **Bug A (logger sync) PASS**, **Bug B (Dip added-load edit) PASS**.
        **MILESTONE (2026-09-15): all agent write-path bugs surfaced by on-device testing are fixed and VERIFIED
        ON-DEVICE (Bugs A, B, C, D). The throwaway PROBE-C diagnostic is REMOVED — the tree is back to clean
        production code + the fixes (grep 0 PROBE-C in source/tests; 65 deletions; no behavior change, 778/53 unchanged).
        See `docs/decisions.md` 2026-09-15 (PROBE-C removed; C + D verified).**
        **Bug C — CLOSED, VERIFIED ON-DEVICE (2026-09-15).** Localized by PROBE-C to MODEL
        BEHAVIOR: the 3a block rendered correctly WITH each set's id, but the model never called a set tool ("can't
        retrieve the set") because the set tools never named the block as the id source (change_set_rir even
        mis-pointed to a read tool) and the prompt said "every figure comes from a tool result, not memory." FIX
        (three text edits, no value/render change): set-tool descriptions + setId params now name the ACTIVE WORKOUT
        SESSION context as the id source (like write_exercise_note/finish_session); the block header self-describes
        (names change_set_rir/edit_set/delete_set as the id consumer); a narrow prompt clause admits the block as a
        valid current-workout id/state source (`coach-scope-8` → `coach-scope-9`). Efficacy is model behavior —
        verified ON-DEVICE via PROBE-C (a TOOL-ENTRY name=change_set_rir + RESOLVE hit, confirm card, RIR changed).
        See `docs/decisions.md` 2026-09-15 (Bug C fixed).
        **Bug D — CLOSED, VERIFIED ON-DEVICE (2026-09-15).** Same shape as Bug C, for the note
        write: an agent-written note WAS persisted ("Saved" only on success) but under a WRONG `variationKey`, so the
        logger (which shows only the note whose vk equals the on-screen variation's `VariationKeyGenerator.key(...)`)
        never displayed it. Cause: `write_exercise_note`'s description/param pointed the model at `get_session_detail`
        for the canonical key, but that read is FINISHED-only (empty for the in-progress session) → mismatched key.
        FIX (text-only, no value/render change): the `variationKey` param now names the ACTIVE WORKOUT SESSION block's
        bracketed `[variationKey]` as the source ("pass it EXACTLY as shown"), dropping the `get_session_detail`
        pointer; the block header gains a second self-describing line naming `write_exercise_note` as the
        `[variationKey]` consumer. Verified ON-DEVICE via PROBE-C (NOTE-WRITE vk == NOTE-READ currentVk, both
        `deadlift|bar_type=standard`; note visible in the logger). **PROBE-C REMOVED (2026-09-15) now that both are
        confirmed.** Anchor: main @ `b1ad747`+bugD, 778 unit / 53 UI. See `docs/decisions.md` 2026-09-15 (Bug D fixed).
        **ROOT-CLASS FIX — variationKey resolve-and-snap (notes) ✅ DONE (2026-09-16).** Bug C + Bug D were one class
        (a model-supplied key → failed/invisible write). CLOSED with a NOTES-ONLY change: `write_exercise_note` now
        canonicalizes the supplied `variationKey` server-side (propose + `confirmWriteExerciseNote`, re-checked at
        confirm) against the session's DISTINCT logged variations — EXACT match writes as-is; a near-miss + exactly ONE
        logged variation SNAPS to the canonical key (threaded into lookup + INSERT + summary, not the half-fix
        lookup-only); ≥2 → `.rejected` naming them; ZERO logged → `.rejected` ("log a set first"). Fully UNIT-TESTABLE
        (+6 `AgentWriteExerciseNoteTests`, live plant-and-catch). The **SET-ID verify half needed NO work** — a UUID
        has nothing to snap to and the set card already shows the resolved-by-id set (verify already satisfied), so the
        root-class item is CLOSED without touching set writes. Anchor: main @ `4a0237`, 784 unit / 53 UI. See
        `docs/decisions.md` 2026-09-16 (resolve-and-snap + note-requires-logged-set narrowing).
        **DISCARD CAPABILITY — `discard_session` agent tool ✅ DONE (2026-09-16).** The agent can now DISCARD (hard
        delete) the ACTIVE workout — un-defers the delete-session capability. Confirmable, ACTIVE-only, id-only +
        re-resolve (finish_session idiom); reuses the `.deleteSession` command via a threaded `confirmed:` token on
        `WriteCommandExecutor.deleteSession` (`.userUI` UI-discard unchanged); sole mint `confirmDiscardSession` runs
        the existing cascade (sets + notes + audio, then the row). A finished/gone session → `.rejected` (rows
        survive; the UI's history-delete of FINISHED sessions is NOT exposed). Destructive card names the set count +
        states irreversibility. +5 `AgentDiscardSessionTests`, live plant-and-catch. Anchor: main @ `b2770e1`, 789
        unit / 53 UI. See `docs/decisions.md` 2026-09-16 (discard_session).
        **EMPTY-WORKOUT-FINISH RULE ✅ DONE (2026-09-16).** SOFT: a ZERO-set finish never completes silently — it
        offers BOTH "finish anyway" AND "discard", applied SYMMETRICALLY at the two UI finish paths (TodayView
        "Finish" → `finishTapped()`; FinishWorkoutSheet "Save" → `saveTapped()`, each opening a "This workout is
        empty" confirmationDialog) AND the agent `finish_session` (empty → a two-card offer via multi-card carry;
        non-empty unchanged). Shared `WorkoutRepository.isSessionEmpty(_:)` (counts ALL sets); no new write (reuses
        the existing finish + discard). Empty discard skips the second "cannot be undone" confirm (nothing to lose).
        +5/6 `AgentEmptyFinishTests`, live plant-and-catch. Anchor: main @ `1c2edcf`, 794 unit / 58 UI. **The
        discard capability + empty-finish item is now FULLY CLOSED (both builds + Tier-1 sign-off).** See
        `docs/decisions.md` 2026-09-16.
        **TIER-1 SIM SIGN-OFF ✅ DONE (2026-09-16).** 5 dark captures via a screenshot UI-test class
        (`EmptyFinishDiscardScreenshotTests`, +5 → UI 58) + 3 launch-arg Coach seams + a test-only stale-empty home
        seed (all inert without the args): discard confirm card, discard "no longer available" reject, the agent
        two-card offer, and the two UI empty-finish dialogs (TodayView Finish + FinishWorkoutSheet Save, both native
        red `.destructive` Discard). ui-reviewer CONSISTENT bar two already-tracked items (the date bug below + the
        deferred red-card visual). See `docs/decisions.md` 2026-09-16 (Tier-1 sign-off).
        **DESIGN ITEM (deferred):** a destructive-RED visual for the discard confirm card (CoachView `:261`; today it
        uses the shared accent styling — the irreversibility wording carries the gravity) — so the agent's most
        dangerous action LOOKS dangerous. Visual pass, not a blocker. (The two native UI dialogs already show a red
        Discard.) See `docs/decisions.md` 2026-09-16.
        **AGENT SESSION-CARD DATE FIX ✅ DONE (2026-09-16).** The raw-ISO copy bug is fixed: `summaryForFinish` +
        `summaryForDiscard` (ConfirmedAgentWrite) + `start_session`'s summary (WriteToolExecutor) now render the date
        via `SessionFormatting.dateLabel(session.startedAt)` ("Mon · Sep 14"), the same formatter + source the app's
        own Today/History session cards use — not the raw ISO `dayKey`. Unit-tested (formatted present, ISO absent) +
        live plant-and-catch. Anchor: main @ `7c021a7`, 795 unit / 58 UI. **Tier-1 RE-CAPTURE ✅ DONE (2026-09-16):**
        `coach-proposal-02-discard-card-dark` + `coach-proposal-04-empty-finish-offer-dark` now show "Wed · Sep 16"
        (capture-only, no source change). home-05 / logger-10 show no date → not re-captured. The date-fix loop is
        fully closed. Stale `// dayKey` code comments (ConfirmedAgentWrite :40/372/409, WriteToolExecutor
        :168/201/228) are cosmetic — left untouched to preserve the gate's tested-tree match; folded into the
        dead-lift build. See `docs/decisions.md` 2026-09-16 (date fix).
        **"DEAD LIFT" RESOLVER FIX ✅ DONE (2026-09-16).** resolve_exercise couldn't resolve spaced/cased names —
        `ExerciseMatcher` scored PER-TOKEN and was space-preserving, so "dead lift" never reached the single-token
        "Deadlift". Added a joined-exact layer ("Layer 0b") over the SPACE-STRIPPED form, after the exact-normalized
        gate and before Soundex/Levenshtein; one joined match → confident, >1 → ambiguous (same contract, LOCKED #6).
        Strict superset — no threshold/`normalize`/token layer changed; the six joined names are distinct (low
        over-match risk). +3 tests + live plant-and-catch. The 3 stale `// dayKey` comments (ConfirmedAgentWrite :40,
        WriteToolExecutor :167/200) were tidied in the same commit — the comment nit is CLEARED. Anchor: main @
        `ca89677`, 798 unit / 58 UI. See `docs/decisions.md` 2026-09-16 (dead-lift resolver fix).
        **DESIGN ITEM (deferred):** exercise aliases / nicknames ("bench" → Bench Press, "ohp" → Overhead Press) — no
        alias field exists today (name-only); a curated per-exercise alias/keyword list is its own small feature
        (Codable-defaulted catalog field + matcher carry/match, no migration). Revisit when voice ergonomics are
        prioritized. See `docs/decisions.md` 2026-09-16 (aliases design item).
        **FINISH + SESSION-NOTE ✅ DONE (2026-09-16, shape b).** finish_session gained an OPTIONAL text-only session
        note: omit → plain finish; present → the confirmed write routes the EXISTING bundled overload (note text,
        audioPath/durationSec nil — voice carve-out). NO new command/tool/payload (reused `.finishSession` + the
        finish_session tool; note rides the shared `SessionTargetArgs.note`, finish-only). Verbatim confirm card;
        empty+note rides finish-anyway (discard ignores); no proactive offer. Chose (b) over post-finish (the
        finished note is read-only in the UI — no precedent). +4 tests + live plant-and-catch. **The session-lifecycle
        agent story is now COMPLETE: start / finish / finish-with-note / discard / empty-finish.** Anchor: main @
        `f2584c0`, 802 unit / 58 UI. **Tier-1 capture ✅ DONE (2026-09-18):** the finish-with-note confirm card via
        the `-uitestCoachFinishNoteProposal` seam + dark screenshot `coach-proposal-05-finish-with-note-dark.png`
        (verified: app-formatted date "Fri · Sep 4", "6 sets logged", verbatim note "Felt strong, good session").
        See `docs/decisions.md` 2026-09-16 (finish-note shape b) + 2026-09-18 (the capture).
        **UI-SMOKE DE-FLAKE (Xcode-27 runner load) ✅ DONE (2026-09-18).** That capture's first gate BROKEN'd on 2
        UI-smoke tests in UNRELATED suites (CoachDataScreenshotTests.testDeleteAllCard_andConfirm,
        RoutinesScreenshotTests.testRoutinesListAndDetail) — proven FLAKY (0/3 isolated; passed the prior Xcode-27
        gate; screens work), not app regressions; Xcode 27's slower runner widened the flake window under full-suite
        load. Test-only fixes: hittable-based scroll (scrollUntilHittable) replacing the fixed-swipe + bogus safe-area
        path; raised waitForExistence timeouts. Verified 3x consecutive full-suite green. Anchor: 807 unit / 59 UI.
        **-uitestClean STATE-BLEED ✅ DONE (2026-09-18).** `-uitestClean` (UITestSeed.swift) deleted
        notes/sets/sessions/bodyweight/custom-exercises but NOT Routine/RoutineExercise, so a routines-polluted store
        made DiscardWorkoutUITests fail DETERMINISTICALLY (Start Workout rendered a menu, not a direct start) — the
        gate could red on a second back-to-back full run without a sim erase. Fix (test-infra): the clean handler now
        also deletes all RoutineExercise then all Routine rows (ID-based, no cascade — mirrors deleteRoutine); it now
        purges 7 of 9 @Model entities. Proven by DiscardWorkoutUITests.testCleanPurgesRoutines_startIsDirectNotMenu
        (live plant-and-catch RED with the purge disabled) + DiscardWorkoutUITests green on BOTH back-to-back
        non-erased full runs. Anchor: 807 unit / 60 UI. See `docs/decisions.md` 2026-09-18.
        **ONE-PASS Coach/screenshot UI-test HARDENING ✅ DONE (2026-09-18).** The Xcode-27 slower runner made ~35
        screenshot tests across 9 files flaky under full-suite load (patch-per-failure surfaced 5, ~30 latent). Root-
        fixed in one pass via the shared ScreenshotVisibility.swift (TEST-TARGET ONLY): (1) hardened
        scrollUntilFullyVisible with a stableWindowFrame(in:) guard (re-reads the window frame until it settles to a
        non-empty PORTRAIT value, so a mid-transition bogus rect is "not settled" not "impossible") + maxSwipes 12→20;
        (2) promoted scrollUntilHittable to the shared helper for the 3 TAP-scroll sites; (3) UITestWait.nav=10 /
        .element=8 constants replacing 82 scattered 2/3/4/5s waitForExistence literals. TAP→hittable, SCREENSHOT→full-
        visibility distinction preserved (no blanket swap). Verified by 3 consecutive back-to-back full-suite runs (no
        erase between) — all green, 0 failures. The gate is now reliably green under load. Anchor: 807 unit / 60 UI.
        See `docs/decisions.md` 2026-09-18. **KNOWN-LATENT SITE:** GoldenSetScreenshotTests.swift:34 — a single-shot
        hittable nudge on a screenshot target, left as-is to avoid re-framing the committed golden-set-01 shot (did not
        flake in 3 runs); convert to scrollUntilFullyVisible only if it ever flakes. **FOLLOW-UPS (smaller):**
        -uitestClean should also purge AgentTurn + AgentMemory (same class of potential bleed; a separate
        -uitestClearAgentTurns arg exists today); the gate-script AppIntents matcher case-sensitivity nit (one-line
        `-i`/`[Nn]o` fix).
        **PHASE 5.3 DEVICE-SIGNOFF SECTION ✅ AUTHORED (2026-09-18).** device-signoff.md had no 5.3 section (predated
        the write tools). Authored "## Phase 5.3 (Command layer + write tools)" from the record (LOCKED "pulled from
        the record, never invented" rule): 11 [T2] items — 7 TICKED BY REFERENCE to the on-device records (log_set/
        selector Bug A; change_set_rir Bug C; edit_set Bug B+C; start/finish/write_exercise_note/log_bodyweight from the
        2026-09-13 Families 1-3 on-device test, iPhone 16 Pro Max iOS 26.6), 4 LEFT for hands-on device work (delete_set;
        finish-with-note; discard_session; the variation-sync SUBTITLE strand — its selector strand is device-proven via
        Bug A), plus the carried Phase-5.2 Build 8a trio. A haptic item was dropped (no haptics in the confirm path);
        confirm-card copy/rendering + empty-finish offer + bodyweight soft-caution are Tier-1, excluded. **5.3 CLOSE now
        needs:** the operator completes those 4 + the Build 8a trio on a physical device and ticks them, then the
        phase-close ceremony. See `docs/decisions.md` 2026-09-18.
        **PHASE 5.3 TIER-2 DEVICE SIGN-OFF ✅ COMPLETE (2026-09-18).** All outstanding 5.3 device checks verified on a
        physical iPhone 16 Pro Max (iOS 26.6) and ticked: delete_set (Coach disambiguated "last set" before the
        destructive delete), finish-with-note (saved + visible in History), discard_session (throwaway session, fully
        deleted), variation-sync Issues 2+3 (BOTH selector AND subtitle reflected the agent set on resume — the
        subtitle strand that had only sim proof is now device-confirmed), and the carried Build 8a trio (clear-on-send
        + cap-blocked restore held; reopen branch did not trigger). The device-signoff "## Phase 5.3" section is FULLY
        TICKED — the HARD Tier-2 close blocker is CLEARED. Only the phase-close ceremony remains. See `docs/decisions.md`
        2026-09-18.
        **XCODE-27 GATE RELIABILITY ✅ DONE / SAGA CLOSED (2026-09-19).** Root cause (web-search-confirmed): Xcode 27
        runs simctl diagnose (600s timeout) after ANY test failure, so on the 2-worker gate one flake stalls its worker
        ~600s and starves the sibling into FROZEN geometry (bogus (0,0,874,338) safe-area rect) → a cascade. Bundled
        fix (all test-infra/gate-script): (1) ROOT — `-collect-test-diagnostics never` on the gate UI-smoke invocation
        (parallel KEPT); a failure now fails fast (~35s) not ~600s. (2) central guard-gap — ScreenshotVisibility's
        safeContentArea/isFullyVisible reject a degenerate/non-portrait safe-area rect (isPlausibleArea). (3) skip-list —
        testAllExerciseStates (regen-excluded, light-mode) added alongside testRecaptureLogger. (4) -uitestClean now
        purges AgentTurn + AgentMemory (all 9 @Model entities; live plant-and-catch). (5) case-insensitive AppIntents
        matcher (SOURCE=0 reported directly). Verified under the gate's EXACT 2-worker config: 3x full UI-smoke, 0
        failures, ZERO 600s stalls; then gate HEALTHY/CONSISTENT 807/60. LESSON: the earlier "3x green" hardening ran at
        5 workers while the gate runs 2 — a flake fix proven under the wrong worker count proves nothing; the
        deterministic signal (no 600s stall) is the real proof. Anchor: 807 unit / 60 UI. See `docs/decisions.md`
        2026-09-19.
        **XCODE 27 WATCH-LIST (next-phase pre-flight — do NOT act now; the app compiles clean today).** Before adopting
        a future SDK or on the next toolchain bump, check: PreviewProvider → `#Preview` (grep old-style previews);
        init-accessor ordering under Swift 6.4 (same class as the actor-conformance break); and the FUTURE/speculative
        UIScene-lifecycle-mandatory + Liquid-Glass-opt-out-removal (TN3187). NOT applicable to this app: ODR, C++
        multimap/multiset, duplicate Clang modules.
        **XCODE 27 TEST-TARGET COMPILE FIX ✅ DONE (2026-09-17).** The dev machine bumped Xcode 26.x → 27.0, whose
        stricter Swift concurrency broke the TEST target (34 errors): an `actor` can no longer conform to the
        implicitly-MainActor LLMProvider protocol. Converted the 10 mock actors → `@MainActor final class` (matching
        the 3 production @MainActor-struct conformers), stripped 39 now-unnecessary `await`s, + one adjacent
        default-arg tweak (AgentLoopTests.makeLoop). TEST-TARGET ONLY — production untouched; LLMProvider stays
        MainActor (rejected weakening it to nonisolated for test mocks). Toolchain is now Xcode 27; the test target
        compiles + runs. Anchor: main @ `7a933e4`, 802 unit / 58 UI (isolated tree; variation-sync will re-add +5).
        See `docs/decisions.md` 2026-09-17. **FOLLOW-UP NIT:** the gate script's AppIntents-exclusion matcher is
        case-sensitive and misses Xcode 27's lowercased note → false SOURCE=3 (real 0); one-line `-i`/`[Nn]o` fix.
        **VARIATION SYNC (Issues 2+3) ✅ DONE (2026-09-17).** confirmLogSet now populates the agent set's `attributes`
        from the variationKey (Issue 2 — the blank per-variation subtitle), and the logger resume seed derives the
        current VARIATION (`selectedAttributes`) from the most-recent set's variationKey (Issue 3 — the stale selector),
        both via `RoutineFormatting.attributes` (robust for OLD empty-attributes agent sets; NO backfill). +5 tests,
        LIVE plant-and-catch on BOTH roots (finally observed on the fixed Xcode-27 toolchain). Anchor: main @ `a9f5f8`,
        807 unit / 58 UI. **The Xcode-update detour is fully resolved** (git license → simulator → compiler → the
        stashed variation-sync build — all closed). See `docs/decisions.md` 2026-09-17.
        **CARRIED to NEXT PHASE — Issue 1 (ask variation dimensions up front):** when the user says "log a pull-up"
        without grip width/direction, the Coach disambiguates only the exercise NAME, not the required variation
        DIMENSIONS; the agent should ASK them up front. Prompt/behavior refinement, not a defect. See `docs/decisions.md`
        2026-09-17.
        **SUB-PHASE 5.3 CLOSE-OUT — remaining before phase close:** (1) finish-with-note Tier-1 capture (a
        `-uitestCoach…` seam + a dark screenshot of the finish-with-note confirm card); (2) **Tier-2 device sign-off**
        (`docs/device-signoff.md` — the HARD blocker, physical device only); (3) phase-close ceremony (docs sweep +
        fresh session pair). **Family 4 (routines + custom-exercise) is the NEXT PHASE, not part of 5.3.**
        **QUEUE / carried + deferred items (not 5.3-blocking unless noted):**
        - **Family 4 — routines + custom-exercise ✅ DONE (2026-09-19, sub-phase 5.3b).** All 14 write tools shipped (B1–B4, HEAD 3b57617); the RoutineFormatting→VariationFormatting rehome landed first (2448998). Close pending Tier-2 device sign-off.
        - **Design items (deferred):** destructive-RED discard-card visual (CoachView `:261`); exercise aliases/nicknames
          ("bench"/"ohp"); gate-script AppIntents case-insensitive matcher fix (`-i`/`[Nn]o`, so a real future warning
          isn't masked under Xcode 27).
        - **Small carried-drift cleanup (fold in soon — now RECURRING at the gate):** regenerate the stale
          `load-model-04d` screenshot (still shows the pre-5.2 four-slot bar); route
          `TodayView.activeExerciseNames` through `SessionFormatting.exerciseTitle` (cap-at-2); and route the
          logger's two per-exercise volume labels (`ActiveWorkoutView.swift` ~:884 and ~:1504) through
          `SetFormatting.excludedVolumeNote(_:)` instead of a bare `"*"` (they lack the standardized "N sets not
          counted (stack/band)" note the other volume surfaces use — ui-reviewer MINOR DRIFT, 2026-09-19,
          pre-existing, NOT a 5.3b regression). So the gate stops re-flagging all three.
        **DEFERRED (revisit later):** `delete_bodyweight_entry` (needs a bodyweight READ tool first — no id/read path
        today; operator deletes a bad weigh-in via the UI swipe today) and the session-note TEXT write (bundled in the
        Finish sheet, not a standalone write).
        **Carry (read-tool touch, not blocking):** surface `variationKey` on `AgentExerciseNote` to make existing-note
        targeting first-class; today the model gets the triple's variationKey from `get_session_detail`.
        **Carry (maintainability, not blocking):** `AgentToolRegistry.notationWithUnit(for:)` (~:86-95) hand-rolls the
        canonical `SetFormatting.notationWithUnit` logic instead of calling it (feeds `get_session_detail` + a PR/top-set
        line); renders identically today but is a second unmaintained copy — route it through `SetFormatting`
        (ui-reviewer MINOR DRIFT, 2026-09-18). Build 8a Tier-2 device sign-off is now DONE (2026-09-18) — no longer a
        5.3 CLOSE blocker.
      - **Harness:** `GOLDEN_CASE` single-case filter added (1cc7c0c); the Xcode-26.6 run recipe corrected in
        `docs/testing-the-agent.md` (launchd env-inject + `destination 'id=<udid>'`; the `SIMCTL_CHILD_`
        passthrough does NOT work on Xcode 26.6).
      - **Carried Tier-2 blocker — ✅ RESOLVED (2026-09-18):** Build 8a device sign-off (the 3 checks) is now ticked in
        `docs/device-signoff.md`; it was the HARD Phase-5.3 close blocker and is cleared. (Phase 5.3 is CLOSED, 2026-09-19.)
    - **SEED — carry these OPEN items into the 5.3 design session (do NOT invent the build order here; the
      design session sets it):**
      - **(a) Two open prompt-adherence findings from the 2026-08-30 golden run** (`docs/decisions.md`
        2026-08-30, 11c first live run): `ambiguity-ask-day` (LOCKED #6, HARD — Coach PICKED a day instead of
        ASKING across the four 90-lb OHP days) and `routine-volume-refusal` (LOCKED #9, SOFT — reported a
        routine "total", treating a template as a session container). Both are RELATIONSHIP failures, both are
        golden cases, both measurable via the 11c harness.
      - **(b) Ontology layer — CANDIDATE, not adopted** (`docs/decisions.md` 2026-08-30): a centralized
        domain-RELATIONSHIP layer as a candidate mechanism for (a). Resolve its three open questions FIRST
        (what relationships exist + where; who consumes it + when; try a prompt fix first, measured) before any
        build. Cheaper-fix-first: test whether a prompt change alone closes the two findings, measured, before
        building a new layer.
      - **(c) Agent/ production force-unwrap coverage** (Build 11f): verify-fitlog step 4a excludes `Agent/`
        (to tolerate the `URL(string:)!` idiom in `AgentConfiguration`), which blinds it to OTHER force-unwraps
        in production agent code. Likely right shape: review `Agent/` with a targeted allowlist rather than a
        blanket exclusion. Decide in 5.3.
      - **(d) Write-cases need golden-set support**: write operations will need their OWN golden cases AND a
        STATE RESET between runs — a write case mutates the fixture, so the harness must restore a clean
        `store-v12` copy per case (the harness already runs on a temp copy; per-case reset is the new need).
    - **Device sign-off (LOCKED phase-close rule):** 5.3 will produce real device surface (write confirmations,
      undo, action-log writes) and MUST have its own Tier-2 device sign-off before 5.3 close — recorded here so
      it is not forgotten (unlike 5.2, which had no Tier-2 items; see the 5.2 close note below).
  - **5.3b — Routines + custom-exercise agent writes (Family 4).** ✅ COMPLETE 2026-09-19 (Tier-2 device sign-off COMPLETE 2026-09-19). 14 confirmable agent write tools over the existing command layer: B1 routine-level (create/rename/delete/reorder), B2 routine entries (add/remove/reorder-entries + the RoutineEntryKeyBuilder attributes→variationKey pipeline), B3 custom-exercise create + free edits (create/rename/set-defaults + CustomExerciseCreateValidator), B4 frozen custom-exercise writes (set-dimensions/set-loadKind/delete/archive/unarchive, freeze-first on live referenceCount). Prereq: RoutineFormatting → VariationFormatting rename (2448998). No schema change. Baseline 869 unit / 60 UI. WHY 5.3b not 5.4: it continues the 5.3 write-tool work (Families 1–4 are one arc); the "5.4 — Apple Health" bullet predates the Family decomposition and keeps its number.
  - **5.3c — Coach multi-step continuation + faithful copy + orchestration (Issue A).** ✅ CLOSED 2026-09-24 — Tier-2 device sign-off COMPLETE (iPhone 16 Pro Max, iOS 26.6: self-drove a multi-step copy end to end with no nudges, crossed exercise boundaries dip→deadlift / pull-up→overhead press and shared-reps sets, faithful grips/warmup/RIR, continuation renders assistant-only, consent invariant verified intact). After each confirmed write with zero pending cards, Coach self-drives: one model turn through perform proposes the next step or stops, no user nudge. Confirmations stay; continuation only proposes; continuation cap 2. No schema change. Progression: (1) continuation shipped (2026-09-21, d57a055); (2) ACT-starter stale-surface fix + L15 amendment (59c98e3); (3) FIDELITY — reversed signal-not-ledger to a CODE-built per-set copy ledger + read-parity (2026-09-21, 3a14736) after a device run collapsed a 3-grip copy to one grip; (4) ORCHESTRATION fix (2026-09-23/24, 5a07b10, gated ed3193d7) — the copy drove correctly WITHIN a same-exercise run but failed at BOUNDARIES: Mode 1 (a proposal-bearing no-text continuation rendered nothing — settle() render gap, FIXED in code + plant-and-catch-proven) and Mode 2 (at an exercise/shared-reps boundary the model re-derived from the ambient session view and asked the user instead of using the handed-over exact target — FIXED by the copy signal asserting authority + the base prompt deferring, coach-scope-10 → coach-scope-11). THREE device follow-ups carried (none a defect, none blocked this close), in priority order: (a) **date-resolution anchor for relative-day requests (HIGHEST)** — the model resolves 'yesterday' with NO today-anchor injected anywhere (no system-prompt date, no ambient date, no date-accepting tool; get_session_detail takes a sessionId only), so it guessed and copied the wrong day; timezones are consistently device-local, NOT a UTC off-by-one; (b) **write-card variation/setKind/RIR detail** — write-card summaries omit the variation subtitle, setKind, and RIR though variationKey is available at card-build time and VariationFormatting.entrySubtitle/entryLabel exist (general to all write cards, verification friction, no data impact); (c) **confirmed-card legibility** — a confirmed card collapses to a bare 'Logged' line, removing the confirm affordance from the transcript (display only, no defect). WHY 5.3c not 5.4: it continues the Coach-execution arc (the confirm/execute path from 5.3), so it takes a letter suffix like 5.3b did; the pre-existing 5.4 (Apple Health) keeps its number.
  - **Carried after 5.3c close (2026-09-24), priority order.** From the 5.3c Tier-2 re-run: (a) **relative-date anchor** — ✅ BUILT + gated (2026-09-24), ✅ DEVICE-VERIFIED (2026-09-25): a per-turn `.system` date anchor (today's local yyyy-MM-dd + weekday + a resolve-from-this-date rule) is injected at request assembly after the ambient block, computed from the injectable clock; no prompt-version bump (rule lives in the injected message). Confirmed on the physical device — the model now resolves relative-day requests. See `docs/decisions.md` 2026-09-24 and `docs/features/agent-layer.md` ("Messages sent each turn"); (b) **write-card detail** — ✅ BUILT + gated (2026-09-25), ✅ DEVICE-VERIFIED (2026-09-25): the log-set / RIR / edit / delete confirm summaries now lead with the variation label (`VariationFormatting.entryLabel`) and the log-set/delete cards carry the warmup marker + RIR (`SetFormatting.agentSetLine` convention; rir==0 shown, nil omitted); (d) **copy start-card summary** — ✅ BUILT + gated (2026-09-25), ✅ DEVICE-VERIFIED (2026-09-25): the copy start card now states it is a copy of the source (date), its contents grouped by exercise+variation with warmup/working distinguished, and the source note, built in CODE (`ConfirmedAgentWrite.summaryForCopyStart`) from the same `orderedSets` fetch the ledger uses (consistent by construction; fresh-start summary unchanged, pinned). The orphaned `coach-14-write-confirm-card-dark.png` screenshot (no producing test since a Slice-1 refactor) was removed. See `docs/decisions.md` 2026-09-25; (c) **confirmed-card legibility** — ✅ BUILT + gated (2026-09-25), CONFIRMED HALF ONLY, device-verification pending: the confirmed row now renders verb + summary inline (`CoachModel.confirmedLine(verb:summary:)` from `confirmedNote`, one site for every write type; spaced-em-dash joiner; word-scoped duplicate-verb strip) so scrollback states what was approved instead of a column of bare checkmarks. TRANSIENCE limit — improves within-session scrollback only (a reopened conversation renders from `AgentTurn.responseText`, no cards). The **CANCELLED half is DEFERRED**: `cancelWrite` does `removeAll` (the proposal is gone), so a cancelled write has nothing to render; giving it the same treatment needs a new `.cancelled` state, `cancelWrite` changed to set-not-remove, a new render branch, and reconciliation of two removal-semantics tests (incl. `testConfirmByID_survivesSiblingRemovalCompaction`, whose scenario dissolves if cancel stops removing) — that invariant needs its own investigation first. See `docs/decisions.md` 2026-09-25. Still-deferred from earlier queues: the load-model screenshot suite (load-model-04d stale shot, accepted exception); Issue 1 (agent asks required variation dimensions up front); destructive-red discard-card visual; exercise aliases/nicknames; `delete_bodyweight_entry` (needs a bodyweight read tool first); HistoryView RIR-placeholder omission.
  - **Copy-override trust guard (Fix 1) — ✅ BUILT + gated (2026-09-24), device-verification pending.** Per-set overrides during a copy are structurally unsupported (the ledger is code-built set-for-set; `StartSessionArgs` carries only the source id), so Coach used to agree to "copy but change one set", drop it, and claim success. Instruction-only guard: the copy signal AND the `start_session` tool description state a copy reproduces the source exactly, per-set changes aren't applied, and the model must say so plainly rather than agree/claim/offer a post-finish edit (the tool description carries it so it reaches the FIRST copy turn, where the promise is made). No behaviour change, no version bump (coach-scope-11). Real proof is the Tier-2 device run: ask for a copy WITH a change → Coach declines honestly. See `docs/decisions.md` 2026-09-24.
  - **Copy-target validation — ✅ BUILT + gated (2026-09-26), ✅ DEVICE-VERIFIED (confirmed by the operator 2026-09-30).** During a copy the code-built ledger is ground truth but the model emits its own `log_set` args and can diverge — on device it sent `rir: 0` for a warmup whose source had NO RIR (RIR 0 = taken to failure, a different, wrong claim); no code coerced the nil, the 0 came from the model's tool call. `CoachModel.validatedCopyProposals` now runs at settle (the only place the emitted proposals and the ledger meet), gated on `isCopyActive && turn.userText.isEmpty` and the single-`log_set` shape, comparing the emitted args against `copyLedger[copyPointer]` (exerciseID/variationKey/setKind/reps/rir exact; loadKg via trimmed-kg with nil==0, never raw `==`) and correcting any divergence to the ledger's value BEFORE the card is shown, surfaced via a new `WriteProposal.correctionNote`. The nil-RIR copy signal branch also now instructs the model to OMIT rir in words. Normal logs, user-driven logs during a copy, and multi-`log_set` turns are untouched. **PRE-EXISTING DATA CAVEAT:** this bug is long-standing (since 3a14736), so copies made BEFORE this fix may have persisted `RIR 0` onto sets whose source had no RIR; finished sessions cannot be edited, so those need manual correction if they matter. See `docs/decisions.md` 2026-09-26 and `docs/features/coach.md` ("The copy flow from the user's side") + `docs/features/agent-layer.md` ("Continuations and copy machinery").
  - **One write proposal per copy turn (cap) — ✅ BUILT + gated (2026-09-27), ✅ DEVICE-VERIFIED (confirmed by the operator 2026-09-30).** A device copy of a 7-set source logged 7 Dips and 0 Squats: a single copy continuation turn emitted SIX identical `log_set` proposals (the loop runs up to `maxIterations` rounds re-reading the same frozen target, and the sink accumulates proposals across them), six confirms advanced `copyPointer` through the Squat targets, and FINISH truthfully reported "7 sets logged" (the count carries no exercise identity). The "propose ONLY this one set" contract was instruction-only; now enforced in code: `CoachModel.cappedCopyProposals` keeps the FIRST write of a copy continuation, drops the rest, and the `proposals.count == 1` validation exclusion (which had switched validation OFF exactly when the model was misbehaving) is REMOVED so the survivor is always validated. Drop-and-tell tells the model it over-proposed and to call `log_set` once per turn. Confirm-advance kept (propose-advance rejected). The `correctionNote` is no longer rendered (faithful copy shown silently; field kept for tests). **RESIDUAL:** a copy step can still burn up to `maxIterations` rounds and end `.degraded` ("Stopped before finishing") — a loop-side stop is unavailable (`AgentLoop` is surface-agnostic, can't see the ledger/sink) and insufficient alone; the cap fixes the DATA (one validated card, one pointer advance per confirm). The model's accompanying "don't confirm this card" prose is a KNOWN, unreconciled stale artifact (authored during the turn; validation runs at settle afterward) — the cap reduces exposure but does not remove it. See `docs/decisions.md` 2026-09-27.
  - **log_set rir schema — nullable + omit-guidance — ✅ BUILT + gated (2026-09-27), ✅ DEVICE-VERIFIED (the operator confirmed a clean copy with no stale warning prose; recorded in `docs/decisions.md` 2026-09-29).** The ROOT cause of the model sending `rir: 0` for nil-RIR source sets: log_set's rir was a bare non-nullable `{"type":"integer","description":"Optional reps-in-reserve."}` — the only schema-valid way to say "no RIR" was to omit the key, and nothing told the model that (whereas its own `loadKg` says "Omit or 0 for bodyweight" and the sibling `change_set_rir` rir is `["integer","null"]` "null clears it" — both handled correctly). Now `["integer","null"]` with "Omit or send null when no RIR was recorded; 0 … taken to failure, so do NOT send 0 for a set with no RIR"; still out of `required`; parse unchanged (absent/null → nil, 0 → 0, pinned by three tests). Applies to ALL log_set calls, not just copies. **NOTE:** the copy signal's per-turn omit instruction is RETAINED as belt-and-braces pending device proof and should be REMOVED once a device run confirms the schema alone suffices (a per-turn reminder for a tool-level property is redundant). The stale-prose-vs-correction ordering (prose authored during the turn, validation at settle) remains UNRECONCILED in general — this fix removes the common cause, not the mechanism. See `docs/decisions.md` 2026-09-27 and `docs/features/agent-layer.md` ("Write tools and the command layer", `log_set`).
  - **Coach architecture review — ✅ DONE (2026-09-29), cleanup shipped (coach-scope-12 layering cleanup ✅ DEVICE-VERIFIED (confirmed by the operator 2026-09-30)).** A full read-only audit of what Coach sends, where each rule lives, its per-turn cost, and how it scales. KEY FINDING: the limiter is NOT the token budget (fixed floor ~9.5k against 100k) but the number of ALWAYS-ON rules that can contradict task-scoped or code-held truth (already fired twice). Cleanup shipped this pass (coach-scope-12): the multi-step continuation rule moved from the base prompt into the signals; the set-id-source clause trimmed to the tool descriptions + ambient block; edit_set optional args gained omit-guidance; the date anchor split (rule cached in the base prompt, only the date per-turn). The **(A) universal / (B) tool-level / (C) task-specific** layering classification is now a **CLAUDE.md convention**. Skills verdict: available to Coach but the copy workflow is the worst conversion candidate (deterministic trigger + per-step dynamic values); keep it code-injected. THREE DEFERRED items it produced, each its own design pass:
    - **Write-tool payload reduction (the biggest token lever).** All 24 write schemas (~5,594 tokens) ride EVERY turn, including pure-read questions. Move the large static clusters (routines 6 + custom-exercise 8 ≈ 14 tools) behind a load_skill / lazy-tool gate, or gate write tools out of read-only turns. Own design pass; medium-large.
    - **Per-workflow id-source scoping — REQUIRED before edit-finished-sessions.** The base prompt/ambient rule says set ids come from the ACTIVE WORKOUT SESSION block; a finished session's sets are not there (ids must come from get_session_detail), so that rule must be scoped per workflow FIRST — otherwise edit-finished-sessions collides with it head-on. Ties into the "Edit finished sessions" candidate phase below.
    - **Make the copy overrideGuard CONDITIONAL — REQUIRED before copy-time overrides.** The copy signal's overrideGuard forbids per-set changes during a copy; copy-time overrides (Fix 2 below) contradict it directly, so the guard must become conditional before overrides can ship.
    See `docs/decisions.md` 2026-09-29 (architecture review).
  - **Copy-finish fixes — ✅ BUILT + gated (2026-09-30), ✅ DEVICE-VERIFIED (confirmed by the operator 2026-09-30).** A device copy logged all 14 sets faithfully but could NOT be closed: after the last set the finish continuation fired and the model narrated completion with no finish_session call, and the resume-line nudge excluded the finish turn (copyPointer < count), so no card and no nudge — the user discarded from the UI. Also the note guard over-refused a session note up front then offered it at the end. FIXED: (1) the overrideGuard + start_session description narrow to PER-SET changes and state a session finish note IS supported (finish_session's note); (2) the finish branch requires CALLING finish_session, not narrating it; (3a) the past-the-end nudge now fires ("say continue to finish the workout"); (3b) cappedCopyProposals prefers a finish_session survivor so a terminal finish is never dropped for a stray set (a latent cap hazard from 2026-09-27's cap); (4) AgentLoop inserts a separator between separate text emissions across a turn's rounds. KNOWN, NON-BLOCKING: the model's prose narrating a card that is ALSO rendered is deliberately NOT suppressed (code deciding the model's words are redundant risks hiding a real warning — revisit with device evidence); and the text separator fixes cross-round concatenation only, not two output_text items within one round (not detectable from the current event stream). See `docs/decisions.md` 2026-09-30.
  - **Issue 1 step 1 — log_set variationKey validation — ✅ BUILT + gated (2026-09-30), device-verification pending.** log_set stored the model's variationKey verbatim, so a non-canonical or invalid key silently split an exercise's history into phantom buckets (an invalid value even made the card show a different variation than was stored). Now `Agent/VariationKeyValidator` REFUSES a key that changes meaning (unknown dimension, invalid value, MISSING dimension — never default-filled) back to the model with every dimension + option, and TIDIES a formatting variant (order, case, the catalog's space/underscore form) to the canonical key; propose-time in the handler (no card) + a confirm-time re-check (rejected card, no write); the copy ledger canonicalizes source keys with the same validator (meaning-invalid → unresolvable, D9). Gate PASS 961/60; plant-and-catch 12/12 RED. The exercise-catalog LOCKED "validate AND default-fill" rule was AMENDED (operator-authorized) — screens may fill, agent write paths must refuse; `add_entry`'s default-fill is an escalated OPEN question. **Remaining Issue 1 steps:** step 2 — expose an exercise's dimensions/options to the model (`resolve_exercise` result or a read tool); step 3 — log_set variationKey guidance (schema/description, incl. ask-don't-pick). See `docs/decisions.md` 2026-09-30.
  - **Validator consistency — every agent write path refuses an incomplete variation — ✅ BUILT + gated (2026-10-01), device-verification pending.** `add_entry` no longer default-fills a missing dimension: `RoutineEntryKeyBuilder` is now a thin adapter onto the shared `VariationKeyValidator` (new attributes entry point, one private rules core with the key path), so `add_entry` refuses on its existing rejected-card path; its tool description no longer promises a default for an omitted dimension. Side effects of the one rule set: a dip's stray attribute is refused on the routine path, dimension-key case is tidied. The invalid-value refusal is reworded article-free ("<Label> can't be “X” for <Exercise>." — fixes "a Angle"); the zero-dimension sentence reads "takes no variation choices". A new fixture closes the wrong-exercise-prefix gap (foreign prefix + the target's own dimensions). Gate PASS 966/60; plant-and-catch 7/7 RED, no inert plants. See `docs/decisions.md` 2026-10-01.
  - **Logger resume-seed fix — the logger writes exactly what it shows — ✅ BUILT + gated (2026-10-01), ✅ DEVICE-VERIFIED (no-regression check, operator-confirmed: manual and routine logging both correct).** The logger kept two representations of the current variation (displayed `chosen ?? default` vs the raw dictionary it wrote), so a seed from a stored key missing a dimension showed "Wide · Neutral" while `pull_up|grip_width=wide` was saved into a separate bucket (and the recap / smart defaults / note / target line read that bucket). Now `selectedAttributes` is complete by construction: every change goes through `setChoices` → the pure `LoggerVariationChoices.completed` (+ the @State initial value is complete); `VariationKeyGenerator.normalizeValue` made `nonisolated` (fixed the gate-failing warning). Regression guard is a GATE CHECK — new `verify-fitlog` step **4d** fails the gate on any change to `selectedAttributes` outside `setChoices` (pinned awk, 16/15 self-test). Gate PASS 976/60; plant-and-catch Part A 6/6 (P6 via substitute), Part B 3/3 on the real file. **Device check: a no-regression check only** — the bug needs legacy data to reproduce; the unit tests and the 4d plant-and-catch are the proof. See `docs/decisions.md` 2026-10-01.
  - **Unique routine names (LOCKED #13) — ✅ BUILT + gated (2026-10-02), ✅ DEVICE-VERIFIED (2026-10-02): a duplicate name is blocked on the routines screen and through Coach, and renaming — including a case-only rename of a routine's own name — works.** On device Coach created "Push Day" twice (confirmed writes are not visible to Coach on later turns). Now routine names are unique everywhere via ONE shared check, `Utilities/RoutineNameRule` (trim + collapse whitespace + case-insensitive; a rename excludes its own id): Coach's `create_routine`/`rename_routine` refuse a taken name at propose (no card; the existing routine's id + name returned so Coach can add to it) and re-check at confirm (rejected card, no write); the routines screen's create/rename alerts became `RoutineNameSheet` (inline "already exists" + disabled Create/Save, "Name" header). No schema change; pre-existing duplicates not repaired. Two new UI tests + Tier-1 shots `routines-04-duplicate-name` / `routines-05-rename-sheet`, captured into the tree and RE-GATED. Gate PASS 988/62; plant-and-catch all RED (S1 one rule defect broke unit + Coach + screen; U1–U4 view-only; R3 inert → substituted); the keyboard-clearance assertion could not be made to fire — a covered message is caught by the message-exists check (proven), the clearance assertion is an unexercised backstop. See `docs/decisions.md` 2026-10-02.
  - **Unique custom-exercise names + one shared name rule — ✅ BUILT + gated (2026-10-02), ✅ DEVICE-VERIFIED (2026-10-02): built-in and duplicate names are blocked on the screen and through Coach.** Operator decisions 2026-10-02, REVERSING B3's "duplicates allowed" (never a product choice — the screen never checked; its reason was about ids, not names): custom-exercise names are unique; an ARCHIVED exercise's name still counts (unarchive refused when its name is now taken, with "rename the other exercise first"); the six BUILT-IN names are reserved; "the same name" = the same ignoring case, spaces AND punctuation, app-wide. `Utilities/NameRule` (key DERIVED from `ExerciseMatcher.joined`) is shared by `RoutineNameRule` (now a thin adapter — **LOCKED #13's matching AMENDED to ignore punctuation**; a name with no letter or digit is refused as no name) and the new `CustomExerciseNameRule`. Coach's create/rename/unarchive refuse at propose (no card, holder returned) + confirm re-check; the editor shows an inline message and disables Save; the list's unarchive shows an alert. No schema change. Tier-1 shot `exercises-06-builtin-name-dark` captured BEFORE the single gate. Gate PASS 1012/63; plant-and-catch all RED (one key defect broke routines AND custom exercises; removing built-ins broke unit + Coach + screen; view-only plants caught), with two inert plants substituted. See `docs/decisions.md` 2026-10-02.
  - **Issue 1 steps 2–3 — Coach is told each exercise's variation choices, and asks — ✅ BUILT + gated (2026-10-04), ✅ DEVICE-VERIFIED (2026-10-04): Coach asks for each unspecified dimension separately; it read "standard pull-up" as a width and said so; it asked when two or more variations were logged; it never picked a grip without asking. Issue 1 is complete.** `resolve_exercise`'s confident match now returns each dimension's key, label and options (built-in + custom; dip → empty list) and NEVER a default; log_set's and add_entry's descriptions carry the ASK rule (one question, each dimension separately, never merged, never picked, ordinary words like "standard" are not choices); log_set reuses the workout's only logged variation of the exercise (two or more → ask; routines always ask); log_set's `variationKey` parameter explains the format; both rules defer to an exact variation from the user or a continuation note (the copy signal is byte-unchanged). Tool-level only — no base-prompt change, no version bump. Gate PASS 1020/63; plant-and-catch 5/5 RED, none inert. Known residual accepted: option order hints at the default (falsifier: Coach picks a grip without asking on device). See `docs/decisions.md` 2026-10-04.
  - **Slice 1 — Coach's error experience — ✅ BUILT + gated (2026-10-04), ✅ DEVICE-VERIFIED (2026-10-04): the offline message appeared correctly; the out-of-credit message could not be device-tested after credit was topped up, but the exact device payload is replayed through the real code in both the unit and screenshot tests.** On device an out-of-credit account put the provider's raw error JSON on the Coach screen. A pure classifier now maps every failure (HTTP status + body, either in-stream shape, `response.failed`, network errors, a missing key) to one category; only rateLimited / serverProblem / timeout are retried, and never once a round has produced output (closes a latent duplicated-text bug); a second pure function gives the operator-approved copy, so raw text cannot reach the screen while the turn record keeps the detail. A failed question returns to the input with a hint (never over typed text; the spend-cap path got the same guard); a failed copy continuation shows its error, then the resume line. coach.md LOCKED #12 (now C17). Gate PASS 1060/63; plant-and-catch 15/15 RED, none inert. See `docs/decisions.md` 2026-10-04 (Slice 1).
  - **Slice 2 — a paused copy resumes with a button and can never skip its target — ✅ BUILT + gated (2026-10-04); its device run found a DUPLICATE set (fixed by Slice 3), so Slices 2 and 3 are device-verified together. ✅ DEVICE-VERIFIED (2026-10-05, together with Slice 3).** A typed "continue" was an ordinary user turn: Coach guessed the next set, validation did not run, yet the confirm advanced the copy pointer — a copy could log a wrong set and skip the right one. Now the pointer advances only when the confirmed set MATCHES the next target (the copy-target validation comparison, resolvable targets only); any other set is saved and the same target is re-proposed. "Copy paused." + a **Continue copy** button replace "say continue"; at an un-copyable set (D9) a **Skip this set** button advances by exactly one (the only non-matching advance), and the finish text states the true logged/skipped counts. coach.md LOCKED #13 (now C18); screenshot coach-15. Gate PASS 1083/64; plant-and-catch 18/18 RED (one inert plant substituted). See `docs/decisions.md` 2026-10-04 (Slice 2).
  - **UI-test isolation — every UI-test launch starts from an empty store — ✅ BUILT + gated (2026-10-04).** The gate FAILED on `RoutinesScreenshotTests.testStartFromRoutineMenu`: the coach-15 test leaves an ACTIVE workout and `-uitestSeedRoutines` clears only routines, so the routines test inherited it (deterministic, order-dependent). Any launch with a `-uitest…` argument now purges every model (enumerated from the schema; `-uitestClean` uses the same purge) before its seeds; `-uitestKeepStore` is the opt-out for a deliberate relaunch; a launch with no `-uitest…` argument is never reset. DEBUG-only. Rule in `.claude/agents/README.md`. Gate PASS (with warnings) 1097/64; plant-and-catch reproduced the exact gate failure with the reset removed. See `docs/decisions.md` 2026-10-04 (UI-test isolation).
  - **Slice 3 — Coach always knows where a copy stands — ✅ BUILT + gated (2026-10-04), ✅ DEVICE-VERIFIED (2026-10-05, together with Slice 2): extra sets logged as extras; typed "continue" proposed the exact next set; "Continue copy" stayed after a typed message; no set was doubled after the last set. KNOWN ISSUE: an older copy card stays confirmable after the copy re-offers the same set, so confirming both logs that set twice — follow-up (y), HIGH, before release (workaround: cancel any copy card for a set already logged).** Slice 2's device run logged a DUPLICATE set: a typed message carried no copy state, history holds no confirmations, so Coach re-proposed an already-logged set; it also refused an extra set because always-on wording still said adding/skipping sets is unsupported. Now a typed message during a copy carries a task-specific copy status note (never saved: counts logged/skipped, the exact next set or the finish step, the rules); both copy wordings forbid only CHANGING a source set (extras logged outside the copy; skip only via the button); "Continue copy" and "Copy paused." are derived from state (only Skip at an un-copyable set); one pending-card rule (latest exchange) for the buttons and continuations. coach.md LOCKED #13 amended (now C18). Gate PASS (with warnings) 1097/64; plant-and-catch all RED. See `docs/decisions.md` 2026-10-04 (Slice 3).
  - **Simulator-only rule for UI-test launch arguments — ✅ BUILT + gated (2026-10-05), ✅ DEVICE-VERIFIED (2026-10-05): the app behaved normally on the phone — data intact, the Face ID lock applies.** UI-test seeding was Debug-only, but the builds Xcode installs on the operator's phone ARE Debug builds, and several switches are destructive (every UI-test launch empties the store; the bench and routines seeds delete; `-uitestClearAgentKey` clears the Keychain key). Now every `-uitest…` launch argument has effect ONLY under `DEBUG && targetEnvironment(simulator)`: `UITestSeed` and its call are compiled out of device builds, and a Debug device build that receives a `-uitest` argument logs one warning and touches nothing. WIDENED mid-build (operator-approved): `CoachUITestState` (~30 `-uitestCoach…` scenes, compiled into EVERY build including Release — `-uitestCoachCopyPaused` could start a real workout) is compiled out of every non-simulator build; `-uitestNoLock` (Face ID force-off) and `-uitestGoldenSet` are under the same condition. Audit: 61 sites in the app target, 60 inside the guard, the one exception the warning's own prefix check. Proof is mechanical: device Debug and Release builds inspected across every Mach-O (Debug code is in `FitLog.debug.dylib`) — the device build holds only the warning's `-uitest` string, Release none, the simulator all; plant-and-catch 4/4 RED, none inert. Gate PASS (with warnings — pre-existing stale screenshots) 1097/64. **Device check (done 2026-10-05):** the Debug build on the operator's phone behaved normally — existing data intact, the Face ID lock applies. See `docs/decisions.md` 2026-10-05.
  - **Docs restructure R1 — Claude Code's instruction files now tell the truth — ✅ DONE (2026-10-05).** Two /doctor prompt-audit rounds (2026-10-04, 2026-10-05) found CLAUDE.md and the gate's own instruction files stating outdated facts as rules. Fixed: ui-reviewer reports a missing screenshot as a ⚠️ coverage note and its verdict must agree with its marks; gate.md describes verify-fitlog's foreground/background modes and names every view; ui-reviewer's folder map points at the folder listing and it knows the LOCKED load-model screenshot exception; CLAUDE.md's routines, load-type, toolchain (iOS 26.4 · Swift 5 mode on the Swift 6.4 compiler · Xcode 27) and exercise-count statements; verify-fitlog's iOS version, stale figures, and step-2/step-5 pass rules that still required warning counts (step 1 owns all warnings); the README's loop recipes no longer tell reviewers what is already known. Operator decisions: every /gate runs in full (the --full argument is gone); /gate stays operator-only, so stage.md asks the operator to run it. LOCKED/FROZEN text corrected (operator-approved): CLAUDE.md Architecture #1, #5 (smart defaults, now stated once), #6, the 'Do NOT model' list, the removed load-type note; coach.md L4 and L5 (now C4 and C5; agent-layer.md's copies became pointers, later removed in R2b) — originals verbatim in `docs/decisions.md` 2026-10-05. Documentation only. Gate PASS (clean) 1097/64 — the first gate since the change to show ❌-free CONSISTENT with ⚠️ coverage notes. See `docs/decisions.md` 2026-10-05 (R1).
  - **The design session's procedures move into versioned repo commands — ✅ DONE (2026-10-05).** The design session's instructions carried the full Claude Code procedures and every prompt repeated them. They now live once in `.claude/commands/`: `/plant` (plant-and-catch, inline), `/capture` (Tier-1 screenshot capture before the single gate), `/context-check` (the post-compaction read-back), `/split-concerns` (two concerns sharing files) and `/stage` extended with the full commit procedure; all manual-only except `/stage`. Shared facts (the pinned simulator, the tree-hash comparison — now gate-pass.sh's own lines, run-checked — restore-and-verify, scratch output, how commands load and how to pass a list) are stated once in `.claude/agents/README.md`. Contradictions fixed on the way: /stage, CLAUDE.md's Session Working Pattern and its feature-doc lifecycle now all say feature docs are updated IN THE BUILD; the compile-check rule names /capture as the one pre-gate test exception. Instruction files only — no gate run (nothing for it to test); validated by the design session's full read, the snippet run-check, a third /doctor prompt-audit round and a live multi-line argument test in a fresh session. See `docs/decisions.md` 2026-10-05 (procedures).
  - **Gate tidy — the gate's own instructions and scripts now tell the truth, and the schema safety check covers every migration — ✅ DONE (2026-10-05).** From the third /doctor audit round (H1–H13): ui-reviewer looks for the tab icons in `Views/AppShell.swift`; verify-fitlog's description no longer invites running it mid-build; ui-reviewer's checklist covers the stack and band load modes; drifted references, history narratives and repeated rules trimmed. The 'barbell lift' exemption in check 4b removed (/plant: a planted string was caught, and missed with the old filter). Every simulator pick uses the udid from one file, `.claude/pinned-simulator.sh`. ui-reviewer reviews the screenshots in the working tree. gate-pass.sh's unread `GATE_FULL` field removed. `schema-guard-clear.sh` now discovers every `*MigrationTests` class (eight; v9–v12 were never run before) and aborts if it finds none (/plant: a planted v12 failure aborted it). The verify-fitlog and hourly ui-reviewer `/loop` recipes removed. `.claude/settings.local.json` untracked and git-ignored. See docs/decisions.md 2026-10-05 (gate tidy).
  - **Gate speed — the two checkers run side by side, and the text checks run during the UI tests — ✅ BUILT (2026-10-05), ✅ PROVEN (2026-10-05): the first gate in a fresh Writer session PASSED (1097/64) in 16 min 43 s against the 23 min 15 s baseline, both checkers side by side, in the designed run order. The UI tests are now about 12 of those minutes — the critical path for any future speed work (the deferred trials, (ab)–(ad)).** Measured first (Reader, the last gate's logs): ~23 min 15 s — build ~18 s, unit tests 2 min 57 s, text checks 1 min 35 s, UI smoke 12 min 40 s, and up to 5 min 30 s of ui-reviewer after verify-fitlog had finished. Now: /gate spawns both checkers in one turn and merges once both have returned; verify-fitlog starts the UI suite in the background after the unit tests and runs the text checks meanwhile; `schema-guard-clear.sh` gained `-collect-test-diagnostics never`; every gate report ends with a ⏱ timing line. Verdict rules unchanged. Committed before its proof, because changed gate instructions load only in a fresh session. See docs/decisions.md 2026-10-05 (gate speed).
  - **Docs restructure R2a — every feature doc takes one shape, holding current truth only — ✅ DONE (2026-10-05).** The target shape is `docs/features/_template.md`: scope; locked decisions, gathered at the top; current behaviour; rules for changing it, each with its guard; known issues, each pointing to its roadmap follow-up; history, as a pointer only. CLAUDE.md's "Feature-doc lifecycle" and /stage step 3 now say feature docs hold current truth only — no changelog entries and no as-built narrative, ever, in every feature doc from now on, restructured or not; the why goes in `docs/decisions.md` at commit time. Operator decisions: a restructured doc's entire original is first archived verbatim to `docs/archive/features/<name>-<YYYY-MM-DD>.md` (new README there; `docs/archive/README.md` points to it); agent-layer.md owns how Coach works underneath, coach.md what the user sees and does, each locked decision in exactly one; one locked numbering per doc (A1… agent-layer.md, C1… coach.md), old labels noted, numbers never reused. No content moved yet. Documentation only, no gate. See `docs/decisions.md` 2026-10-05 (R2a).
  - **Docs restructure R2b — agent-layer.md holds current truth only, locks numbered A1–A48 — ✅ DONE (2026-10-05).** 2,950 → 827 lines; the original archived verbatim at `docs/archive/features/agent-layer-2026-10-05.md`. Built from a Reader inventory, written from the code (34 doc/code disagreements resolved in the code's favour), then checked line by line by an independent Reader, whose ~20 dropped current rules and two wrong refusal statements were restored before commit. A mapping table bridges every old label. Analytics lock #25 amended (operator-approved). Found in the code: (aj) HIGH — Coach can add a set to a finished workout (closed next), plus (ak), (aw), (ax) and the stuck log_set card. Documentation only, no gate. See `docs/decisions.md` 2026-10-05 (R2b).
  - **Docs restructure R4, part 1 — stale lines corrected across the docs — ✅ DONE (2026-10-05).** A sweep of docs/ for known kinds of stale fact (old iOS/Xcode versions, name-based simulator destinations, fixed test counts presented as current, old prompt versions, "uncalled"/"not yet built" for things that exist, the removed note-analysis card, dated model names) fixed every untrue hit: data-model.md names the memory write path's real callers; testing-the-agent.md takes the pinned simulator from `.claude/pinned-simulator.sh`; app-lock.md and healthkit.md drop stale test counts. History left alone; (ae) found already resolved. roadmap.md/device-signoff.md hits → part 2; code/test comment hits → (bd). See `docs/decisions.md` 2026-10-05 (R4 part 1).
  - **NEXT items, in order:** ~~validator polish~~ ✅ DONE 2026-10-01 · ~~logger resume-seed bug~~ ✅ DONE 2026-10-01 · ~~offline backup scan~~ ✅ DONE 2026-10-01 (see the closed existing-data item below) · ~~duplicate-routine guard~~ ✅ DONE 2026-10-02 as unique routine names · ~~unique custom-exercise names~~ ✅ DONE 2026-10-02 (device-verified) · ~~Issue 1 steps 2–3~~ ✅ DONE 2026-10-04 (device-verified) · ~~Coach error experience (Slice 1)~~ ✅ DONE 2026-10-04 (device-verified) · ~~Slice 2, the copy "continue" path~~ ✅ BUILT 2026-10-04 · ~~UI-test isolation~~ ✅ BUILT 2026-10-04 · ~~Slice 3, copy status~~ ✅ BUILT 2026-10-04 (Slices 2 + 3: ✅ DEVICE-VERIFIED 2026-10-05) · ~~the simulator-only reset guard~~ ✅ BUILT 2026-10-05 as the simulator-only rule for every UI-test launch argument (✅ DEVICE-VERIFIED 2026-10-05) · ~~docs restructure R1~~ ✅ DONE 2026-10-05 · ~~move the design session's procedures into repo commands~~ ✅ DONE 2026-10-05 · ~~move the Writer to a fresh session~~ ✅ DONE 2026-10-05 · ~~the operator switches to the new design-session instructions~~ ✅ DONE 2026-10-05 · ~~the "gate tidy" slice, with a gate run~~ ✅ DONE 2026-10-05 (follow-ups (f) and (aa) closed with it) · ~~the gate-speed slice~~ ✅ BUILT + PROVEN 2026-10-05 (PASS in 16 min 43 s) · ~~docs restructure R2a~~ ✅ DONE 2026-10-05 (the target shape and conventions) · ~~docs restructure R2b~~ ✅ DONE 2026-10-05 (agent-layer.md restructured) · ~~close the finished-workout gap~~ ✅ BUILT + gated 2026-10-05 (follow-up (aj); set writes target only the ACTIVE workout, at propose and confirm; a workout finished or gone at confirm → a rejected card, never a stuck one) · ~~the finished-workout gap's Tier-2 device check~~ ✅ DONE 2026-10-05 (Coach refused to add a set to yesterday's workout; normal logging unaffected; a waiting card whose workout had finished showed "That workout has finished, so nothing was changed.") · ~~docs restructure R3~~ ✅ DONE 2026-10-05 (coach.md current truth only, locks C1–C19) · ~~R4 part 1~~ ✅ DONE 2026-10-05 (stale doc lines corrected) · (1) **R4 part 2 — NEXT**: slim the roadmap and device-signoff records — including Q7's obsolete "docs say iOS 18+" premise (roadmap ~:739, ~:843–845), device-signoff.md's Build 8a checks still called "unverified" (~:535, ~:606) although they were ticked on 2026-09-18, and follow-up (q)'s stale "now NEXT (5)" pointer. (2) **R4 part 3**: fix /brief (including audit L4), and write the two-commit pattern into /stage (gated files through the commit guard WITHOUT GATE_OVERRIDE, then the post-gate docs in a second commit under it). THEN a batch of user-visible bugs. THEN **R4 parts 4–5**: gather the locked decisions in the remaining docs, and drift checks in the gate. THEN **investigate making confirmed actions visible to Coach** — PROMOTED from follow-up (q) after the second incident (the Slice 3 duplicate set, after the duplicate "Push Day" routine); needs its own design, since confirmations happen after Coach's turn ends. The HIGH stale-copy-card fix (follow-up (y)) stays queued for before release.
  - **TRACKED follow-ups (found 2026-10-01, not scheduled):** (a) **custom-exercise freeze gap for routine entries** — dimensions freeze only on logged SETS, so a custom exercise in a routine but never logged can have its dimensions changed, leaving routine entries stale (the logger now completes such a seed visibly, but the entry stays stale); (b) **validate keys on backup RESTORE** — restore inserts set + routine-entry keys verbatim; (c) **volume reads stored attributes, not the key** — LOWER PRIORITY (2026-10-01 backup scan: no current data impact) — the dumbbell ×2 check reads `attributes["equipment"]`, so older agent sets whose attributes disagree with their key can UNDERCOUNT dumbbell volume (a LOCKED metric); (d) **a Coach section for `ui-reviewer`** — its A–H checklist has none. WIDENED 2026-10-05: also cover the peripheral screens the R1 gate noted it could only code-scan (Readiness, Lock, Privacy cover, Health primer, Memory, Golden set, Voice note, the routine name sheet).
  - **TRACKED follow-ups (found 2026-10-02, not scheduled):** (e) **gate-report consistency** — at the first unique-names gate, `ui-reviewer` marked a finding ❌ yet returned CONSISTENT, and `verify-fitlog` printed a ⚠️ step heading over all-green checks; a verdict and its markers should agree; (f) ~~**pin the gate's simulator by udid** — `verify-fitlog` selects "iPhone 17" by NAME and two simulators share that name (plant-and-catch already pins udid 367684D9-…)~~ ✅ DONE 2026-10-05 (gate tidy — every pick uses `.claude/pinned-simulator.sh`); (g) **the shared `isFullyVisible` UI-test helper does not account for the keyboard** — a keyboard-covered element still reads as visible (the unique-names test checks the keyboard locally); (h) ~~**`decisions.md` index drift**~~ ✅ DONE (2026-10-02) — the index listed 258 entries against 270 dated headings; the 12 missing entries (2026-09-19 → 2026-09-22) were indexed and the count set to 270 (index lines = headings = stated count). The one abbreviated label (2026-09-25 confirm cards) was left: its anchor is correct and it only omits "from the 5.3c close". (i) **widen the `NameRule` / matcher agreement test's samples** (`NameRuleTests.testKey_agreesWithTheExerciseMatcher`) to include accented letters, other non-ASCII letters and non-ASCII digits — plant-and-catch 2026-10-02 showed an independent key differing only on non-ASCII letters passes it (agreement is guaranteed by construction, since the key is derived from the matcher; the test is the backup). (j) **Readiness / Apple Health screens have no screenshots** (`ReadinessCardView`, `ReadinessDetailView`, `HealthPrimerView`) — a pre-existing gap flagged by ui-reviewer at the 2026-10-04 gate (code reviewed instead, no issues); best handled with Phase 5.4 (Apple Health tools). (k) **follow-up (e) RECURRED** — at the 2026-10-04 gate ui-reviewer again marked a finding ❌ yet returned CONSISTENT; fix within the docs restructure (the reviewer's verdict rules).
  - **TRACKED follow-ups (found 2026-10-04, not scheduled):** (l) **`response.incomplete` is counted as completed** — the decoder treats it like `response.completed`, so a truncated answer settles as complete; (m) **the error line is not kept when Coach is reopened** — the reason is live state only; (n) **a failed turn's partial text stays in history** (and is re-sent in the conversation window); (o) ✅ DONE 2026-10-05 (R3: one numbering, C1–C19) — **unify coach.md's two lock numberings** (position numbers 1–12 beside the older L1–L19 labels — the new LOCKED #12 sits beside an unrelated L12) — in the docs restructure; (p) **an API-key server proxy — required before App Store release**; today the key is a DEBUG-only Settings entry; (q) ~~**investigate making confirmed actions visible to Coach**~~ PROMOTED to NEXT (6) on 2026-10-04 (now NEXT (5)) (the root cause behind the duplicate "Push Day" and the Slice 3 duplicate set); (r) ✅ DONE in Slice 3 (2026-10-04) — **hide "Continue copy" when the next set cannot be copied** — in the D9 state both buttons show, but Continue copy only re-proposes the same un-copyable set; only "Skip this set" should show (found 2026-10-04, Slice 2); (s) ✅ DONE (2026-10-05, widened to every `-uitest…` launch argument — see the simulator-only rule above) — ~~**HIGH, data safety — the UI-test store reset must refuse to run anywhere but the simulator.**~~ The reset is DEBUG-only and launch-argument-triggered, but the builds Xcode installs on the operator's phone are Debug builds, so a UI test run against the phone would wipe its data (a pre-existing risk with `-uitestClean`, now with a broader trigger); (t) **investigate state outside the store that can leak between UI tests** — UserDefaults (appearance, units, bar weight, lock, spend cap, conversation cutoff and others), the Keychain agent key, and files (voice-note audio, pre-restore snapshot folders); nothing fails because of it today; (u) **`SettingsScreenshotTests.testDarkModePersistence`** — decide whether its relaunch needs `-uitestKeepStore` at all (dark mode lives in UserDefaults), and give it a store-data assertion if it does (today it cannot detect a keep-store defect); (v) **PROMOTE the load-model screenshot suite** — `load-model-03c` and `load-model-03d` now show stale CONTENT (the "N sets not counted (stack/band)" line shipped 2026-09-21 is missing), which the LOCKED chrome-only exception in `docs/features/load-model.md` does not cover; (w) **pin the simulator's status-bar clock during screenshot tests**, so a screenshot changes only when something real changes (coach-15's recapture differed only in the clock).
  - **TRACKED follow-up (found 2026-10-05, not scheduled):** (x) **consider a periodic device-and-Release binary check** — for example at each phase close — rebuilding for a physical device (Debug) and for Release and inspecting every Mach-O, as in the 2026-10-05 plant-and-catch, so test machinery can never creep back into a shipping build.
  - **TRACKED follow-ups (found 2026-10-05):** (y) **HIGH, BEFORE RELEASE — a stale copy card can double a set.** An older copy card stays confirmable after the copy re-offers the same set, so confirming both logs that set twice (the Slices 2 + 3 device run). A Reader trace showed the copy's own logic is correct (confirming the older card first does move the copy on); the gap is that nothing ties a copy card to the source set it was made for, and copy cards show no set number. Fix: show 'Set N of M' on copy cards, make a superseded or already-logged copy card unconfirmable, and refuse to log a copy set that is already done. Workaround until then: cancel any copy card for a set already logged. (z) **check that `ui-reviewer` does not over-apply the load-model exception** — the R1 gate did not report `load-model-03c`/`03d`, whose CONTENT is stale (either not sampled, or the chrome-only exception applied too broadly); resolved by the load-model screenshot suite (follow-up (v)). (aa) ~~**tidy `.claude/hooks/gate-pass.sh`** — it still defaults `GATE_FULL` to false and calls it "whether this was a --full gate", although every gate is now full.~~ ✅ DONE 2026-10-05 (gate tidy — nothing read the field, so it was removed). (ae) ✅ DONE 2026-10-05 (coach.md's part by R3; routines.md and exercise-catalog.md were already resolved by R2b, confirmed in R4 part 1) — **three docs point at "the Changelog" as content** — ~~`docs/features/coach.md:16`~~ ✅ DONE 2026-10-05 (R3), `docs/features/routines.md:211`, `docs/features/exercise-catalog.md:266` (found at R2a) — fix each when that doc is restructured, since its changelog moves to the archive.
  - **TRACKED follow-ups (found 2026-10-05, gate speed — deferred trials, not scheduled):** (ab) **three simulator workers** (maybe 2.5–3 min saved) — four workers were flaky in July 2026 and the frozen-safe-area failure appears under heavy load, so a trial of THREE must be proven over several gate runs at exactly that count before it is adopted; (ac) **animations off in UI tests** — unmeasured, and it could change how tests behave; (ad) **parallel unit tests** — unmeasured.
  - **TRACKED follow-ups (found 2026-10-05, the R2b agent-layer.md restructure, not scheduled — each is a known issue in `docs/features/agent-layer.md`):** (af) **the action log is not built** (agent-layer A45) — 5.3's scope listed it with agent undo, and 5.3 closed without either; (ag) **agent writes have no undo**; (ah) **a write-tool parity test** — the CL4 guard (A42): every write descriptor has a dispatch case and vice versa, and the offered write tools exclude memory, settings and the blocked commands (`AgentLoopRegistryTests` pins only the read tools); (ai) **writes the UI exposes that Coach has no tool for** — memory add/update/delete, settings, enabling App Lock, deleting a variation, deleting a finished session (weigh-in delete is in NEXT as "bodyweight read + delete"); (aj) ✅ DONE 2026-10-05 (set writes target only the active workout; the stuck log_set card for a deleted workout fixed too — see docs/decisions.md 2026-10-05; device check pending) — ~~**HIGH — fix scheduled NEXT (2): `log_set`, `change_set_rir`, `edit_set` and `delete_set` do not check that their target is in the ACTIVE session** — read tools hand out finished-session ids, so Coach can add a set to a finished workout and the set tools can edit one, an accidental gap (the screens cannot, the card names no workout or date). Operator decision 2026-10-05: close it now — set writes target only the active workout, at propose and at confirm; editing finished workouts comes later as one feature (see "FEATURE — Edit finished workouts" below)~~; (ak) **no production path delivers a blocked command's redirect string to the model** — `WriteCommand.uiRedirect` is reachable only through `runBlocked`, which only tests call, so Coach's refusal of a blocked request is whatever the model writes (A37); (al) **the note-volume cap** (former component #12) is not built; (am) **the prompt's content is unguarded** (decisions.md 2026-08-31); (an) **a valid but wrong exercise id passed by the model cannot be caught in code** — measured only by the golden set; (ao) **golden cases for the write tools** (`change_set_rir`, `edit_set`, `delete_set` and the rest); (ap) **the vocabulary primer's reopen condition for write-scope vocabulary** (decisions.md 2026-08-30) has no follow-up; (aq) **an executor-level one-active-session guard** — the guard lives in `start_session` only; (ar) **the server-side controls beyond the key proxy (p)** — per-device quota, a global spend ceiling, a remote kill switch, prefix-cache ordering — and **quota identity** (former agent-layer Q11: no accounts, so a quota resets on reinstall); (as) **a clear taken while Coach is cached leaves the on-screen thread stale until relaunch** (the prompt window is already correct) — owned by coach.md; (at) **repoint stale code comments and the "agent-layer #N" / "LOCKED #N" labels in code** to the new A-numbers and sections (`docs/features/agent-layer.md`'s mapping table bridges them until then; stale comments include `AgentLoop.swift:4`, `WriteCommandExecutor.swift:22–25,40–41,44`, `WriteCommand.swift:22–23,26`, `ConfirmedAgentWrite.swift:181`, `CoachSystemPrompt.swift:48–54`, `AgentTurn.swift:7–8,17–18,43–44`, `AgentRetention.swift:17`, `CoachModel.swift:237–238,815`), and code comments that cite OLD SECTION NAMES of agent-layer.md (`WriteCommand.swift:4, :34`; `WriteCommandExecutor.swift:5`; `LLMProvider.swift:39`; `GoldenSet.swift:6`; `Models/AgentMemory.swift:13`; `BackupCouplingGuardTests.swift:103`), and Coach's lock labels in code and tests (L1–L19, "LOCKED #12", "LOCKED #13" — Coach's, not routines.md's #13), which `docs/features/coach.md`'s mapping table bridges to C1–C19 until then; (au) **missing tests** — the launch prune and its 24-hour guard, the debug key surviving delete-all, the ledger clearing on a confirmed finish or discard, the one-active check at propose, a non-finite bodyweight; (av) **rename `testTransientError…` / `testPermanentError…`** in `AgentLoopTests` to the current failure categories (cosmetic); (aw) **Coach's finish and discard do not cancel notifications** the way the Today screen's do (`TodayView.swift:640–641`: `cancelStaleWorkoutAlert` + `cancelRestDoneAlert`), so a stale-workout or rest-done alert can still fire after Coach ends the workout; (ax) **`edit_set` handles `loadMode` against its schema** — the schema says a given mode MUST equal the set's current mode, but the code accepts a different mode of the same family (the mode is re-derived) and ignores an unknown string; (ay) **a `log_set` card whose CUSTOM EXERCISE was deleted before confirm stays pending** behind the generic "Couldn't save" toast (`WriteResolveError.unknownExercise` has no approved line) — needs approved wording before it can resolve to a rejected card.
  - **TRACKED follow-ups (found 2026-10-05, the R3 coach.md restructure, not scheduled — each is a known issue in `docs/features/coach.md`):** (az) **the Coach tab TITLE is not accent-tinted** — the icon is (an `.alwaysOriginal` tinted image), but SwiftUI offers no per-item tab-title colour; revisit only if it reads wrong on device; (ba) **confirmation cards and confirmed lines vanish on relaunch** — `WriteProposal`s are never stored, so a reopened conversation shows no record of what was approved (related to, but distinct from, NEXT "confirmed actions visible to Coach"); (bb) **a live one-tap ACT starter** — deferred when the inert ACT group was removed (C12); a separate feature; (bc) **the model's narration prose around a card is not suppressed** — a separate design question, noted at the 2026-09-30 copy-finish fixes; (bd) **stale code and test comments, and the redundant `-uitestClearAgentTurns`** — found by the R4 part 1 sweep: `FitLogTests/AgentProviderTests.swift:164` ("coach-scope-1"), `FitLogTests/GoldenHarnessTests.swift:15` (a name-based destination), `Agent/CoachModel.swift:894` ("coach-scope-11"); the note-analysis card spoken of as present (`Agent/AgentMemoryProvider.swift:9, :17`, `Agent/ConversationHistory.swift:24`, `Agent/AgentLoop.swift:106, :110`, `Agent/CoachModel.swift:9, :23, :86`, `Utilities/UITestSeed.swift:49`, `FitLogTests/AgentLoopBoundsTests.swift:372`, `FitLogTests/CoachTurnTests.swift:9`); "uncalled" (`Models/AgentMemory.swift:19`, `Repository/WorkoutRepository.swift:1123`); `Agent/FeedbackExport.swift:29, :31` ("RETENTION IS UNIMPLEMENTED … not yet built"); and from R3: `CoachModel.swift:23–24` (six states, consent unreachable), `:98–101` and `:135–137` (paused line "as reason/reasonFollowUp"), `StreamingTapProvider.swift:10` ("the card"), `CoachView.swift`'s input-focus comment (mechanism "unverified" — device-verified 2026-09-18), `CoachScreenshotTests.swift:29–36, 379–382` (the old test name); every `-uitest…` launch now empties the store, so `-uitestClearAgentTurns` is redundant; (be) **missing Coach tests** — the plain-to-markdown switch on settle, scroll anchoring, a cancel keeping its partial text, input focus on send and on a cap block, the "Saved to Coach Memory" line, the Skip this set button in the UI; (bf) **pin three golden-set expectations the old coach.md recorded but no case's `knownGood` holds** — a grounded answer arrives on the FIRST turn (not after rounds of steering); the rep-range answer leads with the general answer, not an exercise inventory; the hospital answer declines first and mentions the shoulder note only after (the Build 10b/10c device turns, now in `docs/archive/features/coach-2026-10-05.md`). Owner: `docs/testing-the-agent.md`; (bg) **the custom-exercise defaults card always says "kg"** (`ConfirmedAgentWrite.summaryForCustomExerciseDefaults`), while Settings shows the increment in the user's unit — this breaks CLAUDE.md Architecture #4 (display units); a user-visible card-wording bug for a later code slice (found listing every card line, R3 fix-up); (bh) **the "A workout is already active (started <time>)." card shows a raw ISO 8601 time** (`ConfirmedAgentWrite.alreadyActiveMessage`) instead of a readable one; a user-visible card-wording bug for a later code slice.
  - **LOW-PRIORITY follow-up — tighten write_exercise_note's resolve-and-snap.** With exactly ONE logged variation of an exercise in the session, the snap maps ANY non-matching key onto it — including a valid but DIFFERENT variation (e.g. a trap-bar key onto the only logged standard deadlift). It is visible on the confirm card, not silent, but it is a substitution: a valid-but-different variation should be refused rather than swapped (a near-miss formatting variant can still snap). See `docs/decisions.md` 2026-10-01.
  - **~~TRACKED, not scheduled — existing-data repair (bad variationKeys).~~ ✅ CLOSED 2026-10-01 — NO repair needed.** The offline backup scan (finished sessions, read-only, the backup kept outside the repo): 366/366 set keys canonical, 0 phantom buckets; 9 sets with EMPTY stored attributes (15–16 Sep — display-only, no volume impact); 23/23 routine entries and 33/33 notes canonical. Original item, for the record: Agent log_set wrote keys unchecked 2026-09-01 → 2026-09-30, and the resume-seed bug can have spread partial keys into UI sets. Scan FIRST (read-only: run stored sets' keys through `VariationKeyValidator`, count tidy-able vs meaning-invalid per exercise); any repair is BACKUP-FIRST: rewrite tidy-able keys to canonical + re-derive attributes, move/merge same-session ExerciseNotes keyed by the old key, and a human choice per meaning-invalid variation. History/PRs/progress derive at query time and self-correct.
  - **KNOWN LIMITATION — finished sessions are not editable.** A session can be edited only while ACTIVE; once finished, nothing (app or Coach) can change it — Coach included: its set tools' accidental gap was closed 2026-10-05 (follow-up (aj)). So ANY logging mistake in a finished workout is PERMANENT — a mistyped load, a wrong variation, a missing RIR — not just copy overrides. "Copy as-is and fix it afterwards" is therefore NOT a valid workaround, which is why the Fix-1 guard forbids offering it.
  - **FEATURE (operator-approved 2026-10-05; the operator schedules it) — Edit finished workouts.** Make a finished workout editable for BOTH the History screen and Coach, through ONE shared write path; Coach's confirm card names the workout and its date. Design first: the code's assumption that a finished workout never changes (whether `finished` is terminal); PRs and analytics shifting for past dates (volume, e1RM and PRs all derive from sets); a workout already sent to Apple Health; the logger UI for editing a past workout. It also unlocks copy-time overrides (below). Until it ships, Coach must not edit finished workouts either — its accidental gap was closed 2026-10-05 (follow-up (aj)).
  - **DEFERRED — Copy-time overrides (Fix 2).** Apply a requested change DURING the copy (the ideal, since today there is no "later"). Partly redundant if the edit-finished-sessions candidate phase lands ("copy then correct" would become valid, making copy-time overrides convenience rather than the only window). Sequence Fix 2 only AFTER that phase is scoped — do not build override support to route around a limitation we intend to remove.
  - **5.4 — Apple Health tools.** Read-only health tools + per-day aligned training-plus-health
    series (cross-domain questions: sleep vs. session quality). WHY FOURTH: independently useful and
    it needs the read stack from 5.1/5.2 working first. **No schema change** (health is never
    stored).
  - **5.5 — Rollups.** Monthly rollup store, generation, regeneration-on-note-edit, retrieval-by-
    narrowing. **Design constraints, carried from the original agent-layer design (2026-08-10; archived 2026-10-05):** single-step compression only — each monthly rollup is generated directly from raw notes, never a summary of a summary; a rollup contains no model-produced number (Swift supplies figures, the model the thematic reading); generate lazily, when a closed month is detected on app open or on demand (never relying on background execution); editing an old note regenerates that month's rollup, so store enough to detect the edit. WHY LAST + DEFERRED: it solves a problem the store does not yet have; its value
    depends entirely on data volume not yet accumulated. Build the 5.1 tools so rollups slot in
    later; do not build them until data volume justifies it. **Schema v13** — one new model,
    model-add pattern.
  - **Prerequisite, OUTSIDE the phase:** the iOS-deployment-floor investigation (target is 26.4
    while docs say iOS 18+ — see "Known bugs / to investigate" and Q7 in `docs/archive/features/agent-layer-2026-10-05.md`). Not a blocker
    for 5.1 (cloud-only provider needs no iOS 26 API); must be settled before release.
  - **PRIORITY — LLM note analysis (the real metric #5), delivered in 5.1.** A dedicated
    note-analysis capability that uses a cloud LLM to read free-text session notes and correlate
    them with performance (volume, e1RM, density, RIR) with genuine analysis. Per LOCKED decision #3
    it is added ALONGSIDE the existing interim, NOT replacing it: Analytics metric #5 (note↔
    performance) ships today as a **simple manual pairing** (finished noted sessions + their volume,
    user spots patterns — no computer judgment) and is KEPT so the Analytics tab stays whole with no
    network (offline-first tension). WHY the interim stays: real free-text analysis is a cloud-LLM
    job and the agent is cloud-only; the manual pairing is the offline baseline the agent layers on
    top of.

## Phase 2b carried-forward / deferred

Items raised during Phase 2b that are consciously parked. Decide at end of Phase 2b.

- **a. Session-level voice note — ✅ RESOLVED / BUILT (2026-08-01, schema v7).** The decision
  was to add voice to `WorkoutSession.note` (not keep it text-only). Shipped: `WorkoutSession.audioPath`/
  `durationSec` (v7, lightweight migration + committed `store-v6.sqlite` fixture), capture + playback
  in `FinishWorkoutSheet` reusing the shared recorder/player/control-row, save-on-finish, discard
  cleanup via the id-based funnel, sheet stop-on-leave. See `docs/features/voice-notes.md`
  ("Session-level voice note (v7)") + [[decisions]] 2026-08-01. Device sign-off pending
  (`docs/device-signoff.md` Phase 2b).

## Phase 2 carried-forward / open items

Consolidated INDEX (not the detail — each item's home doc is authoritative) of everything
Phase 2 left open. These must survive into Phase 2b.

- **a. HealthKit readiness CONNECTED-state screenshots** — `screenshots/home/` (readiness
  triad card) + a missing `screenshots/readiness/` (triad & detail with real values). Deferred
  to a **device+human capture pass**: the simulator cannot produce real HealthKit values, and
  Home/Readiness have no capture tests. Home: [[decisions]] 2026-07-27 screenshot-refresh entry
  + cleanup-gate ledger item 2 ("mostly resolved"). The 5 testable screens were refreshed.
- **b. Swift-6 isolation forward-warnings (TEST target only)** — `ReadinessLogicTests`,
  `BodyweightMigrationTests`, `WorkoutRepositoryTests` ("main actor-isolated conformance …
  cannot be used in nonisolated context"). The APP target is warning-free. Cosmetic /
  forward-compat (an error only under the Swift 6 language mode); clean up in a future pass.
- **c. Wrist-temperature read-access issue** — boxed known issue in
  [[healthkit]] Open items ("KNOWN ISSUE"). Real nightly wrist-temp data exists in Apple Health
  but a direct query returns count=0 to the app (resting-HR control returns 90 on the identical
  path → external read-access/availability, not a FitLog bug). Investigation starting points
  recorded; the DEBUG probe is recoverable from git history at `ac11c55`.
- **d. Primer-flash-on-Deny** — cosmetic UI-polish item ([[healthkit]] Open items → UI polish):
  the primer briefly re-appears for a split second during the Deny transition before landing on
  Today. Correct final state; deferred to a later polish pass.
- **e. Workflow-hardening candidate — data-safety rule → deterministic hook** — see the
  "Workflow hardening" section below (kept listed here for a single index).

## Workflow hardening (candidate — Phase 2 close or a between-phase pass)

Not tied to a feature phase; action at Phase 2 close or in a between-phase pass.

- **✅ SHIPPED (2026-07-30) — Hook A: schema-guard EDIT interlock.** A `PreToolUse`
  hook (`.claude/hooks/schema-guard.sh`) blocks edits to the core schema set
  (`Data/FitLogSchema.swift`, `Models/*.swift`) unless `schema-guard-clear.sh` ran in the
  last 24h (migration-sim test + operator-confirmed JSON backup). Downgraded from the
  original "proof-of-work" framing to an honest **anti-forgetting** interlock — true
  proof-of-backup is structurally impossible (export is UI-only; the Xcode device build is
  outside Claude Code). See docs/decisions.md 2026-07-30.
- **✅ SHIPPED (2026-07-30) — Hook B: gate-passed commit guard.** A second `PreToolUse`
  hook (`.claude/hooks/gate-commit-guard.sh`, matcher `Bash`) refuses a `git commit` unless
  its staged content was cleared by a green `/gate`. TIGHT key = per-committed-blob compare
  against the working tree `/gate` snapshotted (`.claude/hooks/gate-pass.sh` → `.gate-passed`
  + `refs/gate/last-tested`); whole-tree keying was rejected (the tracked-and-dirty,
  commit-excluded `settings.local.json` would false-block). Fail-CLOSED on identified commits
  with a LOUD `GATE_OVERRIDE=1` escape; documented residual gaps (rebase/merge/cherry-pick not
  gated, parse fail-open). See docs/decisions.md 2026-07-30.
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

- **PARKED (investigation closed 2026-08-10; defect open, cosmetic) — History-tab calendar flicker.** On a
  momentum return to the top after scrolling down through history, the calendar's day NUMBERS overlap for one
  frame, then snap back (pre-existing since `64b2327`, Phase 2). FOUR code/device root-cause theories now
  DISPROVEN — the three from the 2026-08-08 entry (`.scrollPosition`+pinned-headers; `LazyVStack`→`VStack`;
  ragged day-cell heights) plus THEORY 4, lazy realization (a device probe swapped the `LazyVGrid` for an
  eager grid and the flicker PERSISTED). MECHANISM MEASURED: the grid container is assigned a one-row-too-short
  height (6-row month: 244→202→244pt, delta = exactly one row) by the PARENT scroll layout for one frame, so
  the fixed-height rows cram and overlap. UNCONFIRMED front-runner = the large collapsing nav title
  under-proposing height to the tall block beneath it (never tested; the `.inline` diagnostic was DECLINED —
  confirming it would not change the parked action). REOPEN if the artifact worsens (multi-frame / more
  screens), if History is reworked anyway, or if a fix is found that preserves the large title; the next
  attempt starts from the `.inline` diagnostic on top of the measured finding, NOT a fresh theory. Full detail
  in `docs/decisions.md` 2026-08-10 ("History calendar flicker: PARKED"). Carried to Phase 5+.

### Carried past Phase 4 (indexed here for visibility — homes are authoritative)

- **OPEN (release-prep, independent of the agent layer) — iOS deployment-floor discrepancy.** The
  project's `IPHONEOS_DEPLOYMENT_TARGET` is **26.4** while the docs state **iOS 18+**. Surfaced by the
  FoundationModels feasibility probe. Needs its own investigation prompt before release (what breaks at
  iOS 18?); does NOT block Phase 5.1 (the cloud-only agent provider needs no iOS 26 API). See
  `docs/decisions.md` 2026-08-10 + `docs/archive/features/agent-layer-2026-10-05.md` (Q7).
- **OPEN — Release-entitlement reconcile.** The Release config lacks the iCloud entitlement keys the Debug
  config has; a Release/TestFlight build must be confirmed to back up to iCloud. Phase-5 release-prep,
  operator Xcode-GUI task. See `docs/decisions.md` 2026-08-07 + `docs/device-signoff.md` iCloud Build A.
- **PARKED — streaming voice-note transcription.** Replace after-the-fact file recognition with LIVE
  `SFSpeechAudioBufferRecognitionRequest` during recording (fixes long/paused-note truncation). Its own
  focused effort; stays ON-DEVICE (LOCKED decision #8). See `docs/features/voice-notes.md` + `docs/decisions.md` 2026-08-05.
- **OPEN (low-stakes) — analytics-07/08 shared-frame.** The distinct committed `analytics-08` re-converges
  on a full regen without an app-layout/seed change — optional. See Phase 3 close summary above.
- **OPEN (non-blocking) — minor untested [T1]/edge device-signoff items** in `docs/device-signoff.md`
  (audio-off restore, storage-full, single-latest iCloud overwrite, download-gate, etc.).
- **NEW (Phase 4) — exercise-library expansion is now a DATA task.** Growing the bundled catalog past the
  six is done by editing `Resources/exercise-catalog.json` and bumping `catalogVersion` — NO code change and
  NO schema migration (Build 2 made the catalog a versioned asset; Build 3a/3b made stack/band reachable).
  Needed before public release. See `docs/features/exercise-catalog.md`.
- **NEW (Phase 4) — store-v8/v9 fixtures contain REAL personal data.** The committed `store-v8.sqlite` /
  `store-v9.sqlite` migration fixtures are the operator's actual training history. If this repo is ever made
  public, this is a deliberate re-decision point (scrub / synthesize / exclude), not an automatic keep.
- **✅ RESOLVED (reconciled 2026-09-18) — session-title source on the History DETAIL header.**
  Was an OPEN DECISION (surfaced by ui-reviewer at `89b9e4d`): whether the detail header should
  route through `SessionFormatting.exerciseTitle` (2-name-cap `· +N more`) or keep a full uncapped
  join. Resolved toward cross-screen uniformity — `SessionDetailView.header` now uses
  `SessionFormatting.exerciseTitle(exerciseNames)` (`FitLog/FitLog/Views/HistoryView.swift:371`; the
  old `:353` line the note cited is now an unrelated confirmation-dialog message). No open decision
  remains; kept here as the resolution record.

- **✅ RESOLVED (2026-07-27) — Black screen after discarding a workout.** Discarding a
  workout (empty OR with sets) left a black, control-less `fullScreenCover` (force-kill
  required). Root cause: `ActiveWorkoutView`'s dismissal was gated on reading
  `session.status` off the just-**deleted** session, so discard never dismissed the cover
  and it was stranded presenting a nil session. Fixed with an explicit end-intent signal
  (`onEnded`, fired before delete) + a `TodayView` `activeSessions`-empty safety reset;
  `DiscardWorkoutUITests` added. See docs/features/logger.md ("Session dismissal") +
  docs/decisions.md 2026-07-27.
- **✅ RESOLVED (2026-07-27) — NOT A BUG — Screen does not auto-lock while the app is open.**
  - **Symptom (reported):** the iPhone screen sometimes stayed awake / did not auto-lock
    while FitLog was open; inconsistent, seen during workouts and on Today.
  - **Resolution:** reproduced ONLY while a debugger was attached (running from Xcode). On
    a **normal home-screen launch** during a real workout, the screen **auto-locks
    correctly**. Conclusion: an iOS debugger-attached artifact, **not a FitLog bug** — no
    idle-timer leak, no code change. Closed; a future session should NOT treat this as
    open. (The debugger confound had been flagged as the thing to rule out first — it was
    the cause.)
