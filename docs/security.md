# Security

Home for FitLog's security reviews. Each review is recorded here in full (all
dimensions, severity, and code references); decisions.md carries the dated
pointer and roadmap.md carries any deferred hardening items.

## Threat model

- **Model:** single-user, single-device, offline.
- **In scope:** device-backup extraction, lock-screen data-at-rest, path/filename
  injection from a corrupted store OR an imported backup, unintended off-device
  audio.
- **Out of scope:** inter-app leakage (iOS sandbox), network MITM (no network
  until Phase 3).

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
3. **Data-at-rest — Med.** No explicit `FileProtection`, no `isExcludedFromBackup`;
   `VoiceNotes/*.m4a` get container-default `CompleteUntilFirstUserAuthentication`
   (readable after first unlock) and ARE in iCloud/Finder device backups
   (`VoiceNoteStore.swift:19-26`). A Phase 3 Face ID app-gate does not raise the FS
   protection class.
4. **Temp-file hygiene — Low.** Recording temp in `tmp/<UUID>.m4a`
   (`VoiceNoteRecorder.swift:52-53`), cleaned on success/failure/cancel;
   killed-mid-record leaves a temp the sweep (`VoiceNotes/`-only) never sees, but iOS
   auto-purges `tmp/` and it's backup-excluded. Effectively self-healing.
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
**resolved 2026-08-02** (see finding #2 above). The Med (two parts — file-protection class +
the open backup-inclusion decision) remains deferred to Phase 3, where it pairs naturally with
the Security & Backup work (see `docs/roadmap.md` → Phase 3). Note: no written definition of
"security review #5" existed before this — **this file is now that definition.**
