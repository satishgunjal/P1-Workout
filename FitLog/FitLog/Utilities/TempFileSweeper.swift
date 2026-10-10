import Foundation

/// FitLog's own temporary-file cleanup (roadmap (bs), 2026-10-10). iOS does NOT reliably purge an app's
/// `tmp/` — a device held every export since July — so FitLog removes its own leftovers. See
/// docs/features/settings-export.md "Temporary files".
///
/// DATA SAFETY: this deletes ONLY entries DIRECTLY inside the given directory whose names match one of
/// FitLog's exact temp-name patterns (`Kind`). It never recurses to choose what to delete, never follows
/// or deletes a symlink, and never touches a near-miss name, iOS's own items (e.g. `TemporaryItems/`), or
/// anything outside that directory. A failed delete is logged and skipped — never thrown.
nonisolated enum TempFileSweeper {

    /// The FitLog leftovers this sweep may remove.
    enum Kind: CaseIterable, Sendable {
        /// `fitlog-backup-<yyyy-MM-dd>/` — the 4.0 export container (`BackupService.exportContainer()`).
        case exportContainer
        /// `fitlog-backup-<yyyy-MM-dd>.json` — an older single-file JSON export.
        case jsonExport
        /// `fitlog-coach-feedback-<yyyy-MM-dd>.md` — the DEBUG Coach feedback export (`FeedbackExporter`).
        case feedbackExport
        /// `<UUID>.m4a` — a recording temp (`VoiceNoteRecorder`) orphaned by an app death mid-recording.
        case recordingTemp
    }

    /// The export copies the pre-export sweep clears (never a feedback export or a recording temp).
    static let exportKinds: Set<Kind> = [.exportContainer, .jsonExport]

    typealias Remover = (URL) throws -> Void
    static let defaultRemover: Remover = { try FileManager.default.removeItem(at: $0) }

    /// Which FitLog leftover `name` is, or nil when it matches none of the exact patterns. A container
    /// must be a directory; every other kind must be a regular file.
    static func kind(ofName name: String, isDirectory: Bool) -> Kind? {
        if isDirectory {
            return dateSuffix(of: name, prefix: "fitlog-backup-", suffix: "") ? .exportContainer : nil
        }
        if dateSuffix(of: name, prefix: "fitlog-backup-", suffix: ".json") { return .jsonExport }
        if dateSuffix(of: name, prefix: "fitlog-coach-feedback-", suffix: ".md") { return .feedbackExport }
        if name.hasSuffix(".m4a") {
            let stem = String(name.dropLast(".m4a".count))
            // Exactly the recorder's `UUID().uuidString` form (uppercase, hyphenated).
            if let uuid = UUID(uuidString: stem), uuid.uuidString == stem { return .recordingTemp }
        }
        return nil
    }

    /// Delete the matching entries directly inside `directory` and return what was removed.
    /// - `kinds`: which patterns to remove (default: all).
    /// - `cutoff`: when set, only entries last modified BEFORE it are removed — the launch sweep passes
    ///   the launch time, so nothing this run creates (a live recording, a test's file) is ever touched.
    /// - `remove`: injectable for tests; a throw is logged and the entry skipped.
    @discardableResult
    static func sweep(directory: URL,
                      kinds: Set<Kind> = Set(Kind.allCases),
                      modifiedBefore cutoff: Date? = nil,
                      remove: Remover = defaultRemover) -> [URL] {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey,
                                      .contentModificationDateKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: []) else { return [] }

        var removed: [URL] = []
        for entry in entries {
            guard let kind = matchingKind(of: entry), kinds.contains(kind) else { continue }
            if let cutoff {
                let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                guard let modified, modified < cutoff else { continue }
            }
            do {
                try remove(entry)
                removed.append(entry)
            } catch {
                print("[FitLog] ⚠️ Temp sweep couldn't delete \(entry.lastPathComponent): \(error)")
            }
        }
        return removed
    }

    /// Delete ONE export container — the copy a finished share sheet was sharing. Refuses anything that
    /// is not an export container directly inside `directory`. Returns true when it was deleted.
    @discardableResult
    static func removeExportCopy(_ url: URL, in directory: URL, remove: Remover = defaultRemover) -> Bool {
        guard url.deletingLastPathComponent().standardizedFileURL.path
                == directory.standardizedFileURL.path,
              matchingKind(of: url) == .exportContainer else { return false }
        do {
            try remove(url)
            return true
        } catch {
            print("[FitLog] ⚠️ Couldn't delete the shared export copy: \(error)")
            return false
        }
    }

    /// Whether a share sheet's completion report means its file is no longer needed. The sheet itself
    /// closed (no activity chosen) or the chosen activity completed → done. A chosen activity that did
    /// NOT complete (e.g. a cancelled Mail draft) can leave the sheet open for another choice, so the
    /// file is kept; the sheet's final close, or a later sweep, removes it.
    static func shareFinished(activityChosen: Bool, completed: Bool) -> Bool {
        completed || !activityChosen
    }

    // MARK: - Private

    /// The entry's kind, judged on the entry ITSELF (never its symlink target): a symlink is never a match.
    private static func matchingKind(of entry: URL) -> Kind? {
        guard let values = try? entry.resourceValues(
                forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]),
              values.isSymbolicLink != true else { return nil }
        if values.isDirectory == true { return kind(ofName: entry.lastPathComponent, isDirectory: true) }
        if values.isRegularFile == true { return kind(ofName: entry.lastPathComponent, isDirectory: false) }
        return nil
    }

    /// True when `name` is exactly `prefix` + `yyyy-MM-dd` + `suffix`.
    private static func dateSuffix(of name: String, prefix: String, suffix: String) -> Bool {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix),
              name.count == prefix.count + 10 + suffix.count else { return false }
        let date = Array(name.dropFirst(prefix.count).prefix(10))
        for (i, ch) in date.enumerated() {
            if i == 4 || i == 7 { guard ch == "-" else { return false } }
            else { guard ch.isASCII, ch.isNumber else { return false } }
        }
        return true
    }
}
