# Roadmap & status

> **New here?** This is the project's working log, so it is long, and much of it is history. Newer notes stand above older
> ones, and a newer note wins. "The operator" is the owner of the app. The open work is under "NEXT" and in the follow-up lists.

The current phase, what comes next, and every open item: follow-ups, deferred work, candidates, features
and release readiness. CLAUDE.md's CURRENT PHASE line points here. This file holds CURRENT state only.
History lives elsewhere: the full roadmap as it stood on 2026-10-06 — every done item, build-by-build
record, superseded plan and dated gate result — is archived verbatim at
[`archive/roadmap-2026-10-06.md`](archive/roadmap-2026-10-06.md), and the reasoning behind each change is in
`docs/decisions.md` under its date. Device sign-off state is in `docs/device-signoff.md`.

**Done work moves out (operator, 2026-12-31).** The note of a finished build and a closed follow-up label
stand in this file only until the next clean-up. A clean-up moves them, word for word, to
[`archive/roadmap-closed.md`](archive/roadmap-closed.md). It is due when this file is larger than 300 KB.
It changes records only: no code, no gate.

**Labels.** A follow-up keeps its label for life: `(a)`…`(zz)`, then `(f703)`…`(f1006)`, is one running series, and a letter is never
renumbered or reused. Closed labels are listed at the end and, after a clean-up, in [`archive/roadmap-closed.md`](archive/roadmap-closed.md), so an old reference still resolves; a follow-up
moves to that closed line once it is done and, where a device check applies, device-verified. The next new
follow-up is `(f1007)` — (ii) is skipped, and after (zz) the series goes on with a number, `(f703)`, `(f704)`, … (see
the notes under "Open follow-ups"). Older, section-local series (Phase 2 "item a", Phase 4 "carry (f)", 5.3c "follow-up
(c)") are always written with their prefix.

## Current phase

**CURRENT PHASE: v2 Phase 5 (Agent layer) — sub-phases 5.1–5.3c are closed (5.3c on 2026-09-24); the work since then runs as the operator's sequence below (set 2026-09-30; R4 parts 2 and 3 ✅ DONE (2026-10-06)), and Phase 5.4 (the Readiness card, with Coach on top — redefined 2026-10-25) follows it, with a fresh design + Claude Code session pair.**

### NEXT — in order

The operator's order of 2026-12-30, after the audits of the app. One feature at a time, each with its own
design and its own phone test. The labels are notes under "Open follow-ups".

1. **The trust fixes** — a failed action never looks done, and no voice note is lost: (f852), (er), (wn),
   (cx), (fg), (dq), (f910). **BUILT** (2027-01-01, slices 1 to 8, the last code commit 91a2994). The phone test
   passed on 2027-01-01: all eleven checks are signed off in `docs/device-signoff.md`. Closed: (dq), (er), (wn), (f910), (f852) —
   see "Closed follow-up labels" — and the first half of (cx). Still open: the second half of (cx), and (fg), which is
   work for the manual loop.
2. **Speed** — the Health calculations leave the main thread; Coach lays out only the messages on screen;
   hidden tabs stop redrawing. **BUILT** (2027-01-01 to 2027-01-02, slices 1 to 6 and slice 7, the phone fix; the last
   code commit 9da065a). The phone test passed on 2027-01-02: all eight checks are signed off in `docs/device-signoff.md`.
   Still open: what a hidden tab does when a set is saved, (f987).
3. **Wrong numbers** — (bn), (df), (f912), (f913), (f914), (f915), (f916). **BUILT** (2027-01-02, slices 1 to 6, the
   last code commit 55c6392). The phone test passed on 2027-01-02: all ten checks are signed off in
   `docs/device-signoff.md`. Closed: (bn), (df), (f912), (f913), (f914), (f915) and (f763) — see "Closed follow-up
   labels". Still open: (f916), whether Stats shows a workout that has just ended; none of the ten checks tried it, and
   the operator still has to check it on the phone.
4. **Coach's words match its tools** — (f757), (f902), (wo).
5. **The tests** — fewer, shorter and faster tests; no change of the app.
6. **Coach's new sign-in, without a server of the operator's** — it replaces the key server of (p). With it:
   (zj), (f818), (zy). Then Coach's cost: (xf), (f847).
7. **The iCloud backup feature** — "Back Up to iCloud" asks before it replaces a copy: (qm), (rw), (rt),
   (dv), (bv), (f911), (gv), (qh), (rp), (rc), (ql), (jj), (qj).
8. **The App Store steps and the launch** — (fu) first; (jd), (yh), (yi), (ar), (ct), (f919), (ut), (nb),
   (ia), (f917), (jc), (f922), (f923), and the lines under "Release readiness".
9. **The AI readiness note** on the Readiness detail screen ("FEATURE candidates" below).
10. **The speech fix** — a long voice note can lose text before a pause ("PARKED — streaming voice-note
    transcription" below).
11. **The logo**, if anything is left to do.
12. **The app's junk code** — last; it changes nothing the user sees.

**Parked — the operator will return to it:** "ready to push" suggestions from lifting history (Phase 5.4
slice 4), to be redesigned on double progression for today's planned exercise (`docs/decisions.md`
2026-10-31); a trial on an M1 MacBook Air (8 GB) — one full gate, watching its time and memory pressure —
before any move.

Finished builds up to 2026-12-31: their notes stand, word for word, in [`archive/roadmap-closed.md`](archive/roadmap-closed.md).

The older plans of this list stand, word for word, in [`archive/roadmap-closed.md`](archive/roadmap-closed.md).

## Open follow-ups

One line or two each; the owner doc, where there is one, holds the detail.

**Label note (operator, 2026-10-28):** from the next label on, skip (ii), which reads like a roman numeral; the next new
label is (ij).

**Label note (operator, 2026-12-15):** after (zz) the series goes on with a number — (f703), (f704), … — the number is the label's place in the series; no letter label is made after (zz).

**How this part is ordered (operator, 2026-12-31).** The notes stand in topic groups. Lost data and privacy
come first, and each note there stands on its own. Inside a group: **Before we go live**, then **Soon after**,
then **Later**. Every note keeps its label and ends with the date it was found. A new follow-up is written at
the end, under "New — not yet in a group", with its found date; the next clean-up puts it into its group. A
closed or merged note moves, word for word, to [`archive/roadmap-closed.md`](archive/roadmap-closed.md).

### AT THE TOP — each note stays on its own

#### 1. Lost data: the user can lose something for good, or a failed action looks done

**Before we go live**
- (cx) Voice notes: a transcription that never returns — a recognizer that gives neither a final result nor an error —
  would leave a card at "Transcribing…" (not seen on a device). Owner: `docs/features/voice-notes.md`.
  Its first half is closed (2027-01-01, 927f51b, slice 7 of the trust fixes): a recording in progress is stopped and
  kept when the logger goes away or the app goes to the background. (found 2026-10-12)
- (ut) FitLog/FitLog/Views/SessionDetailView.swift — Tapping a SET's trash on the only set of a variation sends the user to the card's "Delete Exercise?" dialog, which deletes the variation's note and its voice recording too (HI4). The message reads "Delete {variation}? This removes its 1 set." (or "This removes 1 set.") and never mentions the note or recording. A user who meant to remove one set can lose a note and recording that the dialog didn't name. The routing is what the docs and the feature describe, and the user does confirm deleting the exercise, so this is a wording follow-up for the operator, not a bug in the build. (score 6) The same matter as (uw).
  The review's finding R5-2:F3; the operator accepted it on 2026-11-29 (question q2), as approved in the design
  (decision 8, P14). Any new wording of the message needs his approval. (merged in: (uw), 2026-12-31) (found 2026-11-29)
- (fg) MEDIUM — an interrupted UNDO leaves recordings unreachable: its newer safety copy becomes the one Undo picks,
  and a second Undo then prunes the source snapshot that still holds them (`BackupService.restoreFromLatestPreRestoreSnapshot`,
  `pruneOldPreRestoreSnapshots`). Owner: `docs/features/settings-export.md`.
  Noted 2027-01-01: it stays open. It lives wholly in `Repository/BackupService.swift` and is work for the manual
  loop; the trust fixes do not build it (`docs/decisions.md` 2027-01-01). (found 2026-10-18)
- (qm) The live reading may not show the copy's state on another iPhone or after a reinstall (decision 4). With an old-style `.FitLogBackup.fitlogbackup.icloud` placeholder, the presence check is true but the resource values are read on the real URL, which does not exist. That read throws, the reading becomes unavailable, and the status line disappears. Separately, before iCloud has synced the folder's metadata, a copy that is only in iCloud may not be listed on the phone yet and reads as "Not backed up yet". Only a real device can answer it; the doc records the live reading as NO GUARD (`FitLog/FitLog/Repository/ICloudBackup.swift` `liveCopyState(percentUploaded:)`; review round 1, R1-F3, scored 6). Since 2026-11-28 (d9a8ddb, settings-backup-row-always-value, slice 2) the first case also shows on the main Settings screen: while the reading is unavailable, the Back Up to iCloud row's status line disappears and the main screen's Backup and Restore row reads "Unavailable" (in grey), until the next backup replaces the copy — see (tq). What this follow-up asks is unchanged; it stays open. Owner: `docs/features/settings-export.md`.
  On a new iPhone or after a reinstall the row can so read "Unavailable" for a long time although iCloud backup works,
  and the user can think that it does not; before that change the row showed nothing there. The word is the approved
  one for this state (`FitLog/FitLog/Utilities/SettingsRowValues.swift`; scored 6). (merged in: (tq), 2026-12-31) (found 2026-11-21)
- (rt) The hold taken when the confirmation "Restore from iCloud Backup?" appears is released only by that alert's two buttons. If the alert goes away any other way, the count never drops back, and no automatic backup starts again until FitLog is relaunched; nothing tells the user — the row just keeps an older "Last backed up" date. Ways this can happen: on iPad, the window is closed while the alert is up but FitLog stays running (the trigger is a static object, so its count outlives the window); or the alert fails to appear because a result alert from an earlier restore appears on Settings' NavigationStack at the same moment, and SwiftUI clears the flag without running a button. The restore's own hold (its `defer`) is always released. No data is lost directly, but the protection the user turned on quietly stops. Nothing tests it; the doc lists the screen's calls as NO GUARD (`FitLog/FitLog/Views/SettingsBackupView.swift`; review round 3, R3-N1, scored 4). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (dv) After a successful restore, a recording that fails to copy is only logged — the user still sees "Restore
  Complete". Telling them needs approved wording. Owner: `docs/features/settings-export.md`.
  The other silent case: a restore can keep the phone's recording instead of the backup's. It is only logged, and
  "Restore Complete" does not say so. (merged in: (fz), 2026-12-31) (found 2026-10-16)
- (gv) MEDIUM — if a saved restore's copy can't get its trusted name, "Restore Complete" still shows, and the "Last
  pre-restore backup" line and the Undo offer an OLDER copy without warning. Owner: `docs/features/settings-export.md`.
  The Known issues entry and step 4b of the doc also do not name a crash AFTER the save but before the trust rename.
  That is the one case where the pending copy is the only data from before the restore, and the app does not offer it.
  (merged in: (gz), 2026-12-31) (found 2026-10-24)
- (f911) "Back Up to iCloud" removes the old copy before the new one is written (`ICloudBackup.swift`,
  `replacePackage`), so a failed copy leaves no backup in iCloud. A recording that fails to copy is skipped in
  silence, and routines, custom exercises, weigh-ins and memories are exported as empty when their read fails.
  Built with the iCloud backup feature. (found 2026-12-30, the audits)

**Soon after**
- (eh) A "kept" recording can't actually be recovered — nothing points to it, and the launch's temp sweep removes it
  (`placeRecording` branch (c); `TempFileSweeper`'s recording temps). Owner: `docs/features/voice-notes.md`.
  The other side is a privacy point: in Apple's rare replace failure, when the new take goes in instead, the OLD take
  stays wherever Apple left it — outside `VoiceNotes/`, without `.complete` protection, and never cleaned up
  (`VoiceNoteStore.placeRecording`, branch (b)). The recovery logic is nested three branches deep inside one catch; a
  small helper would make it clearer. (merged in: (eg), (el), 2026-12-31) (found 2026-10-17)

**Later**
- (se) After a failed Log the view still clears the RIR choice (`inputRIR = nil` runs whether or not the save succeeded), so the one more tap on Log that decision 4 promises stores the set WITHOUT the RIR the user picked. Decision 4 promises only that the typed load and reps stay, and `docs/features/logger.md` documents the reset, so it is today's behaviour kept on purpose; the retried set still carries a missing RIR the user has to notice and correct (`FitLog/FitLog/Views/ActiveWorkoutView.swift` `logSet()`; review round 1, R1-F1, scored 3). Owner: `docs/features/logger.md`. (found 2026-11-22)
- (cs) The weigh-in log: `UserDefaultsKeys.defaultBodyweightKg` is retired but still defined and set by `UITestSeed`;
  and the Settings weigh-in field is cleared even when the save fails, losing the typed value. Seen again 2026-11-19
  (Settings — safe confirmations and honest weight fields, slice 3, review round 1, R1-F2, scored 2): the clear now
  lives in `BodyWeightField.takeKilogramsToLog()` (`FitLog/FitLog/Utilities/BodyWeightField.swift`), which empties the
  field before `SettingsView.logWeight()` tries the write, so a fix must change both files; no stored data is lost.
  Owner: `docs/features/analytics.md`. (found 2026-10-12)

#### 2. Privacy: data can leave the phone, or stay where it should not

**Before we go live**
- (zj) FitLog/FitLog/Agent/AgentHealthToolExecutor.swift — The Health consent is checked once, before an await that can take seconds: a HealthKit refresh, plus a wait for a refresh already running. If the user turns the consent off during that wait, the figures are still returned and sent to the provider in the same turn. A49 says a call without the consent returns no figure. This can happen today: the switch is there, in Settings → Coach (corrected 2026-12-31, read in the code). (score 6)
  `get_readiness` is the wide case (`FitLog/FitLog/Agent/AgentHealthReadiness.swift`): it waits for the refresh, and
  it also polls a refresh already running. The loop does not check the consent again before the next request either,
  so the window exists in general. A second, smaller point in the same file (score 2): `get_readiness` awaits the
  source's refresh() before it looks at the access state. When Apple Health was never connected or is not available,
  `HealthKitManager.refresh` then runs its queries for types never asked for, and sets `lastRefreshed` and `signals`
  in memory. The app's own path, `ReadinessRefresh.run`, refuses unless `isHealthDataAvailable &&
  hasRequestedAuthorization`. The answer is still right (not connected, or unavailable). After a later Connect, the
  access state can read accessOff for a moment, until the primer's refresh lands. (merged in: (zi), (zn), 2026-12-31) (found 2026-12-15)
- (f818) FitLog/FitLog/Agent/CoachModelCardsNote.swift — The cards note does not respect the conversation cutoff. It reads `CoachModel.thread`, and the thread reloads only when the Coach cover appears again (`screenAppeared`). So when a cutoff is set while Coach stays open, the next turn still sends the cards of the exchanges that the cutoff hid, along with any lost-question user text. Two things set a cutoff that way: Not now on a Health card while the Health consent was granted (`declineHealthTapped`), and the A49 cut at the top of `beginRun` (for example after a provider switch). The history follows the cutoff, but the note does not, so the note can re-send to the provider a card text (such as a note card's text that Coach drafted from a Health answer) that A49's cut exists to stop. No decision orders the note to read past a cutoff. (score 6)
  Three more symptoms of a screen that does not follow the cutoff at once. (1)
  `FitLog/FitLog/Agent/CoachModelCutoffReload.swift` (score 6): when Coach sets the cutoff itself — the A49 check
  before a turn (`beginRun` → `cutConversationIfHealthAnswersLackConsent` → `setConversationCutoff`), or Not now over
  a grant — nothing updates `loadedCutoff`. The next time the cover appears, `screenAppeared` rebuilds the whole
  thread through `loadThread`, which never rebuilds in-memory state. So the turn that ran AFTER the cutoff stays
  visible but loses its pending write cards, its memory offer, its Health card and its re-read line. coach.md, "Clear
  Conversation", says that only turns at or before the cutoff lose their cards. No test seeds a card on a turn after
  the cutoff. Nothing stored is lost; the user has to ask again. (2) A turn already running when the cutoff is set
  (Turn Off, or Clear while an answer streams) still joins the thread on screen when it settles and stays there until
  the next cutoff change; the prompt window already hides it (score 2). (3)
  `FitLog/FitLog/Agent/CoachModelHealth.swift` (score 4): after an automatic cutoff the screen keeps showing exchanges
  that the model no longer receives, and on the next open they are gone with no message, though the user never chose
  Clear Conversation. That breaks coach.md's "the screen and the model see the same turns" and C13's description of
  the cutoff. Nothing is deleted. Owner: `docs/features/coach.md`. (merged in: (f720), (f723), (zw), 2026-12-31) (found 2026-12-28)
- (zy) FitLog/FitLog/Agent/CoachModelHealth.swift — The memory rule works per turn: only a turn that itself called get_readiness or get_readiness_history offers no memory. A later turn that repeats a Health figure from the conversation window without calling a Health tool still offers its ⟦REMEMBER⟧ fact. A tap on Remember then stores that figure in AgentMemory, which goes into FitLog's backup and iCloud. This matches A49's wording but not its stated reason. The user sees the fact text before saving it. (score 6)
  A second review gave the same finding (score 6). Its example: the user asks about readiness, a LATER turn calls no
  Health tool but still has that answer in its window, and it offers to remember "HRV has been low this week". A49's
  WHY says that this must not happen; only the lock's wording ("an answer of a turn that read Health") is met. (merged
  in: (f705), 2026-12-31) (found 2026-12-15)
- (jc) RAISED PRIORITY (scored 6) — the store's file protection class is still the deferred default
  (`docs/security.md`, "Deferred hardening — SwiftData store file protection"), and the store now also holds a daily
  health-derived summary. Owner: `docs/security.md`.
  The class today is `CompleteUntilFirstUserAuthentication` (Phase 3 security deferral (i)); raising it needs its own
  investigation of the paths that write while the phone is locked. (merged in: "DEFERRED — SwiftData store-file
  protection class" of "Known limitations", 2026-12-31) (found 2026-11-01)

**Soon after**
- (f877) docs/security.md — security.md names body weight as part of the training data in the OpenAI paragraph only. The paragraph for Anthropic, the default provider in every Release build, still says just 'the tool results — the user's training data —'. A reader of the default path's paragraph doesn't learn that weigh-ins and each workout's stored body weight now go to Anthropic. (score 4) (found 2026-12-30)
- (fv) A Settings action to discard recovered data — a recovery's copies folders and lists are never cleaned up, by
  design, so every recording present at a recovery stays (even after its note is deleted), invisible in the app, not in
  the app's export, and in device backups. Owner: `docs/features/voice-notes.md`.
  It must also reach these leftovers. A crash in the middle of a copy leaves a hidden `.partial` file in a copies
  folder, which the app never touches, and a crash can leave a hidden `.tmp` list file beside the store. A recovery
  made BEFORE the recordings list existed (before 2026-10-19) has no list, so the orphan sweep stays off for it and a
  restore neither replaces nor removes audio; only this discard action can resolve it. (merged in: (fx), (fy),
  2026-12-31) (found 2026-10-19)

### Voice notes and the database

#### 3. Voice notes and the database: tests, logs and small faults

**Later**
- (fw) A recovery's recordings list and its temporary file don't get `.complete` protection — they hold only recording
  ids. Owner: `docs/features/voice-notes.md`. (found 2026-10-19)
- (fi) The staged-copy clean-up's primary protection — running once at launch, with the launch time as the cut-off
  (`AppDelegate.runVoiceNoteOrphanSweep`) — has no test. Owner: `docs/features/voice-notes.md`.
  The orphan sweep has the same hole: no gate check forbids a call to it outside the AppDelegate's once-per-launch
  gate (`LaunchSweepGate`), so that call site has NO GUARD today. Owner: `.claude/agents/verify-fitlog.md`. (merged
  in: (do), 2026-12-31) (found 2026-10-18)
- (ep) VN4's wording still says `deleteVariation` has "both note-delete loops" — it now has one — and names the
  funnel's older form (`deleteAudio(forId:)`, where the repository's deletes call `deleteAudio(forId:in:)`). Lock
  wording, for the operator. Owner: `docs/features/voice-notes.md`. (found 2026-10-17)
- (ek) The logger's stop-on-failure (`ActiveWorkoutView.attachRecording`) has no test — moving the attach steps into a
  testable type would allow one, and a gate check could forbid `deleteAudio` inside the two attach functions. Owner:
  `docs/features/voice-notes.md`. (found 2026-10-17)
- (da) The voice-note file side of cleanup: the calls that use the real folder (`deleteAudio(forId:)` and the rest)
  have no automated test, because `VoiceNoteStore.directory()` is not injectable (decisions.md 2026-08-01). The
  orphan sweep's logic and `reprotectAll(in:)` are tested on temp folders (2026-10-16), and the delete funnel itself is
  now exercised against a temp folder through `deleteAudio(forId:in:)` (`WorkoutDeleteAllOrNothingTests`, 2026-10-17);
  only the real-folder call stays untested. Owner:
  `docs/features/voice-notes.md`.
  Two optional tests are missing too: that the finish sheet's held session is intact after a rolled-back failure
  (`session.isDeleted`, and a read), and that a recording which can't be deleted is logged, not thrown
  (`VoiceNoteStore.deleteAudio(forId:in:)`). Owner: `docs/features/history.md` too. (merged in: (eq), 2026-12-31) (found 2026-10-12)
- (jm) The v13→v14 migration test skips `WorkoutSet.attributes` (the per-set variation store), though it claims
  every field — the same gap as (jf) (scored 6). Owner: `docs/data-model.md`.
  (jf) was the same gap in the migration test of the step before, found on 2026-11-01 (scored 6). (merged in: (jf),
  2026-12-31) (found 2026-11-01)
- (gb) `openStore`'s preservation test doesn't reach its file-by-file checks for a wrong-location defect (/plant N6
  failed early, when the fresh open threw) — rework it so the fresh open doesn't depend on the real files moving; and
  its "set aside exactly once" check can't catch a second attempt. Owner: `FitLogTests/StoreLocationTests.swift`. (found 2026-10-24)
- (gc) `openStore` loses the original load error when the second open also fails, and the crash message says "after
  preservation" even when nothing was preserved. Owner: `docs/features/voice-notes.md` ("Where the store is"). (found 2026-10-24)
- (gd) The new log line says "no store file" for a folder or a symlink at the store path too, and voice-notes.md
  quotes it. Owner: `docs/features/voice-notes.md`. (found 2026-10-24)
- (gf) `openStore` takes the schema separately from its configuration, so the two could disagree. Owner:
  `docs/features/voice-notes.md`. (found 2026-10-24)
- (gg) The sweep reports "can't tell" as "recovery pending", so logs and tests can't tell the two apart; and the test
  helpers (temp folders, defaults, recordings) are duplicated in four test files. Owner: `docs/features/voice-notes.md`
  and the test suites. (found 2026-10-24)

### Backup

#### 4. iCloud backup: the status row and the upload

**Before we go live**
- (ql) Some network errors still count as an upload failure. Since slice 4 (fix round 1, 47820b3) seven offline or network errors count as no internet, alone or wrapped at any depth, and a remembered upload failure clears once iOS reports the copy fully uploaded — what this follow-up first described (two exact codes only; wrapped errors, `NSURLErrorNetworkConnectionLost` and `NSURLErrorTimedOut` counted as failures; a failure that outlived the upload) is fixed. Still counted as the general upload failure: `NSURLErrorDomain` CannotConnectToHost (-1004), CannotFindHost (-1003), DNSLookupFailed (-1006), DataNotAllowed (-1020) and InternationalRoamingOff (-1018); `NSPOSIXErrorDomain` ENETDOWN and ENETUNREACH; and "CKErrorDomain" ServiceUnavailable (6), CloudKit's own "server not available". If iOS reports one of these offline, the row shows the orange "The backup couldn't upload. Please try again later." instead of "Waiting to upload", until the copy uploads. Phone check 3 was signed off on the operator's phone on 2026-11-21, on the fixed build: "On the fixed build, Airplane Mode shows Waiting to upload, not the orange error; back online it uploads and shows the date." Which error iOS reported there was not logged ((qz)); the codes listed above are still counted as an upload failure. The set of seven is flagged for the operator (`FitLog/FitLog/Repository/ICloudBackup.swift` `uploadFailure(from:)`, `isOfflineOrNetwork(_:)`; first found in slice 2's review round 1, R1-F2, scored 6; the new sites in slice 4's review round 1, R1-F-1, scored 6). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (rc) Only a quota error at the top level means iCloud full. A quota error wrapped inside another error, or FileProvider's own quota error ("NSFileProviderErrorDomain" -1003, insufficientQuota), shows the general "The backup couldn't upload. Please try again later." instead of the iCloud-full message that points to Export. It was the same before this slice. Reported, not built (DON'T BUILD THE UNASKED) (`FitLog/FitLog/Repository/ICloudBackup.swift` `uploadFailure(from:)`; review round 1, R1-F-5, scored 4). Owner: `docs/features/settings-export.md`.
  Three more points of the same function. (1) The raw error is never logged: when `uploadFailure(from:)` maps an error
  to the general upload failure, nothing records its domain and code; only the write failure is logged ("[FitLog] ⚠️
  iCloud backup failed"). So if the orange upload line shows on the phone, nobody can tell which error caused it
  (scored 3). (2) `isOfflineOrNetwork(_:)` follows `underlyingErrors` with no depth limit and no guard against a loop;
  an error chain that contains itself would overflow the stack and crash the app, and the check runs on every 1-second
  reading while Settings is open. iOS builds these errors, so it needs a malformed one (scored 3). (3) No test checks
  that the CloudKit and FileProvider codes count only in their own domains: without the domain check for codes 3, 4
  and -1004, Cocoa's "file not found" (`NSCocoaErrorDomain` 4) would count as offline (`NSURLErrorDomain` -1004 is
  CannotConnectToHost), and every test would stay green;
  `ICloudBackupTests.testUploadFailure_everyOfflineOrNetworkError_alsoWrapped_isNoFailure_andNothingElseIs` checks
  only the reverse (scored 1). (merged in: (qz), (ra), (rb), 2026-12-31) (found 2026-11-21)

**Later**
- (qk) Two watches of the Back Up to iCloud row can overlap, and the old one stops the shared percent query the new one relies on. If the Backup and Restore screen is closed and quickly opened again, the old `.task`'s `defer { seams.stopWatching() }` can run after the new task's `startWatching()`. The new start did nothing because the query was still running, and the old stop then drops it; the new watch never starts it again, so the row shows "Uploading…" with no percentage until the screen is reopened. `start`/`stop` keep no count of watchers (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `watch()`, `FitLog/FitLog/Repository/ICloudBackupPercentQuery.swift`; review round 1, R1-F1, scored 4). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (qn) Right after the write, the first reading may still see the replaced copy's "uploaded" flag. The model awaits the upload and reads at once, so if iOS reports the new copy as uploaded before it has uploaded, the tick and "Last backed up" show early. This is the smaller bet of decision 7; it is either never or every backup, and only phone check 1 can say which. Phone check 1 was signed off on the operator's phone on 2026-11-21, on the fixed build: "On the fixed build, Back Up to iCloud showed Preparing…, the progress bar, the tick, then Last backed up: Today." (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `backUp(_:)`, `refresh()`; review round 1, R1-F4, unscored — for the operator). Checked in the code 2026-12-31: the code still reads at once after the write; the phone check of 2026-11-21 showed progress first, then the tick (`docs/device-signoff.md:230`), and no test can prove "never", because it depends on iOS. Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (qo) The awaited upload survives leaving the screen. If the user backs up, leaves the Backup and Restore screen (Settings still open) and comes back after the upload finished, the first uploaded reading shows the 3-second "Backed up" tick before the date. Decision 3 says the row shows the copy's state at that moment (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `awaitingUpload`; review round 1, R1-F5, scored 3). Seen again 2026-11-21 (automatic iCloud backup, slice 1, review round 1, R1-F2, scored 6): since the row's model is the app's one model (`ICloudBackupRowModel.shared`, a57140d), `awaitingUpload` also outlives the Settings sheet. Back up, close Settings while the copy is still uploading, and reopen Settings minutes or days later in the same app process: the first fully uploaded reading shows the 3-second "Backed up" tick, and the main screen's Backup and Restore row shows no value during it, instead of going straight to the date. Before, a new sheet built a new model with no awaited upload. Neither the doc's Known issues nor its description of the tick mentions it (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `awaitingUpload`, `FitLog/FitLog/Views/SettingsView.swift`). Since 2026-11-27 (4d47ae4, settings-backup-row-busy-value, slice 1) the main screen's Backup and Restore row shows the copy's own date during the tick, so the clause "shows no value during it" no longer holds; only the rest of (qo) remains: the awaited upload still outlives the Backup and Restore screen and the Settings sheet, so the Back Up to iCloud row shows the 3-second "Backed up" tick before the date, and the doc still does not mention it. Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (qp) While uploading with no percentage, the row draws a determinate progress bar at value 0. An empty bar can read as "nothing uploaded" instead of "uploading" (`FitLog/FitLog/Views/SettingsICloudBackUpRow.swift`; review round 1, R1-F6, scored 3). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (qr) The signed-out "no status line" check of P9 has not been seen to fail. The plant p9-status-signed-out (`ICloudBackupRow.state(for:)` returning `.notBackedUp` for `.unavailable`) and its substitute stayed green in `SettingsBackupScreenUITests.testBackupScreen_threeGroupsInOrder_theirRows_theFootnotes_andTheSignedOutICloudRows`. `ICloudBackupRowModel.refresh()` sets `.unavailable` for an unavailable reading (`.iCloudOff` if signed out meanwhile) before it calls `state(for:)`, and `state(for:)` also gives `.unavailable` for it, so the two hold the same rule, and a break at either one alone may leave the row correct. The test does assert that there is no status line; what is missing is a plant at a site that test can catch, such as the view or the model's own guard. The unit test `testNotAvailable_showsNothing_evenWithARememberedFailure` covers the model's guard, but no plant was run against it (`FitLog/FitLog/Utilities/ICloudBackupRow.swift`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift`; the plant record, slice 2; the Lead's score, how often 1 × how bad 3 = 3). State names brought in line 2026-11-28 (539a340, settings-backup-row-always-value, slice 1): the state `.hidden` no longer exists — `ICloudBackupRow.state(for:)` and `ICloudBackupRowModel.refresh()` both now give `.unavailable` for an unusable reading. What this follow-up asks for is unchanged. Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (tu) FitLog/FitLogUITests/SettingsScreenshotTests.swift — In the new testMainBackupRowICloudFullDark, the check that no descendant of the settingsBackupRow element carries the label "Last backup failed" most likely can never fail: a List NavigationLink row is usually exposed as one combined element whose children are not separate descendants. The "!" case is already caught by assertMainBackupRow (its value list reads 'Last backup failed', and the rest of the row's text must be empty) and by the text check just above it. Test tidiness only. (score 2)
  Three more weak checks of this row. (1) `backup(_:now:)` (SettingsRowValuesTests ~:94) and `row(_:now:)`
  (ICloudBackupRowModelTests ~:123) still return `SettingsRowValues.BackupRow?` although `backup` cannot return nil,
  so `XCTAssertNotNil(tick, "the tick has a value")` (SettingsRowValuesTests ~:156) can never fail, and the comment at
  ~:138 ("never no value") describes a case that no longer exists (score 1). (2) docs/features/settings-export.md and
  the `SettingsBackupRowLabel` comment say "Words only: no spinner, tick, bar or percentage on this row.", but only
  "never a percentage" has a guard, and the invariants list does not say NO GUARD for the rest:
  `testMainBackupRowPreparingDark` says "(words only, no spinner)" and never looks for an activity indicator or a tick
  (score 2). (3) In SettingsMainScreenUITests,
  `testBackupRow_duringTheTick_readsToday_andTheBackupScreenStillReadsBackedUp` ends with
  `XCTAssertEqual(app.alerts.count, 0)`, once, under `-uitestICloudBackupTick`, where nothing can raise an alert, so
  it can never fail (score 1). (merged in: (ts), (tm), (tn), 2026-12-31) (found 2026-11-28)
- (tr) FitLog/FitLog/Utilities/ICloudBackupRowModel.swift — Follow-up (tp) can now be seen. `shared` fixes its first state when it is built. If FitLog launches signed out and the user signs in later, the next time Settings opens the main row reads "iCloud Off" instead of "Checking…" while the first reading runs. That reading's first container lookup can block. It lasts until that reading returns. Before this change both states showed nothing. (score 4)
  The mechanism: `shared` is a lazy static, and `isSignedIn()` fixes its first state when it is built. After a later
  sign-in the model so stays `.iCloudOff`, not `.checking`, until its next refresh. When (tp) was written both states
  were blank, so nothing visible differed (score 1). (merged in: (tp), 2026-12-31) (found 2026-11-28)
- (to) FitLog/FitLog/Utilities/ICloudBackupRowModel.swift — The doc comment (and docs/features/settings-export.md, the 'Three blank states' paragraph near line 805, and ICloudBackupRow.State.checking's comment) says `.checking` lasts 'from the build until the first reading returns' / 'the first reading's result replaces `.checking`'. In the code two other paths also replace it without any reading: a backup's start sets `.preparing` (backUp), and a refresh while `isSignedIn()` is false sets `.iCloudOff` with no reading. Doc wording only: the row is blank either way. (score 2)
  One more comment to complete (`FitLog/FitLog/Utilities/ICloudBackupFakeStatus.swift`, and the matching sentence in
  docs/features/settings-export.md, ~:851; score 1): for `-uitestICloudBackupChecking` it says that "a tap's write
  returns at once". It does, but the reading right after the write never returns while the sheet is open, so after a
  tap the row stays on "Preparing…". It is a simulator-only test fake. (merged in: (tt), 2026-12-31) (found 2026-11-28)
- (rj) The signed-out "no Frequency button is enabled" checks pass trivially when no button carries `backupFrequencyRow`: `rowButtons.contains { $0.isEnabled }` is false for an empty array, and neither test first asserts that at least one such button exists. In `SettingsBackupScreenUITests.testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept` the coordinate tap that follows ("opens no menu") still catches a Frequency row that can be tapped; the picture test `testBackupAutomaticSignedOutDark` has no second check, so if the menu Picker were not exposed as a button, a Picker without `.disabled` would stay green there. The check's shape was a test-only choice flagged for the operator (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift`, `FitLog/FitLogUITests/SettingsScreenshotTests.swift`; review round 1, R1-F1, scored 4). Owner: `docs/features/settings-export.md`.
  More weak checks in the backup tests. (1) `testAutomaticBackup_turnedOnWithABackupDue_showsPreparingAtOnce` stays
  green when the switch's start is delayed by up to about 8 seconds, because `assertICloudStatus` polls for
  `UITestWait.element` = 8 s; "no delay" is pinned only by the trigger test's `delay.asked.isEmpty` (scored 2). (2)
  `attemptSettingsSwitchFlip` (`ScreenshotVisibility.swift`) taps the dimmed switch three times, so two flips that
  took effect would cancel out; today `isEnabled == false` guards the rule (P9) on its own (scored 2). (3)
  `testFrequencyMenu_offersItsFourOptions_andTheChoiceIsKeptThroughOffAndOnAndARelaunch` never checks that no OTHER
  option is offered; the unit test pins `AutoBackupSettings.options`, so only an option the view adds itself would
  slip through (scored 2). (4) In `testBackupDataCardDark` the comment says "and there is no Frequency row", but
  nothing checks it (scored 1). (5)
  `ICloudBackupStartTests.testAutomaticBackup_raisesNoToast_whateverTheWriteThrows_andTheTapStillAsksForItsAlerts` can
  fail with no real cause: a toast left over from an earlier test is cleared by the test host's window
  (`ErrorToastHost`, `reporter.clear()`) while the test checks that `ErrorReporter.shared.message` is unchanged; the
  token check alone is robust; `ICloudBackupRowModelTests` ~:121–133 has the same pattern (scored 2). (6) The last
  check of `testBackUp_stillShowsPreparing_andCannotBeTapped_afterSettingsIsClosedAndOpenedAgain`,
  `XCTAssertEqual(app.alerts.count, 0)`, can never fail: under `-uitestICloudBackupPreparing` the write never returns
  (scored 1). (7) No test checks that the "!" of a failed backup is really drawn: the UI tests read its VoiceOver
  label "Last backup failed", and the unit test only the constant `backupFailedMark == "!"`; it rests on the picture
  settings-21 (`SettingsBackupRowLabel.swift`; scored 2). (8) Tidiness (scored 1): `SettingsMainScreenUITests` copies
  the private helper `tapBackUpToICloud` of `SettingsBackupScreenUITests` instead of sharing it in
  `ScreenshotVisibility.swift`; `ICloudBackupRowModel.Seams.sleep`'s comment still says "the watch's poll interval"
  (the loop is now `follow()`); and some comment and doc lines are longer than their files' usual width
  (`SettingsView`'s `dataGroup`, `ICloudBackupFakeStatus.swift`, `ICloudBackupRowModel.swift`,
  `SettingsBackupView.swift`, `docs/features/settings-export.md`). (merged in: (rs), (rk), (rl), (rm), (rh), (ri),
  (qw), (qx), 2026-12-31) (found 2026-11-21)
- (re) A reopened Settings sheet first shows the shared model's last state — for example "Uploading…", or a status from a past visit — until the first new reading from `follow()`/`watch()` arrives. Before, each sheet's new model started with no state, so nothing stale ever showed. The window is short but visible on the main screen's Backup and Restore row and on the Back Up to iCloud row (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `shared`, `FitLog/FitLog/Views/SettingsView.swift`; review round 1, R1-F3, scored 4). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (rf) The live seams in `ICloudBackupRowModel.makeForApp()` — `settings: .standard` and `write: { context, includeAudio in try await ICloudBackup.backUp(context: context, includeAudio: includeAudio) }` — are exercised by no test. Hard-coding `includeAudio: false` or `true` there, or pointing `settings:` at another suite, keeps every test green: the unit tests build their own seams, and the UI fake's write ignores both arguments. Not a bug today; a way to break P8's "passes the Include voice recordings setting to the write" unnoticed (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `makeForApp()`; review round 1, R1-F4, scored 5). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (qv) While the Backup and Restore screen shows, two polling loops run on the same model at once: the sheet's `follow()` and the screen's `watch()`. That doubles the iCloud readings (two `ubiquityContainerURL()` lookups and two resource-value reads each second). An older reading that returns after a newer one also overwrites it, because `refresh()` drops a stale reading only across a backup start (the generation) or a tick, not between two loops, so the Back Up to iCloud row can briefly step back, e.g. "Uploading… 41%" to "Uploading… 40%", until the next reading. The tick is protected by the `tickOwner` check after the await (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `follow()`, `watch()`, `refresh()`; review round 1, R1-F3, scored 3). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (gm) Nothing calls or tests `ICloudBackup`'s new `service:` seam. Owner: `docs/features/settings-export.md`
  ("iCloud"). (found 2026-10-24)
- (cg) An iCloud backup that fails after building its package leaves `tmp/FitLogBackup.fitlogbackup` behind
  (`ICloudBackup.backUp`); the temp sweep deliberately doesn't match that name. Owner:
  `docs/features/settings-export.md`.
  A test gap on the export side: no unit test would notice if `SettingsView` went back to a bare share sheet, without
  `ExportShareSheet`, which deletes the export copy after sharing. (merged in: (ck), 2026-12-31) (found 2026-10-10)

#### 5. Automatic backup

**Before we go live**
- (rw) The operator answered "later" to the phone check "Set Frequency to "Daily" with your last backup from yesterday or earlier, then turn Automatic Backup off and on: a backup starts at once and the row shows "Preparing…", the upload and the tick — real iCloud only exists on the phone" (2026-11-21), in his words: "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." Not yet tested on the phone; he will report any issue. The device sign-off check stays open until he answers it. An operator answer, not a review finding: unscored. Owner: `docs/features/settings-export.md`.
  Three more phone checks of the same feature got the same answer, "later", on the same day (2026-11-21), and stay
  open in `docs/device-signoff.md`. (1) With Automatic Backup on and a backup due, open FitLog from the home screen:
  it opens normally, with no lag, and a few seconds later the main Settings screen's Backup and Restore row shows
  "Today". (2) With "Include voice recordings" on and a backup due, open FitLog and scroll Today straight away for
  about 10 seconds: no stutter or freeze. This is the bet of the feature's decision 10: the backup is built on the
  main thread (`ICloudBackup.backUp` → `BackupService.exportContainer`). No stutter has been reported. If one is, the
  fix is to build the backup off the main thread; it changes `FitLog/FitLog/Repository/BackupService.swift`
  (schema-coupled) and is manual-loop work. (3) Start a workout with a backup due, then leave and reopen FitLog during
  it: no backup runs ("Last backed up" keeps its old date) until the workout is finished and FitLog is opened again.
  (merged in: (rx), (ry), (rz), 2026-12-31) (found 2026-11-21)
- (rp) An automatic backup whose upload later fails is retried the next day only if the row model has remembered the failure, and only the row's `refresh()` remembers one — while Settings is open, or the one reading right after a backup's write. The trigger's `readCopy()` remembers nothing and `isDue` ignores the copy's own failure, so when the user never opens Settings, a copy carrying an upload failure (iCloud full, an upload error) counts as done by its date and the next try is N days later, not the next day. Decision 5 lists "fully uploaded, uploading, or waiting" by date and gives the row's remembered failures a daily retry; a copy carrying an upload failure sits between the two, and no P4 row pins either reading. Small in practice, because iOS resumes a pending upload by itself (`FitLog/FitLog/Utilities/AutoBackupSchedule.swift` `isDue`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `readCopy()`; review round 1, R1-F5, scored 6). Owner: `docs/features/settings-export.md`. (found 2026-11-21)

**Later**
- (ro) Breaks of the trigger that leave every test green: (a) the opening's `stillWanted` ignored (passing `{ true }`) — every drop test drops during the delay, so the guard after the wait alone passes them, and a period that ends during the copy reading would still back up; (b) the trigger passing `rememberedFailure: nil` or `lastAttemptDay: nil` instead of the real values — no trigger test sets a remembered failure, so the once-a-day retry is never exercised end to end; (c) a constant `frequencyDays` (e.g. always 30) instead of the user's preference — the due case uses no copy and the not-due case a copy made today, so the chosen frequency is never read through the trigger and a broken Daily would ship; (d) the empty-store read moved from step 3 to right after the wait, before `readCopy()` — P11's deletion happens during the delay, so the test can't tell "just before the start" from "after the delay"; (e) the step-3 re-read of the switch and signed in replaced by `true`, because step 1 guards both. The code is correct today; these are gaps against "a condition that is ignored must turn a test RED" (`FitLog/FitLog/Utilities/AutoBackupTrigger.swift` `runConditions`, `FitLog/FitLogTests/AutoBackupTriggerTests.swift`; review round 1, R1-F3, scored 6). Owner: `docs/features/settings-export.md`.
  The restore hold has gaps of the same kind (scored 6): (a) deleting the hold that `restoreFromICloud()` takes
  (`AutoBackupTrigger.shared.restoreBegan()`) — nothing tests the screen's restore, and the doc says NO GUARD; (b)
  deleting its release in the `defer` (`restoreEnded()`) — after one Restore from iCloud no automatic backup starts
  again until FitLog is closed and reopened, silently; (c) reading `restoreInProgress` at step 1, before the
  `readCopy()` pause, instead of at step 3. Removing the condition from `shouldBackUp`, or passing a constant `false`,
  does turn tests RED (`FitLog/FitLog/Views/SettingsBackupView.swift`). For (c), "Rules for changing it" in
  `docs/features/settings-export.md` claims a guard that does not exist (scored 2): it says that "the hold is read
  just before the start, never earlier", but
  `testRestoreFromICloudBegunDuringTheDelay_startsNoBackup_theHoldIsReadJustBeforeTheStart` calls `restoreBegan()`
  during the delay, before `readCopy()`, so it proves only that the hold is read after the wait. (merged in: (rr),
  (ru), 2026-12-31) (found 2026-11-21)
- (rn) A risk for slice 3. `testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept` and `testBackupAutomaticSignedOutDark` end with `autoBackupEnabled = true` in the simulator app's real UserDefaults, with no teardown. The reset (`AutoBackupSettings.resetForUITestLaunch`) runs only on a `-uitest…` launch, so the hosted unit-test app, or a plain DEBUG run on the pinned simulator, starts with the switch on. Once slice 3's trigger on opening exists, such a launch would test the due rule; a backup would be attempted only if iCloud were available, and the pinned simulator is signed out. No user data is involved: it is simulator test state (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift`, `FitLog/FitLogUITests/SettingsScreenshotTests.swift`, `FitLog/FitLog/Utilities/AutoBackupSettings.swift`; review round 1, R1-F6, scored 4). Extended at slice 3 (the schedule), a new site: the unit-test host app now runs the real trigger — `ContentView.onAppear` calls `AutoBackupTrigger.shared` in the host process, with `UserDefaults.standard`, the real store and real iCloud. On a host that is signed in, with the switch on, a workout and a backup due, a real backup would run about 5 seconds into a unit-test run, write `autoBackupLastAttemptDay` and remove `iCloudBackupLastFailure` in `.standard`, and the real-state tripwire would fail whichever armed test is running, a confusing failure. The tripwire's `appLaunchKeys` doesn't exempt these keys (`TestIsolation.swift` was outside the slice's fence), and the doc's sentence that the trigger's own seams "are built in no unit test" is true of the tests only (`FitLog/FitLog/ContentView.swift`, `FitLog/FitLog/Utilities/AutoBackupTrigger.swift`; slice 3 review round 1, R1-F6, scored 2). Owner: `docs/features/settings-export.md`. (found 2026-11-21)

#### 6. Restore, Undo and the safety copies

**Before we go live**
- (jj) The restore warning "Replaces all current data" (`SettingsView` ~:404, ~:526) is no longer exact — the readiness
  history survives a restore. Owner: `docs/features/settings-export.md`. (found 2026-11-01)

**Soon after**
- (b) Validate keys on backup RESTORE — restore inserts set and routine-entry keys verbatim. (found 2026-10-01)
- (f836) A restore from a backup while a workout's detail is open is in no test. (score 1 = HOW OFTEN 1 × HOW BAD 1) Owner: `docs/features/history.md`. (found 2026-12-29)

**Later**
- (qg) P11's wiring is unguarded. `SettingsBackupActionsTests` proves each of the four actions reports once, only on success, and that `barWeightReload(for:)` reloads a field; but nothing turns RED if `SettingsView` passes another closure (e.g. `{}`) as `onDataReplaced`, or if `SettingsBackupView` calls `BackupService` directly and skips its `actions`. Either way the old typed bar would be written back over a restored one when Settings closes. The doc records this as NO GUARD; the live code is correct today (`FitLog/FitLog/Views/SettingsView.swift`, `FitLog/FitLog/Views/SettingsBackupView.swift`; review round 1, R1-F2, scored 5). Owner: `docs/features/settings-export.md`. (found 2026-11-20)
- (gx) A well-formed discard marker naming an unmarked crash copy makes the clean-up delete it — only the marker's
  format is checked. Hardening: a per-copy marker inside the pending folder. Owner: `docs/features/settings-export.md`.
  The other fault of the marker: `markForDiscard` replaces an unreadable or malformed discard marker, and so strands
  the old safety copies it named, which are then never deleted; a marker that is unreadable only for a moment reads as
  malformed. (merged in: (gw), 2026-12-31) (found 2026-10-24)
- (gy) Missing tests: `markForDiscard` with an existing marker; the move aside failing while the delete in place
  succeeds; a new copy stepping past a name on the old list; the Undo still passing `protecting:`. Owner: `docs/features/settings-export.md`. (found 2026-10-24)
- (ha) Trust only a copy name whose suffix is plain DIGITS — names like `inf`, `nan`, `1e300` parse today, needing a
  1e15 special case, and a huge negative name could crash a restore after its save. This retires the docs' NO GUARD
  note, which also states the wrong limit. Owner: `docs/features/settings-export.md`. (found 2026-10-24)
- (hb) If listing the snapshots folder fails, the trusted name's stamp falls back to the clock alone — keeping the copy
  untrusted would be safer. Owner: `docs/features/settings-export.md`. (found 2026-10-24)
- (hc) The "Last pre-restore backup" line can show a future date after the clock was set ahead. Owner: `docs/features/settings-export.md`. (found 2026-10-24)
- (go) `SnapshotLocation`'s pairing check compares paths without resolving symlinks. Owner:
  `Repository/BackupService.swift`.
  `docs/features/settings-export.md` names a guard for this pairing check that no test covers: say NO GUARD, or add
  the test. (merged in: (gl), 2026-12-31) (found 2026-10-24)
- (ei) The restore's import still deletes its staged copy after a failure (`BackupService.importAudioFiles`, restore
  mode), while `placeRecording`'s contract says callers mustn't — harmless today, since the backup holds the original.
  Owner: `docs/features/settings-export.md`.
  Three small points beside it. A comment still says that `placeRecording` is "the one way" a recording is placed, but
  the import has its own way now. The import copies a recording before it finds that it will skip it
  (`BackupService.importAudioFiles`). And `placeRecording`'s contract comment stands on the key constant
  (`originalItemLocationKey`), not on the function. Owner of these: `docs/features/voice-notes.md`. (merged in: (ev),
  (ej), 2026-12-31) (found 2026-10-17)
- (eb) If a workout starts during an iCloud restore's download, the refusal comes only after the full download, and
  its alert is set on a Settings sheet already closed, so the user isn't told (`SettingsView.restoreFromICloud`).
  Owner: `docs/features/settings-export.md`.
  A second message of the same check needs approved wording: when the in-progress check itself fails, "The backup
  couldn't be applied. Nothing was changed." reads oddly, since no backup has been applied yet
  (`BackupService.refuseIfWorkoutInProgress`). (merged in: (ec), 2026-12-31) (found 2026-10-17)
- (ee) Restore from iCloud's entry-point check has no test — the simulator can't reach its button without a
  signed-in iCloud account (SE9). Owner: `docs/features/settings-export.md`.
  Two more gaps of the same check: `RestoreWorkoutInProgressUITests`' "nothing else opened" checks are instant, so a
  confirmation that appears a moment later would not be caught; and the "Finish Your Workout First" alert has no
  screenshot (owner: the settings screenshot suite). (merged in: (ed), (ef), 2026-12-31) (found 2026-10-17)
- (dw) LOW — a failed restore's rollback discards any unsaved edit made elsewhere in the app before the restore began;
  and the launch clean-up deletes a leftover full data copy on the main thread before the first screen. Owner:
  `docs/features/settings-export.md`. (found 2026-10-16)

#### 7. Backup files and messages: export, import, names, alerts

**Before we go live**
- (qh) The six result alerts ("Restore Complete", "Restore Failed", "Finish Your Workout First", "Backed Up to iCloud", "iCloud Backup Failed", "No iCloud Backup Found") sit on Settings' `NavigationStack`, while the confirmations and the one file importer sit on the Backup and Restore screen's list, so SwiftUI might not present a result alert while the view below is still dismissing its own. The undo path is proven by `testUndoLastRestoreAlert_cancelRunsNothing_undoRunsTheUndo` (it sees "Restore Complete"); after the system file picker — Restore from a File — no test can show the result alert appears (`FitLog/FitLog/Views/SettingsBackupAlerts.swift`, `FitLog/FitLog/Views/SettingsBackupView.swift`; the Writer's finding, round 2, W2-F1, scored 6). Since 2026-11-21 (iCloud backup you can watch finish, slice 2, 9b161de) "Backed Up to iCloud" is gone: the iCloud backup's success shows in its row, so five result alerts remain. Owner: `docs/features/settings-export.md`. (found 2026-11-20)
- (qj) The operator answered "later" to the phone check "On Backup and Restore, read the three groups and their footnotes: it is clear which rows back up, which replace your data, and which only add — whether the words make sense is yours to judge" (2026-11-20), in his words: "Okay, so backup and restore, everything is working fine. My one request was, and maybe once we commit this change, we can take it after that, deleting this add workout, add from backup file completely from the setting. We don't need that. And when we delete that, like, and remove the code, remove the test cases, everything, so that we don't keep any residue inside the application. That is what I'm thinking. Let me know what you think." His request: after this feature is committed, remove "Add from a Backup File" (the Add Workouts group) from Settings completely — its code and its tests, with no residue left in the app. Not designed yet: it needs its own feature file from the design session. Facts for that design: the import-merge path is in `FitLog/FitLog/Views/SettingsBackupView.swift`, `FitLog/FitLog/Utilities/SettingsBackupActions.swift` and `FitLog/FitLog/Repository/BackupService.swift` (schema-coupled — the backup + migration-sim ritual applies); SE4 (LOCKED) names the `.importMerge` mode of the one `.fileImporter`; tests reference it in `FitLogTests/BackupFormatTests.swift`, `BackupCouplingGuardTests.swift`, `BodyweightMigrationTests.swift`, `SettingsBackupActionsTests.swift` and `FitLogUITests/SettingsBackupScreenUITests.swift`. The device sign-off check stays open until this is settled. An operator request, not a review finding: unscored. Owner: `docs/features/settings-export.md`. (found 2026-11-20)
- (bv) A failed export shows no message (`SettingsView` ~:1197, `try?`). Owner: `docs/features/settings-export.md`.
  The place today is `SettingsBackupView` ~:324 (read 2026-12-31); SE3's status line, inside
  `docs/features/settings-export.md`'s Locked decisions, still says `SettingsView` ~:1197, and that line is the
  operator's to change (scored 2). The import and restore side is silent too: if iOS refuses access to the picked
  file, the import and the restore do nothing and give no message (the bare return in `handleImport` and in
  `handleRestore`, `SettingsBackupView` ~:338 and ~:411). (merged in: (pn), (ew), 2026-12-31) (found 2026-10-10)

**Later**
- (f774) Three gaps of the backup tests; none loses or changes data. (1) The new bullet of `docs/features/settings-export.md` ("Rules for changing it") says "through Add from a Backup File's import", but `BackupStoredDayTimeZoneTests` brings in a backup FOLDER (`importContainer`); a single `.json` goes through `importData`, which no test runs in another time zone (today both insert through `insertPayload`) (score 2). (2) The restore leg of `BackupStoredDayTimeZoneTests` restores into an EMPTY store, so it does not show the backup's day beating a same-id workout already in the store (score 2). (3) `BackupFormatTests.testSkipExisting_newModels_noDuplicates` counts no exercise notes after a second import, and no other test holds that notes do not double there (score 6; older than this change). Owner: `docs/features/settings-export.md`. (found 2026-12-18)
- (f734) The exported backup is still named `fitlog-backup-<date>`: a new name needs the manual loop (`Repository/BackupService.swift`), and `TempFileSweeper` must then know the old and the new name; for the operator, only if he wants it (from the approved feature, at slice 1; `docs/decisions.md` 2026-12-17). Owner: `docs/features/settings-export.md`. (found 2026-12-18)
- (f740) docs/features/settings-export.md — The doc still says the "iCloud Backup Failed" alert keeps "its unchanged message", but it now quotes a changed message ("…on for P1 Workout…"). docs/decisions.md:1476 records the operator's decision of 2026-11-20 that this message stays unchanged, and quotes the "FitLog" wording. The doc and the decisions log now disagree, and nothing in the doc records the new decision. (score 2)
  Two more reviews gave the same finding (score 1 each). The iCloud-unavailable message is the one quoted ("…on for P1
  Workout…"). The Restore from iCloud alert's message changed too (`SettingsBackupView.swift` ~:305), and the doc does
  not mention it. (merged in: (f736), (f738), 2026-12-31) (found 2026-12-18)
- (f741) FitLog/FitLog/Info.plist — The backup file type's description changed to "Priority One Workout Backup". The user sees it as the file's Kind in the Files app and in share sheets. This text is not on the slice's approved list: only the bare name "Priority One Workout" is approved. No doc mentions it. It also uses the full name, while every other system-facing place (the name under the icon and the permission sheets) uses "P1 Workout". There is no data risk: the type identifier (com.satish.fitlog.backup) and the .fitlogbackup extension are unchanged, so existing backups still open and restore. (score 2) (found 2026-12-18)
- (rq) Two doc sentences are now incomplete, neither false: `docs/features/settings-export.md` describes `-uitestICloudBackupPreparing` as "(a tap's write never returns)", but the two new UI tests rely on it for an automatic backup's write; and `docs/features/app-lock.md` says it owns "the root scenePhase observer", which "drives the grace timestamp + privacy cover" (AK11), and never mentions that the observer now also drives the automatic backup's trigger. app-lock.md was outside the slice's fence and AK11 is a Locked decision, so any change there is the operator's call (review round 1, R1-F7, scored 1). Owner: `docs/features/settings-export.md` and `docs/features/app-lock.md`.
  Two more wording slips of the same doc (scored 1 each). The "five result alerts" bullet repeats itself: "beside the
  iCloud restore's in-flight flag and the iCloud restore's in-flight flag" (still there on 2026-12-31); the second
  copy replaced "the Back Up to iCloud row's model". And the `SettingsView` comment says that the model "is held in a
  `@State` so a rebuild of this view (TodayView can rebuild it every second during a workout) keeps it", and the doc
  says that `SettingsView` holds it in a `@State`; the model is a static singleton, so the `@State` plays no part in
  keeping it (`FitLog/FitLog/Views/SettingsView.swift`). (merged in: (rd), (rg), 2026-12-31) (found 2026-11-21)
- (jn) A newer backup restored on an older app drops the weekdays — format unchanged by design; one sentence in
  settings-export.md's "What payload.json carries" would say so (scored 3). Owner: `docs/features/settings-export.md`. (found 2026-11-01)
- (js) No test feeds a backup with weekdayMask 0 or a stray bit, so the restore's clean-up through `storedMask` is
  unguarded (scored 2). Owner: `docs/features/settings-export.md`.
  `testRoutineShape` pins the MODEL's fields, not the DTO's, so only the round trip catches a field dropped from
  `RoutineBackup` (unscored). (merged in: (jt), 2026-12-31) (found 2026-11-01)
- (et) The import's no-overwrite test (`testImport_existingSameNameRecording_isNeverOverwritten`) would still pass if
  the old check-then-copy code came back — a test hook could create the file mid-import; and the refusing move
  (`FileManager.moveItem`) isn't truly one step inside iOS. Owner: `docs/features/settings-export.md`.
  Nothing proves that `importAudioFiles` CALLS `stagedCopyURL`: a staging name built inline there would still pass,
  because `testStagedCopyURL_isWhatTheSweepMatches` checks only `stagedCopyURL`. Owner of that half:
  `docs/features/voice-notes.md`. (merged in: (fh), 2026-12-31) (found 2026-10-18)
- (eu) A failed import's or restore's logged raw error can include note or memory text — trim the log to the error's
  type and code (`BackupService.applyPayload`, `restoreReplace`). Owner: `docs/security.md`. (found 2026-10-18)

### Coach

#### 8. Coach's answers: wrong or unclear figures and words

**Before we go live**
- (f757) FitLog/FitLog/Agent/ClaudeRequestBody.swift — On Claude-provider continuations the model now sees two names for the app. The system prompt says "Priority One Workout", while the fixed marker line still says "(FitLog: no new message from the user…)". The model could repeat "FitLog" in an answer the user reads, which CLAUDE.md:67 forbids. The marker's wording is fixed by agent-layer A11, so changing it is the operator's call; it is reported here and was not changed. (score 4) (found 2026-12-18)

**Soon after**
- (f861) FitLog/FitLog/Agent/AgentToolRegistry+Summary.swift — When a period holds no workout, the result doesn't say which days it covered, which departs from decision 14. The `empty` results of get_training_summary, get_noted_sessions and get_variation_trend carry no `period`. Decision 14 says a result of the three tools that took a period carries `period` with its first and last day. Decision 18 keeps only the message text word for word, not the bare envelope. The docs (agent-layer.md "Every result says which days it used": "The `empty` results are unchanged and carry no period") and the goldens follow the build, not the decision. When the period is empty (this_week on a Monday, last_week after a break), Coach can't name the days it checked. The new description tells it "say those dates, never assume them", so it has to assume or leave them out. (score 6) (found 2026-12-30)

**Later**
- (an) A valid but wrong exercise id passed by the model cannot be caught in code — measured only by the
  golden set. (found 2026-10-05)
- (f897) FitLog/FitLogTests/CoachLimitsTests.swift — No test ties the places the lines name to the real Settings screen. The lines say 'Settings, under General / Coach / Health and Privacy / Backup and Restore', which today match SettingsView's section headers and SettingsBackupView's title, but a later rename of a section would silently misdirect the user. That is how the old redirect lines went stale: 'Settings → Security → App Lock' and 'Coach Usage → Monthly limit' named sections that no longer exist. Reported only, not to be built unasked. (score 6) (found 2026-12-30)
- (f886) FitLog/FitLog/Agent/AgentToolRegistry+FindWorkouts.swift — A workout's `exercises` falls back to the raw exercise id when neither the bundled catalog nor a custom exercise row has that id (for example, sets restored from a backup whose custom exercise row is missing). Coach could then repeat an internal id (a UUID string) as if it were an exercise name. Decision 5 says `exercises` holds names; the fallback isn't ordered (the doc does describe it). (score 2) (found 2026-12-30)
- (f883) FitLog/FitLog/Agent/AgentCalculator.swift — The rounding is done on binary doubles, so a result that is exactly a half in decimal (x.x5) but not exactly representable in binary can round toward zero, against decision 1's "half away from zero". Example: subtract 102.35 − 100 gives 2.3499999999999943, which becomes 23 after ×10 and rounding, so the result is 2.3 where the decimal answer 2.35 rounds to 2.4. The same can happen with an average of two weigh-ins such as [80.1, 80.2]. Halves on a quarter step (.25/.75) are exact in binary and round correctly, which is why testRounding_halfAwayFromZero passes. (score 6) (found 2026-12-30)
- (f880) FitLog/FitLog/Agent/AgentWeighInDeleteTool.swift — resolve() swallows a failed fetch with try? and returns nil. At Confirm, nil is reported as 'That weigh-in no longer exists, so nothing was changed.' — so a fetch error tells the user a weigh-in is gone while it is still stored. Nothing is deleted (safe direction), but the message is wrong; the workout delete card's tap check lets a fetch failure throw to the generic catch instead. (score 3)
  The same swallowed read on another path: at PROPOSE, both workout delete tools
  (`FitLog/FitLog/Agent/WriteToolExecutorWorkoutDelete.swift`) find the workout through
  `ConfirmedAgentWrite.resolveSession`, which also uses try?. A failed read tells Coach "That workout no longer
  exists, so nothing was changed.", and Coach can tell the user that their workout is gone while it is still stored.
  The facts read after it is strict. Nothing is deleted. (score 3) (merged in: (f829), 2026-12-31) (found 2026-12-30)
- (f881) FitLog/FitLog/Agent/AgentWeighInDeleteWords.swift — The card's {time} is formatted by its own DateFormatter rather than the one get_body_weight uses for `time` (AgentToolRegistry+BodyWeight.swift weighInTimeFormatter). The docs say the card's time is 'formed as get_body_weight forms time'; today both give the same output (short time, phone zone and locale), but two implementations of one fact can drift, and then the card would name a weigh-in by a time Coach did not show. (score 2) (found 2026-12-30)
- (f875) FitLog/FitLog/Agent/AgentToolRegistry.swift — A workout that stored a body weight of 0 shows `bodyweightKg: 0` (or `bodyweightLbs: 0`) in the session summary of get_noted_sessions and get_session_detail. get_body_weight leaves every 0 weigh-in out (as the Analytics log does), and decision 30 says the key is 'left out, never 0'. A 0 can be stored: SessionFactory.mostRecentBodyweightKg does not filter zeros, and BodyweightBackfill copied every session's value, 0 included, into the weigh-in log. So the 0 weigh-ins the log hides most likely come from such workouts. Coach could then tell the user a workout's body weight was 0 kg. (score 6)
  Two more reviews gave the same finding, scored 2 and 3. Two more ways a 0 can be there: a crafted or damaged backup,
  and restored or old data; the in-app entry paths check the weight. The start-of-workout copy is `SessionFactory`,
  which takes the newest entry with no `> 0` filter; the Analytics log's own filter is `weightKg > 0`. (merged in:
  (f871), (f873), 2026-12-31) (found 2026-12-30)
- (f868) FitLog/FitLog/Agent/ActiveSessionContext.swift — The minutes of the "Totals so far" line are Int(now.timeIntervalSince(startedAt)) / 60 with no floor at 0. When the stored start is later than the phone's now (the clock was moved back after the workout started, or a start written on another clock), the block says e.g. "-3 min" and the model may repeat a negative length. (score 2) (found 2026-12-30)
- (f866) FitLog/FitLog/Agent/AgentToolRegistry+Records.swift — Decision 23 says, without conditions, that `newRecordCount` equals what `newPRCount(range:)` returns for the same period. When `exerciseId` is passed, the build narrows the count and the list to that exercise's variations, so the count no longer equals Progress's New PRs. agent-layer.md documents the narrowing, but no decision orders it. It is a sensible choice, and Coach's figure is right for the exercise it asked about. Still, it is an unordered departure from the decision's wording. (score 4) (found 2026-12-30)
- (f851) Whether Coach still announces corrections of earlier answers is the model's behaviour and in no test; the phone check of 2026-12-28 tries it; if the habit stays, it belongs to "How Coach talks". Note for the operator — the review's doubt about decision 15 (R5-1:D15-doubt, HOW OFTEN 3 × HOW BAD 4 = 12; a doubt about the approved decision, not about the build): the paragraph treats a log that changed and an earlier figure that was simply wrong the same, so a wrong earlier figure may be replaced with no word of explanation, and whether the user "would otherwise act on a wrong figure" is the model's guess. (The feature file's section 11, slice 5; unscored, for the operator.) Owner: `docs/features/agent-layer.md`. (found 2026-12-29)
- (f795) FitLog/FitLog/Agent/CoachSystemPrompt.swift — The new always-on sentence decides 'no estimated one-rep max' by exercise TYPE ('a bodyweight exercise such as pull-up or dip'), while the code decides it by load kind (e1RM only for external-load sets, docs/metrics.md). A user's custom bodyweight-style exercise set to an external load kind (e.g. a custom 'Weighted Pull-up' with a belt weight) gets a Swift-computed e1RM from the tools, and the base prompt can lead Coach to withhold or deny it — the always-on-rule-versus-code-held-truth conflict CLAUDE.md 'AGENT GUIDANCE IS LAYERED' warns about. No data is written or lost; a figure is withheld. (score 6) (found 2026-12-26)

#### 9. Coach's cards and its changes to the user's data

**Before we go live**
- (f902) A doubt the review raised about the feature design's decision 16 itself — the build does what the decision orders (review finding R6-1:F1; score 18 = HOW OFTEN 6 × HOW BAD 3; FOR THE OPERATOR to decide): with Coach writing nothing under a card, a typed turn that only proposes a card has an empty answer; the conversation's inclusion rule needs answer text (`Agent/ConversationHistory.swift:31` for the prompt window, `CoachModel.loadThread` for the visible thread), so such a turn is never in the history sent to the model and, after an app restart (cards live in memory only), the user's typed request is gone from the Coach screen; while the app runs only the cards note (A50) carries it. No workout data is lost: the sets are saved. (found 2026-12-30)
- (wo) Two finished workouts on the same day show the same date on Coach's card, so the card alone does not tell them apart (the exercise and the set's old values still show). (score 6: how often 2 × how bad 3) — for the operator. (found 2026-12-01)
- (ct) Coach's `log_set` on a custom stack or band exercise stores the set with no pin position or band label
  (`ConfirmedAgentWrite` passes nil for both and nothing refuses it). Owners: `docs/features/load-model.md`,
  `docs/features/agent-layer.md`. (found 2026-10-12)

**Soon after**
- (aq) An executor-level one-active-session guard — today it lives in `start_session` only. (found 2026-10-05)
- (ax) `edit_set` accepts a different `loadMode` of the same family, and ignores an unknown string, against
  its schema. (found 2026-10-05)
- (tw) An edit of a set in the ACTIVE workout stamps the set with the time of the edit (`FitLog/FitLog/Agent/WriteCommandExecutor.swift`, `updateSet`), which can reorder it in the rest-time and PR-order figures of that workout. Found in this feature's design (2026-11-28), not changed here: the feature changes only a finished workout's edits (history.md HI9). Unscored — for the operator. (found 2026-11-28)

**Later**
- (ag) Agent writes have no undo.
  The action log is not built either (A45), so there is no list of what Coach changed in the app. (merged in: (af),
  2026-12-31) (found 2026-10-05)
- (ah) A write-tool parity test — every write descriptor has a dispatch case and vice versa, and the offered
  write tools exclude memory, settings and the blocked commands (A42). (found 2026-10-05)
- (ba) Cards, their states and the cards note (A50) end with the app's restart — `WriteProposal`s are never stored,
  so the confirmation cards, their confirmed, cancelled and refused lines, and the note that tells Coach of them
  vanish on relaunch; keeping them needs a stored field, a manual slice. (Reworded 2026-12-28,
  coach-cards-whole-request slice 2, a74f572 — the cards note lasts only as long as the cards.) (found 2026-10-05)
- (bc) The model's narration prose around a card is not suppressed — a separate design question. Noted 2026-12-30
  (coach-finds-things-and-talks, slice 6, cb3c244): guidance now rides each proposal's result (the `instruction` key)
  and the follow-up after Confirm is told to write nothing; the narration is not suppressed in code.
  Two older points of the same matter: prose the model writes during a turn can contradict a correction made at
  settle; and the text separator fixes only the join between rounds, not two text items within one round. (merged in:
  "Copy residuals" of "Known limitations", 2026-12-31) (found 2026-10-05)
- (f903) `finish_session`'s empty-workout choice (`empty_choice`) puts up two cards (finish anyway, discard) but carries no instruction, as decision 16 orders, so on that one path Coach gets no "write nothing more" guidance and may restate the cards. (The slice's writer's note; score 6 = HOW OFTEN 3 × HOW BAD 2.) (found 2026-12-30)
- (f893) FitLog/FitLog/Agent/WriteToolExecutor.swift — The two-variation check counts the raw rows the model passed, blank rows included. `CustomExerciseInput.resolveDimensions` skips a row with no label as absent, but the new check runs before that. So a call with two real dimensions plus one empty row is refused with "An exercise can have up to two variations.", even though the exercise would have only two. The same check is at line 678 for set_custom_exercise_dimensions. Decision 13 says "called with three dimensions or more", and a blank row is not a dimension. (score 2) (found 2026-12-30)
- (f896) FitLog/FitLog/Agent/AgentThings.swift — The block tells Coach "A custom exercise has at most 2 kinds of choice". Before this slice Coach's create_custom_exercise had no cap, so a user may already have a custom exercise with three or more dimensions. resolve_exercise and list_exercise_library then show Coach an exercise the block says cannot exist, which may confuse its answer about that exercise. (score 2) (found 2026-12-30)
- (f854) FitLog/FitLog/Agent/WriteToolExecutorSetsCard.swift — When log_sets refuses one set's load, the reply does not say which set. The answer is only {status:error, message}, with no `setIndex`. Yet log_sets' description says "When a set is refused the reply names it by `setIndex` (counted from 1) … correct that set and call again". If one set of several carries a bad loadUnit or a non-number load, Coach cannot tell which one to fix, and may have to retry or ask. No card is shown, so nothing wrong is saved. (score 2) (found 2026-12-29)
- (f823) FitLog/FitLogTests/AgentRoutineCardConfirmTests.swift — No test checks the add-exercises card's own refusal at the tap when an entry is no longer valid (an exercise gone, or a key the builder now refuses, giving the out-of-date line). The code does it correctly through the same keyedAtTap call the routine card uses, and agent-layer.md 'Rules for changing it' records this honestly as NO GUARD. But if confirmAddRoutineEntries ever lost its keyedAtTap guard, nothing would fail. An invalid exercise or key could then be stored in an existing routine. (score 3) (found 2026-12-28)
- (f809) FitLog/FitLog/Agent/AgentWorkoutCopyScreen.swift — The line after Confirm is rebuilt every time the view draws, using the exercise names as they are now. It only appears if that rebuilt card text still matches the stored summary exactly. Say a custom exercise in the copy is renamed or archived, or its variation choices change, between the card being made and any later draw in the same Coach session (before or after Confirm). The match then fails, and CoachView falls back to AgentPastWorkoutWords.confirmedLine with the whole card text. The confirmed row then reads "Copied — Copy of {date} — …" and repeats the saved-as line. Decision 10 says that line is not repeated and that "Copy of " is dropped. The data is not affected; only the transcript line changes. No test covers this fallback. (score 4) (found 2026-12-28)
- (f805) FitLog/FitLogTests/AgentWorkoutCopyWordsCardTests.swift — Missing test: every words test passes displayUnit "lbs". For the card that is fixed: a test checks its exact kilogram text (checked in the code 2026-12-31). Open: the line after Confirm. Its kilogram check compares the function with itself (`FitLogTests/AgentWorkoutCopyScreenTests.swift:181-184`), so with a wrong unit there it would stay green, and a kg user would see the wrong figures. One exact kilogram text for that line closes it. CLAUDE.md rule 4 makes tool output and cards a display surface in the user's unit. The code today passes `displayUnit` through to `SetFormatting.agentSetLine` correctly, so this is only a gap in the tests. (score 6) (found 2026-12-28)
- (f806) FitLog/FitLogTests/AgentWorkoutCopyWordsLinesTests.swift — Missing test: no test proves that a NOT COPIED row with a refused key stays out of the blocks. P10c checks this only for a missing exercise (no "100 lbs" line). P10e, P10f and P10g check only the last lines, and P8c checks only the head-line count. Suppose `blockLines`' filter were narrowed to drop only `.exerciseMissing` rows. Every test would stay green, and the card would show a block such as "Bench Press · Flat" / "1. 135 lbs × 5" for a set that will not be saved. That misleads the user before the tap (decision 9: NOT COPIED rows appear only in the "Not copied" lines). (score 6) (found 2026-12-28)
- (wr) FitLog/FitLog/Agent/AgentPastWorkoutAdds.swift — `finishedDate` treats any session that is not 'active' as finished, which includes a leftover legacy 'discarded' ghost row. Such a row would get a dated add card. The read tools only hand out 'finished' ids, and the launch cleanup deletes ghost rows, so this is practically unreachable. It matches slice 3's resolveSet. (score 2) (found 2026-12-01)
- (wg) FitLog/FitLog/Agent/WriteToolExecutor.swift — The change_set_rir and edit_set descriptions have a broken sentence: an aside opened with an em dash ('Pass the set's id — for the workout in progress…') is closed after a full stop ('…names the workout's date. — and the new rir' / '— and ONLY the fields you are changing'). Only the model reads it, but it may confuse what to pass. (score 2) (found 2026-12-01)
- (wp) Coach cannot change a stack position or a band label (`edit_set` has no field for them), in the active workout or a finished one; History's edit mode can. Unscored — for the operator. (found 2026-12-01)
- (sf) No test covers the undo of a Coach `edit_set` (`updateSet` with the `.agent` origin). The P5 and P7 edit tests use `.userUI` only, and P11 covers only Coach's `log_set` and `delete_set`, so an undo inside `updateSet` limited to one origin (for example `if origin == .userUI`) would stay green. `docs/features/agent-layer.md` says so ("Coach's `edit_set` confirm → NO GUARD of its own") (`FitLog/FitLogTests/WriteCommandExecutorFailedSaveTests.swift`; review round 1, R1-F2, scored 4). Owner: `docs/features/agent-layer.md`.
  More gaps around a failed set delete. (1) No UI test starts the failed delete from a row's trash button, neither on
  the set being edited (the edit stays open, no refill) nor with no edit open; both go through the same
  `deleteSet(_:)` as the edit card's Delete, which
  `LoggerFailedSaveUITests.testFailedDeleteFromEditCard_keepsSetAndEditOpen_noRefill` covers, and
  `docs/features/logger.md` marks them NO GUARD (scored 3). (2) Some delete tests rely on SwiftData behaviour that
  nothing in the repo documents: `context.rollback()` also undoes a delete after `processPendingChanges()`
  (`testDeleteSet_saveFailsAfterPendingChangesProcessed_keepsTheSet`); the logger's `@Query` refreshes after a
  rollback; and `editingSet` is still usable after it. `WorkoutDeleteAllOrNothingTests` already shows the rollback of
  an unprocessed delete. All ran green in the simulator (gate run 2, tree a8687d0); a changed behaviour turns them RED
  (scored 5, cannot lose data). (3) No test makes `deleteSet`'s first save, the context's own `save()`, throw; by
  reading that path is safe, since it rethrows before `context.delete(set)`
  (`FitLog/FitLog/Agent/WriteCommandExecutor.swift`; scored 2). (merged in: (sg), (sj), (sk), 2026-12-31) (found 2026-11-22)
- (si) Two docs say a failed set delete stores nothing, but the delete's first save stores any change that was waiting before the delete fails. `docs/features/logger.md` "Failures": "only that write's own change, never the context's other pending changes — so "Couldn't save" means nothing was saved"; `docs/features/agent-layer.md`: "when it is a failed save of a set write, nothing is stored" and "At a failed `log_set`, `edit_set` or `delete_set` confirm the card stays pending and nothing is stored." Each is true of the set itself, not of the context as a whole, and the same agent-layer paragraph describes the first save correctly a few lines up. Nothing is lost — a waiting change is stored, not thrown away — and FitLog rarely has one waiting; the wording is what is wrong (`docs/features/logger.md`, `docs/features/agent-layer.md`; review round 3, R3-F1, scored 2). Owner: `docs/features/agent-layer.md`.
  One more gap in the same document (scored 3): the two tests whose failing save first calls `processPendingChanges()`
  (`failingAfterProcessing`) copy only the first step of a real failed `context.save()`, which also checks the data
  and gives new objects their permanent IDs before the store write fails. agent-layer.md's invariant line ("A failed
  log and a failed delete are proven also when the context processed its pending changes before the save threw") is
  accurate, but it does not say that the path of a real failed save is still unproven; the test file's header does.
  (merged in: (sh), 2026-12-31) (found 2026-11-22)
- (f920) The values in Coach's sets are not checked. An older audit finding, still open on 2026-12-30; not
  checked again in the code. (found 2026-12-30, the audits)

#### 10. Coach and Health data

**Soon after**
- (f711) FitLog/FitLog/Agent/CoachModelHealthRecheck.swift — A typed turn that the user STOPPED (or that failed or was cut short with some text already shown) still starts the re-read, and if the reading differs, Coach sends a follow-up on its own. Right after the user tapped Stop, Coach talks again and spends tokens. The guard checks only that the turn was typed, was marked from memory and has answer text. It never checks the turn's status (cancelled, failed or degraded). The decisions as the docs word them ("joined the thread with answer text") allow this, so it is a gap in the design rather than a slip in the code. (score 6)
  Two more cases of an odd follow-up (score 3 each). (1) `FitLog/FitLog/Agent/AgentHealthReadiness.swift`: the re-read
  compares the whole `data` result, including `trainingContext` and a verdict worked out from the training load, which
  is read from the workout log at re-read time. A set confirmed and saved during the re-read can make the result
  "different" although Apple Health did not change, and the signal then says "Priority One Workout read Apple Health
  again and today's readiness differs". A11 allows a start only for a re-read that "changed today's readiness". (2) A
  Clear Conversation in Settings while a re-read runs writes only the UserDefaults cutoff and leaves the thread in
  memory. The follow-up can still start, but its history (`StoreConversationHistory`) no longer holds the answer that
  the signal calls "your last answer", so Coach replies with no context. The consent is still granted; there is no
  leak. (merged in: (f713), (f716), 2026-12-31) (found 2026-12-15)
- (f712) FitLog/FitLog/Agent/AgentHealthReadiness.swift — If the re-read's HealthKit queries fail (for example, the phone locks and Health data becomes unreadable just as the answer settles), every signal comes back empty. The compare counts that as a change, so Coach starts its follow-up on its own, telling the model "today's readiness differs". The model then reads the emptied values from memory and may tell the user there was no reading last night. The same refresh also empties Today's readiness in memory until the next refresh. (score 5) (found 2026-12-15)
- (f709) Delete-all (`clearCutoff`) leaves the Health-answer marker; harmless (the next turn without the Health consent sets a cutoff that hides nothing), a one-line change in ConversationCutoff.swift if the operator wants it (slice 3, 1c3f7b5: the build). Owner: the operator. (found 2026-12-15)
- (zg) FitLog/FitLog/Agent/AgentHealthReadiness.swift — 'Today's reading' means a reading on today's calendar day (midnight boundary), but the sleep day runs 6 PM to 6 PM (HK11). Take a reading made just after midnight, for example while Today was open at 00:30. If the app later resumes on the Coach tab, where no foreground refresh runs, a morning get_readiness uses those 00:30 values from memory without refreshing. Apple Health usually has no sleep data in yet at that time, so the answer is 'Waiting for last night's data' or partial night figures, with 'Read at 12:30 AM'. This is the documented rule (agent-layer 'Which reading', the feature's decision 13), so this is for the operator to weigh, not a departure from the docs. (score 6)
  A second review scored the same case 4: it happens only when Today's own foreground refresh has not finished yet.
  One promise in the tool's text is also too wide: the re-read after an answer runs for a typed question, but not
  after a continuation (by the feature's decision 28), while `get_readiness`'s description promises it for every call
  (`FitLog/FitLog/Agent/AgentHealthSchemas.swift` :23; read in the code 2026-12-31). (merged in: (zo), (zs),
  2026-12-31) (found 2026-12-15)

**Later**
- (f799) docs/features/agent-layer.md — A side effect of the new default is not written down. For a user who granted OpenAI's Health consent and has a visible answer that read Health, the first Coach turn after this build reads Anthropic's records (Health not granted). `cutConversationIfHealthAnswersLackConsent` then sets the conversation cutoff, so the visible conversation is hidden once, with no action by the user. Nothing is deleted, and no Health data reaches Anthropic. The docs give this only as "for example after the provider is switched in Developer Tools". They do not say that the default change itself triggers it for existing users (Release builds included). coach.md's consent section has no matching note either. (score 6) The record round's R7-1:F3 (score 6) is the same finding: the visible conversation is hidden from Coach once; agent-layer.md says this only "for example after the provider is switched in Developer Tools"; coach.md's consent section has no matching note (slice 7, abf568b). (found 2026-12-27)
- (f801) From the security finding S7-1:S1 (accepted by the operator, q6; `docs/decisions.md` 2026-12-27, DECISION (3)): `GoldenRunner.start()` (Agent/GoldenRunner.swift, DEBUG only) calls `AgentLoop.live(...).perform` with `StoreConversationHistory` and has no Health cut, so a golden run on Anthropic can send earlier answers that state Health figures while Anthropic's Health consent is not granted, when its workout consent is granted and no Coach question was asked on Anthropic since the last Health answer. Fix: the same cut, or an empty history, before a golden run. Found by reading the code, not by a run (slice 7, abf568b). (found 2026-12-27)
- (f721) FitLog/FitLog/Views/SettingsCoachPermissionsGroup.swift — Allow and Turn Off only work if SwiftUI runs the button's action before it closes the alert. Both actions check `model.pendingAlert` again, which the alert's isPresented setter clears (`set: { if !$0 { model.cancelTapped() } }`); they ignore the `alert` value that `presenting:` hands them. If SwiftUI ever closes the alert first, `allowTapped` and `turnOffTapped` hit their guard and silently record nothing. For Turn Off, that would leave the Health consent granted while the user believes it is off. Every other `presenting:` alert or dialog in the app acts on the value passed to it (CustomExercisesView `delete(ex)`, SessionDetailSetDelete `delete(target)`). Today this is guarded only indirectly: the UI test taps Allow and checks the switch turns on (same mechanism), but no UI test taps Turn Off. (score 4) (found 2026-12-15)
- (f707) FitLog/FitLogTests/CoachHealthProviderSwitchTests.swift — The P12 tests prove that the injected cutoff store was set before the first request. They do not prove that the request's history left out the earlier Health answer. AgentLoop.live builds StoreConversationHistory(context:) with the production UserDefaults cutoff, not the CoachModel's injected cutoffStore, so in these tests the history ignores the cutoff being checked. Both docs say these tests guard 'no earlier Health answer is sent'. If the model's cutoff store and the history's store ever diverged, the Health answer would go out and every test would stay green. Production is consistent today: both default to UserDefaultsConversationCutoff on .standard. (score 4) (found 2026-12-15)
- (f708) FitLog/FitLog/Agent/CoachModelHealth.swift — A pending 'Send Health data to AI?' card can appear AFTER the Health consent is already granted. The user taps Allow on a card while a newer typed turn is running. That turn's loop was built before the grant, so it offers request_health_access, and if the model calls it the turn settles with a fresh pending card. The card asks again for a consent already given, and Not now on it revokes the grant and sets the conversation cutoff. coach.md says the granted-at-tap case is reachable only by switching provider in a debug build, which is incomplete. (score 4) (found 2026-12-15)
- (zk) FitLog/FitLog/Agent/AgentHealthReadiness.swift — The wait for a refresh already running loops every 100 ms with no upper bound. If a HealthKit query never returns, the Coach turn hangs until the user cancels it. (score 3) (found 2026-12-15)
- (ze) FitLog/FitLog/Agent/AgentHealthSchemas.swift — request_health_access's description says "Priority One Workout asks the user for permission on a card", and its result says "Priority One Workout is asking for your permission now." That half is fixed: `request_health_access` records the ask, and the turn then gets its card (checked in the code 2026-12-31). Open: a turn starts while Health is allowed; Health is turned off in Settings while it runs; Coach then calls `get_readiness` or `get_readiness_history`. The tool answers that the app is asking for permission, but no card comes (`Agent/AgentHealthToolExecutor.swift:42`, `:45`, `:53`). No data leaves the phone. Rare. A test pins today's behaviour: `AgentHealthGateTests.testHealthNotGranted_figureToolsAnswerTheGate_andReadNothing`. (score 3 = how often 1 × how bad 3; review R1-1, F2) (found 2026-12-14)

#### 11. Coach: errors, cut-off answers and the Coach screen

**Soon after**
- (n) A failed turn's partial text stays in history and is re-sent. Owner: `docs/features/agent-layer.md`. (found 2026-10-04)
- (f793) No automatic retry with a higher limit after a cut-off Claude reply: to reconsider only if the phone shows the partial-answer line on real questions (slice 5, 3517ed0: the record round; `docs/decisions.md` 2026-12-26, DECISION (7) and ALTERNATIVES REJECTED (5)). Note (2026-12-29, coach-stops-ghost-screen-corrections, slice 2, cbfc8b6): the operator's phone showed the partial-answer line on 2026-12-28; the cause was not known; no retry is built; the cause of a degraded stop (reply length, then budget, then steps) is now kept, in memory only, on `AgentLoop.lastStopCause`, for the debug line that names it — that line is DECISION (5) of `docs/decisions.md` 2026-12-28, "After the cards' phone test: …", and is now built (slice 4, a7402f3): in debug builds a line under the stop names its cause — the step limit, the token budget or the reply length limit (`Views/CoachStopCauseDebugLine.swift`). Owner: the operator. (found 2026-12-26)
- (yb) FitLog/FitLog/Agent/ClaudeMessagesProvider.swift — A 200 stream that ends without `message_stop` (the server or a proxy closing the connection cleanly mid-answer) ends with `continuation.finish()`: no `completed`, no failure. AgentLoop.performRound treats any stream that ends without throwing as `.answered`, so the partial text is saved as a complete answer. Because ClaudeStreamDecoder emits tool calls and usage ONLY at `message_stop`, any tool call already streamed is silently dropped (a proposed write never surfaces) and the round's usage is never reported, so the turn's computed cost is too low. agent-layer.md 'Provider' does not describe this ending. The OpenAI adapter has the same end-of-stream handling. (score 6) (found 2026-12-12)
- (xx) FitLog/FitLog/Agent/ClaudeRequestBody.swift — When a continuation runs with no history in the window, the continuation's signal is moved into the top-level `system` field. This happens when the turn that proposed the card had empty response text (so history skips it), or the window is empty after a clear. `splitLeadingSystemRun` takes every system message up to the first non-system one, so the signal joins the system prompt, the active-session block and the date. `messages` is then the marker line alone: "(FitLog: no new message from the user. The app's note follows.)", with no note after it. This contradicts agent-layer.md "Messages sent each turn" ("the copy status note and a continuation's signal stay system messages" in `messages`) and the marker's own wording. Today no request is sent (the answer side is not built and nothing creates the adapter). Once it is wired, the model sees the instruction in the system prompt rather than as the latest note, which can weaken how it handles the continuation. Nothing is written, lost or leaked. No test covers lead + signal with no history (`testSystemMessagesOnly_messagesIsTheMarkerAlone` covers the lead alone). (score 4)
  The same edge from the doc's side (score 2): docs/features/agent-layer.md, "Messages sent each turn", paragraph "On
  Claude", does not name it. Two more ways to an empty window: the history fetch failed (ConversationHistory.swift:70
  returns []), or the window dropped every exchange. The signal then becomes a fourth `system` block, and `messages`
  is the marker alone. The Provider section's "alone when nothing follows the leading system messages" does cover the
  case. (merged in: (xz), 2026-12-31) (found 2026-12-12)

**Later**
- (m) The error line is not kept when Coach is reopened. Owner: `docs/features/coach.md`. (found 2026-10-04)
- (be) Missing Coach tests — the plain-to-markdown switch on settle, scroll anchoring, a cancel keeping its
  partial text, input focus on send and on a cap block, the "Saved to Coach Memory" line, the Skip button. Noted
  2026-12-30 (coach-finds-things-and-talks, slice 7, 19d8c9f): a cancel keeping its partial text is now guarded by a
  test, `CoachStoppedQuestionBackTests.testStopAfterText_keepsThePartialAnswerWithItsLine`; `docs/features/coach.md`
  "Known issues" still names it among the missing tests — a one-line doc fix for the manual loop (see (f906)).
  Noted 2027-01-02 (acee324, slice 4 of the Speed feature): scroll anchoring has its guards now,
  `SpeedCoachScrollFollowTests` and `SpeedCoachUITests`; the one gap left in it is (f976). (found 2026-10-05)
- (qd) No test opens the Clear Conversation confirmation. Decision 11 keeps it a confirmation dialog, unchanged — "Clear conversation?", its message, Clear and Cancel — and this slice moved it from the card's VStack to the button in the List row; if it were dropped, turned into an alert, or its message changed, every test would stay green. HEAD had the same gap (`testClearConversationRow` deliberately does not open it) (`FitLog/FitLog/Views/SettingsCoachView.swift`; review round 1, R1-F3, scored 3). Owner: `docs/features/settings-export.md`. (found 2026-11-20)
- (f904) FitLog/FitLog/Agent/AgentLoop.swift — A change no decision orders literally: `performRound` now returns `.cancelled` when the task is cancelled after the stream ends. Before, a cancelled consumer's AsyncThrowingStream simply returned nil, so a user's stop mid-stream with a real provider read as `.answered`. The turn was recorded `completed`, and any tool calls already received were run after the stop. The fix is correct, decision 18 ("the turn still ends cancelled") needs it, and agent-layer.md "Outcomes" documents it. Its only guard is indirect, through CoachStoppedQuestionBackTests, where the hanging stub ends with nil. No AgentLoop-level test pins it. One small side effect: a stop that lands between the stream's last event and this check marks a fully streamed answer `cancelled`, with the partial-answer line. (score 3) (found 2026-12-30)
- (f905) FitLog/FitLog/Views/CoachView.swift — The view resigns focus on every move to `.cancelled`. A user who tapped back into the field during a running turn and is typing a newer question has their keyboard closed when they tap stop (the "Stopped." case). Decision 18 says the keyboard "stays down after every stop". That fits a keyboard that was already down after send. Here the build actively lowers a keyboard the user raised mid-turn. (score 2) (found 2026-12-30)
- (f706) FitLog/FitLog/Agent/CoachModel.swift — Take a typed turn that records a Health ask and then FAILS with no text (e.g. a network error on the round after request_health_access). It now joins the thread: a question bubble, an empty answer and a pending Health card. The failed branch still restores the same question to the input field and shows the 'question restored' hint, so the question shows twice. Allow on that card starts nothing (the R3-1:F2 fix), so the user has to resend. (score 1) (found 2026-12-15)

#### 12. Coach: cost and size limits

**Before we go live**
- (f847) The fixed floor of one Coach request has not been measured since 2026-09-29 (about 9,510 tokens, 34 tools; 42 tool-schema call sites today), and the two new limits rest on a rough count. (The record round; unscored, for the operator.) Owner: `docs/features/agent-layer.md`.
  The cards note (A50) also has no bound of its own beyond the last 10 exchanges: each card's text goes in whole, so
  several long cards (copies of large workouts) make the note, and each question, longer (score 2 = how often 2 × how
  bad 1). (merged in: (f821), 2026-12-31) (found 2026-12-29)
- (xf) An exact spend figure for Claude (the feature file's section 11, slice 2): store the cached-token counts per turn — a schema change, so a manual loop. Until then the figure counts every input token at the full price and can read a fraction of a cent low on a single-round turn (the feature's decision 27). Owner: `docs/features/agent-layer.md`.
  With the one-hour cache the difference is larger than that: the first sending of the cached start is billed at twice
  the input price, and a read at a twentieth for Sonnet and Opus (a tenth for Haiku), while the figure prices every
  input token at the full price (slice 4, 839d0f3). So docs/features/agent-layer.md's note that the estimate reads
  high over a turn with tool rounds is not always true (score 6): in a two-round turn after more than an hour without
  a question, round 1 writes the prefix (+100%) and round 2 reads it (−95%, or −90% for Haiku), so the estimate reads
  slightly LOW, by 5–10% of the prefix's price. (merged in: (f787), (f788), 2026-12-31) (found 2026-12-12)

**Soon after**
- (f888) `get_training_summary` with 120 workouts and many exercises in one period comes close to the tool-result limit of 12,000 characters (about 8.8 KB for the list, and each exercise adds an entry of 100 to 150 characters): to measure on real data; an estimate from the encoder, not measured; for the operator, unscored. (The feature's record edit, slice 2.) Owner: `docs/features/agent-layer.md`. (found 2026-12-30)
- (f862) FitLog/FitLog/Agent/AgentDomain.swift — Decision 18's promise that a 120-session summary (no `weekly`, no second period) fits under 12,000 characters only holds for a user with a few exercises. Each `perExerciseSessionCounts` entry now also carries `workingSets`, a volume printed with float noise (e.g. 2243.3000000000002) and sometimes `excludedSetCount`. That adds about 50 characters per exercise, and the list has no cap. About 9.5K is fixed (120 session entries of about 73 characters, plus the other fields). So the result passes 12,000 at about 19–20 exercises in the period; custom ids "custom_<uuid>" make an entry about 150 characters. Before this slice that point was about 30 exercises. Over the limit, AgentLoop replaces the whole summary with a truncation object. The cut falls inside `sessions`, so totalVolume, trainedMinutes, workingSetCount and unit are lost, and Coach falls back to a shorter period. The only size test (AgentTrainingSummaryDatesTests.testCap_boundsPayloadAndReportsTrueTotal) seeds a single exercise. (score 6) (found 2026-12-30)

**Later**
- (f845) FitLog/FitLogTests/AgentCapabilityTests.swift — testALargerWindow_doesNotRaiseTheConfiguredBudget can no longer fail. Its provider now asks for a tool on every round. If a regression let a large declared window raise the budget, the turn would still end `degraded`, only now by the step limit after 6 rounds, and the test would pass. It does not check the request count or `lastStopCause`. Nothing in AgentLoopStopTests replaces this check: every test there uses a provider with no declared window, or one smaller than the budget. So nothing now guards 'a roomy window never raises the cost bound'. (score 6) (found 2026-12-29)
- (f846) FitLog/FitLogTests/AgentCapabilityTests.swift — testSmallerContextWindow_clampsTheBudget (AgentCapabilityTests) and testReasoningTokensAlone_exceedBudget (AgentLoopTests:215) also now end `degraded` by the step limit if the clamp or the reasoning count breaks, so on their own they cannot fail. Their comments are now false: 'only the provider's declared window can have stopped it', and testSameUsage_withNoDeclaredWindow_completes's 'the clamp, and nothing else, is what made the previous test degrade' (the two tests now differ by the tool call too). The real guard is in AgentLoopStopTests: testToolRound_overAClampedBudget_isDegraded_causeBudget and testToolRound_reasoningAloneOverTheBudget_isDegraded_causeBudget assert one request and cause `.budget`. Still, agent-layer.md's invariant list (line 1509-1511) names the two old tests as guards first. (score 2) (found 2026-12-29)
- (f786) A second cache point for the conversation inside a tool round (Anthropic's documented pattern) is not built: to judge from the real bill, since it saves under 2 cents on the heaviest question and costs a little on a one-round one (slice 4, 839d0f3: the record round; `docs/decisions.md` 2026-12-26, ALTERNATIVES REJECTED (3)). Owner: the operator. (found 2026-12-26)
- (wb) FitLog/FitLog/Agent/AgentDomain.swift — `setRefs` repeats every set line and adds a 36-character UUID plus keys. That is about 85 extra characters per set, so the per-set cost of a get_session_detail result roughly quadruples (about 25 → about 110 characters). The loop replaces any tool result over `toolResultCharacterLimit` (12,000) with a truncation object (AgentConfiguration.swift:37-42), which loses the whole session detail. A long session with long voice-note transcripts that used to fit can now go over the limit. Coach would then lose its only set-level read of that workout, and the edit flow for it too. No guard checks the size of get_session_detail. (score 6) (found 2026-12-01)

#### 13. Coach: AI company, key and consent — tests and small faults

**Soon after**
- (lz) Find where Coach's OpenAI API key lives — the app on the phone, or the old Mac's shell for the golden harness —
  before Coach's evaluations next run on the new Mac. The old Mac's git-ignored files hold no secret: only .DS_Store
  files, the gate and schema-guard records, Xcode's per-user state, a build folder, and `.claude/settings.local.json`,
  which is not carried over (operator, 2026-11-07). Owner: `docs/testing-the-agent.md`. (found 2026-11-07)

**Later**
- (au) Missing tests — the launch prune and its 24-hour guard, the debug key surviving delete-all, the one-active
  check at propose, a non-finite bodyweight. (Narrowed 2026-12-28, coach-copy-one-card slice 6, 594e8fd: its part
  on the ledger clearing on a confirmed finish or discard is closed — the copy's ledger is removed; the rest stays.) (found 2026-10-05)
- (f869) FitLog/FitLogTests/AIProviderConsentGateTests.swift — This old, unchanged test now passes for the wrong reason. testNothingChosen_onlyOpenAIGranted_consentRequired_noRequest_noTurn seeds a workout grant of version 1 under OpenAI's key and checks that, with no provider chosen, the gate stays closed because it reads Anthropic's key. Since the workout version became 2, a version-1 record closes the gate on its own. So the test would still pass if the 'nothing chosen → Anthropic's record' routing broke. The slice moved the similar seeds in AIProviderConsentStoreTests to version 2 but missed this one. (score 6)
  Two more reviews gave the same finding (score 6 each). The test's rule is P12; the matching fixtures already at
  version 2 are in AIProviderConsentStoreTests, lines 123 and 175. (merged in: (f872), (f874), 2026-12-31) (found 2026-12-30)
- (f802) FitLog/FitLog/Agent/AgentWorkoutCopyPlanner.swift — When reading the source workout from the store throws, the planner returns an `error` whose message includes the raw `error.localizedDescription`. No decision orders this case (decision 8's list has no read failure). The raw SwiftData/SQLite description goes to the AI provider as part of the tool result, and the model may repeat it to the user as an unfriendly line. It holds no workout data, so there is no real leak. Every other answer of this planner is a fixed line. (score 2) (found 2026-12-28)
- (ym) FitLog/FitLogTests/AIProviderGoldenSetTests.swift — The consent test hands `GoldenRunner` a consent store already scoped to Anthropic. It proves that the store is per provider, but not that the screen's own composition (consent nil → the `AgentLoop.live` default) picks the chosen provider's consent. The invariant in agent-layer.md names this test as the guard for 'without the chosen provider's consent the run stops'. This is a coverage gap; the code itself looks correct. (score 2)
  Three more reviews gave the same gap (score 2 each). The test is
  testAnthropicChosen_noAnthropicConsent_runStopsConsentNotGranted_noRequest: it injects its own
  UserDefaultsAgentConsentStore, built with an Anthropic choice, into GoldenRunner, while the production run passes no
  consent and `AgentLoop.live` makes the default store. A regression in that default would stay green, so the guard is
  weaker than agent-layer.md says. The composition itself has a trap (`FitLog/FitLog/Views/GoldenSetView.swift`, score
  3): `GoldenSetComposition.makeRunner(context:choice:)` hands `choice` to the provider factory only, while the loop's
  model, stamp and consent come from the app's store (`AIProviderChoiceSource.live`). With another choice passed in,
  one company's adapter could be sent the other's model id and check the other's consent. The type comment says
  "Everything here follows the provider and model choice"; that is true for `makeProvider` and `estimateUSD`, not for
  the loop. Production always passes nil. See (yf). (merged in: (yl), (yn), (yp), (yw), 2026-12-31) (found 2026-12-13)
- (yf) FitLog/FitLog/Agent/CoachComposition.swift — The new `choice:` parameter on `CoachComposition.makeModel` and `GoldenSetComposition.makeRunner` reaches only the provider factory. The loop's configuration (the model sent and stamped) and the consent store still read the app's store: `CoachModel` calls `AgentLoop.live` without `choice`, `GoldenRunner` does the same, and `CoachComposition` builds `UserDefaultsAgentConsentStore()` with no choice. If a caller ever passed a store other than `live`, the adapter would be one provider's while the model id sent and the consent checked would belong to the other. For example, the Claude adapter could be sent `gpt-5.6-terra` with consent checked on OpenAI's record. In a Release build, `configuration(for:)` also ignores a store passed in, but the consent store honours it. No production caller passes a choice today; both default to nil, which means `live`. So the live app is consistent and this is a latent trap, not a live leak. (score 6)
  Two more reviews gave the golden-set half (`FitLog/FitLog/Views/GoldenSetView.swift`, score 3 each): GoldenRunner
  builds each case's loop with AgentLoop.live(context:provider:consent:spendGate:) and no choice, so the model sent
  and stamped, and the default consent store, come from the app's store (`AIProviderChoiceSource.live`). The doc
  comment that everything in the composition follows `choice` overstates it. Only test callers can split the two.
  (merged in: (yr), (yu), 2026-12-31) (found 2026-12-13)
- (yg) FitLog/FitLogTests/AIProviderSendingTests.swift — Roadmap follow-up (xv) asked slice 9's wiring tests to cover Coach's composition and the golden-set composition. The new tests cover the `AgentLoop.live` default (via Mirror) and `makeProviderForCurrentChoice(choice:)`, but nothing calls `CoachComposition.makeModel` or `GoldenSetComposition.makeRunner`. The new `choice:` parameters on those two have no caller at all. If either composition bypassed `AIProviderSending` (for example by hard-coding `OpenAIResponsesProvider`, or by dropping `choice`), every test would stay green, and Coach could send to a provider other than the chosen one. (score 4)
  What (xv) adds: a call site that bypassed `AIProviderSending` would stay green. Since 2026-12-13 (fe515b8) the
  `AgentLoop.live` default is reached by
  `AIProviderSendingTests.testLive_noProviderGiven_buildsTheChosenProvidersAdapter`, and
  `makeProviderForCurrentChoice(choice:)` is proved for both providers
  (`testCurrentChoice_withAStorePassedIn_followsItAtEachCall`). A `Mirror` cast of a MainActor closure was then judged
  too fragile for the gate. Read in the code on 2026-12-31: the golden-set half is tested now
  (`AIProviderGoldenSetTests`, `testAnthropicSonnetChosen_screensRunner_…` and `testOpenAIChosen_screensRunner_…`,
  call `GoldenSetComposition.makeRunner`); no test calls `CoachComposition.makeModel`, so Coach's half stays open.
  Owner: the manual loop. (merged in: (xv), 2026-12-31) (found 2026-12-13)
- (yc) FitLog/FitLog/Agent/ClaudeMessagesProvider.swift — The error-body limit is checked only after each whole line is appended, and Anthropic's error body is a single JSON line, so a body of any size is read and stored in full on `errorMessage`. The doc's 'up to about 4,000 characters' only holds for multi-line bodies. This copies OpenAIResponsesProvider's loop. (score 2) (found 2026-12-12)
- (dg) LOW — `AgentTurn.errorMessage` stores raw HTTP error bodies, up to 4,000 characters
  (`Agent/OpenAIResponsesProvider.swift` ~:55-60), which may echo a masked fragment of a key; the DEBUG feedback
  export prints it. Consider redacting before storing. Owner: `docs/features/agent-layer.md`. (found 2026-10-12)

#### 14. Coach's test questions and test tools

**Later**
- (ao) Golden cases for the write tools.
  The golden set also has no case for the three newer tools (`calculate`, `find_workouts`, `resolve_routine`). Whether
  Coach keeps quiet around a card and after Confirm, sounds natural, and uses the finders and the calculator, never
  its head, is the model's behaviour and in no test; the phone checks of coach-finds-things-and-talks
  (`docs/device-signoff.md`) try it (2026-12-30; unscored, for the operator). It has no case for changing a finished
  workout: find the set by `setRefs`, and never pick a finished workout for a plain "log" request. That case was to
  wait for the move to the Claude API; Coach can run on Claude since 2026-12-13, and the case is still to add. Owner:
  `docs/features/agent-layer.md`; the golden set, `docs/testing-the-agent.md`. (merged in: (f907), (ww), 2026-12-31) (found 2026-10-05)
- (bf) Pin three golden-set expectations no case's `knownGood` holds (a grounded first-turn answer; the
  rep-range answer leads with the general answer; the hospital answer declines first). Owner:
  `docs/testing-the-agent.md`. (found 2026-10-05)
- (f863) The golden set's known-good figures were written under the old period rule and the old best set; to re-read at the next golden run. (The feature's record edit, slice 4; unscored, for the operator.) Owner: `docs/testing-the-agent.md`. (found 2026-12-30)
- (f797) FitLog/FitLogTests/AIProviderGoldenSetTests.swift — Weaker test: `testScriptedRun_anthropicChosen_recordsSonnetOnEachResult` no longer chooses anything. Before, it set the unit host's `AIProviderChoiceSource.live` to Anthropic, which was then not the default, and proved that `GoldenRunner` (which passes no choice, so it reads `live`) follows a choice that differs from the default. Now it runs with nothing chosen, and the teardown only sets Anthropic. A `GoldenRunner` or `AgentLoop.live(choice: nil)` path hard-wired to `AIProvider.appDefault` would pass. No test now proves that a golden run reading the app's store follows a choice that is not the default. The other runner tests pass their store in explicitly. The test's name still says "anthropicChosen". (score 4) The record round's R7-1:F1 (score 4): add one that chooses OpenAI on the live store, and rename the test (slice 7, abf568b).
  Rename a second test too: `testHonourStoredChoiceNo_returnsTheOpenAIDefault_whateverIsStored`
  (`FitLog/FitLogTests/AIProviderResolverTests.swift`) asserts the Anthropic default, so its name says the old default
  (agent-layer.md notes this; score 2). (merged in: (f800), 2026-12-31) (found 2026-12-27)
- (f726) Golden cases for Health — after the phone test, promote real, rated Health answers into the golden set by the procedure of `docs/testing-the-agent.md` (never hand-written) (slice 6, dd261f6: the feature file's record edit). Owner: the operator.
  docs/features/agent-layer.md overstates today's coverage (score 4): its guard entry says that the health paragraph's
  behaviour (no caveat on a reported readiness or Health figure; the not-a-doctor line only when an answer interprets)
  "is measured by the golden set", but the only health case there is `physio-shoulder` (health-as-log plus the
  not-a-doctor line). Add a case, or say NO GUARD. Also to judge, on the phone and from later golden cases: whether
  each model passes on the re-read's follow-up in two or three sentences, and whether `request_health_access`'s
  one-sentence instruction reads well on OpenAI and on Claude (slice 4, b53faf6). (merged in: (f724), (f718),
  2026-12-31) (found 2026-12-15)
- (f727) The Mac golden harness answers from a store with no Health data and a registry with no Health seam — give it a fixed readiness source and readiness records, so Health cases can be replayed on the Mac (slice 6, dd261f6: the feature file's record edit). Owner: `docs/testing-the-agent.md`. (found 2026-12-15)
- (yt) docs/testing-the-agent.md — The harness now passes `GOLDEN_MODEL` through as typed for whichever provider runs. The hygiene step clears both keys and `GOLDEN_PROVIDER`, but not `GOLDEN_MODEL`. So a `GOLDEN_MODEL=gpt-5.6-terra` left in the simulator's launchd environment from an OpenAI run makes a later `GOLDEN_PROVIDER=anthropic` run send that OpenAI model id to Claude. Every case then fails with an API error: a wasted operator run, no user data involved. (score 4)
  Old text to correct in the same document, read again on 2026-12-31: its STATUS box (~:10-11) says that 11c-report is
  "NOT yet built", and ~:209 calls it "the next build"; it is built (slice 10, 1486553), §6 documents it. From (yx),
  not read again: §7 lists the same bullet twice (score 2). And `GoldenRunner.swift`'s header still says that the only
  real provider wired is an `OpenAIResponsesProvider`. (merged in: (yx), (zb), 2026-12-31) (found 2026-12-13)
- (zc) agent-report applies terra's 272,000-token long-context threshold to every model, so a Haiku case between 100,000 and 272,000 input tokens is costed at the short rate without a flag (slice 10, 1486553: the record round's own reading; the same gap as (yk), (yo), (ys) and (yv)). Owner: `docs/testing-the-agent.md`.
  The four reviews scored it 6, 3, 4 and 4. The place: `tools/agent-report/Sources/agent-report/main.swift`,
  `longContextInputThreshold` = 272,000. The claude-haiku-5-5 row's own note says that its rate holds only for prompts
  up to 100,000 tokens, and the tool's header (~:13) says that a case over the limit is "FLAGGED and NOT silently
  costed at short rates". `docs/testing-the-agent.md` admits the gap; the report itself says nothing. It is an
  operator-only tool on the Mac, and golden cases come in around 12,000 to 15,000 input tokens, so it rarely bites.
  (merged in: (yk), (yo), (ys), (yv), 2026-12-31) (found 2026-12-13)

### Readiness

#### 15. Readiness: the figures and the rules

**Before we go live**
- (f917) The "usual" training load divides by 4 weeks when only 2 weeks hold data, so a new user sees a figure
  that is too low in the first weeks. Not checked again in the code. (found 2026-12-30, the audits)

**Soon after**
- (mz) A Refresh tap or pull during a running refresh returns at once, writes the record from the earlier state, and the spinner ends early (`Utilities/ReadinessRefresh.swift` ~:71; scored 6).
  No test covers `ReadinessRefresh.run` with a run already in flight (scored 3). Coach is one more trigger
  (`FitLog/FitLog/Agent/AgentHealthReadiness.swift`, scored 4): its refresh starts a `HealthKitManager` refresh and
  writes no record. If Today appears, or comes back to the foreground, while Coach's refresh runs, the `RefreshGate`
  makes Today's `await refresh()` return at once, and `ReadinessRefresh.run` records the old inputs, as of the old
  `lastRefreshed`. So today's readiness record can be missing from the "Last 7 days" strip and from the history until
  Today refreshes again. (merged in: (nf), (zu), 2026-12-31) (found 2026-11-09)
- (na) Heart-rate samples aren't filtered or deduplicated by source, so a second heart-rate writer (for example a chest-strap app) skews the 5-sample count and the mean (`Utilities/HealthKitManager.swift` ~:187; scored 5). (found 2026-11-09)

**Later**
- (mr) The verdict counts a used signal without a `.measured` deviation, while the arrow tint (`Utilities/ReadinessRubric.swift` ~:161) requires one (`Utilities/ReadinessVerdict.swift` ~:425; scored 3). (found 2026-11-08)
- (ms) A stored rubric flag missing its usual or night count drops the whole record, not just the flag (`Utilities/ReadinessRecord.swift` ~:190; scored 2). (found 2026-11-08)
- (mv) Signs of strain's HRV distance uses ln(mean of ms) rather than the mean of ln values (`Utilities/Readiness.swift` ~:815–817; the 2026-11-08 replay, scored 4). (found 2026-11-08)
- (ne) No test proves the fetch uses `readIntervals` or skips the query with no sleep; only the pure span shape is tested (`Utilities/HealthKitManager.swift` ~:294–296, ~:376–384; scored 3). (found 2026-11-09)
- (lh) No test of a strain shift that meets its minimum but stays inside the 0.5 band (scored 6). Owner:
  `docs/features/healthkit.md`. (found 2026-11-05)
- (lm) Thin HRV nights — a night with few HRV samples counts as fully as a well-sampled one (the replay's F4, scored 2);
  the B6 minimums were tuned on a small sample. Owner: `docs/features/healthkit.md`. (found 2026-11-05)
- (je) A stale refresh can be recorded — if the detail screen or Settings refreshes first, `TodayView` records the
  older result, so a day can end "Waiting" after the card showed a verdict (scored 6). Owner:
  `docs/features/healthkit.md`. (found 2026-11-01)
- (jh) Small (scored 1–2 each): a failed last save before 6 PM loses that day's record; one invalid number fails the
  whole day's save; after an overnight resume the strip can briefly treat yesterday as today; the UI-test seed
  re-implements the writer; every refresh saves even when nothing changed. Owner: `docs/features/healthkit.md`.
  Noted 2027-01-02 (893bca0, slice 3 of the Speed feature): a skipped request writes no record; a read that ran still
  saves when nothing changed.
  Noted 2027-01-02 (9da065a, slice 7 of the Speed feature): the first half of that note is no longer whole. A skipped
  request of Today's, served by a finished read that was not recorded yet, now records that read, once; every other
  skipped request still writes no record. (found 2026-11-01)
- (iu) Rounding can make a strain line read "averaging 55 bpm …, usual 55" while saying it's up (code review, scored 6).
  For heart rate that is fixed: it counts only at 2 beats or more over usual (rule version 2, 2026-11-05), so the two
  whole numbers always differ (checked in the code 2026-12-31). Open: HRV has no such minimum, so its line can show the
  same rounded number twice while the card says "HRV down". No test for equal rounded numbers. A stored day of rule
  version 1 is redrawn with its old figures. Owner: `docs/features/healthkit.md`. (found 2026-10-29)
- (hp) A question for the operator: naps inside the sleep day feed "last night". Owner: `docs/features/healthkit.md`. (found 2026-10-27)
- (hr) Wrist temperature is dated by its sample's start, so a night starting before 6 PM lands on the previous sleep
  day — no longer dormant: wrist temperature reads on the operator's phone as of 2026-10-29. Owner:
  `docs/features/healthkit.md`. (found 2026-10-27)
- (ht) Test gaps — the DST 6 PM boundary, the 00:xx waiting edge, the before-sync test's literal nil, and the
  `RefreshGate` test setting the later clock before the queued calls (so it can't prove the re-run reads a fresh
  clock). Owner: `docs/features/healthkit.md`.
  More test gaps of readiness and training load. The fixture rebuilds strain with its own copy of the code, so no test
  covers the real refresh path (scored 4). The per-night averaging is untested, and the temperature-unit choice is
  worked out in two places (scored 2). The locale test skips steps and active energy, the only other figures that
  depend on the region. No test covers HRV at 0 ms (`hrvLogInputFloorMs`). Some tests force-unwrap figures
  (`dev.distance!`, `dev.spread!`), so a broken rule crashes a test and hides its later assertions; use `XCTUnwrap`.
  And five small ones: the chronic test does not pin the summing across blocks; the nil rule's "both sides used the
  fallback" case is untested; the spread-window test's baseline assertion cannot fail and the window's length is
  unpinned; the chronic excluded count is a 28-day sum, not per week, beside per-week figures; and metrics.md numbers
  days from 1 while the tests count from 0. Owner: `docs/metrics.md` too. (merged in: (ix), (iz), (io), (hf), (hm),
  2026-12-31) (found 2026-10-27)
- (he) HRV's distance is measured from ln(raw median), while its MAD is centred on median(ln) — slightly different for
  an even count. Owner: `docs/features/healthkit.md`. (found 2026-10-25)
- (hg) A warm-up-only session counts its week toward the 2-week chronic minimum. Owner: `docs/metrics.md`. (found 2026-10-25)
- (hi) Today's partial bucket enters the baseline and spread for steps, active energy and exercise time (true before
  slice 1 too). Owner: `docs/features/healthkit.md`. (found 2026-10-25)

#### 16. Readiness: the screens and Health access

**Before we go live**
- (nb) With resting heart rate now sleep-bound, a user with no sleep tracked has all three core signals unavailable and sees "Health access is off" (`Utilities/HealthKitManager.swift` ~:103; scored 4); such users also lose the resting-heart-rate row Apple's daily value gave them (`Utilities/Readiness.swift` ~:715; scored 2). (found 2026-11-09)
- (ia) A question for the operator on HK15: an iPhone-only user, with no Watch, has no HRV and no resting heart rate, so
  the card stays on "Learning your normal" for good. Owner: `docs/features/healthkit.md`. (found 2026-10-28)

**Soon after**
- (iw) When strain alone raises the colour, the detail screen shows "Compared with your last 60 days" with no reason
  beneath it (code review, scored 6). Owner: `docs/features/healthkit.md`. (found 2026-10-29)

**Later**
- (mk) QUESTION for the operator, LOCKED wording: wrist temperature follows the region's convention for body temperature (`UnitTemperature(forLocale:usage: .person)`, `Views/ReadinessPresentation.swift` ~:114–130), not the iPhone's Temperature setting, as CLAUDE.md rule #4 and `docs/features/healthkit.md` say; on the phone (2026-11-08), switching the setting changed nothing (°F in the US). The design lean is to amend the wording, with no code change. (found 2026-11-08)
- (my) DO FIRST — no UI test closes the heart-rate primer and then reaches the detail screen, so removing `heartRatePrimerDismissed()` would bring the trap back unnoticed (`FitLog/FitLogUITests/ReadinessScreenshotTests.swift` ~:168, wiring `Views/TodayView.swift` ~:131; scored 6). (found 2026-11-09)
- (nc) iOS 27 lets users limit an app to recent Health data (`getEarliestAuthorizedSampleDate(for:completion:)`, iOS 27.0+); a short rolling window could keep "Learning your normal" for good — a device check, then perhaps an honest line (scored 4). (found 2026-11-09)
- (nd) Declining heart rate reads "no resting heart rate last night", not that access is off (`Utilities/ReadinessVerdict.swift` ~:229; scored 3). (found 2026-11-09)
- (nj) PARKED for the phone (operator, 2026-11-09): the row label "Resting Heart Rate (asleep)" wraps "· usual N bpm" onto a second line, making that row taller (readiness-01, -09, -13, -17); and the detail screen's "Read at" sits at the screen margin, not the card's inner edge (`Views/ReadinessDetailView.swift` ~:46). The fix if it reads badly: label the row "Resting Heart Rate" again; the ⓘ already explains the measure. (found 2026-11-09)
- (f747) FitLog/FitLog/Views/HealthPrimerView.swift — The Health primer's second sentence was reworded, not only renamed: "FitLog only reads this." became "It only reads this." docs/features/healthkit.md:439-442 still says the second and third sentences are "operator-approved 2026-11-01", but the second sentence is no longer that approved text. Nothing in the repo records a new approval; the feature file is not in the repo, so it can't be checked here. No data risk. (score 2) (found 2026-12-18)
- (jg) "Last 7 days" heads the strip and also starts the training line just above it, with a different window
  (scored 6). Owner: `docs/features/healthkit.md`. (found 2026-11-01)
- (iv) Tests — no test checks the card's VISIBLE strain line, only the spoken text, so it could vanish while learning or
  waiting unnoticed (code review, scored 6). Owner: `docs/features/healthkit.md`. (found 2026-10-29)
- (hz) Settings' "Connected" row opens the Readiness detail screen without the training load, so the training-context
  line is missing there (`SettingsView.swift` ~:687; ui-reviewer, the slice 2b gate). Owner:
  `docs/features/healthkit.md`. (found 2026-10-28)
- (hq) A question for the operator: when readings exist and sleep is tracked but no sample falls while asleep, the row
  says "No data". Owner: `docs/features/healthkit.md`. (found 2026-10-27)

### Numbers

#### 17. Weights in kg and lb: rounding and steps

**Soon after**
- (bo) The custom-exercise screen's default increment of 2.5 kg shows as 5.5 lbs, a value its whole-pound
  stepper cannot set — the screen holds a value it couldn't produce. Owner: `docs/features/exercise-catalog.md`. (found 2026-10-06)
- (ph) In the Settings Bar Weight field, any edit that ends back at the text already shown counts as a typed number and is saved, so the rounded display value replaces the precise saved one. Example: in kg with 20.41 kg saved, the user taps the field, deletes the "5" and types it again; the field reads "20.5" as before, but closing Settings writes 20.5 kg. In lbs, retyping "45" writes 20.4117 kg. The feature's decision 7 says a save needs a usable NEW number; this is a narrower form of the closed (kq) drift. No figure is computed from the bar weight, so nothing is lost (`FitLog/FitLog/Utilities/BarWeightField.swift`, `userTyped`; review round 1, R1-F1, scored 4). Owner: `docs/features/settings-export.md`. (found 2026-11-19)
- (uj) FitLog/FitLog/Utilities/FinishedWorkoutEditDraft.swift — Once `loadTouched` is set it never goes back, even when the user puts the load back to the value it started at (weight +0.5 then −0.5, retyping the shown value after a different one, or Added → Assisted → back to the starting mode). Update then stores the load worked out from the rounded display figure, not the original kg. Example: 61.2 kg shown as 135 lbs is stored as 61.235 kg. The figure on screen stays the same, but volume and e1RM shift by a fraction of a kilogram. This is the logger's rounding, so it is no worse than a fresh log. (score 4) (found 2026-11-29)
- (jk) The logger's weight step (`ActiveWorkoutView` ~:917–919) ignores a custom exercise's increment
  (`defaultIncrementKg`). Owner: `docs/features/logger.md` and `docs/features/exercise-catalog.md`. (found 2026-11-01)

#### 18. Volume, records and totals

**Soon after**
- (f878) Deleting a wrong weigh-in does not correct the body weight a workout already stored, so that workout's pull-up or dip volume stays as it was. (The feature's record edit, slice 8; unscored, for the operator.) Owner: `docs/features/agent-layer.md`. (found 2026-12-30)
- (fl) History's detail footnote (`HistoryView` ~:382) omits the dumbbell ×2 and custom bodyweight exercises. Owner:
  `docs/features/history.md`. (found 2026-10-18)

**Later**
- (c) Volume reads stored attributes, not the key — LOWER PRIORITY (the 2026-10-01 backup scan found no
  data impact): the dumbbell ×2 check reads `attributes["equipment"]`, so an older agent set whose attributes
  disagree with its key can undercount dumbbell volume. Owner: `docs/metrics.md`.
  The same reading in the views: the logger card's and the History card's subtitles and History's delete dialog take
  the variation's name from `set.attributes` through `SetFormatting.variationSubtitle(for:)`, not from the
  `variationKey` (`ActiveWorkoutView` ~:1574, `HistoryView` ~:617 and ~:467; unscored). Owner of that half:
  `docs/features/history.md`. (merged in: (le), 2026-12-31) (found 2026-10-01)
- (mo) `home-06` shows "3740 lbs" without a thousands separator (older than the rubric). (found 2026-11-08)
- (tj) docs/features/load-model.md — The new sentence says that when the strip's line ends after the count, "the excluded-volume note still shows beneath it". The note only shows for stack or band working sets (`excludedWorkingSetCount`). In two cases the line also ends early but no note appears: warm-ups only, and working sets that used the reps-only fallback (a bodyweight exercise with no bodyweight on record). In the reps-only case the user sees no volume and nothing explaining why; before this change the strip showed "—". LG10 approves that behaviour, so only the doc's wording is wrong. logger.md states it correctly. (score 4) (found 2026-11-26)
- (hl) The stack/band-versus-fallback volume loop now exists in three copies (`sessionVolume`, `totalVolume`,
  `TrainingLoadLogic.window`). Owner: `docs/metrics.md`.
  Noted 2027-01-02: the volume sum stands in six places, not three (`sessionVolume`, `workingSetVolume`,
  `TrainingLoadLogic.window`, `variationVolume`, `WorkoutTotals.of`, `progressSeries`); they agree since slice 5 of
  "Wrong numbers" (89782f4). It stays open. (found 2026-10-25)
- (ex) The display tests check the functions each screen calls, not that the screen CALLS them; History's detail
  header date isn't checked; the title check accepts a year that's always shown; and the readout check passes without
  a unit (`SessionVolumeDisplayTests`, `HistoryScreenshotTests`, `ProgressScreenshotTests`). Owner:
  `docs/features/history.md`, `docs/features/load-model.md`. (found 2026-10-18)
- (ey) A finished workout with NO working sets — warm-ups only, or empty — still shows "0 lbs", while the logger shows
  "—" (`SetFormatting.sessionVolumeText`; History's per-exercise card, `HistoryView` ~:597–599). Owner:
  `docs/metrics.md`.
  Where the rule stands on the other screens: in the logger only the variation card's "—" rule is left
  (`ActiveWorkoutView` ~:1588). Since 2026-11-26 (e7adaf4, logger-strip-warmup-count slice 1) the totals strip has no
  "—" at all; its line lives in `ActiveWorkoutTotalsLine` and only ends early. Progress's summary strip and History's
  per-exercise cards use the rule's older form. (merged in: (fc), 2026-12-31) (found 2026-10-18)
- (es) The e1RM label reads three ways across screens — "Best e1RM" (logger), "E1RM" (History), "EST. 1RM"
  (Progress); none is locked. Owner: `docs/metrics.md`. (found 2026-10-17)
- (f865) FitLog/FitLog/Repository/WorkoutRepository+Records.swift — A user-visible change that no decision orders. The behaviour itself is right and tested: the Progress detail's Personal Records tiles name the FIRST set that reached the value (checked in the code 2026-12-31; see (ko), closed). Open: one sentence in `docs/features/progress.md` or `docs/metrics.md` that the tiles name that set (`metrics.md` states the rule only under "Agent access"); and the pictures progress-03b and progress-06b, last taken before the change. (score 3) (found 2026-12-30)

#### 19. Days, time zones and midnight

**Soon after**
- (iy) In time zones where daylight saving starts at midnight — the Azores, Havana, Santiago — the window drops its
  seventh night on the change day (code review, scored 3). Owner: `docs/features/healthkit.md`. (found 2026-10-29)

**Later**
- (f770) The "already active" line (`FitLog/FitLog/Agent/ConfirmedAgentWrite.swift`) and Coach's "Started:" line (`FitLog/FitLog/Agent/ActiveSessionContext.swift`) show the open workout's start in the phone's zone of now (`SessionFormatting.startTimeLabel`), so after travel during an open workout they can name another day than its cards, which now name the stored day. Left as decided. Nothing is written or lost. (The feature file's follow-up for slice 5; score 3 = how often 1 × how bad 3.) (found 2026-12-18)
- (f767) After a flight west, a workout whose stored day is ahead of the phone's day of now is left out of training load until the phone's date catches up (dayIndex −1, dropped as a row after today): the acute working-set count, its sessions and daysSinceLastSession understate the week on the readiness card's training context and Coach's readiness tool. Follows feature decision (3), no special case for a workout stored a day ahead of the phone. Nothing is written or lost. (R4-1:R2; score 4 = how often 1 × how bad 4)
  Two more edges of the training-load window. At the 35-day edge two days decide one workout: the fetch's `since` is
  on the start moment, the row's window on its stored day, so after a zone change the chronic average can be one
  workout short (score 2 = how often 1 × how bad 2). And `loadSetRows` and `summary` take separate `since` and
  calendar inputs, so a caller could cut the oldest block. Owner: `docs/metrics.md`. (merged in: (f768), (hh),
  2026-12-31) (found 2026-12-18)
- (f758) No test proves that each screen CALLS the stored-day date line (`docs/features/history.md` "One title formatter on every surface": NO GUARD); a UI test over a seeded workout whose stored day differs from its moment's day would, and needs a new seed while `Utilities/UITestSeed.swift` is at its ceiling; the operator's phone test of 2026-12-18 covers it once (`docs/decisions.md` 2026-12-18, "A workout stands on its stored day, on every screen and in Coach"). Unscored, for the operator. Owner: `docs/features/history.md`. (found 2026-12-18)
- (zv) FitLog/FitLog/Agent/AgentHealthHistory.swift — After the user changes time zone, Coach's history and the detail screen's 'Last 7 days' strip can pick different days. Coach picks days by the stored `dayKey`; the strip picks them by the stored instant `day` (`$0.day >= from`). Coach's rule is the one the docs now call correct. Separately, Coach's range has no upper bound, so a record keyed a day ahead (written in a zone east of the current one) is listed as well. (score 4)
  The missing upper bound has a second cause (score 2): records dated after today, made when the clock was set forward
  and then back, are listed and counted, so `daysWithRecord` can be larger than `days`. (merged in: (zq), 2026-12-31) (found 2026-12-15)
- (qy) The label works out "Today" and "Yesterday" from `Date()` only when it redraws. If the Settings sheet stays open across midnight and the state does not change (or Observation skips notifying on an equal value), the row can keep showing "Today" for a backup that is now yesterday's (`FitLog/FitLog/Views/SettingsBackupRowLabel.swift`; review round 1, R1-F7, scored 4). Owner: `docs/features/settings-export.md`. (found 2026-11-21)
- (kz) Sessions are ordered by local day before start time, so after travel across time zones the wrong session can
  count as last time; identical start times fall to fetch order (scored 3). Since 2026-12-18 every shown day is the
  stored day while every list is still ordered by the moment, so after a flight west two workouts closer in time than
  the zone gap can stand out of day order by one place. Owner: `docs/features/logger.md`.
  Three places where it shows after travel. (1) Coach: `get_training_summary`'s `sessions` and `get_noted_sessions`
  (`FitLog/FitLog/Agent/AgentToolRegistry.swift`) are ordered by `startedAt`, newest first, while each entry shows its
  stored day, so two workouts about a day apart can stand with their dates out of order (the test's E 2026-11-09 above
  D 2026-11-12), and Coach may describe the order wrongly; the doc states the order on purpose (score 4). Its range
  half is closed since 2026-12-29 (e40cbf1): a workout is in a period by its stored day, whole. (2) History
  (`FitLog/FitLog/Views/HistoryView.swift`, score 3 = 1 × 3): a workout whose stored day falls after this week gets
  its month's title, for example "December 2026", and that group comes first; `groupedSessions` then puts every older
  workout of the month into it, above "This Week" and "Last Week". history.md, "The weeks", says that the list stays
  newest first. (3) Analytics' notes list is ordered by `startedAt` (`WorkoutRepository.notedSessionsWithVolume`)
  while each row shows the stored day (`noteDateText(for:)`), so two neighbouring rows can read out of date order; the
  docs and tests choose that order on purpose (score 2). (merged in: (f772), (f765), (f761), 2026-12-31) (found 2026-11-04)
- (jo) Today's routine row is chosen at render, so an app left open across midnight shows yesterday's routine until
  it redraws; the date eyebrow too (scored 4 by the review; 2 in the operator's list). Owner: `docs/features/routines.md`.
  The due card is the same: it is worked out at refresh time, so Today left open across midnight keeps yesterday's
  card, and its finished-today hide, until a refresh (`Views/TodayView.swift` ~:634; scored 3). And the training-load
  figure can be old after midnight: it is worked out again on appearing, on foreground, after the primer and when a
  workout finishes; "waiting" is judged at refresh time, not as the clock moves. Owner of that half:
  `docs/features/healthkit.md`. (merged in: (nv), (ib), 2026-12-31) (found 2026-11-01)
- (fa) On a phone set to a non-Gregorian calendar, the year can appear as an era number without its name. For a
  workout's date line and its start time that is fixed: always the Western date (`Utilities/SessionFormatting.swift:53-56`,
  `:84-87`; checked in the code 2026-12-31). Open, still on the phone's calendar: History's month heading, the Progress
  dates and the weigh-in delete card. No test with such a calendar. Not tried on a phone. Owner:
  `docs/features/history.md`.
  No test covers the branch for such a calendar, which puts the stored day in a Gregorian calendar with the injected
  calendar's zone: both test calendars are Gregorian, so a later edit that used the injected calendar directly would
  fail no test on a Buddhist or Japanese calendar phone (score 2 = how often 1 × how bad 2). And history.md, "The date
  line (HI7)", says that "The look of the line is unchanged"; that holds only for phones with a Gregorian calendar,
  because the old `dateLabel` used the device's calendar (`.autoupdatingCurrent`) for the year's form and for its
  this-year test (score 2). (merged in: (f769), (f760), 2026-12-31) (found 2026-10-18)

### Screens

#### 20. Today and the logger

**Soon after**
- (no) A variation changed inside a finished workout, without changing its set count, isn't picked up until Today reappears (the build; scored 6). Another way to reach it since 2026-11-29 (3c94b16, history-edit-finished-workout, slice 7): an edit in History's edit mode. Today's training-load card and today's-routine offer refresh only when a count changes or Today reappears, so a reps-or-weight-only edit of a finished workout may leave them stale until then (a phone check of that feature, `docs/device-signoff.md`).
  The same staleness in Settings, a sheet over Today: after a routine entry's variation is changed there, the due card
  stays old until Today reappears or the app returns to the foreground (`Views/TodayView.swift` ~:642; scored 6).
  (merged in: (nn), 2026-12-31) (found 2026-11-09)
- (ke) CHECK AGAINST THE METRICS LOCK: Today's "Top:" compares raw kg across exercises and variations (`TodayView`
  ~:615–619) (unscored). Owner: `docs/metrics.md`. (found 2026-11-02)

**Later**
- (tb) FitLog/FitLogTests/TodayLastWorkoutCountTests.swift — The header says the inputs are 'the ones the screens pass: WorkoutRepository.workingSetCount'. That holds for SessionRow (SessionRow.swift:50), but Today's Last Workout card counts with `allWorkingSets.filter { $0.sessionID == session.id }.count` (TodayView.swift:587). So the P7 guard for the Last Workout card tests only the pure `lastWorkoutStatLineText`, not the count TodayView feeds it. If someone switched that input to all sets, the card would count warm-ups on a finished workout and these tests would stay green. history.md's new rule says `TodayLastWorkoutCountTests` guards the Last Workout card's line, which overstates what the test covers. (score 4)
  A second review gave the same gap (score 2) and names the one real guard of the card's count: the UI test
  testLastWorkoutCard_finishedWorkoutWithWarmups_reads3Sets. The count is made in `TodayView.lastWorkoutStatLine`,
  from the view's own @Query. (merged in: (tf), 2026-12-31) (found 2026-11-26)
- (tg) FitLog/FitLog/Views/TodayActiveCard.swift — Unrecorded behaviour change. The removed TodayView.activeExerciseEntries dropped any exercise missing from the catalog (`ExerciseCatalog.exercise(id:) != nil`). TodayActiveCard.entries uses sessionExerciseEntries directly, which shows such an exercise by its raw exerciseID (VariationFormatting.exerciseName fallback). Today's active and stale cards now show a raw id where they used to hide the exercise. That matches History, but neither history.md nor the slice says so, and roadmap follow-up (kb) still says 'an exercise missing from the catalog is hidden on Today'. (score 2) (found 2026-11-26)
- (ci) On Today, the Resume button covers the end of the Last Workout line (`home-01`, `home-03`). (found 2026-10-10)
- (lp) No view-level guard that an exercise switch seeds the NEW exercise's key: `InputSeedSetTests` covers only the
  repository, and `testLastTimeBlock` asserts nothing about the inputs after switching to Pull-up (scored 6). Owner:
  `docs/features/logger.md`.
  In the same test the weight assertions after a log and after Cancel expect 175, which the old behaviour also gives;
  only the reps checks tell the rule apart. Give last time's set 2 its own load in the fixture (scored 2). (merged in:
  (lt), 2026-12-31) (found 2026-11-05)
- (fs) The RIR chip reads "4+" while the set's pill reads "RIR 4" (`ActiveWorkoutView` ~:686, :1845, :1870;
  `HistoryView` ~:628). Owner: `docs/features/logger.md`.
  A second difference between the two screens, a question for the operator: the logger marks a warm-up with a "Warmup"
  caption (`ActiveWorkoutView` ~:1805), History with a "W" chip (`HistoryView` ~:610); neither is locked. (merged in:
  (en), 2026-12-31) (found 2026-10-19)
- (by) A question for the operator: the rest card hides while a set is being edited (`ActiveWorkoutView` ~:162),
  and no doc says whether that is intended. Owner: `docs/features/logger.md`. (found 2026-10-10)
- (f996) No test covers that the logger's Update calls `LoggerEditLoad.storedLoad` with the edited set's own load, mode
  and load kind, because the view is not unit-testable; the feature's phone check tries it. From slice 2 of "Wrong
  numbers" (edeb821). Unscored, for the operator. Owner: `docs/features/logger.md`. (found 2027-01-02)

#### 21. History and a workout's page

**Soon after**
- (f842) FitLog/FitLog/Views/SessionDetailView.swift — The detail opened from Today's "Last Workout" card closes even though its workout is still stored, whenever a NEWER finished workout appears. Decision 3 says the screen stays while its workout is stored. history.md "Session detail" says "A change that leaves the workout stored never closes it". The realistic case: the user opens the Last Workout detail, opens Coach, confirms the copy card ("Copy of …"), and closes Coach. The detail is gone, though the workout it showed is untouched. Finishing a new workout while that detail is pushed would do the same. (score 6)
  Test gap (`FitLog/FitLogUITests/SessionDetailGoneUITests.swift`, score 6): both UI tests open the detail only from a
  History row, in the plain view. No test opens it from Today's "Last Workout" card or from Today's "Earlier" rows, or
  in edit mode, and then deletes the workout. So the fix for Today's card being rebuilt with the previous workout
  (R1-1:F1) has no test. It depends on SwiftUI keeping the `@State openedForID` when the link's destination is
  rebuilt; if SwiftUI made a new view instead, the screen would stay open and show a different workout. (merged in:
  (f843), 2026-12-31) (found 2026-12-29)
- (kb) An unrecognised variation value shows as the default option, for example "Barbell" (scored 3); an exercise
  missing from the catalog is hidden on Today but shown by raw id in History — older than this slice (scored 2).
  Extended 2026-11-26 (warmup-set-counts, slice 3, 4146735): since that slice Today's in-progress and stale cards name
  an exercise missing from the catalog by its fallback name (`VariationFormatting.exerciseName`, the raw exercise id),
  as History does, instead of hiding it. No Today surface hides such an exercise any more — the Last Workout card and
  the earlier sessions' rows name it through `repo.exerciseNames`, and the routine offer counts a routine's entries
  without a catalog check — so the Today half is settled. Its other half, an unrecognised variation value shown as the
  default option, is unchanged and stays open. (tg) tracks the matching doc wording.
  Owner: `docs/features/history.md`. (found 2026-11-02)
- (kf) History's delete-variation confirmation names the variation without its exercise — "Delete Flat · Barbell?"
  (scored 4). Owner: `docs/features/history.md`. (found 2026-11-02)

**Later**
- (f859) FitLog/FitLogTests/FinishedWorkoutEditWritePathTests.swift — testCorrection_countsOnTheWorkoutsDay_neverToday keeps its PLANT line ('stamp the edited set's loggedAt, or build the added set with loggedAt now → RED'), but totalVolume(range:) now takes the workout by its stored day, so that plant no longer turns the test red: the test stopped guarding loggedAt stamping (other assertions in the file still check loggedAt unchanged). The stale PLANT misleads a reader and a /plant run. (score 2) (found 2026-12-29)
- (f833) The two tests of the freeze (`SessionDetailDeleteSetUITests.testLastSetOfWorkout_dip_setQuestionThenWorkoutQuestion_closesAndRowIsGone` and `HistoryListAfterDeleteUITests.testDeleteNewestWorkout_listStaysUsable`) do not go red without the fix on every date (of the dates tried on 2026-12-29, the first one's delete froze on 3 of 29, the second one's on 6 of 7): the freeze depends on the exact heights in the list, and the seed's days are counted back from today. A test that does so on every date needs a simulated clock in the app, or a layout found by a search of test runs. Owner: `docs/features/history.md`. (found 2026-12-29)
- (f834) With 3,000 workouts the list does not come back to exactly its place far down: near row 100 it moved 14, 14, 19 and 106 points in four deletes (one row is about 98) and 38 to 68 after an add; down to about row 31 it moves 0 to 1. For about 0.9 s after the detail closes the list shows other rows, months away, before it is put back — seen with 3,000 workouts, not measured with a shorter history (score 6 = HOW OFTEN 2 × HOW BAD 3). Why is not known; the next step is to log the target and the final position of the scroll-back. Owner: `docs/features/history.md`.
  NOT SEEN, from reading only: `onDisappear` in `FitLog/FitLog/Views/HistoryView.swift` empties the remembered frames
  of the rows (`HistoryListPlace`), so a tap with no scroll may store an empty place, and a second delete in a row far
  down, with no scroll between, may then lose the list's place. The check: two deletes in a row near row 100 of 3,000
  workouts, with no scroll between (score 6 = HOW OFTEN 2 × HOW BAD 3). (merged in: (f835), 2026-12-31) (found 2026-12-29)
- (vb) FitLog/FitLog/Views/SessionDetailSetSheet.swift — A very fast double tap on "Add" might log two sets. `add()` calls `dismiss()` after a successful `logSet`, but the button is not disabled while the sheet animates away. If a second tap gets through before the sheet stops taking touches, it builds a second set from the same, now out-of-date, `sessionSets`, so both sets get the same `orderIndex`. I did not confirm this: UIKit usually ignores touches during a sheet's dismiss animation, and `update()` and the logger use the same pattern. If it does happen, the extra row shows in the card and can be deleted. (score 3) (found 2026-11-29)
- (fb) History's detail now shows the same date twice — the title and the header (`HistoryView` ~:313, ~:379). Owner:
  `docs/features/history.md`. (found 2026-10-18)

#### 22. Progress and Stats

**Before we go live**
- (f916) Stats may not show a workout that has just ended: nothing reads its workout figures again on return.
  Not proven; the operator checks it on the phone first.
  Noted 2027-01-02: not proven from the code. It stays open; the operator checks it on his phone after the Speed
  build. (found 2026-12-30, the audits)
- (f919) Coach says "no data" for stack and band exercises. From the audit of 2026-12-30; not checked in the
  code. With (ct). (found 2026-12-30, the audits)

**Soon after**
- (f860) Progress's range control says "LAST MONTH" for the month up to today (`FitLog/FitLog/Views/ProgressChartView.swift`, `.oneMonth`), while Coach's `last_month` is the calendar month before; the label is the operator's to change. (The feature's record edit, slice 3; unscored, for the operator.) Owner: `docs/features/progress.md`. (found 2026-12-30)

**Later**
- (oq) No test proves that a finished session WITHOUT a finish time is counted by `sessionAverageRIRSeries` and `notedSessionsWithVolume`, as AN20 and AN26 now state: `RIRTrendTests` ~:43 and `NotePerformanceTests` ~:43 always give a finished session a `finishedAt` (the Writer's search; scored 4 by the design session: how often 1, how bad 4). Owner: `docs/features/analytics.md`. (found 2026-11-15)
- (f858) FitLog/FitLog/Views/ProgressChartView.swift — Two range rules on one Progress screen: the row's variation chooser (ProgressUI.chosenVariationKey, PR1) still keeps sets by each set's own loggedAt, while every figure of the same row (currentValue, topAddedLoadSet, progressSeries, windowDelta) and the strip now take whole workouts by their day. On the range's first day (1M/3M/6M/1Y end at now, so the first day's sets logged before now's time of day are outside the chooser's interval but inside the figures' period), a workout counted by the strip's Workouts/Volume can be ignored by the chooser, so a row reads 'No data in range' or charts another variation than the one those sets would pick. Documented in progress.md as intentional; no decision orders either way. (score 6)
  The same gap is noted in the feature file of coach-figures-from-the-app, slice 2 (score 2). The Analytics charts
  (duration, density, RIR, rest) also keep their ranges by `startedAt` and `loggedAt`, not by the workout's day, so
  they drop a morning workout on the first day of a range that Progress counts (unscored; owner:
  `docs/features/analytics.md`). And the chooser and each row take their own `Date()` for the range, so their windows
  can differ at the start boundary (scored 2). Owner: `docs/features/progress.md`. (merged in: (f856), (f857), (kl),
  2026-12-31) (found 2026-12-29)
- (ki) A chosen key that lacks a dimension or holds a value no longer in the catalog: the row's subtitle names the
  default-filled variation while it charts that key, and the detail rebuilds a different key and opens on another
  variation (the Reader, scored 5; the build's own estimate 4). Owner: `docs/features/progress.md`. (found 2026-11-04)
- (kk) No test fails if a row's series, delta or headline go back to the default key while its subtitle stays on the
  chosen one; the chooser's range-start boundary is untested (scored 5). Owner: `docs/features/progress.md`. (found 2026-11-04)
- (fm) On Progress, an archived custom exercise's history can't be reached — the exercise list is built from the
  catalog without archived exercises (`ProgressChartView` ~:116–123). Owner: `docs/features/exercise-catalog.md`. (found 2026-10-18)
- (cu) A dedicated stack/band progress view (for example position over time) — Progress excludes stack and band
  exercises today. Owner: `docs/features/load-model.md`. (found 2026-10-12)

#### 23. Exercises and routines

**Later**
- (a) Custom-exercise freeze gap for routine entries — dimensions freeze only on logged SETS, so a custom
  exercise in a routine but never logged can change dimensions, leaving its routine entries stale. (found 2026-10-01)
- (nw) The + menu sorts routines by sortOrder alone, while Today breaks ties by createdAt (`Views/TodayView.swift` ~:21, `Utilities/RoutineWeekdays.swift` ~:71; scored 1). (found 2026-11-09)
- (on) `testDue_scanPassesMoreThanOneWorkoutThatMatchesNoRoutine_andStillUsesTheOlderMatches` catches a scan limited to 1, 2 or 3 workouts, but a limit of 4 or more still passes every test in the file — for example `prefix(2 * candidateIDs.count)`, a fixed `prefix(4)`, or a counter that stops at 2 × candidates. The cause is the one (of) described for the older test: the oldest match (Dumbbell, Nov 2) never changes the result. If it is lost, Dumbbell counts as never done, and the answer is still "Dumbbell". So the test proves the scan reaches the 4th-newest workout (Barbell, Nov 4), not the 5th. P2 as written is met. This is a test gap only; the app behaves correctly (`FitLogTests/RoutineDueTests.swift` ~:303; scored 6). (found 2026-11-15)
- (f891) Nicknames for custom exercises need a field on `Models/CustomExercise.swift`, a schema change — the manual loop; today `ExerciseCatalog.definition(from:)` passes none. (The feature's record edit, slice 3; unscored, for the operator.) Owner: `docs/features/exercise-catalog.md`. (found 2026-12-30)
- (cy) Exercise catalog: `ExerciseCatalog.all` never sorts the bundled exercises — it relies on the JSON being written in
  `sortOrder`; ~~and Coach's `create_custom_exercise` does not cap variations at 2 (the limit is only in the tool
  description).~~ ✅ DONE, this half only (2026-12-30, coach-finds-things-and-talks, slice 4, 431d86e) — Coach's path
  now limits a custom exercise to two variations in code (`CustomExerciseVariationLimit`, checked by
  `create_custom_exercise` and `set_custom_exercise_dimensions`); the first half, the bundled exercises never sorted,
  stays open. Owner: `docs/features/exercise-catalog.md`. (found 2026-10-12)
- (cr) The start-from-routine queue has no test: nothing references `RoutineQueueEntry`, the seed on appear or the
  "Next in routine" cue, and `RoutinesScreenshotTests.testStartFromRoutineMenu` asserts only that the "Start Workout"
  button exists — not the menu or the queue. Owner:
  `docs/features/routines.md`. (found 2026-10-12)
- (f918) A routine's queue can leak into another workout, and it starts again after Close and Resume. From the
  audit of 2026-12-30; not checked in the code. (found 2026-12-30, the audits)

#### 24. Settings, notifications, VoiceOver and large text

**Soon after**
- (ur) FitLog/FitLog/Views/SessionDetailSetRow.swift — The new set trash is only as big as a .subheadline SF Symbol (about 17×19 pt). It has no frame or contentShape, so the tap target is well under 44 pt. A missed tap does nothing, or lands on the row button beside it (which has a Rectangle contentShape) and opens the Edit Set sheet. That is harmless but annoying, and nothing is lost: every delete still asks for confirmation. The card trash uses the same pattern. (score 6) (found 2026-11-29)
- (uk) FitLog/FitLog/Views/SessionDetailSetRow.swift — In edit mode VoiceOver reads each set row only as "Edit set n". The row's notation, warm-up tag and RIR are replaced, so a VoiceOver user can't tell which set they are about to edit from its values. In the sheet, the − / + buttons for weight, stack and reps have no label, so VoiceOver can't tell them apart, and the selected RIR chip has no selected trait. The doc describes "Edit set {n}" as the intended VoiceOver reading; this finding is about the values that are lost, not about the approved text. (score 4) (found 2026-11-29)
- (f921) The weight + and − buttons have no spoken name for VoiceOver, and the chosen RIR shows only by
  colour. With (uk). (found 2026-12-30, the audits)

**Later**
- (pm) The Apple Health row's tap behaviour does not come from `SettingsRowValues.health(...).isTappable`: the view switches on `health.accessState` itself and reads only `row.value`. So the unit test that proves P2's tappable states checks a value no view uses; a view change that made Unavailable or Reading… tappable, or Off untappable, would turn nothing RED (`FitLog/FitLog/Views/SettingsView.swift`, `FitLog/FitLog/Utilities/SettingsRowValues.swift`; review round 1, R1-F1, scored 2). Seen again 2026-11-20 (the Settings redesign, slice 3, review round 1, R1-F3, scored 2): the Undo Last Restore row's "None yet, not tappable" is proven only on `SettingsRowValues.undoLastRestore`'s value; no UI test opens the Backup and Restore screen without a seeded safety copy, so a view that ignored `row.isTappable` and always drew a button would turn nothing RED (`FitLog/FitLog/Views/SettingsBackupView.swift`). Owner: `docs/features/settings-export.md`.
  More gaps in the Settings tests. (1) In `testRestoreFromFileConfirmDark` the check that Cancel opens no file picker
  watches for only 3 seconds, while the test that proves Restore DOES open it allows 1 s + up to 10 s; on a slow
  simulator the check could pass when it should fail. Fix: a window at least as long, for example `UITestWait.nav`
  (`FitLog/FitLogUITests/SettingsScreenshotTests.swift`; scored 4). (2) The Body Weight field's comma rule is checked
  only in its logic type (`BodyWeightFieldTests.testComma_enablesLog_andLogs80Point5Kg`); the UI test types only
  "180", so a view with a parse of its own could leave Log disabled for a comma and every test would stay green
  (`FitLog/FitLogUITests/BodyWeightFieldUITests.swift`; scored 3). (3) No UI test reads the Health line of the Health
  and Privacy footnote; it is pinned only through `SettingsRowValues.healthFootnote`, and only the App Lock line is
  checked on screen (scored 2). (4) The tests of the Coach screen (Usage, Memory and Conversation) and of the Backup
  and Restore screen find each footnote anywhere on the screen, not under its own group, so a footnote that moved to
  another group would still pass; a changed wording still turns the Backup test RED
  (`SettingsCoachScreenUITests.swift`, `SettingsBackupScreenUITests.swift`; scored 2 and 1). (merged in: (pg), (pj),
  (pr), (qe), 2026-12-31) (found 2026-11-19)
- (f750) docs/features/app-lock.md — app-lock.md does not describe the lock screen's first line (now "Priority One Workout is locked") or the Passcode Required alert's message. Its "Rules for changing it" section doesn't name the new AppNameTextsTests that check the lock texts and the unlock reason. healthkit.md added such a row for the Sleep explanation. (score 1) (found 2026-12-18)
- (cl) Notification permission is fire-and-forget: `NotificationService.requestPermission` ignores the result and
  stores nothing, so there is no in-app hint when notifications are denied. Owner: `docs/features/notifications.md`. (found 2026-10-12)
- (cm) Notification categories and actions (for example "Log next set" from the banner) are not designed. Owner:
  `docs/features/notifications.md`. (found 2026-10-12)
- (nz) VoiceOver may not read a menu item's subtitle ("Due today"); iOS exposes neither it nor `.accessibilityValue` to tests. If the phone check shows it isn't read, put "Due today" into the item's title text. (found 2026-11-09)
- (pp) The Not Connected and Off Apple Health rows are Buttons with a hand-drawn `Image(systemName: "chevron.right")` in their label; VoiceOver will likely read the symbol as part of the row ("…, Forward"), while the Connected row's system NavigationLink chevron is not read, so the three tappable states sound different (`FitLog/FitLog/Views/SettingsView.swift`; review round 1, R1-F5, scored 2). Owner: `docs/features/settings-export.md`. (found 2026-11-19)
- (f743) FitLog/FitLog/Views/TodayTitle.swift — On a narrow phone at the largest text sizes, the short name can still be cut off. ViewThatFits shows its last child when neither name fits. That child has .fixedSize(horizontal: true) and .lineLimit(1), with no wrapping and no shrinking, so a too-wide "P1 Workout" runs past the right edge of the page. The doc comment promises each name "never wraps, cuts or shrinks". At AX5 the large title is about 60 pt bold, so "P1 Workout" is roughly 330–345 pt wide. On 375-pt-wide phones (iPhone SE 2nd/3rd gen, 13 mini, or Display Zoom) only 343 pt is free after the page's 16-pt padding, so this is borderline. The tests run only on the pinned simulator (iPhone 17, 402 pt wide), so they cannot catch it. Only the title's look is affected; no data is involved. (score 4) (found 2026-12-18)
- (kc) At the largest accessibility sizes with very many exercises, the names can shrink to "…" (scored 4). Owner:
  `docs/features/history.md`. (found 2026-11-02)

#### 25. Speed: work the app repeats

**Soon after**
- (vh) FitLog/FitLog/Views/SessionRow.swift — Each SessionRow now owns a live @Query of WorkoutSet filtered by sessionID, and `WorkoutSet.sessionID` has no index. In History, the lazy part of the list is only the period groups: each "LLLL yyyy" group is a plain VStack, so every row of a visible group is built. Today's Earlier section builds up to 4 rows. Once those rows exist (TabView keeps History alive after a visit), every save of any WorkoutSet, such as each Log tap in the logger, makes every row's query fetch again, each one a scan of the sets table. Before this change a row fetched only when it redrew. For a user with a long history this means a few dozen small unindexed fetches on the main thread per save: possible lag, no wrong figure, no data at risk. A follow-up, not a fix. (score 4) (found 2026-11-29)
- (kj) The Progress overview's all-time `@Query` of working sets re-runs the whole overview — chooser and every row's
  reads — on every set or session save (scored 6; not confirmed that the hidden tab re-renders). Owner:
  `docs/features/progress.md`.
  Smaller repeats on the same screen: the chooser rescans every working set once per exercise (scored 2);
  `chosenAttributes` is computed twice per row (scored 2); and the detail's `onAppear` empty-attributes fallback is
  now dead code (scored 1). (merged in: (km), 2026-12-31)
  Noted 2027-01-02 (4ffedff, slice 6 of the Speed feature): the Progress screen is no longer created again when Coach
  opens or closes. Whether the hidden tab redraws on a save is still not confirmed; see (f987). (found 2026-11-04)

**Later**
- (nm) The read predicate's real term count and speed are unmeasured on a phone with a long history — note how fast the card appears after install (review round 1, unscored). (found 2026-11-09)
- (nt) Working out the due routine groups every working set even when no routine is assigned today — on every logged set during a workout (`Views/TodayView.swift` ~:649; scored 3). (found 2026-11-09)
- (f887) FitLog/FitLog/Agent/AgentToolRegistry+FindWorkouts.swift — Every `find_workouts` call fetches every finished workout and every working set in the store, then filters in memory, on the main actor. A user with years of history could see a short UI hitch while Coach searches, even for `day: today`. Decision 7 orders the existing repository reads, so this is the cost of that choice and not a departure from it. (score 3) (found 2026-12-30)
- (f867) `StoreActiveSessionContext` (`FitLog/FitLog/Agent/ActiveSessionContext.swift`) now calls `newPRs(for:)` once per working set every turn (about two small fetches each) — a performance cost only. (The record round, slice 5; score 5 = HOW OFTEN 5 × HOW BAD 1.) Owner: `docs/features/agent-layer.md`. (found 2026-12-30)
- (la) Each exercise switch now looks history up twice (`selectExercise` and the `.task` re-seed; scored 3). Owner:
  `docs/features/logger.md`.
  `inputSeedSet` repeats fetches too: past last time's count `lastWorkingSet` fetches again what was already fetched,
  and an exercise change runs `previousWorkoutSets` three times (scored 1). (merged in: (ls), 2026-12-31) (found 2026-11-04)
- (jz) Custom exercises are looked up from the database several times per title (scored 5). Owner:
  `docs/features/exercise-catalog.md`. (found 2026-11-02)
- (hu) Efficiency — run the raw fetches concurrently: a Health refresh's raw reads still run one after another. Owner:
  `docs/features/healthkit.md`.
  Its first half, "build the per-day asleep unions once, not per signal", is closed (2027-01-01, 0802365, slice 2 of
  the Speed feature): the per-day asleep stretches are built once per refresh. (found 2026-10-27)
- (hk) `loadSetRows` fetches every set in the store. Owner: `docs/metrics.md`.
  Noted 2027-01-02 (893bca0, slice 3 of the Speed feature): Today still reads its training load, every set of the store,
  on the main actor at each appearing, also when the Health read is skipped. (found 2026-10-25)
- (dp) LOW — if the container isn't ready at startup, the `.complete` re-protection pass now runs all the same: that
  part is fixed, it stands outside the store check (`FitLogApp.swift:303`, checked in the code 2026-12-31). Open: the
  startup order relies on behaviour Apple doesn't document (the App value's properties initialised before
  didFinishLaunching; `FitLogApp.swift:56-57`); and the startup work is synchronous on the main thread and grows with
  history (the sweep reads every note and session; `FitLogApp.swift:283`). Owner: `docs/features/voice-notes.md`.
  With no model container at startup, the once-per-launch gate is now used up and `reprotectAll` runs; that is not
  documented. Resolving `VoiceNoteStore.directory()` once at launch was not done. And the clean-up's folder listing
  reads every recording's attributes at launch, though only the staging names need them
  (`VoiceNoteStore.sweepStagedCopies`). (merged in: (fj), 2026-12-31) (found 2026-10-16)

### The App Store

#### 26. The road to the App Store

**Before we go live**
- (p) An API-key server proxy — required before App Store release; today the key is a DEBUG-only Settings
  entry. Today there are two DEBUG-only key entries, one per provider (OpenAI and Anthropic), on Settings →
  Developer Tools. Owner: `docs/features/agent-layer.md`. (found 2026-10-04)
- (ar) Server-side controls beyond the key proxy (p) — per-device quota, a global spend ceiling, a remote
  kill switch, prefix-cache ordering — and quota identity (former agent-layer Q11: no accounts, so a quota
  resets on reinstall). (found 2026-10-05)
- (yh) One security review of this feature's merged change, in the manual loop, before any release work such as the key proxy (p) or the server controls (ar): the second off-device flow, the two key slots, consent per provider, and the debug-only choice (the operator's decision, 2026-12-12; the feature file's record list for slice 9). It also covers the feature "coach-health-readiness": the `health` consent, the tools withheld without it, the gate at the call, the memory rule, the switch-off's cutoff and the re-read's follow-up (the operator's decision, 2026-12-14). Owner: the manual loop.
  That review also reads one sentence of docs/security.md again: "**Review:** this change was built without a
  dedicated security review" now stands straight after the sentence on the one-hour cache, so a reader can take "this
  change" to mean the cache. Its line break also leaves "dedicated" alone on its own source line. (score 2) (merged
  in: (f790), 2026-12-31) (found 2026-12-13)
- (yi) Anthropic's two pages on retention do not say the same thing (not retained by default; deleted within 30 days): to settle with Anthropic's terms before any release that sends other users' data (the feature file's record list for slice 9). Read again on 2026-12-26: `claude-opus-5-6`, offered in debug builds only, is a Covered Model with 30-day retention (the feature coach-claude-default, slice 1; the wording is in docs/security.md). Owner: the operator.
  To settle in the same step (score 6): docs/security.md says that Anthropic holds the cached part "in memory only,
  not stored at rest, and never shared across organizations", with no source and no "Read on" date, unlike every other
  retention claim there. Those words come from Anthropic's pages on data retention and zero data retention, so they
  may not hold word for word for a standard key's one-hour cache. (merged in: (f789), 2026-12-31) (found 2026-12-13)
- (jd) RELEASE — the privacy policy must state that FitLog's data, the readiness history included, rides in the
  iPhone's own device backup: the Apple 5.1.3(ii) release-review risk the operator accepted (`docs/decisions.md`
  2026-11-01). Owner: the App Store release blockers, with (fu).
  It must also name the one-hour holding at Anthropic, and so must the privacy label (score 6): with the one-hour
  cache, Anthropic holds the cached start of every Claude request for at least an hour instead of about five minutes.
  That start is the tool list and the system prompt with the user's memory facts, which are personal data the user
  wrote (`FitLog/FitLog/Agent/ClaudeRequestBody.swift`). If the user withdraws the consent, or edits or deletes a
  memory fact, the earlier text can stay in Anthropic's in-memory cache for up to an hour; the app cannot clear it,
  and each further question within the hour starts the hour again. The risk is low: the same text was already sent
  with the user's consent, Anthropic's own pages allow up to 30 days, and no memory fact is offered from a turn that
  read Health. The code stays as it is; docs/security.md already says it. Still open for the device backup itself:
  whether the voice recordings stay in the iCloud and Finder device backups, yes or no (`isExcludedFromBackup`;
  `docs/security.md` review #5, #3(b)). The app's own backup carries audio, routines and settings (the 4.0 container).
  (merged in: (f791), "Phase 3 item 2" of "Carried from earlier phases", 2026-12-31) (found 2026-11-01)
- (fu) RELEASE BLOCKER — the repo has no `PrivacyInfo.xcprivacy`, which Apple requires for an app that reads file
  timestamps, and FitLog does (the orphan sweep's modification dates, the staged-copy clean-up's change times). Owner:
  `docs/security.md`. (found 2026-10-19)
- (f922) `Resources/golden-set.json` is copied into the app in every build configuration, the App Store build
  too; its loader is not debug-only. Keep it out of the released app. (found 2026-12-30, the audits)
- (f923) Nobody has settled whether Apple lets the app send Health data to an AI company. `docs/security.md`
  calls it a release blocker; the answer can change what Coach may do. (found 2026-12-30, the audits)

**Soon after**
- (x) Consider a periodic device-and-Release binary check (for example at each phase close): rebuild for a
  physical device and for Release and inspect every Mach-O, so test machinery cannot creep into a shipping
  build. (found 2026-10-05)

### Our own tools, not the app

#### 27. The gate, the commit guard, other tools, and documents

**Later**
- (ma) TOOLING — rule f's first-run skip never expires: if the ceiling file leaves HEAD (for example through `git rm --cached`), raises and new entries go unchecked; skip only when the file has never existed in git history (`scripts/check-file-sizes.sh` ~:166; scored 7). Owner: `.claude/agents/verify-fitlog.md` step 4g. (found 2026-11-07)
- (mg) TOOLING — `SYNC_ROOTS` is a hand-kept copy of project.pbxproj's synchronized roots, so a new target's root would leave its git-ignored Swift files unmeasured (`scripts/check-file-sizes.sh` ~:48; review round 2 scored it 2 × 5 = 10, re-scored 1 × 5 = 5 by the operator — it needs a new target AND a git-ignored Swift file inside it). Owner: `.claude/agents/verify-fitlog.md` step 4g. (found 2026-11-07)
- (f729) TOOLING — five small points of `/gate --ui-classes`, none loses data: such a gate leaves no UI count in the marker, so the next full gate compares its UI count with nothing and a UI test deleted between the two is not seen (scored 6); commits that such gates cleared on a branch run/… could be merged to `main` by hand, because git's hooks guard no merge (scored 6); a gate that stops INCOMPLETE after step 0 leaves its list behind (scored 4); `/brief` does not show `uiScope` (scored 3); several texts say that the Claude Code hooks never fire in the desktop app, and one did in the build's session. (found 2026-12-16)
- (f731) TOOLING — `/stage` item 6 (two concerns in one gated tree, a commit for each) cannot be done: the guard's check c blocks a second gated commit once HEAD has moved. Correct the text: one gated commit for all concerns of one gate, then the docs. (found 2026-12-16)
- (f728) TOOLING — four small points of the commit guard, none loses data, all older or comments only: `.githooks/pre-commit` and `gate-commit-guard.sh` list the staged files without `--no-renames`, so when the gate tested a copy of a file and the original is removed after it, the guard sees only the new name and lets the removal through; a file that becomes a folder of the same name is blocked with a wrong reason; the header comments of `gate-commit-guard.sh` and `gate-pass.sh` still speak of blobs only; a name with special characters is always blocked. (found 2026-12-15)
- (lg) TOOLING: the pre-commit hook's check (c) — HEAD must equal the marker's `headSha` — blocks a second gated
  commit from one gate even when every staged blob equals the tested tree, so /stage step 5's "separate gated commits
  per concern" can't work; fix the hook, or /stage's text (2026-11-04, three slices committed together). Owner:
  `.claude/hooks/guard-core.sh` and `.claude/commands/stage.md`. (found 2026-11-04)
- (hn) TOOLING — `/brief` fails on this Mac's Python 3.9 (a backslash inside an f-string) and cuts a follow-up's first
  sentence at a full stop inside a quote; and its output is over twice its 20 KB limit, from the follow-up list.
  Owner: `.claude/commands/brief.md`.
  A shell that is not a login shell may still find the system Python 3.9, which breaks `/brief`. (merged in: (ly),
  2026-12-31) (found 2026-10-25)
- (gh) TOOLING — Xcode updates itself; after an update, a stale CoreSimulator service blocks every simulator run until
  it is replaced — record the remedy in the shared procedure facts. Owner: `.claude/agents/README.md` ("Shared
  procedure facts"). (found 2026-10-24)
- (cd) Teach the git hook's commit guard to accept a HEAD that moved ONLY through commits whose files all match
  the tested tree, so two concerns gated together can be committed separately — and align /stage step 5.6, whose
  two-commit wording predates a working guard (`docs/decisions.md` 2026-10-10, the commit note). Owners:
  `.claude/hooks/guard-core.sh`, `.claude/commands/stage.md`. Noted 2026-12-31: the second half, /stage step 5.6, is done
  (39ddd09 — one gate, one gated commit); the first half, the change of the guard, stays open. (found 2026-10-10)
- (bq) Consider making the schema token check its CONTENTS as well as its age — that the migration simulation
  passed and the backup was confirmed — so a token written by hand can't pass. Today only
  `schema-guard-clear.sh` writes it, and only after both. Owner: `.claude/hooks/guard-core.sh`. (found 2026-10-09)
- (f879) docs/features/agent-layer.md — Known issues still lists 'deleting a variation; deleting a finished session' among writes the UI exposes that Coach has no tool for. Coach has delete_workout (a finished workout) and delete_workout_exercise (command deleteVariation) — A38 and coach.md C22 say so. The slice edited this very line (removing the weigh-in part) and left the stale part, so the doc contradicts itself. (score 4) (found 2026-12-30)
- (ea) `docs/security.md` cites `BackupService.swift` line numbers (`:31-38`, `:160`) that are out of date. Owner:
  `docs/security.md`. (found 2026-10-16)
- (dh) Code comments citing old facts or section names, found by batch 4. `Utilities/Readiness.swift` ~:137
  ("healthkit.md #7", now HK7), ~:63 ("any °F display conversion is Stage 3's job" — the conversion now exists, in the view
  layer's `ReadinessFormat.text` (Phase 5.4 slice 3a); only the "Stage 3" label is stale) and ~:78–79 (`isWatchDependent` "drives the state-4 explanatory copy" — it doesn't;
  `unavailableCopy` switches on the signal). `Views/HealthPrimerView.swift` ~:8, :77 and :89 (backing out "returns to
  Today" — it returns to wherever the primer was opened, Today or Settings). `Repository/BackupService.swift`
  `restoreReplace`'s comment ("Clear all 6 tables" — it clears eight models) and ~:136–139 (the store schema
  is "currently v8" — it is 12; and the build "ships zero networking" — Coach is a network user). `Views/SettingsView.swift`
  ~:987 and ~:1210 (the feedback export "reuses the backup share-sheet path" — it uses a plain
  `UIActivityViewController`, not `ExportShareSheet`) and ~:1286 (points at "iCloud backup", now "iCloud backup and
  restore"). `FitLogTests/BackupCouplingGuardTests.swift` ~:11 ("each of the six models" — it pins eight, plus
  `AgentTurn` as excluded). Comment-only. Owners: `docs/features/healthkit.md`, `docs/features/settings-export.md`. (found 2026-10-14)
- (cw) Bring R4 batch 1's locks (`docs/features/history.md`, `logger.md`, `notifications.md`, `app-lock.md`) to batch
  2's RAW-EXACT block layout — the label, the raw archive text, any amendment with its original beneath, then the
  metadata — so their spacing and list structure match the archives exactly (for example HI7's flattened sub-list). A
  docs-only pass, beside batch 4. Owners: those four docs. (found 2026-10-12)

#### 28. The screen reviewer and its checklists

**Later**
- (d) A Coach section for `ui-reviewer` — its checklist has none; widened 2026-10-05 to the screens the R1
  gate could only code-scan (Readiness, Lock, Privacy cover, Health primer, Memory, Golden set, Voice note,
  the routine name sheet). (found 2026-10-01)
- (os) By the operator's decision, an UNCLEAR item never changes the verdict: a real violation written as UNCLEAR passes with a green marker. /gate lists every UNCLEAR item for the operator; watch what lands there (review round 1, F5, scored 14). Owner: `.claude/agents/ui-reviewer.md`. (found 2026-11-15)
- (pb) The full screenshot sweep is not built. It is a separate, deliberate job — before a release, and after a general-rule change, which the gate announces. Design it with the answer to (oz).
  The question of (oz): a full re-shoot makes every screenshot required in ONE reviewer run; whether one reviewer can
  open about 122 is not measured, and it may stall (scored 7). The sweep also checks that no committed picture still
  shows the OpenAI launch state (scored 6). The five named pictures — settings-10, settings-34, settings-35, coach-18
  and coach-04 — were retaken on 2026-12-27 (abf568b). Left out then: settings-05 and settings-06, still from
  2026-12-12, and coach-data-01, coach-data-02 and coach-17. (merged in: (oz), (f798), 2026-12-31) (found 2026-11-16)
- (pc) R4 PART 5 EVIDENCE, extending (em), (it), (or) and (ow): the floor proves that a screenshot was OPENED, not that it was judged. In the probe the reviewer opened a screenshot whose content did not match its file name (rest-time rows under "bodyweight-3M") and recorded only a coverage note. At the same gate its prose said 6 screenshots opened and its block listed 5; the script does not compare the two. Owner: `.claude/agents/ui-reviewer.md`.
  Two more limits of `scripts/check-ui-review.sh`: it matches the block to the prose by COUNT only, so a finding
  described one way in the prose and another way in the block is valid (scored 10); and only the ❌ character counts as
  a finding mark, so a finding marked another way is not counted (scored 7). (merged in: (ot), (ou), 2026-12-31) (found 2026-11-16)
- (f753) From the approved feature, at slice 4: `.claude/agents/ui-reviewer.md`: its checklist follows CLAUDE.md's new line on the app's two names; a manual edit (the Runner does not change `.claude/`) (`docs/decisions.md` 2026-12-18, slice 4). Owner: the operator. (found 2026-12-18)
- (va) `.claude/agents/ui-reviewer.md` must follow HI8 and HI9 (`docs/features/history.md`): the session detail's plain view has no control that changes anything; a finished workout changes only in the edit mode, entered with "Edit" and left with "Done"; an edit never moves a workout in time; the exercise card's trash shows only in edit mode. CLAUDE.md ("UI-review checklist ownership") asks for the agent's checklist to follow a changed lock. A manual slice: the Runner does not change `.claude/`. From the feature file. Owner: `.claude/agents/ui-reviewer.md`. (found 2026-11-29)
- (ti) .claude/agents/ui-reviewer.md — The UI reviewer's checklist (section E, Logger layout) still describes the strip as `exercise · N working sets · total volume`. LG10 is amended in this slice, but the checklist was not updated to match. CLAUDE.md says a change to a locked app-behaviour decision must be followed by updating the agent's checklist, and docs/ locks carry the same weight. At this slice's gate the reviewer will see 'Bench Press · 1 warmup set' and 'Lat Pulldown · 1 working set' with no volume, and may report them as departures from a lock that no longer reads that way. This affects the review tooling only; the app's users never see it. (score 6) The edit of `.claude/agents/ui-reviewer.md` (section E, :80-83) to the amended LG10 is a manual slice. (found 2026-11-26)
- (lo) `.claude/agents/ui-reviewer.md`'s new line says the inputs ALWAYS match the highlighted set, without the approved
  exceptions — a delete, a warm-up log, the Working / Warmup toggle, a failed save — so the reviewer would flag approved
  behaviour (scored 6). Owner: `.claude/agents/ui-reviewer.md`. (found 2026-11-05)
- (jx) The "marker never cut off" rule has no line in history.md's guard list or the ui-reviewer checklist, and the UI
  test checks only the full text — only the screenshots prove it (scored 6). Owner: `docs/features/history.md`. (found 2026-11-02)

#### 29. Test pictures and their scripts

**Later**
- (v) PROMOTE the load-model screenshot suite — `load-model-03c` / `03d` show stale CONTENT (no "N sets not
  counted (stack/band)" line), which the chrome-only exception does not cover. In NEXT item 11.
  Check at the same time that `ui-reviewer` does not over-apply the load-model exception: it did not report 03c and
  03d. Two test seeds now log such sets (corrected 2027-01-01): `-uitestSeedLastTime` stack sets, `-uitestSeedBand`
  band sets. Still no suite takes the load-model pictures, and no screenshot shows the excluded-volume note on Progress, or the
  session screens' stack and band notes outside the hand-made load-model shots. `load-model-04d` is stale too; it is
  an accepted stale shot under the LOCKED exception in `docs/features/load-model.md` (LM8). "NEXT item 11" above is an
  item of the older NEXT list, now in `docs/archive/roadmap-closed.md`.
  Two more places are behind, both outside the fence of the trust fixes (noted 2027-01-01): `docs/features/progress.md`
  (Known issues, "No seed logs stack or band sets"), and `screenshots/load-model/README.md`, whose row for
  `load-model-02b` does not say that the picture predates the line under a gray Log Set. (merged in: (z), (cf), NEXT item 11 of the old
  list, "Small carried drift" of "Carried from 5.3", 2026-12-31) (found 2026-10-04)
- (pv) `testFeedbackExportCard` can pass while its picture cuts off the group it is named for: `bringOnSettingsScreen` returns once the Coach Feedback header is wholly on screen, usually in the lower half, and the checks that follow (`feedbackExportStats`, `feedbackExportButton`) test only `exists`, so a group whose button falls below the window's bottom edge still passes and `coach-feedback-01-settings-card-dark` shows part of it. HEAD had the same weakness (`FitLog/FitLogUITests/FeedbackExportScreenshotTests.swift`; review round 3, R3-F1, scored 6). Owner: `docs/features/settings-export.md`. (found 2026-11-19)
- (uf) The picture `screenshots/voice-notes/voice-notes-01-playback-control-dark.png` still shows the session detail with the card trash, which the plain view no longer has. The feature (decision 14) asked for it to be retaken in this slice by running `VoiceNotesScreenshotTests.testSessionDetailPlaybackControlDark` unchanged, but the engine refused it on slice 3's capture list: `screenshots/voice-notes/` was not a seeded picture folder of the slice (only `screenshots/history/`). For the operator: retake it with /capture. The writer's note, how often 10 × how bad 1 = 10, for a stale picture. Owner: `docs/features/voice-notes.md`. (found 2026-11-29)
- (sr) `scripts/regen-screenshots.sh` does not know the new picture `logger-15-finish-sheet-warmup-chips-dark` (its hand-kept logger map and suite list), so a full regeneration would skip it; the script is outside this feature's fence. Extended 2026-11-26 (warmup-set-counts, slice 2, 3f78474): the script does not know the new picture `logger-16-finish-sheet-first-logged-order-dark` either — the same gap, seen by that slice's reviews as (su), (sv) and (sy). Extended 2026-11-26 (warmup-set-counts, slice 3, 4146735): the script does not know the new picture `home-09-active-warmup-count-dark` either — it maps the home folder only to `HomeScreenshotTests`, so a full regeneration would skip it; seen by that slice's reviews as (tc). Owner: the screenshot tooling. (found 2026-11-26)
- (fn) `scripts/regen-screenshots.sh` trusts xcodebuild's exit code alone, so a renamed suite runs zero tests and still
  exits 0 — route it through `scripts/run-named-tests.sh`. Owner: `scripts/regen-screenshots.sh`.
  The same gap in the checker's guide: `verify-fitlog`'s on-demand `testRecaptureLogger` run (~:716–718) does not
  count the tests that ran. Owner: `.claude/agents/verify-fitlog.md`. (merged in: (fo), 2026-12-31) (found 2026-10-19)
- (fd) In January, seeded test dates from the previous year will gain a year on the History and Analytics
  screenshots (`UITestSeed`, relative dates). Owner: the History and Analytics screenshot suites.
  A second picture of this kind: `voice-notes-01`'s seeded session date is two days before today (`UITestSeed` ~:886),
  so the screenshot changes on every recapture. Owner of that half: the voice-notes screenshot suite. (merged in:
  (fk), 2026-12-31) (found 2026-10-18)

#### 30. The tests' own safety and speed

**Later**
- (g) The shared `isFullyVisible` UI-test helper ignores the keyboard — a keyboard-covered element reads as
  visible. (found 2026-10-02)
- (t) Investigate state outside the store that can leak between UI tests — UserDefaults, the Keychain agent
  key, files (voice-note audio, pre-restore snapshots); nothing fails because of it today. (found 2026-10-04)
- (ps) The UI tests' inline-menu pick (`pickSettingsMenuOption`) tries up to three times, and a pick that takes only on the second or third try passes, recorded only as an activity in the test log, which nobody reads in a passing run. A menu that never writes its setting still fails (P4), but one that drops a pick now and then is hidden — and the failure measured during the run (System not taken, cause unknown) has exactly that shape. Decide whether a later-try success should fail, or at least be reported outside the activity log; the Reader's choice not to count it as a P4 breach is on the run's flagged list (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 2, R2-F1, scored 6). Owner: `docs/features/settings-export.md`. (found 2026-11-19)
- (f901) FitLog/FitLogTests/CoachSilentFollowUpTests.swift — The new test runs a real confirmed write through `CoachModel.confirmWrite` and the live loop, but its setUp never calls `armRealStateTripwire()`. The comparable `CoachModel` tests do call it (CoachHealthRecheckTests, CoachCardOlderIdenticalTests), and so does the other new file, AgentCardInstructionTests. If this test ever changed the app's real UserDefaults or folders, it would not fail itself. Only the next armed test would fail, naming the wrong test. Nothing in the path I read writes real state (in-memory store, sandbox audio folder, NoCutoff, unlimited spend gate), so this is about how well the test is guarded, not a leak. (score 2) — review finding R6-1:F3, HOW OFTEN 1 × HOW BAD 2. (found 2026-12-30)
- (f814) FitLog/FitLogTests/AgentWorkoutCopyRemovalTests.swift — The new test class confirms start_session and log_set cards through CoachModel and sends turns, but it does not arm the (ga) real-state tripwire and passes no TestSandbox audio folder (audioDirectoryOverride) to CoachModel. TestIsolation.swift says every test must do both. Its slice siblings (AgentWorkoutCopyToolTests, …ConfirmTests, …LiveCardTests, …ScreenTests) do, and so did the AgentCardStoredDayTests it partly replaces. Today the paths it drives are not known to write real state, so this is a gap in the guard, not a seen leak. (score 3) The record round's R6-1:F3 (1 × 3 = 3, FitLogTests/AgentWorkoutCopyRemovalTests.swift) — the new test class does not arm the real-state tripwire and passes no TestSandbox audio folder (audioDirectoryOverride) to CoachModel, as TestIsolation.swift asks of every test; a gap in the guard, not a seen leak. (found 2026-12-28)
- (xp) FitLog/FitLogUITests/AIProviderGroupUITests.swift — The UI test assumes that a UI-test launch keeps the choice in memory. But `AIProviderChoiceSource.isUITestLaunch` is true only under `#if DEBUG && targetEnvironment(simulator)`. If someone runs this test by hand on a real device in a Debug build, the source is in `stored` mode, and the test writes Anthropic and claude-opus-5-5 into the device's real UserDefaults. Once sending is wired, Coach would follow that choice. This is the UI-test twin of roadmap follow-up (xb). The gate runs on a copy of the pinned simulator, so this only happens on a manual device run. No workout data or key is touched. (score 2) (found 2026-12-12)
- (vx) The cause of the lost tap is not known. In a whole-suite run the app does not complete one tap in about one run of five (measured by the Workshop, 2026-11-30); the feature "uitest-lost-tap-sent-again" (40e6b4e, 026a66a) sends such a tap again but does not find why. Open questions: why does the app not complete the touch? Is the system's segmented control more open to it than other controls? Can a finger on the phone meet it? Every case so far is a test's tap on a simulator copy in a whole-suite run. Unscored — for the operator.
  The tests that met it: `FinishWorkoutChipsUITests`, `testChips_countWarmups_fromEachExercisesOwnSets` ("step 5
  (Squat working set 1): 'Working' is selected after the tap") and `testChips_standInFirstLoggedOrder_warmupsCounted`.
  They failed in gate 4 and gate 7 of one run, and each passed in the same tree's next gate; the first also passed
  alone. Since 2026-11-30 (40e6b4e, slice 1) the lost tap is sent again there; the cause is not found. The price of
  sending it again (`FitLog/FitLogUITests/ScreenshotVisibility.swift`, `tapUntilTaken` / `tapChoice`; score 4 = how
  often 2 × how bad 2): seven call sites now pass when the app drops the first tap, or the first two, on the
  Working/Warmup or the BW/Added/Assisted picker, so a control that really ignored a first tap would not fail a test.
  It only writes a `TAP SENT AGAIN:` activity line, and nothing in this repo counts those lines; the Workshop builds
  the count, by the operator's decision of 2026-11-30 (`docs/decisions.md` 2026-11-30, uitest-lost-tap-sent-again,
  DECISION (6)). (merged in: (vs), (vr), (ve), 2026-12-31) (found 2026-11-30)
- (vo) The UI-test classes outside the seven Settings-side ones (SettingsScreenshotTests, BarWeightUnitFlipUITests, SettingsBackupScreenUITests, SettingsMainScreenUITests, BodyWeightFieldUITests, SettingsConfirmAlertUITests, SettingsCoachScreenUITests) still call XCTest's raw existence waits, which make their first check about one second after the call (the Workshop's measurement, 2026-11-30: 1,416 such waits in one gate, 482 of them in the seven); whether they change to the shared look-first pair `appears(within:)` / `disappears(within:)` is the operator's later decision, on measured figures. (found 2026-11-30)
- (gi) DEFERRED — one global `XCTestObservation` tripwire for the whole suite, replacing the 18 hand-armed
  `armRealStateTripwire()` calls (registering it needs a test-bundle principal class). Owner:
  `FitLogTests/TestIsolation.swift`.
  Two smaller points of the same tripwire: no test proves that it notices a store set aside by a recovery
  (`*.corrupt-*`, `*.recordings`, `*.corrupt-*.VoiceNotes/`), and it lists the real recordings folder twice per test.
  (merged in: (gk), (gq), 2026-12-31) (found 2026-10-24)
- (gj) DEFERRED — sandbox the remaining ~36 test files that build a `WriteCommandExecutor` or `CoachModel` without the
  audio seam, so a delete there would use the real recordings folder. Owner: the test suites
  (`docs/features/voice-notes.md` "Rules for changing it"). (found 2026-10-24)

#### New — not yet in a group

- (f924) The data store is set aside at the first opening error, whatever the error, with no second try, and nothing in
  the app brings a set-aside store back (the audit's decision 18, read in `FitLogApp.swift` `openStore`). Its own
  feature, not part of the trust fixes. Unscored, for the operator. Owner: CLAUDE.md "Data safety" (the store-recovery
  rule). (found 2027-01-01)
- (f925) docs/features/voice-notes.md — The new sentences on failure texts directly follow the sentence about the finish sheet's session recording: "A failed save of the attached recording says the same; a failed save of its transcript, or of 'Replace' in 'Replace note text?', says 'Couldn't save the note'". That is true of the logger only. On the finish sheet the recording, the transcript and Replace are held in local state and stored by Save Workout, whose failure says "Couldn't save the workout — please try again". A reader takes the sentences as describing the finish sheet. Docs only; the code is right. (score 2) (found 2027-01-01)
- (f926) FitLog/FitLogTests/RoutineWeekdaysTests.swift — Stale comments about the old generic text. This test comment still says the screen shows "Couldn't save — please try again"; it now shows "Couldn't save the routine — please try again". Two app comments still speak of the generic "Couldn't save" toast, which no longer exists: ConfirmedAgentWrite.swift:1049 and ConfirmedAgentWriteResolveError.swift:33. Comments only, no effect on behaviour. (score 1) (found 2027-01-01)
- (f927) FitLog/FitLog/Utilities/ToastWindow.swift — A quick double tap on a failure message lets the second tap reach the app beneath. The first tap removes the text from the reporter at once, so holdsMessage(at:) is false immediately, while the message is still fading out on screen for 0.25 s. A second tap in that time, on a message the user still sees, falls through to the bar button under it: the logger's Finish or Close, a back button, or the finish screen's Cancel, which drops a typed workout note. Decision 10 says a touch on a message reaches nothing under it. (score 3) (found 2027-01-01)
- (f928) FitLog/FitLogUITests/LoggerFailedSaveUITests.swift — Test comments still describe the old behaviour. Three UI test files say the toast 'is on screen for 3 seconds', and ErrorReporterTests says the reporter's `init` is private; neither is true after this slice. SessionDetailEditSetUITests had the same comment and was corrected. (score 1) (found 2027-01-01)
- (f929) A failure message at the top of the screen can cover a title bar and its buttons until it is tapped away. The
  operator judges it on his phone. Unscored, for the operator. Owner: `docs/features/settings-export.md` SE1.
  (found 2027-01-01)
- (f930) The failed saves that are still not undone in memory: a note's text (`insertNote`, `updateNoteText`,
  `deleteNote`), a logged weigh-in (`logBodyweight`), and the routine and custom-exercise writes of
  `WorkoutRepository`. After a failed save a second try can store a weigh-in or a routine's exercise twice.
  HOW OFTEN 1 × HOW BAD 5. (score 5) Owner: `docs/features/agent-layer.md` ("Write tools and the command layer") for
  the executor's writes, `docs/data-model.md` for the repository's. (found 2027-01-01)
- (f931) docs/features/logger.md — The "Failures" section now says: so "Couldn't save …" means nothing was saved, a retry saves once, and no later save stores the failed change. Before this slice the sentence named only "Couldn't save the set". The same section also lists "Couldn't save the note …" and "Couldn't save the recording …". Those writes are not undone by the executor: their change stays pending in the context and a later save can store it. Read as written, the widened sentence claims more than the code does. It should name the texts it covers: the set, the RIR, the workout's save and the workout's start ("Couldn't start the workout" is undone but does not fit the quoted form). This is a wording error in the doc only; app behaviour is not affected. (score 2) (found 2027-01-01)
- (f932) FitLog/FitLog/Views/ActiveWorkoutView.swift — The comment at the finish sheet's .onDisappear still describes the old rule: "Finish AND discard both flip `workoutEnded` before the sheet dismisses (discard only once its delete is committed)". Since this slice a finish also flips it only after its save succeeded (LG18 as amended). The comment in FinishWorkoutSheet.swift was brought up to date; this one was not. Comment only; the code is right. (score 1) (found 2027-01-01)
- (f933) FitLog/FitLog/Views/ActiveWorkoutView.swift — Saving an Update to a logged set while a rest is running still cancels the rest-done alert before the write, whether or not the Update saves. The rest itself goes on: restEndsAt is untouched and the rest card returns when the edit ends. Nothing schedules the alert again, so a user who corrects a set during the rest and then leaves the app gets no 'Rest complete'. This behaviour is older than the slice. The slice kept it on purpose and wrote it down in the code comment and in notifications.md. Decision 18 covers only Log Set, so this is not a departure from a decision. It leaves the Update path doing what was just fixed for a failed Log Set. (score 6) (found 2027-01-01)
- (f934) docs/features/notifications.md — Locked rule NO2 (4) still says '`logSet` cancels FIRST; a new *working* set then reschedules via `startRest`'. After this slice, logSet cancels for a new set only after the save, and not at all when the save fails. Decision 18 orders that behaviour, and lines 65-69 of the same doc describe it correctly. The locked sentence has no approved amendment, so a reader who follows it literally could move the cancel back to the top of logSet and undo decision 18. No test would catch that: the doc lists the notification calls as NO GUARD. The wording needs the operator. (score 3) (found 2027-01-01)
- (f935) FitLog/FitLog/Views/ActiveWorkoutView.swift — The input card's RIR chips now carry the accessibility 'selected' trait, which no decision orders. It changes nothing on screen, and it helps: VoiceOver now says which chip is chosen, and the new UI test reads it. The same five choices on a logged row's opened RIR line (lines 1809-1828) did not get the trait, so VoiceOver announces the chosen value in one place and not in the other. (score 1) (found 2027-01-01)
- (f936) That a rest already running goes on after a failed Log Set (decision 18 of the trust fixes' feature file), its
  card and its alert, is in no test: the launch argument fails the first Log Set, before any rest runs.
  HOW OFTEN 1 × HOW BAD 2. (score 2) Owner: `docs/features/logger.md` (the invariants). (found 2027-01-01)
- (f937) scripts/regen-screenshots.sh — The script's coverage-gap comment says no shot() name in FitLogUITests mentions stack/band/load. This slice adds three shot names with 'band' in them, so the comment is now wrong for band as well (it was already wrong for stack, from logger-14-last-time-stack-dark). The script's behaviour is unaffected: a load-model selector still aborts, and the six load-model pictures still have no suite. Comment only; no app effect. (score 1) (found 2027-01-01)
- (f938) docs/security.md — The safety reason given for `.complete` file protection is no longer true. Three places say no audio path holds a `VoiceNotes/` file open across a lock, because recording writes to `tmp/` and playback stops on backgrounding. They are docs/security.md finding 3(a), the WHY inside VN3 (docs/features/voice-notes.md:65) and the comment at VoiceNoteStore.swift:124-126. Since this slice the transcription reads the STORED, `.complete` file, and nothing stops it when the phone locks. Before, it read the temp file in `tmp/`. If the user taps Stop and locks the phone at once, the read can fail and the words are lost. The recording stays, which decision 25(c) allows. The slice updated security.md's line numbers in this same review but not this statement. VN3 is locked text, so correcting it there is the operator's call. (score 6) The same matter as (f944). (found 2027-01-01)
- (f939) FitLog/FitLog/Views/ActiveWorkoutView.swift — There is a very short window in which a transcript can be overwritten with an empty text. The user has the cursor in an empty note field, taps Stop, then Close while the card says "Transcribing…". Close flushes the notes, calls `loggerWentAway()` and dismisses. If the transcript arrives now, it goes to the store only, because no logger is on screen. If the closing logger's focus change is delivered after that, `saveNote(for:)` runs with the still empty `noteTexts[vk]` and saves "" over the transcript. The recording itself stays. (score 4) (found 2027-01-01)
- (f940) FitLog/FitLog/Views/ActiveWorkoutView.swift — "Replace note text?" can be asked where the user can't see it. If a note has text, and the user taps Stop and then Finish before the transcript arrives, the logger still counts as on screen under the finish sheet. The capture therefore raises the logger's alert while that view is already presenting a sheet, and the alert may not appear. After Save Workout the logger closes and the transcript is gone without a question. The typed text and the recording stay. (score 4) (found 2027-01-01)
- (f941) FitLog/FitLog/Views/VoiceNoteCapture.swift — When a re-record's file is placed but the note's save then fails, the app says "Couldn't save the recording — please try again", yet the earlier take has already been replaced. The note then plays the new take under the old duration. The docs say so openly (voice-notes.md, "Putting the file in place"), and the new take is kept. (score 3) (found 2027-01-01)
- (f942) docs/features/voice-notes.md — VN16 (locked) says the finish sheet reuses `VoiceNoteRecorder`, `VoiceNotePlayer` and `VoiceNoteControlRow` with "no new types". The sheet now holds `VoiceNoteSessionCapture`, a new type that wraps the recorder, as decision 26 orders. The point of the rule, own instances and isolated audio, still holds. Only the words in brackets are out of date, and no amendment of VN16 was approved. (score 1) (found 2027-01-01)
- (f943) FitLog/FitLog/Views/VoiceNoteRecorder.swift — A comment in `transcribe(url:)` still refers to "the attach paths' `guard let transcript`". That guard is gone; the empty-transcript check now lives in `VoiceNoteCaptureShared.startTranscription`. (score 1) (found 2027-01-01)
- (f944) docs/security.md — A stated safety reason is no longer true. security.md finding 3(a) says the .complete protection is safe because 'no audio path holds a VoiceNotes/ file open across a lock'. Since this slice the transcription reads the STORED VoiceNotes/ file, so a phone locked right after Stop can lock that file while the recognizer reads it. The recording is not at risk; at worst no transcript comes, which decision 25(c) allows. The same reason stands in the locked text VN3 (docs/features/voice-notes.md line 65) and in the comment of VoiceNoteStore.setCompleteProtection (lines 124-126). The slice edited security.md's line references in this same review section but not this sentence. VN3 is locked, so its wording is the operator's. (score 2) The same matter as (f938). (found 2027-01-01)
- (f945) FitLog/FitLogTests/FailureMessageSuccessTests.swift — Two source-reading guards can't see the new capture files, and settings-export.md still describes them as covering every file. testAppSource_everyReportedConstant_isAlsoSucceeded_inTheSameFile and FailureTextTests' 'no call site passes a literal' match only 'ErrorReporter.shared.report(' and 'ErrorReporter.shared.succeeded('. The captures call 'reporter.report(' and 'reporter.succeeded('. A literal text or a missing success in those files would pass both checks. Today nothing is wrong: the captures pass constants, the total count is exact, and behaviour tests cover the logger's messages. (score 1) (found 2027-01-01)
- (f946) docs/features/voice-notes.md — The rewritten paragraph 'The recording temp' says a temp left in tmp/ is an orphan only if the app died while recording or if placing it failed. A third case exists: the logger closed while a recording is still running. Nothing stops or cancels that recording, so its temp stays in tmp/ until the next launch's temp sweep deletes it. The lost recording itself is the known issue (cx) and slice 7's work; only this sentence is wrong. (score 2) (found 2027-01-01)
- (f947) Cancel on the finish screen drops the typed note and a recording made there (VN17). Left as it is by the
  operator's decision of 2027-01-01. Unscored, for the operator. Owner: `docs/features/voice-notes.md` VN17.
  (found 2027-01-01)
- (f948) The views' own wiring of the voice capture (which button calls it) and everything a real microphone does are in
  no test; the phone checks of 2027-01 try them. Unscored, for the operator. Owner: `docs/features/voice-notes.md`
  ("Rules for changing it"). (found 2027-01-01)
- (f949) FitLog/FitLog/Views/VoiceNoteCapture.swift — A start still in flight when Finish is tapped is not caught. finishScreenOpens() finds nothing running, and the logger still counts as shown, so the check after the start passes and the logger's recorder runs unseen under the finish screen. On Save Workout it is then stored with the exercise's note. On Discard Workout the logger's disappearing stores it as a NEW note for a workout that was just deleted, leaving an ownerless note and recording in the store. The same gap exists for the app going to the background during the start. It needs Record and Finish tapped within milliseconds of each other, because the system permission alerts block touches. (score 5) (found 2027-01-01)
- (f950) FitLog/FitLog/Views/ActiveWorkoutView.swift — Deleting the only set of a variation while its card is recording takes the card, and with it the Stop button, off the screen. The recorder runs on unseen and every other card's Record is disabled. The user can only end it by leaving the logger, switching exercise or logging that variation again. The recording is then kept, on a note of a variation that has no sets. This was so before the slice, but it is the one way left in which the Stop button leaves the screen while recording. (score 4) (found 2027-01-01)
- (f951) FitLog/FitLog/Views/VoiceNoteRecorder.swift — Nothing handles an audio interruption (an incoming call that is declined, Siri, an alarm). iOS pauses the recorder then, while the app only becomes inactive, so the card keeps the red dot and Stop with a frozen timer. What the user says after the interruption is not recorded, and nothing says so. The docs say an inactive app leaves the recording running. The logger already behaved like this; for the finish screen it is new, because that screen used to drop the recording when the app became inactive. Read from the code and AVAudioRecorder's known behaviour, not tried on a device. (score 6) (found 2027-01-01)
- (f952) FitLog/FitLog/Views/ActiveWorkoutView.swift — When Finish stops a running recording of a note that already has text, its transcript arrives while the finish screen is open. The logger still counts as showing the exercise, so 'Replace note text?' is raised on the logger underneath the finish screen, where it can't be answered. After Save Workout the logger closes and the transcript is gone without the question having been seen. The recording and the old text stay. The path existed before for a Stop followed by a quick Finish; Finish as a Stop makes it the normal case for a re-record. Whether iOS shows the alert after a Cancel was not tried. (score 6) (found 2027-01-01)
- (f953) FitLog/FitLogTests/VoiceNoteCaptureSessionTests.swift — A test comment is out of date: it says cancel() is what the finish screen does 'when it goes away or the app leaves the foreground'. Since this slice, leaving the foreground never cancels: inactive does nothing and the background stops and keeps the recording. (score 1) (found 2027-01-01)
- (f954) screenshots/settings/settings-30-developer-tools-coach-spend-dark.png — The committed picture settings-30 no longer shows what the screen shows. It is scrolled so that the Golden Set group ends above the bottom edge, with empty space under it. In this build the new group's header 'Test a Failed Save' follows there, so a retake would show it, or the list would stop at another scroll position. Decision 30 says the pictures of the five groups above stay unchanged, and for this one that is probably not true. Only a repository picture of a debug-only screen is affected; retaking settings-30 together with trust-fixes-07 settles it. coach-feedback-01 and settings-10 stop above that point and are not affected. (score 2) (found 2027-01-01)
  Stale comments beside it, named by the writer: `GoldenSetScreenshotTests` line 22 and `AIProviderGoldenSetUITests` lines 41 and 63 call Golden Set the last group on Developer Tools; "Test a Failed Save" is the last one now.
- (f955) A recording's file is put in place before the save that "Fail the next save" fails. With the switch on, a new
  recording over a note that already has one replaces the old take although the save fails, as in any failed attach
  save. The switch is in debug builds only. The writer's finding, HOW OFTEN 1 × HOW BAD 5. (score 5) (f941) is the same
  matter for a real failed save. Owner: `docs/features/voice-notes.md` ("Putting the file in place").
  (found 2027-01-01)
- (f956) FitLog/FitLog/Views/VoiceNoteCapture.swift — Leaving during a Re-record replaces the earlier recording for
  good, with no question. In the logger the ways out are Close, Finish, picking another exercise, and the app going to
  the background: a user who taps Re-record by mistake and then leaves in one of these ways gets the new short recording
  in place of the earlier one. On the finish screen Save Workout and the background do the same; only Cancel, a swipe
  down and Discard drop the re-record. Before the trust fixes (slice 7), leaving the logger stored nothing, so the
  earlier recording stayed. Stop during a Re-record also puts the new recording in place of the earlier one; that was
  already so before the trust fixes. From the review of the trust fixes, finding R7-1:S7-1: data loss,
  HOW OFTEN 2 × HOW BAD 7. (score 14) It questions decision 27 of the feature file "trust fixes" ("a recording in
  progress is kept … and no question is asked"), which the operator approved. The build does what the decision orders, so
  this is no fault of the build: the fix needs a new decision of the operator's, in a feature design. Kept by the
  operator for after the Speed feature. Owner: `docs/features/voice-notes.md`. (found 2027-01-01)
- (f957) FitLog/FitLog/Views/VoiceNoteCaptureSession.swift — A recording made on the finish screen can be lost before
  Save Workout. When the app goes to the background while that recording runs, it is stopped and its file is put in
  `VoiceNotes/`, but the workout does not name the file until Save Workout (VN17). If iOS ends the app in the background,
  or the user swipes it away, the clean-up at the next launch deletes the file, with no message: no note and no workout
  names it, and it is less than 7 days old (VN6, `VoiceNoteStore.sweepOrphans`). In the logger the same event saves the
  note at once, so there the recording is safe. From the review of the trust fixes, finding R7-1:S7-2: data loss,
  HOW OFTEN 2 × HOW BAD 7. (score 14) It questions decision 27 of the feature file "trust fixes" ("a recording in
  progress is kept … and no question is asked"), which the operator approved. The build does what the decision orders, so
  this is no fault of the build: the fix needs a new decision of the operator's, in a feature design. Kept by the
  operator for after the Speed feature. Owner: `docs/features/voice-notes.md`. (found 2027-01-01)
- (f958) FitLog/FitLog/Utilities/ReadinessFreshness.swift — If the phone's clock is set back after a read, the age is negative and counts as fresh, so passive requests are skipped until the clock catches up with the read plus 5 minutes, or the day changes. Decision 7 orders a skip only when the read finished 'less than 5 minutes ago', which a finish in the future did not. Pull to refresh and the Refresh button still read. (score 2) Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f959) FitLog/FitLog/Utilities/ReadinessFreshness.swift — With the UI-test fixture the waiting question is asked at the fixture's 08:00, not as of now. Decision 8(d) says 'asked as of now' and decision 10 says the fixture's 08:00 is not used for the rule. It exists only in DEBUG simulator builds, so no user meets it. The reason is written in the code and in healthkit.md: the waiting test must pass after noon too. The effect is that the UI test does not exercise the as-of-now question; the unit test testLeftCardWaiting_asOfNow does. (score 1) Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f960) No test reaches `HealthKitManager.refresh()` with a live Health store: that `performRefresh` hands its reads to
  the engine, and that three requests at a launch start one read, are read by the review and tried on the phone only.
  From the Speed feature file, slice 3. HOW OFTEN 2 × HOW BAD 2. (score 4) Owner: `docs/features/healthkit.md`.
  (found 2027-01-02)
- (f961) The 5 minutes of the freshness rule (`ReadinessFreshness.window`) are the operator's first choice. He weighed
  30 minutes; a larger window is his to take after some mornings with this one. From the Speed feature file, slice 3.
  Unscored, for the operator. Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f964) FitLog/FitLog/Views/CoachScrollReports.swift — Only the phases tracking, interacting and decelerating count as the user's scroll. A tap on the status bar, which makes iOS scroll the list to the top, is also the user's scroll, but it has no finger on the list and would be reported as the app's move. Coach then keeps following, and the next streamed piece, or the settle, pulls the user back to the end. Decision 13 says following stops when the USER scrolls more than 40 points from the end. (score 4) The same matter as (f968) and (f971). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f965) FitLog/FitLog/Views/CoachWriteCardIcon.swift — Code comments still point to the card code in CoachView, which this slice moved to CoachSettledRow. `CoachView.confirmCard` no longer exists. (score 1) The same matter as (f969) and (f973). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f966) FitLog/FitLog/Agent/CoachUITestStateSlowStream.swift — The slow stream does more than decision 15 (c) orders: after the eighth piece it holds the turn open for 4 more seconds, and it answers every question of the launch, not only the next one. This is test-only code in debug simulator builds, and coach.md describes it. (score 1) In the commit (acee324) it is 8 seconds. The same matter as (f970). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f967) FitLog/FitLog/Views/CoachView.swift — Decision 12 (d) says only the input row reads `input`. CoachView's body still reads it, through `showsEmptyState`, while the thread is empty and the phase is idle. No settled row exists then, so no row code runs, and the empty state needs the value to hide when the user types. The goal of the decision holds. (score 1) The same matter as (f975). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f968) FitLog/FitLog/Views/CoachScrollReports.swift — Only the phases tracking, interacting and decelerating count as the user's scroll. A scroll the user starts without dragging (tapping the status bar to jump to the top, or a VoiceOver page scroll) runs as a system animation. It is therefore reported as the app's own move, and Coach keeps following. If this happens while an answer streams, the next piece pulls the user back to the end, although decision 13 says Coach stops following when the user scrolls away. A drag afterwards does stop it. (score 4) The same matter as (f964) and (f971). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f969) FitLog/FitLog/Views/CoachWriteCardCancelled.swift — Code comments still point at code this slice moved out of CoachView. Two name `CoachView.confirmCard`, which no longer exists (it is now CoachSettledRow.confirmCard). Others say CoachView reads the confirmed note, the card title, the red look or the gone line. coach.md was corrected; these comments were not. (score 1) The same matter as (f965) and (f973). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f970) FitLog/FitLog/Agent/CoachUITestStateSlowStream.swift — The slow-stream test helper keeps the turn in flight for 4 more seconds after the eighth piece. Decision 15 (c) orders only eight pieces, 0.3 seconds apart. It affects simulator UI-test launches only and is written down in coach.md; no user can meet it. (score 1) In the commit (acee324) it is 8 seconds. The same matter as (f966). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f971) FitLog/FitLog/Views/CoachScrollReports.swift — A scroll counts as the user's only in the phases tracking, interacting and decelerating. Every other move, `animating` included, goes to `appScrolled`, which changes nothing. A tap on the status bar (scroll to top) or a VoiceOver or keyboard scroll is made by the user, but probably arrives as an animated scroll with no finger tracking. Coach would then keep following: during a streaming answer, a user who jumped to the top this way is pulled back to the end by the next piece or the settle. Decision 13 says Coach stops following when the USER scrolls away. I could not confirm which phase iOS reports for these scrolls, because that needs a run. When nothing is streaming there is no effect. (score 4) The same matter as (f964) and (f968). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f972) FitLog/FitLogUITests/SpeedCoachUITests.swift — No UI test shows decision 13's own example, a user who scrolls up WHILE pieces still arrive. The test says its gesture is performed only after all eight pieces have come, so only the settle is proved for a scrolled-up user. To make that possible, the slow stream stays open 8 seconds after the last piece, which decision 15(c) does not order (it orders eight pieces, 0.3 seconds apart). coach.md states both openly. The code path for a piece asks the same `follow.follows` guard as the settle, so I see no fault in the app itself. (score 2) Its first half is the same matter as (f976). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f973) FitLog/FitLog/Views/CoachWriteCardCancelled.swift — Comments in unchanged files still name `CoachView` as the home of code that moved to `CoachSettledRow`. `CoachView.confirmCard` no longer exists, yet CoachWriteCardCancelled.swift:6 and CoachWriteCardIcon.swift:4 name it. The confirmed note, the gone line and the title reader are likewise placed in CoachView by AgentWeighInDeleteWords.swift:44, AgentWorkoutCopyScreen.swift:4, CoachCardLook.swift:4, CoachCardTitle.swift:4 and CoachCardsNote.swift:14. Comments only; no behaviour is affected. (score 1) The same matter as (f965) and (f969). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f974) docs/features/coach.md — The doc says the list goes to its end 'when the thread changes'. The code scrolls only when the NUMBER of exchanges changes. A rating, a confirmed or cancelled card, or a re-read line changes the thread and moves nothing by itself. Decision 13 says 'when the thread gains an exchange', so the code is right and the doc's words are too wide. (score 1) Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f975) FitLog/FitLog/Views/CoachInputRow.swift — Decision 12(d) says only the input row reads `input`, and this file's comment says so without exception. `CoachView`'s body still reads `input`, through `model.showsEmptyState`, while the thread is empty and the phase is idle. The effect decision 12 wants holds: with an empty thread there is no settled row to run, and the empty state must vanish on the first character as before. CoachView's own comment and coach.md state the exception ('in a conversation'); this comment does not. (score 1) The same matter as (f967). Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f976) Coach: no automatic test shows that a later streamed piece leaves a scrolled-up user where he is; the same CoachScrollFollow is asked for a piece and for the settle, and only the settle is proved (slice 4, plant PL10 NOT RED). Check on the phone: scroll up while a long answer is being written; the text being read stays where it is. HOW OFTEN 3 × HOW BAD 2. (score 6) Owner: `docs/features/coach.md`.
  Noted 2027-01-02: the check on the phone passed, with the feature's phone test; the automatic test is still missing. (found 2027-01-02)
- (f977) FitLog/FitLog/Views/CoachView.swift — The consent prompt replaces the conversation inside the same ScrollView, and the window rule takes that swap for an arrival at the top. In a conversation of more than 20 exchanges, a send without the workout consent shrinks the content to the short prompt. The distance from the top falls from over 300 points to 0, so 20 earlier exchanges are added although the user scrolled nowhere. CoachEarlierExchanges then also holds a pending wait, and 'keeps the place' when the conversation comes back, beside the follow rule's own scroll to the end. Decision 17 adds earlier exchanges only when the user has scrolled up. Effect from reading the code: 40 exchanges built instead of 20 for the rest of that opening. The list should still end at its end, because the send set the follow rule on. No data is touched. (score 2) Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f978) FitLog/FitLog/Agent/CoachModel.swift — The comment on CoachModel.thread still says 'the screen shows everything'. Since this slice the screen opens with the newest 20 exchanges and adds the earlier ones as the user scrolls up. coach.md and CoachView's own comment were brought in line, this one was not. Comment only, no effect on behaviour. (score 1) Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f979) Coach still loads every visible turn into memory at launch (`loadThread`); the audit measured its cost as almost nothing; HOW OFTEN 2 × HOW BAD 1 = 2. (score 2) Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f980) FitLog/FitLog/Views/TabRootProgress.swift — A custom exercise that is added, renamed, archived or unarchived in Settings or by Coach may not show on tabs already visited in this run. Progress (its exercise list), History (row titles) and Stats (rest-time names) read the exercise catalog through a plain closure over a separate ModelContext, not through a query. Until now the next tab change created those screens again and picked the change up. Now an old name can stay, or a new exercise can be missing from Progress, until something else redraws the screen, such as a finished workout, a logged working set (Progress) or a new day. The figures are right; only names and the presence of a row are affected. Not run: whether SwiftData's observation across the two contexts already refreshes a rename is not certain from the code. (score 6) The same matter as (f984). Owner: `docs/features/exercise-catalog.md`. (found 2027-01-02)
- (f981) FitLog/FitLog/Views/TodayView.swift — The in-progress card no longer turns into the stale card by itself. isSessionStale compares with the clock in Today's body, and the removed one-second timer ran that body every second, so the card changed at 2 hours after the last set. Now it changes only when something else redraws Today. Returning to the foreground does, because Today reads scenePhase, so this needs the app to stay open in front past the 2 hours. Coming back from another tab no longer redraws Today either. Until then the card lacks the stale card's Finish and Discard buttons; Resume still works. (score 3) The same matter as the first half of (f985). Owner: `docs/features/history.md`. (found 2027-01-02)
- (f982) FitLog/FitLog/Views/TabRootToday.swift — Today is the one tab root that does not follow a new day. The History, Progress and Stats roots read TabRootDay; TabRootToday does not. If the app stays in front past midnight, Today's date line, the ringed week dot, the streak and the weekly counts keep the old day. Before, a tab change, or the one-second timer during a workout, refreshed them. Returning to the foreground still redraws Today, so only a session that runs across midnight without leaving the app is affected. (score 3) The same matter as the second half of (f985). Owner: `docs/features/history.md`. (found 2027-01-02)
- (f983) FitLog/FitLog/Views/TabRootDay.swift — An addition no decision orders: TabRootDay, an observable calendar day that three of the four tab roots read and that runs them again on a new day. Decision 19 orders roots that take no input and does not mention a day. It looks like a sound way to keep the date words right once the shell stops creating the screens again, it is documented in coach.md, and it has unit tests. Reported only because it is not in the approved text. (score 1) Owner: `docs/features/coach.md`. (found 2027-01-02)
- (f984) FitLog/FitLog/Views/TabRootHistory.swift — A custom exercise that is renamed, added, archived or unarchived may not show on the History and Progress tabs (or on Today after a Coach rename) until something else runs those screens. Both screens read custom names through ExerciseCatalog, not through a live query. HistoryView and SessionRow query only workouts and sets; ProgressChartView queries only working sets and finished workouts. Before this slice every tab change, and every opening or closing of Coach, created the screens again and so re-read the catalog. Now their roots run again only on a new day. Example: the user has already visited History, renames a custom exercise in Settings or by Coach, and returns to History. The rows can keep the old name, and Progress can lack a new exercise's row or keep an archived one, until a set or workout is saved, the day changes or the app restarts. TabRootStatsChanges counts CustomExercise for Stats for this very reason, but History and Progress have no equivalent. No data is changed. (score 6) The same matter as (f980). Owner: `docs/features/exercise-catalog.md`. (found 2027-01-02)
- (f985) FitLog/FitLog/Views/TodayView.swift — What Today works out from the clock in its own body no longer moves on while the app stays in the foreground. The in-progress card used to turn into the stale card (Finish and Discard buttons) at the two-hour mark, because the one-second timer ran the body; a tab change also ran it. Now the card switches only when something else runs Today's body. The same holds for the date line, the week dots, the streak and the 'this week' counts when midnight passes with the app open: History, Progress and Stats read TabRootDay, but TabRootToday does not. Returning from the background still corrects all of it, because the body reads scenePhase, so this needs the app to stay open in the foreground past the two-hour mark or past midnight. (score 3) The same matter as (f981) and (f982). Owner: `docs/features/history.md`. (found 2027-01-02)
- (f986) docs/features/analytics.md — The owner doc of the Stats screen does not say how the screen now stays up to date. Stats' rest, duration, density, RIR and notes sections are plain fetches that run again only through TabRootStatsChanges (a saved workout, set or custom exercise) or a new day. The only text about it is a sentence in coach.md's UI-test plumbing section. 'Rules for changing it' in analytics.md has no entry for the rule or its guards (SpeedTabRootStatsTests, SpeedTabsUITests). A later builder who adds a Stats figure from another model would not learn that the model must be added to shownModels, and the figure would go stale. CLAUDE.md asks for the feature's doc to be updated in the build. (score 2) Owner: `docs/features/analytics.md`. (found 2027-01-02)
- (f987) Not measured: what a hidden tab does when a set is saved, and Today's reads under the logger at each save. One
  recording in the operator's next real workout decides. With it the note of `docs/decisions.md` 2026-12-29 ("The
  History list could still freeze after a delete"), KNOWN (5), which had no label: the hidden Today tab redraws after a
  Coach add while History is scrolled, up to 440 ms with 3,000 workouts. See also (kj), for Progress. From the Speed
  feature, slice 6. Unscored, for the operator. (found 2027-01-02)
- (f988) FitLog/FitLog/Utilities/ReadinessRefresh.swift — The build departs from approved decision 9. That decision says a skipped request writes no day record. Now a Today request (appearing, or returning to the foreground) that is served from memory writes the day's record when the last finished read has not been recorded yet. It also adds a seventh piece of in-memory state, HealthKitManager.lastRecordedRead, and a protocol, ReadinessRefreshSource, that decision 10 does not name. The behaviour itself looks right: the record equals what the card shows, goes through the one writer and its policy, and is written at most once per read. No record is lost or put on the wrong day. But the approved text in this prompt still orders the opposite, so the operator's approval of the change has to exist or be obtained. (score 3) The operator's word "fix" on item 9 of the phone test, 2027-01-02, is that approval (`docs/decisions.md` 2027-01-02, slice 7). The same matter as (f991). Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f989) FitLog/FitLog/Utilities/ReadinessFreshness.swift — The build departs from approved decisions 7, 8 and 10. Their list of what is never skipped does not hold 'the last read left Health access off', and decision 10 lists the rule's inputs without it. The build adds the input leftAccessOff, so every passive request reads while the access state is off. This fixes a real dead end: a user who turns access on and comes back sees it at once. One side effect: by HK13 a user who granted access but has no sleep, HRV or heart-rate data also counts as 'off', so for them the five-minute rule never applies and every appearance and return reads Health again. Those reads are small and run without any visible change. As with R1, the operator's approval of the change has to exist or be obtained. (score 4) The operator's word "fix" on item 10 of the phone test, 2027-01-02, is that approval (`docs/decisions.md` 2027-01-02, slice 7). The same matter as (f992). Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f990) FitLog/FitLog/Utilities/ReadinessHistoryStore.swift — Comments and one doc line about when the day's record is written no longer match. The store's comments say it is 'upserted on each Today refresh' and 'called by TodayView after its readiness refresh'; HealthKitManager's header says the record is written by TodayView; docs/data-model.md says 'called from TodayView'. Records are now also written for a request that refreshes nothing, and the detail screen's Refresh button already wrote one before this slice. healthkit.md itself is correct. Partly older than this change. No behaviour. (score 1) Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f991) FitLog/FitLog/Utilities/ReadinessRefresh.swift — The build departs from decision 9 as worded. Decision 9 says 'A skipped request writes no day record.' Now a skipped request of Today's (appearing, or returning to the foreground) does write the day's record when the last finished read was not recorded yet. Decision 10 is also touched: it names what HealthKitManager keeps in memory, and lastRecordedRead is a further mark. The approved text I was given holds no amendment for this. The change answers the doubt already written about decision 9 (roadmap f962), and the code looks correct: one write per read, as of that read's time, never while a read runs, through the one writer and its policy. The effect for the user is a more correct 'Last 7 days' record. The operator's decision text needs to be brought in line. (score 2) The operator's word "fix" on item 9 of the phone test, 2027-01-02, is the approval of the change (`docs/decisions.md` 2027-01-02, slice 7). The same matter as (f988). Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f992) FitLog/FitLog/Utilities/ReadinessFreshness.swift — The build departs from decisions 7 and 8 as worded. Decision 7 orders a skip when the last read finished less than 5 minutes ago, the day has not changed and the card is not waiting, and also while a fresh read runs. Decision 8's list of what is never skipped does not name Health access off. Now every passive request reads while the last read left access off, and a request that comes while a read runs queues a second read behind it. The approved text I was given holds no amendment for this. The change answers the doubt already written about decision 8 (roadmap f963). The only cost is extra reads for a user with access off, or with no sleep, HRV or heart-rate data at all (HK13 treats both the same); those reads find little, and they run off the main thread. The test-only launch argument -uitestReadinessAccessOffUntilBackground comes with it and is not ordered by a decision either. (score 2) The operator's word "fix" on item 10 of the phone test, 2027-01-02, is the approval of the change (`docs/decisions.md` 2027-01-02, slice 7). The same matter as (f989). Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f993) FitLog/FitLog/Utilities/ReadinessRefresh.swift — One way is left in which the day's record does not follow the card. Today's card waits for last night's data, the user taps it, the detail screen starts its own read, and the user goes back before that read ends. Today's request must read (the card is waiting), but RefreshGate only queues it and refresh() returns at once. So the step records the old 'waiting' figures again and is finished. The running read and the queued one then find the night and the card shows a verdict, but nobody records it. The next request of Today's repairs it. If none comes before 6 PM, that day stays 'waiting' in 'Last 7 days' and in Coach's history. The queueing is older than this slice, so this is not a new fault, but healthkit.md says 'so the day's record follows the card' and its guard entry says 'nothing is written while a read runs', and neither is true in this case. No test covers it: the fake source never queues a refresh. Found by reading the code, not by running it. (score 5) See also (mz) and (je), the same queueing. Owner: `docs/features/healthkit.md`. (found 2027-01-02)
- (f994) Coach's calculator rounds every result but a conversion to one decimal, so a difference of two quarter values
  loses its quarter (61.25 − 60 gives 1.3). HOW OFTEN 2 × HOW BAD 3. (score 6) Owner: `docs/features/agent-layer.md`.
  (found 2027-01-02)
- (f995) FitLog/FitLog/Views/ActiveWorkoutView.swift — A typed weight with more than two decimals is not always stored as typed (decision 3: stored as typed, shown with two). When the weight field loses focus before Log Set, commitWeightText reads 61.125, writes back formatValue's text "61.13", and logSet's own commitWeightText then reads that text and stores 61.13. If the field still has focus when Log Set is tapped, 61.125 is stored. The same path existed before this slice with one decimal, so the slice makes it smaller, not worse. (score 2) Owner: `docs/features/logger.md`. (found 2027-01-02)
- (f997) FitLog/FitLogTests/WrongNumbersLoadRepairTests.swift — The repair's mode filter is only partly tested. Every faulty set in the tests has the mode "external" or nil. No test holds a bodyweight-exercise set with no load whose stored mode is "bodyweight", "added" or "assisted" (decision 13 says these are repaired). None holds one with an unknown mode word (the doc says it is left alone). A later change narrowing the filter to nil/"external", or widening it to every mode but stack and band, would pass all tests. The code itself is right today. (score 2) Owner: `docs/features/load-model.md`. (found 2027-01-02)
- (f998) A repair of the sets without a load (`BodyweightLoadRepair`) that fails after a restore that succeeded is only
  logged, and the start's key is already set, so such sets can stay without a load until the next restore. From slice 4
  of "Wrong numbers" (872a554). HOW OFTEN 1 × HOW BAD 3. (score 3) Owner: `docs/features/load-model.md`.
  (found 2027-01-02)
- (f999) Retake `screenshots/progress/progress-01-overview-3M.png` and
  `screenshots/progress/progress-02-overview-1Y.png`. They still show the smoothed curve, while the app draws straight
  lines since 89782f4. The build engine refused them for the capital letters in their names, so either the files get
  lowercase names or the engine's naming rule takes them. Left out of slice 5 of "Wrong numbers" on the operator's word,
  2027-01-02. Unscored, for the operator. Owner: `docs/features/progress.md`. (found 2027-01-02)
- (f1000) Progress and Stats read the one range control by two rules: Progress takes whole days, Stats the exact moment
  (`range.contains(startedAt)`), so a workout of the range's first day can count on Progress and not on Stats.
  HOW OFTEN 2 × HOW BAD 3. (score 6) See also (f858), which names the same gap. Owner: `docs/features/progress.md`.
  (found 2027-01-02)
- (f1001) screenshots/progress/ — Decision 20 orders the nine pictures of screenshots/progress/ and screenshots/analytics/analytics-04-tab-icons-on-progress.png to be retaken. None of them is changed in the working tree, so the committed pictures were taken before the change to straight lines. docs/features/progress.md line 134 already says 'the pictures show the lines', which does not hold until they are retaken. The repo's /capture step runs before the gate, so this may simply still be to come. The app itself is not affected. (score 1) Noted 2027-01-02: eight of the ten were retaken after the review and are in 89782f4; the two left are (f999). Owner: `docs/features/progress.md`. (found 2027-01-02)
- (f1002) The custom exercise screen stores the weight increment from its rounded display value on every Save, also one
  that changed nothing (5 lbs becomes 2.25 kg for a kg user). From slice 6 of "Wrong numbers" (55c6392).
  HOW OFTEN 2 × HOW BAD 2. (score 4) Owner: `docs/features/exercise-catalog.md`. (found 2027-01-02)
- (f1003) Two equal options inside one variation are accepted and give two rows with one id; and three dictionaries of
  `WorkoutRepository` keyed by a workout's id would trap on a backup file that holds one id twice. From slice 6 of
  "Wrong numbers" (55c6392). Unscored, for the operator. Owner: `docs/features/exercise-catalog.md` for the first half,
  `docs/features/settings-export.md` for the second.
  Noted 2027-01-02, from the phone test: on the same screen (Settings → Exercises → "+"), a variation row with options
  typed but its name box left empty is skipped on Save with no message, so the exercise is saved without that variation
  and what was typed in the row is gone. It is older than "Wrong numbers" and was not built in it:
  `CustomExerciseInput.resolveDimensions` skips such a row on purpose, and `CustomExerciseInputTests` pins it. The likely
  reason it happens is that the name box's grey example text can be taken for a filled name; that is a guess from
  reading the code, not proven on the phone. The operator expects Save to say that the variation's name is missing, and
  will take it up later with the other work on the exercises; any new text needs the operator's approval. (found
  2027-01-02)
- (f1004) FitLog/FitLog/Views/RoutinesView.swift — The routine's variation picker no longer traps, but it still lists the variations with ForEach(id: \.key). Two variations of one key give two rows with the same identity, which SwiftUI does not support: it may draw the first variation twice or leave one out. Both rows also share one stored value, so one of the two pickers can hold a value that is not among its options. The read-only variations list of an exercise with sets (CustomExercisesView.swift:286) uses the same id. This touches only stored duplicates from before this build or from a restore. The test states that what the picker shows is not checked. (score 2) Owner: `docs/features/routines.md`. (found 2027-01-02)
- (f1005) docs/features/exercise-catalog.md — The guard line says the UI test proves "the typed text kept". After OK the test reads back only the exercise's name. It does not check that the two variation names and their options are still there, so that part of the claim has no guard. From the code the text is kept: save() returns before any change of state. (score 1) Owner: `docs/features/exercise-catalog.md`. (found 2027-01-02)
- (f1006) FitLog/FitLog/Agent/WriteToolExecutor.swift — The comment on setCustomExerciseDimensions still names a label without options as the only row refusal at propose. Two variations of the same name are now refused there too. The matching comments in ConfirmedAgentWrite and CustomExerciseCreateValidator were updated; this one was not. (score 1) Owner: `docs/features/agent-layer.md`. (found 2027-01-02)

## Known limitations, features, deferred work and candidates

- **KNOWN ISSUE — the wrist-temperature read (Phase 2 item c).** Wrist temperature now READS on the operator's
  phone (operator, 2026-10-29), after reading empty since Phase 2, when a direct query returned count=0 while the
  operator's Health export held samples. The probable cause of the change is Phase 5.4 slice
  2a's move to a raw-sample query (`fetchRawSamples`) — not proven. It stays OPEN until the device check passes
  (`docs/device-signoff.md`, "Wrist temperature's sleep day"); with readings arriving, (hr) is no longer dormant.
  Since Phase 5.4 slice 3b wrist temperature also feeds signs of strain (HK16), so its read can change a colour.
  On 2026-10-06 (operator decision) it absorbed, as one item, the four
  wrist-temperature device checks — the read-access check, "Wrist temp reads as a sensible absolute",
  "Wrist temp shows a value…" and the wrist half of the overnight-window check; their wording is kept in
  `docs/device-signoff.md` → "Retired and moved checks". Owner: `docs/features/healthkit.md` (KNOWN ISSUE).
- **KNOWN LIMITATION — Coach changes a finished workout's sets only within HI8's limits.** Since 2026-11-29 a
  finished workout can be changed in History, in the session detail's edit mode (`docs/features/history.md` HI8,
  HI9; "FEATURE — Edit finished workouts" in `docs/archive/roadmap-closed.md`). Since 2026-12-01 (the feature "coach-edit-finished-workout",
  slices 3 and 4: 03e5f79, a6b4210) Coach can change a finished workout's sets too, within HI8's limits, with a
  card the user confirms that names the workout's date: edit a set's load, reps, RIR and working / warm-up kind;
  delete a set while another set of its variation remains; add a set to a variation already in the workout.
  Deleting an exercise, the whole workout or the only set of a variation, and changing a stack position or a band
  label ((wp)), are still made by hand in History. Copies made before
  2026-09-26 may have stored RIR 0 on sets whose source had no RIR; those need manual correction if they matter.
- **KNOWN LIMITATION — History's set row omits the dashed "+ RIR" placeholder** that the logger's row shows
  (`docs/decisions.md` 2026-08-31); not checked again in the code on 2026-12-31.
- **LOW-PRIORITY follow-up — tighten write_exercise_note's resolve-and-snap.** With one logged variation, the
  snap maps ANY non-matching key onto it, including a valid but different variation; refuse that case (a
  formatting near-miss can still snap). `docs/decisions.md` 2026-10-01.
- **DEFERRED, from the Coach architecture review (`docs/decisions.md` 2026-09-29):**
  - Write-tool payload reduction — all 24 write schemas (~5,600 tokens) ride every turn; gate the large
    clusters behind a lazy-tool step, or out of read-only turns.
- **Carried from 5.3 (not blocking):**
  - Surface `variationKey` on `AgentExerciseNote`, so targeting an existing note is first-class.
  - The session-note TEXT as a standalone write (today it rides `finish_session`).
- **Xcode 27 watch-list (pre-flight before the next SDK or toolchain bump):** PreviewProvider → `#Preview`;
  init-accessor ordering under Swift 6.4; the speculative UIScene-lifecycle-mandatory and
  Liquid-Glass-opt-out removal (TN3187).
- **PARKED — History-tab calendar flicker** (Phase 3/4 carry (a)): a one-frame overlap of the day numbers on
  a momentum return to the top; four theories disproven; mechanism measured; reopen conditions and the next
  step (the `.inline` diagnostic) in `docs/decisions.md` 2026-08-10.
- **PARKED — streaming voice-note transcription** (Phase 3/4 carry (c)): live
  `SFSpeechAudioBufferRecognitionRequest` during recording, to fix long/paused-note truncation; its own focused
  effort; stays on-device (`docs/features/voice-notes.md` VN8, formerly LOCKED #8). Owner: `docs/features/voice-notes.md`.
- **CANDIDATE — docs staleness/consistency audit:** find drift (a doc claiming behaviour the code no longer
  has; two docs contradicting; the routing table incomplete), never trim `docs/decisions.md`. R4 parts 4–5
  are its current vehicle. Of R4 part 5, slice C — a docs drift check in the gate, which finds old text by itself — is
  still open.
- **FEATURE candidates (future):** an LLM readiness analysis above the verdict on the Readiness detail screen (HK2),
  with Coach's Health tools (Phase 5.4 slice 5). HK1, as amended 2026-10-28, shows a verdict and no numeric score.
  Noted 2026-12-15: Coach's Health tools and the separate Health permission are built (the feature
  "coach-health-readiness", its six slices done, the last dd261f6) for what is already on the phone; history from
  Apple Health and the AI analysis remain.
  Owner: `docs/features/healthkit.md`.
- **CANDIDATE — Sign in with ChatGPT, as an optional extra for subscribers (operator, 2026-10-06).** Coach must
  be available to ALL users, so Sign in with ChatGPT — plan usage only for Plus and Pro subscribers, and
  currently gated for paid closed-source apps — is not Coach's path now. The API-key server proxy (p) stays the
  release path. Revisit later as an optional extra for subscribers.

### Carried from earlier phases

Nothing is open here: the three items left on 2026-12-31 and stand in `docs/archive/roadmap-closed.md`.

## Release readiness

Before an App Store release:
- (p) the API-key server proxy, and (ar) the server-side controls and quota identity.
- **Release-entitlement reconcile** (Phase 3/4 carry (b)): the Release config lacks the iCloud keys the Debug
  config has; confirm a Release/TestFlight build backs up to iCloud — an operator Xcode-GUI task
  (`docs/decisions.md` 2026-08-07). The device check lives here since 2026-10-06 (operator decision): it blocks
  the App Store, not Phase 3; its wording is kept in `docs/device-signoff.md` → "Retired and moved checks".
- **Exercise-library expansion** (Phase 4 carry (f)): growing the catalog past six is a DATA task — edit
  `Resources/exercise-catalog.json`, bump `catalogVersion`; no code, no migration.

## Scope

v1 shipped the full logging loop for the six exercises, signed bodyweight load, volume/e1RM/PRs, the rest
timer, plate math, per-variation notes and JSON export/import. v2 adds the phases below. Every new capability
is built with a clean callable interface, so the agent layer orchestrates it through tools rather than a
retrofit.

## v2 Phase sequence

One line per phase; the detail is in `docs/decisions.md` under each date, and in the archive.

- **v1 Phase 1 (data layer) and Phase 2 (UI)** — ✅ DONE (before v2). Archive → "v1 Build status".
- **"FitLog v2 — Phase 0 (Foundations)"** — ✅ DONE 2026-07-23 (hardening 2026-07-18; the gate certified).
- **"FitLog v2 — Phase 1 (Analytics)"** — ✅ DONE 2026-07-25 (five read-only metrics; the gate made real).
- **"FitLog v2 — Phase 2 (HealthKit + Notifications)"** — ✅ DONE — built 2026-07-28; device sign-off complete
  2026-10-12 (`docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md`).
- **"FitLog v2 — Phase 2b (Routines/Templates + Voice notes)"** — ✅ DONE — built 2026-08-03 (schema v6–v8);
  device sign-off complete 2026-10-12 (`docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md`).
- **"FitLog v2 — Phase 3 (Security & Backup)"** — built 2026-08-08 (Face ID, local + iCloud backup, CRUD
  toast; its Tier-2 checks signed off); ✅ DONE — device sign-off complete 2026-10-10
  (`docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md`).
- **"FitLog v2 — Phase 4 (Schema expansions)"** — ✅ DONE 2026-08-10 (load mode v9, custom exercises v10, JSON
  catalog; device-migrated).
- **"FitLog v2 — Phase 5 (Agent layer)"** — IN PROGRESS. Owner docs: `docs/features/agent-layer.md`,
  `docs/features/coach.md`.
  - **5.1 — Foundations + note analysis** — ✅ core complete 2026-08-18 (schema v11, `AgentTurn`); its
    deferred hardening shipped in 5.2.
  - **5.2 — Conversational read + learning loop** — ✅ DONE 2026-09-18: feature and docs complete
    2026-08-30 (Coach, golden set, memory, schema v12); its one Tier-2 item, Build 8a, ticked 2026-09-18.
  - **5.3 — Command layer + write tools** — ✅ CLOSED 2026-09-19 (device-signed 2026-09-18).
  - **5.3b — Routines + custom-exercise agent writes (Family 4)** — ✅ DONE 2026-09-19 (device-signed).
  - **5.3c — Coach multi-step continuation + faithful copy + orchestration (Issue A)** — ✅ CLOSED 2026-09-24
    (device-signed).
  - **Since the 5.3c close** — IN PROGRESS: the operator's sequence (NEXT, above; latest done: R4 part 3,
    2026-10-06); its finished items are in
    the archive and `docs/decisions.md`, its device checks in `docs/device-signoff.md`.
  - **5.4 — the Readiness card, with Coach on top** — IN PROGRESS, the first feature (NEXT item 4); slice 1 ✅ DONE
    (2026-10-25, 2dc10dc), slice 2a ✅ DONE (2026-10-27, 36b77cf), slice 2b ✅ DONE (2026-10-28, dd6bc43), slice 3a ✅ DONE
    (2026-10-29, bcf2347), (hy) ✅ DONE (2026-10-29, 2b795bc), slice 3b ✅ DONE (2026-10-29, 313f935), slice 4 PARKED in its RIR form (2026-10-31, `docs/decisions.md` 2026-10-31), the daily history ✅ DONE (2026-11-01, 75b4c48 — schema v13), routines linked to weekdays ✅ DONE (2026-11-01, 5f77be9 — schema v14), variation titles ✅ DONE (2026-11-02, e63467a), Progress's most-trained variation (PR1), the bar weight ((dl)) and the "Last time" block ✅ DONE (2026-11-04, 10974b6), bundle B6 ✅ DONE (2026-11-05, d06811b), the inputs follow the highlighted set ✅ DONE (2026-11-05, 798ce79 — rule #5 amended), the move to the new development Mac ✅ DONE (2026-11-07, e3036ff); Xcode 27.2 with a second gate ✅ DONE (2026-11-07) and the old Mac's git-ignored files checked ✅ DONE (2026-11-07); NEXT the new Mac's two remaining steps (the first phone install after a fresh backup, the old Mac's files deleted), then the file-size limits, then the night-time resting heart rate (design), then the alternation helper, then slice 4 redesigned, then slice 5. REDEFINED 2026-10-25 as a Readiness
    card that connects recovery to training, with Coach on top — the operator's decisions in principle are in
    `docs/decisions.md` 2026-10-25. SLICES, in order: (1) baselines and deviations for all nine signals, plus
    training load — ✅ DONE (2026-10-25, 2dc10dc); (2) the card — 2a ✅ DONE (2026-10-27, 36b77cf): true night-time values, (bz)
    foreground refresh, waiting (logic only) and arrows that follow the engine; 2b NEXT: colour, verdict, reasons,
    suggestion, raw numbers a tap away, the waiting state on the card, the "How readiness works" ⓘ and the HK1
    amendment (NEXT item 4); (3) the strain and illness pattern, after
    fixing wrist temperature reading empty; (4) "ready to push" suggestions from lifting history — PARKED in its RIR form (2026-10-31), to be redesigned on double
    progression for today's planned exercise once routines are linked to weekdays; (5) Coach's
    Health tools and the separate Health permission — noted 2026-12-15: built (the feature "coach-health-readiness", its
    six slices done, the last dd261f6) for what is already on the phone; history from Apple Health and the AI analysis
    remain. The daily stored card ✅ DONE (2026-11-01, 75b4c48) and the AI analysis join where they
    fit. BACKGROUND — the earlier plan (before 2026-10-25): read-only health tools and a per-day aligned
    training-plus-health series; no schema change (health is never stored). CANDIDATES, ranked, from the
    2026-10-10 Health inventory (types and counts only; no values read): (1) sleep stages and wake-ups, from
    the samples FitLog already reads — no new permission; (2) heart rate during logged workouts; (3) Apple's
    PhysicalEffort score as a daily load signal; (4) VO2Max as a slow fitness trend. Each new read type needs a
    new permission prompt, under the LOCKED read-only rule.
  - **5.5 — Rollups** — PLANNED, DEFERRED until data volume justifies it: a monthly rollup store, generated
    lazily, each rollup straight from raw notes (never a summary of a summary), no model-produced number,
    retrieval-by-narrowing, regenerated when an old note is edited (store enough to detect the edit);
    a schema change (v15 or later — v13 is the daily readiness history and v14 routines linked to weekdays, Phase 5.4).

## Closed follow-up labels

Closed — detail in the archive and `docs/decisions.md`; never reused. Closed up to 2026-12-31: see [`archive/roadmap-closed.md`](archive/roadmap-closed.md).

- (dq) (closed 2027-01-01, 00d9d9e, trust-fixes slice 1 — the "Database Recovery" alert now says what happened and what the user can do, and no longer says "on the previous launch" (`docs/decisions.md` 2027-01-01); proven by the UI test `TrustFixesDatabaseRecoveryUITests`; no device check applies; the entry, word for word: The "Database Recovery" alert says "on the previous launch", but it appears on the SAME launch the recovery happened (`ContentView` ~:87–90). Owner: CLAUDE.md "Data safety" (the store-recovery rule). (found 2026-10-16))
- (er) (closed 2027-01-01, 086cdb3, trust-fixes slice 3 — a failed finish is undone, and the finish screen stays open with the typed note and the recording (`docs/decisions.md` 2027-01-01); proven by the UI test `TrustFixesSessionUITests` and the unit tests `WriteCommandExecutorSessionFailedSaveTests`, except that the second Save Workout stores a recording the screen held, which was read in review only (`docs/features/logger.md`, the invariants); the feature's phone items are written by its last slice; the entry, word for word: The finish sheet's Save still ends the workout and closes the sheet when the save fails, losing the typed note (`FinishWorkoutSheet.saveWorkout` ~:258-272). Owner: `docs/features/logger.md`. (found 2026-10-17))
- (wn) (closed 2027-01-01, 086cdb3, trust-fixes slice 3 — a failed RIR change is undone, so no later save stores it (`docs/decisions.md` 2027-01-01); proven by the unit tests `WriteCommandExecutorSessionFailedSaveTests` and the UI test `TrustFixesSessionUITests`; the feature's phone items are written by its last slice; the entry, word for word: FitLog/FitLog/Agent/WriteCommandExecutor.swift — `updateSetRIR` is the one set write whose failed save is not undone. It sets `set.rir` and calls `context.save()` with no catch-and-restore, unlike logSet, updateSet and deleteSet (the 'A failed set write is undone' rule). This slice now sends Coach's RIR change for a FINISHED workout through it. After a failed save the user sees 'Couldn't save — please try again', but the new RIR stays in memory, and a later save could store it into the past workout. The gap existed before this slice; the slice widens it to finished workouts. (score 4) Coach's card (the dated change_set_rir card) stays pending behind the message, and coach.md says that a failed save "leaves it pending", which suggests that nothing was stored. (merged in: (wf), 2026-12-31) (found 2026-12-01))
- (f910) (closed 2027-01-01, 4985731, trust-fixes slice 6 — a recording's note is fixed when the recording starts: the exercise and variation of the card whose Record was tapped (`docs/decisions.md` 2027-01-01); proven by the unit tests `VoiceNoteCaptureLoggerTests`, except the logger's own wiring of the capture, which was read in review only (`docs/features/voice-notes.md`, "Rules for changing it"); the feature's phone items are written by its last slice; the entry, word for word: A voice note can be saved under the wrong exercise. True in the code (2026-12-30). Built with the trust fixes. (found 2026-12-30, the audits))
- (f852) (closed 2027-01-01, 91a2994, trust-fixes slice 8 — the feature it asked for is built, slices 1 to 8 (`docs/decisions.md` 2027-01-01); each slice's entry there names its tests and what no test covers; the feature's phone checks were signed off on 2027-01-01 in `docs/device-signoff.md`; the entry, word for word: The trust-rule feature — four places where a failed action looks like a done one, with the sweep's scored list — was analysed on 2026-12-29 and parked by the operator behind the Coach items; the list stands in the Feature Design session's record of that day. (The record round; unscored, for the operator.) Owner: the operator. (found 2026-12-29))
- (f962) (closed 2027-01-02, 9da065a, speed-health-coach-tabs slice 7 — a request of Today's that is served by a finished read not recorded yet records that read, once, with no Health read; the operator's word on the doubt was "fix" (`docs/decisions.md` 2027-01-02); proven by the unit tests `SpeedReadinessServedRecordTests`, except that Today asks again when the detail screen closes and that a failed write is tried again, which no test shows; one case is left, (f993); the phone test passed on 2027-01-02; the entry, word for word: FitLog/FitLog/Utilities/ReadinessRefresh.swift — Doubt about decision 9 (a skipped request writes no day record). A read that never writes a record (the detail screen's on appearing, Settings', Coach's) now serves Today's next passive request, so the record Today used to write is not written. Realistic case: in the morning Today reads 'Waiting for last night's data' and records 'waiting'. The user taps the card, the detail screen's own read finds the synced night and shows a verdict. The user goes back to Today within 5 minutes: the card no longer waits, so the request is skipped and the stored record stays 'waiting'. If Today makes no further read before 6 PM, that day is final in 'Last 7 days' and in Coach's history with the wrong outcome (or with no record, when a Coach read came first). Before this slice Today's own read wrote it. Any later Today read before 6 PM repairs it. Nothing already stored is deleted, so data_loss is false. A doubt about an approved decision of the feature speed-health-coach-tabs, for the operator. From the review of slice 3, finding R3-1:R1: no data loss, HOW OFTEN 2 × HOW BAD 5. (score 10) Owner: `docs/features/healthkit.md`. (found 2027-01-01))
- (f963) (closed 2027-01-02, 9da065a, speed-health-coach-tabs slice 7 — a passive request always reads while the last read left Health access off; the operator's word on the doubt was "fix" (`docs/decisions.md` 2027-01-02); proven by the unit tests `SpeedReadinessServedRecordTests` and the UI tests `SpeedReadinessAccessOnUITests`, except real access turned on in iOS Settings, which no test shows; the phone test passed on 2027-01-02; the entry, word for word: FitLog/FitLog/Utilities/ReadinessFreshness.swift — Doubt about decision 8 (the list of what is never skipped): a last read that left the access state OFF is not on it. The card says 'Health access is off. Turn it on in Settings > ...' and its tap opens iOS Settings. A user who turns access on and comes back within 5 minutes of the last read gets a skipped foreground request, so the card still says access is off although they just fixed it. Settings' Apple Health row also stays 'Off', and that screen has no refresh of its own. Pulling Today down, or waiting out the 5 minutes, fixes it. Before this slice the return to the foreground read at once. A doubt about an approved decision of the feature speed-health-coach-tabs, for the operator. From the review of slice 3, finding R3-1:R2: no data loss, HOW OFTEN 2 × HOW BAD 4. (score 8) Owner: `docs/features/healthkit.md`. (found 2027-01-01))
- (bn) (closed 2027-01-02, 56ed724 and edeb821, wrong-numbers slices 1 and 2 — the quarter prints exactly and the field's text reads back as its number (slice 1), and an Update that did not change the weight keeps the stored load (slice 2) (`docs/decisions.md` 2027-01-02); proven by the unit tests `WrongNumbersFormatTests` and `WrongNumbersEditLoadTests`, except that the logger's Update calls the tested function, which no test shows, (f996); the phone test passed on 2027-01-02; the entry, word for word: `UnitConversion.formatWeight` / `formatValue` print one decimal place after `toDisplay` rounds kg to quarter steps, so 2.25 kg shows as "2.2" and 1.25 kg as "1.2". Investigate every place it formats a kg value — especially logged loads in the logger and History for a kg user. Owner: `docs/features/logger.md` (display) and the formatter's callers. It is not only the display: `UnitConversion.formatValue` does not round-trip a quarter-kg value (61.25 shows as "61.2"), and the logger's edit path can STORE the rounded figure, 61.2, when it reads its field's text again. History's edit sheet is already guarded: it ignores a field text equal to its own current text, so an untouched load is never read again. (Scored 9 = how often 3 × how bad 3; no data loss.) Noted 2027-01-02: the format and the reading back are done (56ed724, slice 1 of "Wrong numbers"): 61.25 kg prints "61.25", and that text reads back as 61.25. What is left is an untouched Update in the logger's edit card, which still stores the load read from the shown value. It stays open until slice 2. (merged in: (un), 2026-12-31) (found 2026-10-06))
- (f914) (closed 2027-01-02, edeb821, wrong-numbers slice 2 — the edit card takes its style from the set being edited, not from the variation picker (`docs/decisions.md` 2027-01-02); proven by the UI tests `WrongNumbersLoggerUITests`; the phone test passed on 2027-01-02; the entry, word for word: The edit card can say "Per hand" for a barbell set: it takes its title from the variation selected, not from the set. (found 2026-12-30, the audits))
- (f763) (closed 2027-01-02, edeb821, wrong-numbers slice 2 — the variation sheet's date line is the "Last time" block's heading, from the stored day; (lb), merged into it, is closed with it (`docs/decisions.md` 2027-01-02); proven by the UI test `WrongNumbersLoggerUITests.testVariationSheet_showsTheLastTimeBlocksHeading`; the phone test passed on 2027-01-02; the entry, word for word: FitLog/FitLog/Views/ActiveWorkoutView.swift — The variation sheet's own last-time line ("3 Days Ago · Nov 1", recapDateLabel(contextDate)) still dates the same session by its FINISH in the phone's zone of now, while the "Last time · …" block on the same screen now uses the session's stored day. Before this slice, both used the session's start and finish in the phone's zone of now, so they disagreed only for a session crossing midnight (roadmap (lb), scored 2). Now they also disagree after any time-zone change that moves the finish to another calendar day than the stored day, e.g. block "Last time · Thu · Jul 16" vs sheet "… · Jul 17". Nothing is written. It also leaves decision (1) ("the stored day everywhere a day is shown") unmet on this screen. That may be planned for a later slice of the feature; the feature file is not in the repo, so this review can't tell. (score 6) The older half, from 2026-11-05: for a session that crosses midnight, the block's heading (the session's start) and the sheet's recap (its finish) can show different days (scored 2). The sheet writes a relative date with `RelativeDateTimeFormatter`, capitalized, while the block uses the shared date line (`ActiveWorkoutView` ~:1088-1094, ~:1370-1371). Owner: `docs/features/logger.md`. (merged in: (lb), 2026-12-31) (found 2026-12-18))
- (f913) (closed 2027-01-02, 6cddf6f and 872a554, wrong-numbers slices 3 and 4 — a load Coach leaves out on a bodyweight exercise is stored as bodyweight (slice 3), and the sets already stored without a load are repaired, once at the app's start and after every restore (slice 4) (`docs/decisions.md` 2027-01-02); proven by the unit tests `WrongNumbersCoachBodyweightTests` and `WrongNumbersLoadRepairTests`, except that the app's start calls the repair, which no test shows; the phone test passed on 2027-01-02; the entry, word for word: Coach logs pull-ups and dips with no load: the set shows "— × 8" and is missing from the added-load chart, because the tool's own text tells Coach to leave the load out. Volume is right. A test pins the wrong reading. The sets already stored this way are repaired too (operator, 2026-12-30). Noted 2027-01-02: new sets are done (6cddf6f, slice 3 of "Wrong numbers"): a load Coach leaves out on a bodyweight exercise reads "BW × 8" and is stored as 0, "bodyweight". What is left is the repair of the sets already stored without a load. It stays open until slice 4. (found 2026-12-30, the audits))
- (f915) (closed 2027-01-02, 89782f4, wrong-numbers slice 5 — a day's volume weighs each set with the body weight its own workout stored, in Progress and in Coach's `get_variation_trend` (`docs/decisions.md` 2027-01-02); proven by the unit test `WrongNumbersProgressSeriesTests`; the phone test passed on 2027-01-02; the entry, word for word: Two workouts in one day share one body weight, the first workout's, in Progress and in Coach's `get_variation_trend` (`WorkoutRepository.progressSeries`): the pull-up volume is wrong when the two stored different body weights. (found 2026-12-30, the audits))
- (df) (closed 2027-01-02, 89782f4, wrong-numbers slice 5 — the row's sparkline and the detail's chart draw straight lines between the real points (`docs/decisions.md` 2027-01-02); it has no test of its own, the retaken pictures show the straight lines, and the two overview pictures not retaken are (f999); the phone test passed on 2027-01-02; the entry, word for word: A question for the operator: the Progress charts draw smoothed curves (`.catmullRom`, `Views/ProgressChartView.swift` ~:287, :460), which can bulge above or below the real points. Owner: `docs/features/progress.md`. (found 2026-10-12))
- (f912) (closed 2027-01-02, 55c6392, wrong-numbers slice 6 — two variations with the same name are refused, in Settings and by Coach, and an exercise already stored with such a pair no longer crashes Progress or the routine's variation picker (`docs/decisions.md` 2027-01-02); proven by the unit tests `WrongNumbersVariationNamesTests`, `WrongNumbersCoachVariationNamesTests` and `WrongNumbersVariationDefaultsTests` and the UI test `WrongNumbersExerciseUITests`, except the routine's picker on screen, which is in no test; what the screens show for a stored pair is (f1004); the phone test passed on 2027-01-02; the entry, word for word: Progress crashes at every opening when a custom exercise has two variations with one name ("Grip" and "grip", or two equal names); the Routines screen has the same trap. (found 2026-12-30, the audits))
