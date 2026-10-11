# Security

Home for FitLog's security reviews. Each review is recorded here in full (all
dimensions, severity, and code references); decisions.md carries the dated
pointer and roadmap.md carries any deferred hardening items.

## Threat model

- **Model:** single-user, single-device, offline — with ONE user-initiated off-device flow: iCloud backup
  (see below). Still no custom network endpoints.
- **In scope:** device-backup extraction, lock-screen data-at-rest, path/filename
  injection from a corrupted store OR an imported backup, unintended off-device
  audio, and the iCloud backup off-device data flow (below).
- **Out of scope:** inter-app leakage (iOS sandbox); network MITM against a CUSTOM endpoint (there is none —
  the only off-device flow is Apple-managed iCloud, which handles its own transport security).
- **UI-test launch arguments are simulator-only (2026-10-04).** Every `-uitest…` argument — the UI-test seeding
  (`UITestSeed`: it empties the store on every `-uitest…` launch, and some seeds delete on their own), the Coach
  test states, and the `-uitestNoLock` Face ID force-off — has effect only under
  `#if DEBUG && targetEnvironment(simulator)`, so a DEBUG build installed on a real phone cannot run test
  machinery against real training data or skip the lock. See `.claude/agents/README.md` (UI-test seeds).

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
Still single-user / single-device / offline; no networking (Drive is B3).

---

## Security review #5 — voice-note file-handling (2026-08-01)

Read-only review of voice-note capture, storage, playback, deletion, and the
import input-vector. All six dimensions with severity + code reference:

1. **Off-device leakage — OK.** `requiresOnDeviceRecognition = true`, guarded by
   `supportsOnDeviceRecognition`, no server fallback (`VoiceNoteRecorder.swift:146,149`);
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
   device backups, folded into the Phase 3 backup-inclusion gate (roadmap Phase 3 item 2). A Face ID
   app-gate does not raise the FS protection class — which is why (a) was done independently.
4. **Temp-file hygiene — Low (corrected 2026-10-10, (bt)).** Recording temp in `tmp/<UUID>.m4a`
   (`VoiceNoteRecorder.swift:52-53`), cleaned on success/failure/cancel;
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
   created (`VoiceNoteRecorder.swift:44`) — no silent capture, no recording without the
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
tracked as a Phase 3 item (`docs/roadmap.md` → "DEFERRED — SwiftData store-file protection class") to schedule deliberately, NOT bolted onto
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
