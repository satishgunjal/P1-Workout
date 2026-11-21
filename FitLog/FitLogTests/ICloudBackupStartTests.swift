import XCTest
import SwiftData
@testable import FitLog

/// The two starts of the app's one backup model, `ICloudBackupRowModel` (docs/features/settings-export.md, "iCloud
/// backup and restore" → "Back up"): the tap's `backUp(context:)` and the schedule's `backUpAutomatically(context:)`.
/// Every model is built with `init(seams:)` on its own UserDefaults suites (`makeTestDefaults()`), a sleep that returns
/// at once and a write the test supplies, over an in-memory store. Nothing touches `ICloudBackupRowModel.shared`,
/// `UserDefaults.standard`, the app's store or iCloud.
@MainActor
final class ICloudBackupStartTests: XCTestCase {

    // MARK: - Helpers

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A model with the given write, no copy in iCloud (`.absent`), and its own suites for the remembered failure and
    /// the voice-recordings setting.
    private func makeModel(defaults: UserDefaults? = nil, settings: UserDefaults? = nil,
                           write: @escaping @MainActor (ModelContext, Bool) async throws -> Void) -> ICloudBackupRowModel {
        ICloudBackupRowModel(seams: .init(
            status: { .absent },
            sleep: { _ in },
            defaults: defaults ?? makeTestDefaults(),
            settings: settings ?? makeTestDefaults(),
            write: write))
    }

    /// A write that counts its calls and holds on the first one until `release()`; every later call returns at once.
    @MainActor private final class HeldWrite {
        private(set) var calls = 0
        private(set) var isHolding = false
        private var continuation: CheckedContinuation<Void, Never>?

        func write() async {
            calls += 1
            guard calls == 1 else { return }
            isHolding = true
            await withCheckedContinuation { continuation = $0 }
        }

        /// Lets the held write return. Safe to call when nothing is held, and more than once.
        func release() {
            continuation?.resume()
            continuation = nil
        }
    }

    /// Yields until `condition` holds — bounded, never a timed sleep. False when it never did.
    private func yieldUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<2_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }

    private func preparingText(_ model: ICloudBackupRowModel) -> String? {
        ICloudBackupRow.text(for: model.state, now: Date(), calendar: Calendar(identifier: .gregorian),
                             locale: Locale(identifier: "en_US"))
    }

    // MARK: - P8: one model — a second start while a backup is built or written does nothing

    func testBackupStartedAutomatically_showsPreparing_andATapMeanwhileStartsNoSecondWrite() async throws {
        let context = try makeContext()

        // Part A — the schedule's backup is in flight; the tap does nothing.
        let held = HeldWrite()
        let model = makeModel(write: { _, _ in await held.write() })
        let automatic = Task { await model.backUpAutomatically(context: context) }
        let started = await yieldUntil { held.isHolding }
        if !started {
            held.release()
            await automatic.value
            return XCTFail("the automatic backup's write never started")
        }
        XCTAssertEqual(model.state, .preparing, "an automatic backup shows Preparing…")
        XCTAssertEqual(preparingText(model), "Preparing…", "the row's text, exactly")
        let tapAlert = await model.backUp(context: context)
        XCTAssertNil(tapAlert, "a tap while a backup is built asks for no alert")
        XCTAssertEqual(held.calls, 1, "the tap started no second write")
        XCTAssertEqual(model.state, .preparing, "the row still shows Preparing…")
        held.release()
        await automatic.value
        XCTAssertEqual(held.calls, 1, "still one write once the backup is over")
        XCTAssertEqual(model.state, .notBackedUp, "the backup is over; no copy shows in the fake reading")
        let nextTap = await model.backUp(context: context)
        XCTAssertNil(nextTap)
        XCTAssertEqual(held.calls, 2, "a backup can start again once the first is over")

        // Part B — the other order: the tap's backup is in flight; the schedule does nothing.
        let heldB = HeldWrite()
        let modelB = makeModel(write: { _, _ in await heldB.write() })
        let tap = Task { await modelB.backUp(context: context) }
        let startedB = await yieldUntil { heldB.isHolding }
        if !startedB {
            heldB.release()
            _ = await tap.value
            return XCTFail("the tap's write never started")
        }
        await modelB.backUpAutomatically(context: context)
        XCTAssertEqual(heldB.calls, 1, "the automatic start meanwhile started no second write")
        XCTAssertEqual(modelB.state, .preparing, "the row still shows Preparing…")
        heldB.release()
        let tapResult = await tap.value
        XCTAssertNil(tapResult)
        XCTAssertEqual(heldB.calls, 1)
    }

    // MARK: - The setting reaches the write, read when the backup starts

    /// What a write was given.
    @MainActor private final class WriteLog {
        var records: [(context: ObjectIdentifier, includeAudio: Bool)] = []
    }

    func testEachStart_passesIncludeVoiceRecordingsToTheWrite_asItReadsWhenTheBackupStarts() async throws {
        let context = try makeContext()
        let settings = makeTestDefaults()
        let log = WriteLog()
        let model = makeModel(settings: settings, write: { context, includeAudio in
            log.records.append((ObjectIdentifier(context), includeAudio))
        })
        let key = UserDefaultsKeys.backupIncludeAudio
        var starts = 0

        /// Runs one start and checks what its write was given and that the model wrote nothing to the settings suite.
        func start(_ name: String, expecting expected: Bool, automatic: Bool) async {
            let keysBefore = Set(settings.dictionaryRepresentation().keys)
            if automatic { await model.backUpAutomatically(context: context) } else { _ = await model.backUp(context: context) }
            starts += 1
            XCTAssertEqual(log.records.count, starts, "\(name): one write per start")
            XCTAssertEqual(log.records.last?.context, ObjectIdentifier(context), "\(name): the write got this store")
            XCTAssertEqual(log.records.last?.includeAudio, expected, "\(name): the setting as it was when it started")
            XCTAssertEqual(Set(settings.dictionaryRepresentation().keys), keysBefore,
                           "\(name): the model wrote nothing to the settings suite")
        }

        settings.set(true, forKey: key)
        await start("tap, on", expecting: true, automatic: false)
        settings.set(false, forKey: key)
        await start("tap, off", expecting: false, automatic: false)
        settings.set(true, forKey: key)
        await start("automatic, on", expecting: true, automatic: true)
        settings.set(false, forKey: key)
        await start("automatic, off", expecting: false, automatic: true)
        settings.removeObject(forKey: key)
        await start("tap, key removed", expecting: false, automatic: false)
        await start("automatic, key removed", expecting: false, automatic: true)
        XCTAssertEqual(log.records.count, starts, "as many writes as starts")
        XCTAssertEqual(starts, 6)
    }

    // MARK: - No toast; the tap still asks for its alerts

    func testAutomaticBackup_raisesNoToast_whateverTheWriteThrows_andTheTapStillAsksForItsAlerts() async throws {
        let context = try makeContext()
        let cases: [(error: Error, alert: ICloudBackupRowModel.Alert?, remembered: Bool)] = [
            (ICloudBackup.CloudError.notSignedIn, .notSignedIn, false),
            (ICloudBackup.CloudError.unavailable, .unavailable, false),
            (ICloudBackup.CloudError.writeFailed, nil, true),
            (NSError(domain: "ICloudBackupStartTests", code: 7), nil, true)
        ]
        let reporter = ErrorReporter.shared

        for (index, item) in cases.enumerated() {
            let label = "case \(index)"
            let tokenBefore = reporter.token
            let messageBefore = reporter.message

            // The schedule's start: the row is as after a tap, and no toast.
            let defaults = makeTestDefaults()
            let automatic = makeModel(defaults: defaults, write: { _, _ in throw item.error })
            await automatic.backUpAutomatically(context: context)
            XCTAssertEqual(reporter.token, tokenBefore, "\(label): the automatic backup raised no toast")
            XCTAssertEqual(reporter.message, messageBefore, "\(label): and left the toast's message alone")
            if item.remembered {
                XCTAssertEqual(automatic.state, .failed(.couldNotBackUp), "\(label): the row shows the failure")
                XCTAssertEqual(defaults.string(forKey: ICloudBackupRowModel.failureKey), "couldNotBackUp",
                               "\(label): and it is remembered")
            } else {
                XCTAssertEqual(automatic.state, .notBackedUp, "\(label): the row shows the copy's reading")
                XCTAssertNil(defaults.object(forKey: ICloudBackupRowModel.failureKey), "\(label): nothing is remembered")
            }

            // The tap's start: the same error, its alert request returned, and no toast either.
            let tapped = makeModel(write: { _, _ in throw item.error })
            let alert = await tapped.backUp(context: context)
            XCTAssertEqual(alert, item.alert, "\(label): the tap's alert request")
            XCTAssertEqual(reporter.token, tokenBefore, "\(label): the tap raised no toast")
            XCTAssertEqual(reporter.message, messageBefore, "\(label): and left the toast's message alone")
        }
    }
}
