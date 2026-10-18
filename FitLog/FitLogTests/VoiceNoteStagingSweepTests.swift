import XCTest
@testable import FitLog

/// (dt) — the launch clean-up of staged copies. A restore or an import copies each backup recording into
/// `VoiceNotes/` under a hidden `.<UUID>.restoring` name (`VoiceNoteStore.stagedCopyName()`), then moves it into
/// place; an app death in between leaves the copy for good. `VoiceNoteStore.sweepStagedCopies` removes ONLY regular
/// files directly inside the folder, named exactly that pattern, whose CHANGE time is before the cut-off — never a
/// recording, a near-miss name, a folder or a symlink (or its target) — and a failed delete never throws. Every test
/// runs on its own temp folder. Files made here get a change time of "now", so a cut-off in the near future plays
/// "the next launch".
@MainActor
final class VoiceNoteStagingSweepTests: XCTestCase {

    private let fm = FileManager.default

    /// A launch that comes after every file a test has made so far.
    private func nextLaunch() -> Date { Date().addingTimeInterval(5) }

    private func makeTempDir() throws -> URL {
        let dir = fm.temporaryDirectory
            .appendingPathComponent("VoiceNoteStagingSweepTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    @discardableResult
    private func file(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data("bytes of \(name)".utf8).write(to: url)
        return url
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    /// Runs the real remover, recording every entry it is asked to remove.
    private final class RemoveLog { var asked: [String] = [] }
    private func recordingRemover(_ log: RemoveLog) -> (URL) throws -> Void {
        { url in log.asked.append(url.lastPathComponent); try VoiceNoteStore.unlinkEntry(url) }
    }

    // MARK: - What is removed, and what is kept beside it

    func testSweep_stagedCopyFromBeforeTheLaunch_isRemoved() throws {
        let dir = try makeTempDir()
        let staged = try file(VoiceNoteStore.stagedCopyName(), in: dir)

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch())

        XCTAssertFalse(exists(staged), "a staged copy left before this launch is removed")
        XCTAssertEqual(removed.map(\.lastPathComponent), [staged.lastPathComponent])
    }

    func testSweep_recordingBesideAStagedCopy_isUntouched() throws {
        let dir = try makeTempDir()
        let recording = try file("\(UUID().uuidString).m4a", in: dir)
        let lowercaseRecording = try file("\(UUID().uuidString.lowercased()).m4a", in: dir)
        let staged = try file(VoiceNoteStore.stagedCopyName(), in: dir)
        let bytes = try Data(contentsOf: recording)

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch())

        XCTAssertTrue(exists(recording), "a <UUID>.m4a recording is never removed")
        XCTAssertEqual(try Data(contentsOf: recording), bytes, "and its bytes are untouched")
        XCTAssertTrue(exists(lowercaseRecording))
        XCTAssertFalse(exists(staged))
        XCTAssertEqual(removed.map(\.lastPathComponent), [staged.lastPathComponent], "only the staged copy")
    }

    func testSweep_nearMissNames_areKept() throws {
        let dir = try makeTempDir()
        let id = UUID().uuidString
        let nearMisses = [
            ".restoring",                                   // the suffix alone
            "\(id).restoring",                              // no leading dot
            ".\(id).restored",                              // a different suffix
            ".\(id).m4a",                                   // a hidden recording-shaped name
            ".\(id).restoring.m4a",                         // a further suffix
            ".\(id).restoring~",
            "..\(id).restoring",                            // two leading dots
            // Each case-only near miss gets its OWN UUID: the simulator's disk ignores case, so two names that
            // differ only in case would be one file.
            ".\(UUID().uuidString.lowercased()).restoring",  // not `uuidString`'s form
            ".\(id.replacingOccurrences(of: "-", with: "")).restoring",
            ".x.restoring",
            ".\(UUID().uuidString).RESTORING",
        ]
        XCTAssertEqual(Set(nearMisses.map { $0.lowercased() }).count, nearMisses.count,
                       "test setup: no two near-miss names may be the same file on a case-insensitive disk")
        let kept = try nearMisses.map { try file($0, in: dir) }

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch())

        XCTAssertEqual(removed, [])
        for url in kept { XCTAssertTrue(exists(url), "\(url.lastPathComponent) is a near miss and must be kept") }
    }

    // MARK: - The cut-off is the CHANGE time, which a real copy resets

    /// The case the cut-off exists for: a copy staged AFTER the launch — by `copyItem`, exactly as
    /// `importAudioFiles` stages — from a backup recording last modified a day ago. The copy keeps that old
    /// modification date, so only its change time shows it is new. Fails if the sweep compares the modification date.
    func testSweep_copyStagedAfterTheCutoff_fromAnOldSource_isKept() throws {
        let backup = try makeTempDir()
        let dir = try makeTempDir()
        let source = try file("\(UUID().uuidString).m4a", in: backup)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-86_400)], ofItemAtPath: source.path)
        let launch = Date().addingTimeInterval(-0.5)
        let staged = dir.appendingPathComponent(VoiceNoteStore.stagedCopyName())
        try fm.copyItem(at: source, to: staged)
        let copied = try staged.resourceValues(forKeys: [.contentModificationDateKey, .attributeModificationDateKey])
        XCTAssertLessThan(try XCTUnwrap(copied.contentModificationDate), launch,
                          "test setup: the copy keeps its source's old modification date")
        XCTAssertGreaterThan(try XCTUnwrap(copied.attributeModificationDate), launch,
                             "test setup: the copy's change time is after the launch")

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: launch)

        XCTAssertEqual(removed, [], "a copy staged after the cut-off is never touched, however old its source")
        XCTAssertTrue(exists(staged))
        XCTAssertTrue(exists(source), "the backup's own file is never touched")
        // The same copy at the NEXT launch is a leftover, and goes — it was kept only for its change time.
        XCTAssertEqual(VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch()).map(\.lastPathComponent),
                       [staged.lastPathComponent])
    }

    func testSweep_changeTimeAtTheCutoff_orMissing_isKept() throws {
        let dir = try makeTempDir()
        let atCutoff = try file(VoiceNoteStore.stagedCopyName(), in: dir)
        let undated = try file(VoiceNoteStore.stagedCopyName(), in: dir)
        let unreadable = try file(VoiceNoteStore.stagedCopyName(), in: dir)
        let cutoff = Date()
        let info: (URL) -> VoiceNoteStore.StagedEntryInfo? = { url in
            switch url.lastPathComponent {
            case atCutoff.lastPathComponent: return .init(isSymbolicLink: false, isRegularFile: true, changed: cutoff)
            case undated.lastPathComponent: return .init(isSymbolicLink: false, isRegularFile: true, changed: nil)
            default: return nil
            }
        }

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: cutoff, entryInfo: info)

        XCTAssertEqual(removed, [], "only a change time strictly BEFORE the cut-off; an undated or unreadable entry is kept")
        for url in [atCutoff, undated, unreadable] { XCTAssertTrue(exists(url)) }
    }

    // MARK: - Never a symlink, never a folder

    func testSweep_symlinkNamedLikeAStagedCopy_isNotFollowed_targetSurvives() throws {
        let dir = try makeTempDir()
        let elsewhere = try makeTempDir()
        let target = try file("\(UUID().uuidString).m4a", in: elsewhere)
        let targetBytes = try Data(contentsOf: target)
        let link = dir.appendingPathComponent(VoiceNoteStore.stagedCopyName())
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        // A link to another staged-named file, too: its target must not be reached through the link.
        let stagedTarget = try file(VoiceNoteStore.stagedCopyName(), in: elsewhere)
        let link2 = dir.appendingPathComponent(VoiceNoteStore.stagedCopyName())
        try fm.createSymbolicLink(at: link2, withDestinationURL: stagedTarget)

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch())

        XCTAssertEqual(removed, [], "a symlink is never a match")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link.path), "the link itself is kept")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link2.path))
        XCTAssertEqual(try Data(contentsOf: target), targetBytes, "the link's target survives")
        XCTAssertTrue(exists(stagedTarget), "a staged-named target outside the folder survives")
    }

    /// The symlink clause on its own: an entry reported as a link is kept even when it ALSO reads as a regular
    /// file — so the clause is proven by itself, not only through the regular-file check.
    func testSweep_entryReportedAsASymlink_isKept_evenIfItReadsAsARegularFile() throws {
        let dir = try makeTempDir()
        let staged = try file(VoiceNoteStore.stagedCopyName(), in: dir)
        let log = RemoveLog()

        let removed = VoiceNoteStore.sweepStagedCopies(
            in: dir, changedBefore: nextLaunch(),
            entryInfo: { _ in .init(isSymbolicLink: true, isRegularFile: true, changed: .distantPast) },
            remove: recordingRemover(log))

        XCTAssertEqual(removed, [])
        XCTAssertEqual(log.asked, [], "a link is never handed to the remover")
        XCTAssertTrue(exists(staged))
    }

    func testSweep_folderNamedLikeAStagedCopy_isKept_andNeverHandedToTheRemover() throws {
        let dir = try makeTempDir()
        let folder = dir.appendingPathComponent(VoiceNoteStore.stagedCopyName(), isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let inside = try file(VoiceNoteStore.stagedCopyName(), in: folder)
        let log = RemoveLog()

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch(),
                                                       remove: recordingRemover(log))

        XCTAssertEqual(removed, [])
        XCTAssertEqual(log.asked, [], "a folder is never handed to the remover — the regular-file check, not unlink, keeps it")
        XCTAssertTrue(exists(folder), "a folder is never removed")
        XCTAssertTrue(exists(inside), "nothing inside a subfolder is touched")
    }

    func testUnlinkEntry_refusesAFolder_andRemovesOnlyALinkNotItsTarget() throws {
        let dir = try makeTempDir()
        let folder = dir.appendingPathComponent("folder", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let inside = try file("inside.m4a", in: folder)
        XCTAssertThrowsError(try VoiceNoteStore.unlinkEntry(folder), "unlink never removes a folder")
        XCTAssertTrue(exists(inside))

        let target = try file("target.m4a", in: dir)
        let link = dir.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        try VoiceNoteStore.unlinkEntry(link)
        XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: link.path))
        XCTAssertTrue(exists(target), "unlinking a link leaves its target")
    }

    // MARK: - Failures never throw

    func testSweep_failedDelete_isLoggedNotThrown_andNotReported() throws {
        let dir = try makeTempDir()
        let staged = try file(VoiceNoteStore.stagedCopyName(), in: dir)
        var attempts = 0

        let removed = VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch(), remove: { _ in
            attempts += 1
            throw CocoaError(.fileWriteNoPermission)
        })

        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(removed, [], "a failed delete is not counted as removed")
        XCTAssertTrue(exists(staged))
    }

    func testSweep_missingFolder_returnsEmpty() {
        let missing = fm.temporaryDirectory.appendingPathComponent("absent-\(UUID().uuidString)")
        XCTAssertEqual(VoiceNoteStore.sweepStagedCopies(in: missing, changedBefore: nextLaunch()), [])
    }

    // MARK: - One staging name, shared

    /// Ties `BackupService.stagedCopyURL` — the staging URL restore and import are meant to use — to the pattern the
    /// clean-up matches: fails if `stagedCopyURL` builds the name any other way. It does NOT prove that
    /// `importAudioFiles` calls `stagedCopyURL`; a name built inline there would still pass (that call has no guard
    /// beyond review).
    func testStagedCopyURL_isWhatTheSweepMatches() throws {
        let dir = try makeTempDir()
        let a = BackupService.stagedCopyURL(in: dir)
        let b = BackupService.stagedCopyURL(in: dir)

        XCTAssertTrue(VoiceNoteStore.isStagedCopyName(a.lastPathComponent), a.lastPathComponent)
        XCTAssertEqual(a.deletingLastPathComponent().standardizedFileURL, dir.standardizedFileURL,
                       "staged directly inside the recordings folder")
        XCTAssertNotEqual(a, b, "a fresh random name every time")
        try Data("x".utf8).write(to: a)
        XCTAssertEqual(VoiceNoteStore.sweepStagedCopies(in: dir, changedBefore: nextLaunch()).map(\.lastPathComponent),
                       [a.lastPathComponent], "a copy left under the staging name is swept")
    }

    func testIsStagedCopyName_exactPattern() {
        XCTAssertTrue(VoiceNoteStore.isStagedCopyName(VoiceNoteStore.stagedCopyName()))
        XCTAssertTrue(VoiceNoteStore.isStagedCopyName(".\(UUID().uuidString).restoring"))
        XCTAssertFalse(VoiceNoteStore.isStagedCopyName("\(UUID().uuidString).m4a"), "a recording")
        XCTAssertFalse(VoiceNoteStore.isStagedCopyName(".restoring"))
        XCTAssertFalse(VoiceNoteStore.isStagedCopyName("\(UUID().uuidString).restoring"))
        XCTAssertFalse(VoiceNoteStore.isStagedCopyName(".\(UUID().uuidString.lowercased()).restoring"))
        XCTAssertFalse(VoiceNoteStore.isStagedCopyName(""))
    }
}
