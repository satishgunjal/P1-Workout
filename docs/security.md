# Security

Home for FitLog's security reviews. Each review is recorded here in full (all
dimensions, severity, and code references); decisions.md carries the dated
pointer and roadmap.md carries any deferred hardening items.

## Threat model

- **Model:** single-user, single-device — with TWO user-initiated off-device flows: iCloud backup (when the user
  taps Back Up to iCloud, or on the automatic schedule the user turned on — off by default), and Coach's requests
  to its AI provider's API — Anthropic's by default, or OpenAI's when the operator chooses it in a debug build
  (both below). FitLog runs no server of its own.
- **In scope:** device-backup extraction, lock-screen data-at-rest, path/filename
  injection from a corrupted store OR an imported backup, unintended off-device
  audio, the iCloud backup off-device data flow, and Coach's network flow (below).
- **Out of scope:** inter-app leakage (iOS sandbox); network MITM against a FitLog server (there is none — iCloud
  is Apple-managed and handles its own transport security; Coach talks to its AI provider's API, OpenAI's or
  Anthropic's, over HTTPS with the system's default certificate checks).
- **UI-test launch arguments are simulator-only (2026-10-04).** Every `-uitest…` argument — the UI-test seeding
  (`UITestSeed`: it empties the store on every `-uitest…` launch, and some seeds delete on their own), the Coach
  test states, and the `-uitestNoLock` Face ID force-off — has effect only under
  `#if DEBUG && targetEnvironment(simulator)`, so a DEBUG build installed on a real phone cannot run test
  machinery against real training data or skip the lock. See `.claude/agents/README.md` (UI-test seeds).
  The one deliberate exception (operator, 2027-01-01) is the "Fail the next save" switch on Developer Tools, which works
  in a DEBUG build on a real phone too, so that the operator can see a failed save on his own phone; it is off unless he
  turns it on, acts once, writes nothing, is held in memory only, is not a launch argument and is in no Release build.

**iCloud backup — first off-device data flow (Backup gate iCloud Build A, 2026-08-07).** This SUPERSEDES the
former "no network until Phase 3 / off-device flow out of scope" note. "Back up to iCloud" writes the 4.0
container to the user's OWN iCloud Documents container (`iCloud.com.satish.FitLog`) — Apple-managed transport,
NO custom server/endpoint, no third-party. The data leaves the device only to the user's personal iCloud (the
same trust boundary as an iCloud device backup). NOTE: the iCloud-bound container copy is **account-protected,
NOT device `.complete`** (IC2) — a `.complete` file can't be read by iCloud's upload daemon while locked, so
the copy inherits the container-default class; the LOCAL `VoiceNotes/*.m4a` originals stay `.complete`. We use
iCloud **Documents (file), NOT CloudKit** — the SwiftData store is explicitly opted out of CloudKit mirroring
(`cloudKitDatabase: .none`), so no store data is synced as CloudKit records. Restore-from-iCloud (Build B) will
re-use the existing restore-replace input guards (filename-safety + validate-before-clear + seatbelt).
**Automatic backup (approved 2026-11-21):** off by default; once the user turns it on, the same backup runs when
FitLog is opened and the last backup in FitLog's iCloud folder is older than the chosen interval (1, 7, 14 or 30
days), never while a workout is in progress and never while FitLog is closed — the same container and the same
Apple-managed transport.

**Coach's network flow — nothing is cached on disk (roadmap (db), 2026-10-12).** After the user's consent, Coach
sends each turn to OpenAI's Responses API (`AgentConfiguration.endpoint`) over HTTPS: the conversation, the tool
results — the user's training data: the logged sets, notes, dates and body weight (the weigh-ins and the body weight
each workout stored; the workout consent's sentence names all four, agent-layer.md "Consent and spend") — and, in
DEBUG builds, the API key in the `Authorization: Bearer` header (the
key's only writer is the DEBUG Settings entry; the release path is a server proxy, roadmap (p), which removes the
key from the device but not the responses). `store: false` asks OpenAI not to keep the request. **No disk cache:**
Coach's requests go through `NoStoreNetworkSession` — ONE reused `.ephemeral` session with `urlCache = nil` (so
nothing is stored, on disk or in memory) and `requestCachePolicy = .reloadIgnoringLocalCacheData`; every request
also sets that policy (it governs reads; `urlCache = nil` is what stops storage). Before this fix Coach used the
system's shared session, whose cache stored its requests in `Library/Caches/com.satish.FitLog/Cache.db` — key
included, and very likely the responses — found in app-data container copies during the 2026-10-12 reformat backup;
the exposed key was revoked that day. **The launch clean-up:** at every launch, off the main thread,
`NetworkCacheSweeper` (`Utilities/NetworkCacheSweeper.swift`) deletes exactly `Cache.db`, `Cache.db-wal`,
`Cache.db-shm` and `fsCachedData/` directly inside `Library/Caches/<bundle id>/` — never anything else there (iOS
keeps its own data in `Library/Caches`), never through a symlink; a failed delete is logged and skipped, never
blocking launch. It does not call the shared cache's `removeAllCachedResponses()`: nothing in the app opens the
shared cache any more, and opening it could recreate the files. **Guard:** the gate's `verify-fitlog` step 4f fails
on any use of the system's shared URL session in `FitLog/FitLog/` or `tools/*/Sources/`. The Mac benchmark tool
(`tools/agent-benchmark/`) uses the same no-store session. Device-verified 2026-10-14: on the operator's phone, the four cache files present before the fix were gone after the first launch, and none returned after a Coach turn (see docs/device-signoff.md).

**Coach through Claude — the default AI provider (a second provider, approved 2026-12-12; the default in every build,
approved 2026-12-26).** Anthropic is the default provider, with `claude-sonnet-5-6`; the paragraph above describes
OpenAI's path. In a DEBUG build the operator can choose OpenAI, or another Claude model, on Settings → Developer
Tools; a Release build ignores the stored choice and uses the default. With Anthropic chosen, and only
after the user's consent for Anthropic — consent is kept per provider, and a grant for OpenAI never counts for
Anthropic — Coach sends each turn to Anthropic's Messages API (`AgentConfiguration`'s Claude endpoint,
`https://api.anthropic.com/v1/messages`) over HTTPS: the conversation, the tool results — the user's training
data — and the Anthropic API key in the `x-api-key` header. Each adapter reads only its own Keychain item (service
`com.satish.FitLog.agent`; account `openai-api-key` or `anthropic-api-key`), so one provider's key is never sent
to the other; both items are this-device-only, written only by the DEBUG Settings entry, and never displayed,
logged or put in an error. The Claude adapter uses the same `NoStoreNetworkSession` and sets the same cache policy
on every request, and `verify-fitlog` step 4f scans it like every other file. **Retention:** the Claude API has no
per-request "do not store" setting (OpenAI's `store: false` has no equivalent there). Read on 2026-12-12:
Anthropic's API documentation says prompts and outputs are not retained by default, except for its "Covered
Models", which require 30-day retention; Anthropic's privacy pages say API inputs and outputs are deleted within
30 days. The two pages do not say the same thing. Read again on 2026-12-26: of the three Claude models FitLog
offers, `claude-sonnet-5-6` (the default) and `claude-haiku-5-5` are not Covered Models; `claude-opus-5-6`, which only
a DEBUG build can choose, is one: Anthropic requires 30-day retention of its prompts and answers. Prompt caching is
on for the stable start of the
Claude request (the tool list and the system prompt with the user's memory facts), with the one-hour lifetime:
Anthropic holds that part for at least one hour — its documentation says in memory only, not stored at rest, and
never shared across organizations — to bill a repeat at a lower price. **Review:** this change was built without a
dedicated
security review (the operator's decision, 2026-12-12); one review of the merged change, in the manual loop, is a
roadmap follow-up to be done before any release work. The change that made Anthropic the default (approved
2026-12-26) was built with the Runner's security review on every code slice; the manual review stays a follow-up
before any release work.

**Coach and Apple Health — a second class of data, behind its own consent (approved 2026-12-14).** With the user's
Health consent for Coach — a scope of its own (`health`), kept per provider like the workout consent, asked on a
card in Coach when a question first needs it, and switched on or off on Settings → Coach — Coach's requests may
also carry Health-derived data: today's readiness as the Readiness screen shows it (the verdict, its reasons and
notes, signs of strain, and each of the nine signals' value and usual) and the stored daily readiness records.
Never a raw Health sample. Without that consent no tool that returns a Health figure is in the request, and a
call to one returns none (agent-layer A49); tests pin both. The data travels as the rest of a turn does: the same
provider API, the same `NoStoreNetworkSession`, no new endpoint, key or storage. **On the phone:** Coach's Health
tools store nothing; an answer that states a Health figure is saved with the conversation (`AgentTurn` — in the
store and the iPhone's own backup, excluded from FitLog's backup file and its iCloud backup; HK3 as amended); no
memory fact is offered from a turn that read Health, because memory is in FitLog's backup and iCloud (App Store
Review Guideline 5.1.3(ii)); and turning the Health consent off sets the conversation cutoff, so an earlier
answer's figures are not sent again. **Retention at the provider** is as for the rest of a turn (the two
paragraphs above). **Open before any release:** Apple's HealthKit documentation and the Developer Program License
Agreement (3.3.3(H)) allow sharing HealthKit data with a third party only with the user's consent and only where
that party provides a health or fitness service to the user — whether an AI provider qualifies is not settled (a
roadmap follow-up, a release blocker); a privacy policy and the App Store privacy label must name this flow.
**Review:** built without a dedicated security review (the operator's decision, 2026-12-14); it joins roadmap
(yh), the review to be done before any release work.

**Restore-replace input vector (Build B2, 2026-08-04).** Restore-replace is a NEW import vector: it
reads a user-chosen local 4.0 backup CONTAINER and rebuilds the store from it. The container's audio
filenames are UNTRUSTED (a tampered/hand-edited container could carry a traversing/non-UUID `.m4a`
name). This is covered by the SAME Security-review-#5 guard as Import: every restored `.m4a` filename
is validated by `VoiceNoteStore.isValidAudioFilename` (accept ONLY `"<UUID>.m4a"`); a rejected name is
skipped (text note kept), so a traversing path is never constructed inside `VoiceNotes/`. Restore also
**validates + version-checks the payload before any clear** (a bad container can't wipe data) and
**auto-writes a pre-restore snapshot** before replacing — the CURRENT recovery path is never
hard-deleted. (Refined 2026-08-08 by the undo path: it may prune STRICTLY-OLDER superseded snapshots
AFTER a newer one is written, but never the current recovery path and never down to zero — see
`docs/features/settings-export.md` "Last pre-restore backup line" + `docs/decisions.md` 2026-08-08.)
Still single-user / single-device; restore-replace itself makes no network call (Drive is B3).

---

## Security review #5 — voice-note file-handling (2026-08-01)

Read-only review of voice-note capture, storage, playback, deletion, and the
import input-vector. All six dimensions with severity + code reference:

1. **Off-device leakage — OK.** `requiresOnDeviceRecognition = true`, guarded by
   `supportsOnDeviceRecognition`, no server fallback (`VoiceNoteRecorder.swift:172,181`);
   audio absent from backup payload (`BackupService.swift:31-38`); no network API.
   Transcript-in-note is expected, not a leak.
2. **Path/filename safety — Low — ✅ RESOLVED (2026-08-02).** Originally: `url(forFilename:)` did
   no validation, so `appendingPathComponent` would traverse a `../` value; only read/playback
   consumed the stored field (`ActiveWorkoutView.swift:1264-1271`); writes/deletes/sweep were all
   UUID-derived; import cannot set `audioPath` (`NoteBackup` has no audio field —
   `BackupService.swift:31-38,160`); worst case = read-only, needs a corrupted store, no exfil.
   **FIX:** `VoiceNoteStore.url(forFilename:)` now guards with `isValidAudioFilename` (accepts ONLY
   `"<UUID>.m4a"` via `UUID(uuidString:)`); a malformed/traversing name resolves to a non-existent
   path inside `VoiceNotes/` → the existing "Audio unavailable" degradation, never a traversing
   read. Covered by `VoiceNoteStoreTests`. Commit: see decisions.md 2026-08-02.
3. **Data-at-rest — Med — file-protection part ✅ RESOLVED (2026-08-03); backup-inclusion part still OPEN.**
   Two parts. **(a) File-protection class — RESOLVED.** `VoiceNotes/*.m4a` are now written with
   explicit `.complete` file protection (unreadable/unwritable while the device is locked), applied
   in the single `VoiceNoteStore` write funnel (`store(tempURL:as:)`) and re-applied to pre-existing
   files by an idempotent pass in the launch orphan sweep (`VoiceNoteStore.reprotectAll`). This
   replaces the former container-default `CompleteUntilFirstUserAuthentication` (readable after first
   unlock). Confirmed safe (no audio path holds a `VoiceNotes/` file open across a lock; no `audio`
   background mode) by the prior read-only investigation. Covered by `VoiceNoteStoreTests`
   (functional path strict on the simulator; the `.complete` value is a **device-signoff item** —
   the simulator does not surface `.protectionKey`). Commit: see decisions.md 2026-08-03.
   **(b) Backup-inclusion (`isExcludedFromBackup`) — STILL OPEN**: the `.m4a` remain in iCloud/Finder
   device backups, folded into the Phase 3 backup-inclusion gate (`docs/roadmap.md` follow-up (jd)). A Face ID
   app-gate does not raise the FS protection class — which is why (a) was done independently.
4. **Temp-file hygiene — Low (corrected 2026-10-10, (bt)).** Recording temp in `tmp/<UUID>.m4a`
   (`VoiceNoteRecorder.swift:65-66`), cleaned on success/failure/cancel;
   killed-mid-record leaves a temp the `VoiceNotes/` orphan sweep never sees. This review
   originally called that "self-healing" because iOS auto-purges `tmp/` — **that was wrong**:
   a device's `tmp/` was found unpurged after about 10 weeks, holding every export since July
   (full copies of the history) and a recording temp from 2026-08-01. FitLog now sweeps its
   own temp files: `TempFileSweeper` deletes exactly FitLog's temp-name patterns at every
   launch (only entries older than the launch), deletes an export copy when its share
   finishes, and clears earlier copies before each export. `tmp/` is still backup-excluded.
   See docs/features/settings-export.md "Temporary files".
5. **Deletion completeness — OK.** Single funnel `deleteAudio(forId:)` + stale-dest
   pre-clear + `sweepOrphans` leave no residue (`VoiceNoteStore.swift:40-65`); plain
   unlink acceptable — single-user offline, APFS/flash makes secure-erase unneeded and
   unachievable.
6. **Permission/privacy — OK.** Honest mic+speech usage strings
   (`project.pbxproj:403-404,439-440`); mic-denied returns before any recorder is
   created (`VoiceNoteRecorder.swift:57`) — no silent capture, no recording without the
   system indicator.

**Outcome.** No High. Highest = **#3 Data-at-rest (Med)**. Nothing exploitable in the
current offline single-device model. The one Low (#2 filename UUID-shape guard) was
**resolved 2026-08-02** (see finding #2). Of the Med's two parts, the **file-protection class was
resolved 2026-08-03** (`.complete` on `VoiceNotes/*.m4a`, see finding #3a); the **backup-inclusion**
part stays in the Phase 3 backup gate (roadmap item 2). Note: no written definition of "security
review #5" existed before this — **this file is now that definition.**

**Update (2026-08-03, Phase 3 Build 2b) — Face ID app-gate now exists.** An opt-in
LocalAuthentication (`.deviceOwnerAuthentication`, Face ID + passcode fallback) app-lock now gates the
whole app on cold launch + background-return past a 60s in-memory grace, with an app-switcher privacy
cover (see `docs/features/app-lock.md`). It **pairs with** the Build 1 file-protection work: the
app-gate governs UI ACCESS while `.complete` file protection governs DATA-AT-REST — and as #3a already
noted, the app-gate alone does NOT raise the FS protection class, which is why both were built. The
gate does not by itself close the remaining #3 items (audio backup-inclusion; the store's own
protection class) — those stay tracked as above.

---

## Deferred hardening — SwiftData store file protection (raised 2026-08-03, Phase 3 Security gate)

**Item.** The SwiftData store file (`default.store` + `-wal`/`-shm`) is created by
`ModelConfiguration` with NO explicit `.protectionKey` (`FitLogApp.swift`), and the app holds no
Data Protection entitlement (only HealthKit — `FitLog.entitlements`), so the store inherits the
container-default `CompleteUntilFirstUserAuthentication` (readable after first unlock).

**Status: DEFERRED, not dropped — a conscious scope boundary of the Phase 3 Security gate, which
was `.m4a`-only.** Raising the store to `.complete` is materially riskier than the audio files: the
store is held OPEN continuously by SwiftData, and background/locked writes (e.g. a persist while the
device is locked) would fail under `.complete` — this needs its own investigation of every
write-while-locked path (rest-timer persistence, notification-driven updates) plus likely
`.completeUnlessOpen` rather than `.complete`, and possibly a Data Protection entitlement. It is
tracked as a Phase 3 item (`docs/roadmap.md` follow-up (jc)) to schedule deliberately, NOT bolted onto
the audio-file change.

---

## Privacy cover over a presented modal during grace — ✅ RESOLVED by C1 (raised 2026-08-03 Build 2b; resolved 2026-08-07)

**Item.** The app-switcher privacy cover (Build 2b) is a `ContentView`-level SwiftUI ZStack overlay,
so — like any such overlay — it cannot sit above a presented `.fullScreenCover`/`.sheet` in the
app-switcher snapshot. When the app is **locked** this is moot (the replacement gate unmounts the
presenter, so no modal survives). The sole uncovered case is a switcher snapshot taken **during the
60s grace window while an active-workout `fullScreenCover` or the Settings `.sheet` is open** — that
snapshot could show the modal's content rather than the cover.

**Status: ✅ RESOLVED (C1, 2026-08-07).** C1 moved the privacy cover (and the lock) out of the
`ContentView` ZStack into a separate high-level opaque `UIWindow` (`LockWindowManager`) — exactly the
"classic pattern" fix called for here — which DOES sit above a presented `.fullScreenCover`/`.sheet`,
so the app-switcher snapshot is covered even during the 60s grace with a modal open. This closes the
`ContentView`-ZStack limitation. (Code-resolved; the on-device app-switcher-snapshot-over-modal proof
is the Tier-2 item in `docs/archive/device-signoff-2026-10-06.md` → "C1", signed off 2026-08-08.) See `docs/features/app-lock.md` → AK5, AK10
(the former Open item is retired in its mapping table) + `docs/decisions.md` 2026-08-07 (C1).
