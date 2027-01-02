import XCTest
import SwiftData
@testable import FitLog

/// (ga), DATA SAFETY — unit tests are HOSTED in the app, so `UserDefaults.standard` and `Application Support/` are the
/// app's own: on a phone, the user's settings, App Lock flag, untrusted-copy list, recordings and safety copies. A
/// test never reads or writes those. It takes a `TestSandbox` — its own UserDefaults suite and its own temp
/// recordings and safety-copy folders — and hands it to every seam (`BackupService.isolated(_:)`,
/// `AppLock(defaults:)`, `WorkoutRepository` / `WriteCommandExecutor` / `CoachModel` `audioDirectoryOverride`).
struct TestSandbox {
    /// The test's own suite, never `.standard`; its domain is removed at teardown.
    let defaults: UserDefaults
    /// The test's own recordings folder, in place of `Application Support/VoiceNotes/`.
    let audio: URL
    /// The test's own safety-copy folder, in place of `Application Support/PreRestoreSnapshots/`.
    let snapshots: URL

    /// The test's own safety copies with their list in the test's own suite.
    var snapshotLocation: SnapshotLocation { snapshotLocation(at: snapshots) }

    /// Safety copies in `folder` (a test's own temp folder), their untrusted list in the test's own suite.
    func snapshotLocation(at folder: URL) -> SnapshotLocation { SnapshotLocation(folder: folder, defaults: defaults) }
}

extension XCTestCase {
    /// A UserDefaults suite of this test's own, removed at teardown.
    func makeTestDefaults() -> UserDefaults {
        let name = "FitLogTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    /// A fresh sandbox for this test: its own suite and its own temp recordings and safety-copy folders (created
    /// empty), all removed at teardown.
    func makeTestSandbox() throws -> TestSandbox {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FitLogTests-sandbox-\(UUID().uuidString)", isDirectory: true)
        let audio = root.appendingPathComponent("VoiceNotes", isDirectory: true)
        let snapshots = root.appendingPathComponent("PreRestoreSnapshots", isDirectory: true)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return TestSandbox(defaults: makeTestDefaults(), audio: audio, snapshots: snapshots)
    }

    /// The tripwire ((ga)): FAILS this test if the app's REAL state changed while it ran — any FitLog key in the app's
    /// own UserDefaults domain, anything in the real `VoiceNotes/` or `PreRestoreSnapshots/` folder, or a store
    /// recovery's set-asides beside the real store (`*.corrupt-*`, `*.recordings`, `*.corrupt-*.VoiceNotes/`). Call it first in
    /// `setUp`. It reads only, never writes. It also fails if the state changed since the last armed test finished —
    /// that test's `tearDown` (which runs after this check), or an unarmed test run in between.
    func armRealStateTripwire(file: StaticString = #filePath, line: UInt = #line) {
        let name = self.name
        // `setUp` always runs on the main thread, so reading these main-actor values here is safe.
        let (exempt, storeFolder) = MainActor.assumeIsolated {
            (RealStateTripwire.appLaunchKeys, FitLogApp.storeConfiguration.url.deletingLastPathComponent())
        }
        let before = RealStateTripwire.take(exempting: exempt, storeFolder: storeFolder)
        if let last = RealStateTripwire.lastSeen, last.state != before {
            XCTFail("The app's real state changed after \(last.test) finished — in its tearDown, or in a test run "
                    + "since: \(RealStateTripwire.differences(last.state, before))", file: file, line: line)
        }
        addTeardownBlock {
            let after = RealStateTripwire.take(exempting: exempt, storeFolder: storeFolder)
            if after != before {
                XCTFail("\(name) changed the app's real state: \(RealStateTripwire.differences(before, after))",
                        file: file, line: line)
            }
            RealStateTripwire.lastSeen = (after, name)
        }
    }
}

extension BackupService {
    /// This service, isolated ((ga)): the sandbox's defaults for the settings, and the sandbox's recordings folder and
    /// safety-copy location wherever the test named none of its own. (A location the test named already carries the
    /// test's own list — `SnapshotLocation` pairs only the real folder with the real list.)
    func isolated(_ sandbox: TestSandbox) -> BackupService {
        var service = self
        service.defaults = sandbox.defaults
        if service.audioDirectoryOverride == nil { service.audioDirectoryOverride = sandbox.audio }
        if service.snapshotLocation.defaults === UserDefaults.standard { service.snapshotLocation = sandbox.snapshotLocation }
        return service
    }
}

/// A read-only fingerprint of the app's real state, for `armRealStateTripwire`.
enum RealStateTripwire {
    struct State: Equatable, Sendable {
        /// FitLog's keys in the app's own persistent domain → each value as an XML property list.
        let defaults: [String: String]
        /// Every entry under the real recordings folder → its size and modification time.
        let voiceNotes: [String: String]
        /// The real safety-copy folder, two levels deep (each `pre-restore-<ts>/` and its direct entries — its
        /// `VoiceNotes/` folder's modification time moves when a recording is added or removed) → size and time.
        let snapshots: [String: String]
        /// A store recovery's set-asides beside the real store — every top-level `*.corrupt-*` or `*.recordings` entry,
        /// and everything inside a `*.corrupt-*.VoiceNotes/` copies folder → size and time.
        let setAsides: [String: String]
    }

    /// The state the last armed test left, and its name.
    nonisolated(unsafe) static var lastSeen: (state: State, test: String)?

    /// Keys the HOST APP writes itself, at launch — its one-time clean-up, backfill and repair flags and the daily prune
    /// stamp (`FitLogApp`'s `onAppear`) — which can land while the first test runs. No test writes them.
    @MainActor static let appLaunchKeys: Set<String> = [
        UserDefaultsKeys.ghostCleanupV1Done, UserDefaultsKeys.didBackfillBodyweightV5,
        UserDefaultsKeys.didBackfillLoadModeV9, UserDefaultsKeys.didRepairBodyweightLoadsV1,
        UserDefaultsKeys.lastAgentPruneAt,
    ]

    static func take(exempting exempt: Set<String>, storeFolder: URL) -> State {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return State(defaults: realDefaults(exempting: exempt),
                     voiceNotes: listing(base.appendingPathComponent("VoiceNotes", isDirectory: true)),
                     snapshots: listing(base.appendingPathComponent("PreRestoreSnapshots", isDirectory: true), depth: 2),
                     setAsides: setAsides(beside: storeFolder))
    }

    /// The store folder's TOP level only (one listing), keeping each set-aside entry; a set-aside copies folder is
    /// walked (it holds one flat copy per recording). Everything else beside the store — the live store files, the
    /// recordings and safety-copy folders watched above — is skipped without being opened.
    private static func setAsides(beside storeFolder: URL) -> [String: String] {
        let marker = RecoveryRecordingsList.setAsideMarker, list = RecoveryRecordingsList.fileSuffix
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: storeFolder.path) else { return [:] }
        var out: [String: String] = [:]
        for name in names where name.contains(marker) || name.hasSuffix(list) {
            let url = storeFolder.appendingPathComponent(name)
            out[name] = describe(url)
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
                for (path, value) in listing(url) { out[name + path] = value }
            }
        }
        return out
    }

    /// FitLog's keys only: every FitLog key starts with a lowercase letter (`displayUnit`, `lockEnabled`,
    /// `untrustedPreRestoreSnapshots`, `fitlog.agent.consent.…`), while the system's own (`AppleLanguages`, `NS…`,
    /// `com.apple.…`) don't — so a framework writing its own key can't trip the wire.
    private static func realDefaults(exempting exempt: Set<String>) -> [String: String] {
        guard let id = Bundle.main.bundleIdentifier,
              let domain = UserDefaults.standard.persistentDomain(forName: id) else { return [:] }
        var out: [String: String] = [:]
        for (key, value) in domain where !exempt.contains(key) && !key.hasPrefix("com.apple.") {
            guard let first = key.unicodeScalars.first, ("a"..."z").contains(first) else { continue }
            let xml = try? PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
            out[key] = xml.map { String(decoding: $0, as: UTF8.self) } ?? String(describing: value)
        }
        return out
    }

    private static let resourceKeys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]

    /// Every entry under `folder` down to `depth` levels (nil = all), hidden ones included; a missing folder reads as
    /// an empty one (resolving the recordings folder's path creates it empty, and nothing is lost by that).
    private static func listing(_ folder: URL, depth: Int? = nil) -> [String: String] {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: resourceKeys)
        else { return [:] }
        var out: [String: String] = [:]
        let prefix = folder.standardizedFileURL.path
        for case let url as URL in walker {
            if let depth, walker.level >= depth { walker.skipDescendants() }
            out[String(url.standardizedFileURL.path.dropFirst(prefix.count))] = describe(url)
        }
        return out
    }

    private static func describe(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: Set(resourceKeys))
        return "\(values?.fileSize ?? -1) bytes, modified \(values?.contentModificationDate?.timeIntervalSinceReferenceDate ?? -1)"
    }

    static func differences(_ a: State, _ b: State) -> String {
        func diff(_ label: String, _ x: [String: String], _ y: [String: String]) -> [String] {
            Set(x.keys).union(y.keys).sorted().compactMap { key in
                x[key] == y[key] ? nil : "\(label) \(key): \(x[key] == nil ? "added" : y[key] == nil ? "removed" : "changed")"
            }
        }
        return (diff("UserDefaults key", a.defaults, b.defaults)
                + diff("VoiceNotes/", a.voiceNotes, b.voiceNotes)
                + diff("PreRestoreSnapshots/", a.snapshots, b.snapshots)
                + diff("store recovery set-aside", a.setAsides, b.setAsides)).joined(separator: "; ")
    }
}
