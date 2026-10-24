import Foundation
import SwiftData

/// The list of recordings a store recovery leaves beside the store it set aside ((dm), DATA SAFETY, operator
/// decisions 2026-10-19).
///
/// When the store fails to load, `FitLogApp.preserveCorruptStore` renames its files aside
/// (`<store>.corrupt-<ts>`, `-wal`, `-shm`) and a fresh, EMPTY store opens — so the owners of every recording made
/// before the failure sit in the files set aside, and the launch orphan sweep would see those recordings as
/// unowned. In the same step — FIRST, before it renames anything, and before the fresh store opens — it writes the name
/// of EVERY entry then in `VoiceNotes/` into `<store>.corrupt-<ts>.recordings`, one list per recovery. A name on any list is never deleted,
/// by the orphan sweep (VN6) or by a restore's removal of old recordings, nor replaced by a restore's copy (VN4). The list records what existed at
/// that moment, so no clock is involved: a clock correction or a device migration can't make an old recording look
/// new. It also copies every entry into `<store>.corrupt-<ts>.VoiceNotes/` (`copyRecordings`), so once a restore
/// brings a listed owner back, a delete or re-record of it can never destroy the set-aside store's take. The app reads
/// only WHICH names a copies folder holds, and adds clones to it; it never reads, moves or deletes a copy. The
/// timestamp is always a free one (`freeTimestamp`).
///
/// FAIL-SAFE. `check(storeURL:)` answers `.clear` only when it can be SURE: the store FILE itself exists, as a regular
/// file (a folder or a symlink at its path doesn't count); the store's folder can be listed; every set-aside name
/// beside the store is one this code recognises; every set-aside store has its list; and each of those lists is
/// readable and well-formed. The store file must exist ((dn), operator decisions 2026-10-20) because a WRONG location
/// whose folder exists would otherwise find no set-aside files there and read as clear. Every check runs after the
/// launch container has opened — and so created — the store file, on a first launch and on the launch after a recovery
/// alike, so a missing store file means a wrong location (or a store gone from under the app): either way it can't
/// tell.
///
/// A LONE list — one whose timestamp no set-aside store file carries — is IGNORED: read for nothing, protecting
/// nothing, and never making the check unsure, even if malformed. The list is written before the renames, so a lone
/// list means the renames never happened (the app died in between, or every rename failed): no store was set aside
/// for it, so the owners of the recordings it names are still in the store in place, or in a LATER recovery's
/// set-aside store, which carries its own list. Ignoring it can expose nothing set aside — only a set-aside store
/// hides owners, and every one still needs its own well-formed list — while honouring a damaged lone list would
/// switch the sweep off for good over a store that was never set aside. Anything else — no list, an unreadable or
/// malformed one, a set-aside name it doesn't recognise, a store file that isn't there, a folder it can't list — is
/// `.unsure`, and then the sweep deletes nothing and a restore removes no old recording, exactly as before the lists
/// existed.
///
/// THE FORMAT (version 1) — plain UTF-8 text, every line ending in a line feed (`\n`, U+000A), the last included:
///
///     FitLog recordings list
///     version 1
///     count <N>
///     <name 1>
///     …
///     <name N>
///     end
///
/// `<N>` is the number of names, in plain decimal with no sign and no leading zero (`0` for none). Each name is one
/// entry of `VoiceNotes/` exactly as the folder listing gave it: not empty, not `.` or `..`, and with no `/`, line
/// feed, carriage return or NUL. No name appears twice. The writer puts them in ascending order; the reader doesn't
/// require it. A file that differs in ANY way — another header or version, a count that doesn't match, a missing
/// `end` or final line feed, anything after it, a byte that isn't valid UTF-8 or a byte-order mark — is UNREADABLE.
nonisolated enum RecoveryRecordingsList {

    static let headerLine = "FitLog recordings list"
    static let versionLine = "version 1"
    static let countPrefix = "count "
    static let endLine = "end"
    static let fileSuffix = ".recordings"
    /// The copies folder's suffix: `<store>.corrupt-<ts>.VoiceNotes/`.
    static let copiesSuffix = ".VoiceNotes"
    /// How many later seconds `freeTimestamp` tries before giving up.
    static let timestampSearchLimit = 10_000
    /// The part of every set-aside name that marks it as a recovery's (`preserveCorruptStore`'s rename).
    static let setAsideMarker = ".corrupt-"

    /// What `check(storeURL:)` found.
    enum Check: Equatable {
        /// It can't be sure — delete nothing.
        case unsure
        /// Every set-aside store has a well-formed list (or there is none); `listed` is every name on every list.
        case clear(listed: Set<String>)

        /// The protected names, or nil when unsure.
        var listed: Set<String>? {
            if case .clear(let names) = self { return names }
            return nil
        }
    }

    /// The store file whose folder holds a recovery's set-aside stores and lists, for a container's configuration —
    /// the ONE way the launch sweep and a restore find it, so they read every case alike. nil (→ unsure) for no
    /// configuration, and for an in-memory store: it has no file, so where a recovery would have set one aside can't
    /// be known.
    static func storeURL(of configuration: ModelConfiguration?) -> URL? {
        RecoveryStore.of(configuration).url   // the ONE in-memory rule, in `RecoveryStore.of`
    }

    /// The list's name for the recovery that set `<storeName>` aside at `timestamp`.
    static func listName(storeName: String, timestamp: Int) -> String {
        storeName + setAsideMarker + String(timestamp) + fileSuffix
    }

    /// The copies folder's name for the recovery that set `<storeName>` aside at `timestamp`.
    static func copiesFolderName(storeName: String, timestamp: Int) -> String {
        storeName + setAsideMarker + String(timestamp) + copiesSuffix
    }

    /// Every name a recovery at `timestamp` would create beside the store: the three set-aside store files, the list
    /// and the copies folder.
    static func recoveryNames(storeName: String, timestamp: Int) -> [String] {
        ["", "-wal", "-shm"].map { storeName + $0 + setAsideMarker + String(timestamp) }
            + [listName(storeName: storeName, timestamp: timestamp),
               copiesFolderName(storeName: storeName, timestamp: timestamp)]
    }

    /// The first timestamp, from `start` on, for which NONE of `recoveryNames` exists beside `storeURL` — so a
    /// recovery never shares a timestamp with an earlier one (two in the same second, or a clock set back), and never
    /// adopts another recovery's list or copies. nil only if `timestampSearchLimit` seconds are all taken.
    static func freeTimestamp(startingAt start: Int, besideStoreAt storeURL: URL,
                              exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> Int? {
        let folder = storeURL.deletingLastPathComponent()
        for ts in start ..< start + timestampSearchLimit {
            let names = recoveryNames(storeName: storeURL.lastPathComponent, timestamp: ts)
            if !names.contains(where: { exists(folder.appendingPathComponent($0)) }) { return ts }
        }
        return nil
    }

    // MARK: - The format

    /// Whether `name` can go on a list (and is what a well-formed list may hold).
    static func isListableName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && !name.unicodeScalars.contains { $0 == "/" || $0 == "\n" || $0 == "\r" || $0 == "\0" }
    }

    /// One or more ASCII digits, nothing else.
    static func isDigits(_ s: some StringProtocol) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 0x30 && $0.value <= 0x39 }
    }

    /// The list's bytes for `names`, or nil if any name can't be written on one (then NO list is written).
    static func encode(_ names: [String]) -> Data? {
        guard names.allSatisfy(isListableName), Set(names).count == names.count else { return nil }
        let lines = [headerLine, versionLine, countPrefix + String(names.count)] + names.sorted() + [endLine]
        return Data(lines.map { $0 + "\n" }.joined().utf8)
    }

    /// The names on a list, or nil if `data` isn't EXACTLY a version-1 list.
    static func decode(_ data: Data) -> Set<String>? {
        // Valid UTF-8 that round-trips to the same bytes — so a byte-order mark or any invalid byte is rejected.
        guard let text = String(data: data, encoding: .utf8), Data(text.utf8) == data else { return nil }
        let lines = text.components(separatedBy: "\n")
        // header, version, count, the names, end, and the empty remainder after the final line feed.
        guard lines.count >= 5, lines[0] == headerLine, lines[1] == versionLine,
              lines[2].hasPrefix(countPrefix) else { return nil }
        let digits = String(lines[2].dropFirst(countPrefix.count))
        guard isDigits(digits), let count = Int(digits), String(count) == digits,
              lines.count - 5 == count,
              lines[count + 3] == endLine, lines[count + 4].isEmpty else { return nil }
        let names = Array(lines[3 ..< 3 + count])
        guard names.allSatisfy(isListableName) else { return nil }
        let set = Set(names)
        guard set.count == count else { return nil }
        return set
    }

    // MARK: - Writing (at a recovery)

    /// The file operations the writer and the copier use — a TEST SEAM, so a test can make the listing, the write,
    /// the rename, the folder or a copy fail. Production always uses `.live`.
    struct IO: Sendable {
        var listFolder: @Sendable (_ folder: URL) throws -> [String]
        /// Writes `data` to a NEW file at `url` and flushes it to disk before returning.
        var write: @Sendable (_ data: Data, _ url: URL) throws -> Void
        var move: @Sendable (_ source: URL, _ destination: URL) throws -> Void
        var remove: @Sendable (_ url: URL) throws -> Void
        var makeFolder: @Sendable (_ url: URL) throws -> Void
        var copy: @Sendable (_ source: URL, _ destination: URL) throws -> Void
        /// Gives a copy `.complete` file protection, as on the recordings themselves (VN3).
        var protect: @Sendable (_ url: URL) throws -> Void

        static let live = IO(
            listFolder: { try FileManager.default.contentsOfDirectory(atPath: $0.path) },
            write: { data, url in try writeFlushed(data, to: url) },
            move: { try FileManager.default.moveItem(at: $0, to: $1) },
            remove: { try FileManager.default.removeItem(at: $0) },
            // Created `.complete`, so a file created inside it — a `.partial` copy included — takes that class from
            // its creation on, before `protect` runs (iOS gives a new file its folder's class).
            makeFolder: { try FileManager.default.createDirectory(
                at: $0, withIntermediateDirectories: false,
                attributes: [.protectionKey: FileProtectionType.complete]) },
            copy: { try FileManager.default.copyItem(at: $0, to: $1) },   // an APFS clone: almost no extra space
            protect: { try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                             ofItemAtPath: $0.path) })
    }

    /// Writes `data` to a new file at `url` and flushes it to disk (`FileHandle.synchronize`) before returning, so
    /// the rename that follows never puts an unflushed list in place.
    static func writeFlushed(_ data: Data, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        let handle = try FileHandle(forWritingTo: url)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } catch {
            try? handle.close()   // the write's own error is the one reported
            throw error
        }
        try handle.close()
    }

    /// Writes the list for the recovery about to set `storeURL`'s files aside at `timestamp` (called BEFORE the
    /// renames): the name of every entry in `voiceNotesDirectory`, into `listName(storeName:timestamp:)` beside the
    /// store. ATOMIC — written under a hidden
    /// temporary name in the same folder, then renamed into place (a rename never replaces an existing list). If the
    /// listing, the encoding, the write or the rename fails, NO list is written (the temporary file is removed) and
    /// it returns false: the guard then stays fully on for this recovery. Never throws.
    @discardableResult
    static func write(listing voiceNotesDirectory: URL, besideStoreAt storeURL: URL, timestamp: Int,
                      io: IO = .live) -> Bool {
        guard let names = listVoiceNotes(voiceNotesDirectory, io: io) else { return false }
        return write(names: names, besideStoreAt: storeURL, timestamp: timestamp, io: io)
    }

    /// The entries of `VoiceNotes/`, listed ONCE per recovery and shared by the list and the copies; nil (logged)
    /// when the folder can't be listed — then neither a list nor any copy is made.
    static func listVoiceNotes(_ voiceNotesDirectory: URL, io: IO = .live) -> [String]? {
        do { return try io.listFolder(voiceNotesDirectory) }
        catch {
            print("[FitLog] ⚠️ Store recovery: couldn't list the VoiceNotes folder, so no recordings list was "
                  + "written and no recording copied — the orphan sweep and a restore will delete no recording. "
                  + "Error: \(error)")
            return nil
        }
    }

    /// The list of `names` (see `write(listing:…)`). Never throws; false when no list was written.
    @discardableResult
    static func write(names: [String], besideStoreAt storeURL: URL, timestamp: Int, io: IO = .live) -> Bool {
        let folder = storeURL.deletingLastPathComponent()
        let finalName = listName(storeName: storeURL.lastPathComponent, timestamp: timestamp)
        guard let data = encode(names) else {
            print("[FitLog] ⚠️ Store recovery: a VoiceNotes entry's name can't go on a recordings list, so none was "
                  + "written — the orphan sweep and a restore will delete no recording.")
            return false
        }
        let temp = folder.appendingPathComponent("." + finalName + "." + UUID().uuidString + ".tmp")
        do {
            try io.write(data, temp)
            try io.move(temp, folder.appendingPathComponent(finalName))
        } catch {
            removeTemporary(temp, io: io)
            print("[FitLog] ⚠️ Store recovery: couldn't write the recordings list, so none was written — the orphan "
                  + "sweep and a restore will delete no recording. Error: \(error)")
            return false
        }
        print("[FitLog] Store recovery: listed \(names.count) VoiceNotes entr\(names.count == 1 ? "y" : "ies") in \(finalName).")
        return true
    }

    /// A recovery's copies folder, beside the store.
    static func copiesFolder(besideStoreAt storeURL: URL, timestamp: String) -> URL {
        storeURL.deletingLastPathComponent().appendingPathComponent(
            storeURL.lastPathComponent + setAsideMarker + timestamp + copiesSuffix, isDirectory: true)
    }

    /// Copies each of `names` (the entries of `voiceNotesDirectory`, listed once) into `copiesFolderName(storeName:timestamp:)` beside the store —
    /// the recovery's own copy of each recording its set-aside store owns, so a later delete or re-record of a
    /// restored owner can never destroy the set-aside store's take (VN6). Called at a recovery, BEFORE the renames.
    /// `copyItem` clones on APFS, taking almost no extra space; each copy then gets `.complete` protection. Each failure
    /// is logged and the rest go on — whatever was copied is kept, and the list's protections stand regardless. A
    /// listed recording that wasn't copied is cloned here the first time anything would delete or replace it
    /// (`cloneBeforeDestroying`, which reads only which names this folder holds). Nothing in the app ever reads, moves
    /// or deletes a copy in it. Never throws;
    /// returns how many entries were copied and how many failed.
    @discardableResult
    static func copyRecordings(_ names: [String], from voiceNotesDirectory: URL, besideStoreAt storeURL: URL,
                               timestamp: Int, io: IO = .live) -> (copied: Int, failed: Int) {
        let folder = copiesFolder(besideStoreAt: storeURL, timestamp: String(timestamp))
        do { try io.makeFolder(folder) }
        catch {
            print("[FitLog] ⚠️ Store recovery: couldn't create \(folder.lastPathComponent), so no recording was copied. "
                  + "Error: \(error)")
            return (0, names.count)
        }
        var copied = 0, failed = 0
        for name in names where isListableName(name) {
            do {
                try clone(voiceNotesDirectory.appendingPathComponent(name), into: folder, io: io)
                copied += 1
            } catch {
                failed += 1
                print("[FitLog] ⚠️ Store recovery: couldn't copy \(name) beside the set-aside store — it will be cloned "
                      + "there the first time anything would delete or replace it: \(error)")
            }
        }
        print("[FitLog] Store recovery: copied \(copied) VoiceNotes entr\(copied == 1 ? "y" : "ies") into "
              + "\(folder.lastPathComponent)\(failed > 0 ? ", \(failed) failed" : "").")
        return (copied, failed)
    }

    /// Removes a failed write's temporary file — a hidden name nothing reads, so a failure is only logged.
    private static func removeTemporary(_ temp: URL, io: IO) {
        do { try io.remove(temp) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { return }   // the write never made it
        catch { print("[FitLog] ⚠️ Store recovery: couldn't remove \(temp.lastPathComponent): \(error)") }
    }

    // MARK: - Reading the set-aside files — ONE scanner, shared by `check` and `clonePlan`

    private enum SetAsideName { case store(String), list(String), copies }

    /// What a name beside the store is: `<store>[-wal|-shm].corrupt-<digits>` (a set-aside store file),
    /// `<store>.corrupt-<digits>.recordings` (its list) or `<store>.corrupt-<digits>.VoiceNotes` (its copies — never
    /// read by `check`, so it neither protects nor doubts anything); nil for anything else carrying the marker.
    private static func classify(_ name: String, storeName: String) -> SetAsideName? {
        let rest = String(name.dropFirst(storeName.count))
        func stamp(_ s: Substring) -> String? { isDigits(s) ? String(s) : nil }
        for part in ["", "-wal", "-shm"] where rest.hasPrefix(part + setAsideMarker) {
            let tail = rest.dropFirst((part + setAsideMarker).count)
            if let ts = stamp(tail) { return .store(ts) }
            if part.isEmpty, tail.hasSuffix(fileSuffix), let ts = stamp(tail.dropLast(fileSuffix.count)) {
                return .list(ts)
            }
            if part.isEmpty, tail.hasSuffix(copiesSuffix), stamp(tail.dropLast(copiesSuffix.count)) != nil {
                return .copies
            }
        }
        return nil
    }

    /// One reading of the store's folder: each set-aside store (oldest first) with its list's names — nil when it has
    /// no readable, well-formed list — and whether a name carrying the marker wasn't recognised. A lone list (no
    /// set-aside store of its timestamp) is not read at all. Read ONCE per operation; `check` and `clonePlan` both use
    /// it, so they apply the same rules.
    struct SetAsideScan {
        struct Recovery {
            let timestamp: String
            let names: Set<String>?
        }
        /// Oldest first (timestamps compared as numbers).
        let recoveries: [Recovery]
        let unrecognised: Bool
    }

    /// nil when `storeURL` is nil, no regular store file is there (see the type's FAIL-SAFE note), or its folder can't
    /// be listed.
    static func scan(storeURL: URL?, readFile: (URL) throws -> Data = { try Data(contentsOf: $0) }) -> SetAsideScan? {
        guard let storeURL else { return nil }
        guard isRegularFile(storeURL) else {
            print("[FitLog] ⚠️ Store recovery check: no store file \(storeURL.lastPathComponent) in "
                  + "\(storeURL.deletingLastPathComponent().path) — it can't tell.")
            return nil
        }
        let folder = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var storeStamps = Set<String>()
        var listStamps = Set<String>()
        var unrecognised = false
        for name in entries where name.hasPrefix(storeName) && name.contains(setAsideMarker) {
            switch classify(name, storeName: storeName) {
            case .store(let ts): storeStamps.insert(ts)
            case .list(let ts): listStamps.insert(ts)
            case .copies: continue
            case nil: unrecognised = true   // something set aside that this code doesn't recognise
            }
        }
        let recoveries = storeStamps.sorted { ($0.count, $0) < ($1.count, $1) }.map { ts -> SetAsideScan.Recovery in
            guard listStamps.contains(ts) else { return .init(timestamp: ts, names: nil) }
            let url = folder.appendingPathComponent(storeName + setAsideMarker + ts + fileSuffix)
            return .init(timestamp: ts, names: (try? readFile(url)).flatMap(decode))
        }
        return SetAsideScan(recoveries: recoveries, unrecognised: unrecognised)
    }

    /// Whether a REGULAR file is at `url` — not a folder, a symlink or anything else, and not nothing. Read without
    /// following a symlink (`attributesOfItem`), so only the store file itself counts.
    static func isRegularFile(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeRegular
    }

    /// Whether the recordings' owners are safely accounted for, beside the store at `storeURL` — see the type's
    /// FAIL-SAFE note. `readFile` is injectable for tests.
    static func check(storeURL: URL?,
                      readFile: (URL) throws -> Data = { try Data(contentsOf: $0) }) -> Check {
        guard let scan = scan(storeURL: storeURL, readFile: readFile), !scan.unrecognised else { return .unsure }
        var listed = Set<String>()
        for recovery in scan.recoveries {
            guard let names = recovery.names else { return .unsure }   // a set-aside store without a usable list
            listed.formUnion(names)
        }
        return .clear(listed: listed)
    }

    // MARK: - Clone before destroying (operator decisions 2026-10-19)

    /// Where a store recovery's set-aside files would sit, for one operation.
    enum RecoveryStore: Equatable {
        /// An explicit in-memory configuration: it has no file, so no recovery can have set anything aside beside it.
        case inMemory
        /// No container or configuration to look at — it can't tell.
        case unknown
        /// The store file beside which set-aside stores, lists and copies sit.
        case at(URL)

        /// The location for a container's first configuration: in-memory only when the configuration SAYS so.
        static func of(_ configuration: ModelConfiguration?) -> RecoveryStore {
            guard let configuration else { return .unknown }
            return configuration.isStoredInMemoryOnly ? .inMemory : .at(configuration.url)
        }

        /// The store file, when there is one to look beside.
        var url: URL? {
            if case .at(let url) = self { return url }
            return nil
        }
    }

    /// What one delete or replace must clone first — read ONCE per operation (`clonePlan`): the store's folder, every
    /// list, and every copies folder's contents are each read once, then every recording is decided from memory.
    struct ClonePlan {
        /// An explicit in-memory store: no recovery can have set anything aside here, so there is nothing to clone.
        var nothingToProtect = false
        /// It can't tell what's at risk — no container or configuration, the store file isn't there, the folder beside
        /// the store couldn't be listed, or a set-aside name it doesn't recognise with no set-aside store file to name
        /// a copies folder after: destroy NOTHING. (A set-aside store with no usable list is NOT this — it is case (b),
        /// `unlisted`. A copies folder that exists but can't be listed is the same doubt, raised by `heldNames` when
        /// that folder is first needed, without setting this flag.)
        var cantTell = false
        /// The names each copies folder already holds — ONE set per folder, read the first time that folder is needed
        /// (`heldNames`) and updated after every clone, so later recordings and later steps of the same operation see
        /// what earlier ones cloned.
        var held: [URL: Set<String>] = [:]
        /// (a) Each recovery whose list is usable: its names and its copies folder.
        var listed: [(names: Set<String>, folder: URL)] = []
        /// (b) While ANY set-aside store has no readable, well-formed list: the NEWEST set-aside store's copies folder,
        /// which then receives a clone of ANY recording before it is destroyed.
        var unlisted: URL? = nil

        /// The copies folders a clone of `name` belongs in — each folder ONCE, in order, even when the newest set-aside
        /// store is both a recovery whose list names it and the no-list target. Whether each already holds it is
        /// `heldNames`' to say.
        func folders(for name: String) -> [URL] {
            var out: [URL] = []
            for entry in listed where entry.names.contains(name) && !out.contains(entry.folder) { out.append(entry.folder) }
            if let unlisted, !out.contains(unlisted) { out.append(unlisted) }
            return out
        }

        /// The names `folder` holds — read through `io` the first time it is needed, then kept. A folder that doesn't
        /// exist holds nothing (the recovery couldn't create it; the first clone will); any OTHER failure to list it
        /// THROWS — it can't tell, never "empty".
        mutating func heldNames(_ folder: URL, io: IO) throws -> Set<String> {
            if let names = held[folder] { return names }
            let names: Set<String>
            do { names = Set(try io.listFolder(folder)) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                // Safe ONLY because `clone` never overwrites: its final step is a `moveItem`, which refuses an existing file.
                names = []
            }
            held[folder] = names
            return names
        }
    }

    /// Thrown when a needed clone couldn't be made — the caller must then delete or replace NOTHING.
    struct CloneFailed: Error {
        let name: String
        let underlying: Error?
    }

    /// The plan for one operation. Fail-safe: no container or configuration, no store file, or a folder it can't read →
    /// `cantTell`.
    static func clonePlan(_ store: RecoveryStore,
                          readFile: (URL) throws -> Data = { try Data(contentsOf: $0) }) -> ClonePlan {
        var plan = ClonePlan()
        let storeURL: URL
        switch store {
        case .inMemory: plan.nothingToProtect = true; return plan
        case .unknown: plan.cantTell = true; return plan
        case .at(let url): storeURL = url
        }
        guard let scan = scan(storeURL: storeURL, readFile: readFile) else { plan.cantTell = true; return plan }
        func folder(_ ts: String) -> URL { copiesFolder(besideStoreAt: storeURL, timestamp: ts) }   // held: read lazily
        for recovery in scan.recoveries {
            if let names = recovery.names { plan.listed.append((names, folder(recovery.timestamp))) }
        }
        let anyUnlisted = scan.unrecognised || scan.recoveries.contains { $0.names == nil }
        if anyUnlisted {
            if let newest = scan.recoveries.last { plan.unlisted = folder(newest.timestamp) } else { plan.cantTell = true }
        }
        return plan
    }

    /// Before anything deletes or replaces `name` in `voiceNotesDirectory`: CLONE it (`clone`) into (a) the copies
    /// folder of every recovery whose list names it, and (b) while any set-aside store has no usable list, the NEWEST
    /// set-aside store's copies folder — each folder once, and only if it doesn't hold the name yet. The live recording
    /// is never moved. Throws `CloneFailed` if a needed clone can't be made, or if `plan.cantTell` and the recording
    /// exists — the caller must then delete or replace NOTHING. A clone already made is kept (it is the copy that
    /// recovery should have had). Updates `plan` so a later call in the same operation sees the new clone.
    static func cloneBeforeDestroying(_ name: String, in voiceNotesDirectory: URL, plan: inout ClonePlan,
                                      io: IO = .live) throws {
        let live = voiceNotesDirectory.appendingPathComponent(name)
        guard !plan.nothingToProtect, FileManager.default.fileExists(atPath: live.path) else { return }
        guard !plan.cantTell else {
            print("[FitLog] ⚠️ \(name) was not deleted or replaced — FitLog can't tell whether a store set aside by a "
                  + "recovery owns it.")
            throw CloneFailed(name: name, underlying: nil)
        }
        for folder in plan.folders(for: name) {
            let held: Set<String>
            do { held = try plan.heldNames(folder, io: io) }
            catch {
                print("[FitLog] ⚠️ \(name) was not deleted or replaced — couldn't list \(folder.lastPathComponent), so it "
                      + "can't tell whether the copy is there: \(error)")
                throw CloneFailed(name: name, underlying: error)
            }
            guard !held.contains(name) else { continue }
            do { try clone(live, into: folder, io: io) }
            catch {
                print("[FitLog] ⚠️ Couldn't clone \(name) beside the set-aside store, so it was not deleted or "
                      + "replaced: \(error)")
                throw CloneFailed(name: name, underlying: error)
            }
            plan.held[folder, default: []].insert(name)
            print("[FitLog] Cloned \(name) beside the set-aside store before it was deleted or replaced.")
        }
    }

    /// `cloneBeforeDestroying` for each of `names`, under ONE plan; returns the updated plan, for the same operation's
    /// later steps. When none of `names` exists, no plan is read at all.
    @discardableResult
    static func cloneBeforeDestroying(_ names: [String], in voiceNotesDirectory: URL, store: RecoveryStore,
                                      io: IO = .live) throws -> ClonePlan {
        let existing = names.filter {
            FileManager.default.fileExists(atPath: voiceNotesDirectory.appendingPathComponent($0).path)
        }
        guard !existing.isEmpty else { return ClonePlan(nothingToProtect: true) }
        var plan = clonePlan(store)
        for name in existing { try cloneBeforeDestroying(name, in: voiceNotesDirectory, plan: &plan, io: io) }
        return plan
    }

    /// One clone of `source` into `folder` (created if missing, `.complete`): copied under a hidden `.partial` name,
    /// given `.complete`, then renamed into place — so a partial copy never sits under the recording's name. A failure
    /// removes the partial and rethrows; the caller logs. Shared by the recovery's copies and every clone before a
    /// delete or replace.
    private static func clone(_ source: URL, into folder: URL, io: IO) throws {
        let name = source.lastPathComponent
        let partial = folder.appendingPathComponent("." + name + "." + UUID().uuidString + ".partial")
        do {
            if !FileManager.default.fileExists(atPath: folder.path) { try io.makeFolder(folder) }
            try io.copy(source, partial)
            do { try io.protect(partial) }
            catch { print("[FitLog] ⚠️ Couldn't give the copy of \(name) .complete protection: \(error)") }
            try io.move(partial, folder.appendingPathComponent(name))
        } catch {
            removeTemporary(partial, io: io)
            throw error
        }
    }
}
