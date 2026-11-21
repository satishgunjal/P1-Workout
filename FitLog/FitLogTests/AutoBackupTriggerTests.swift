import XCTest
import SwiftData
import SwiftUI
@testable import FitLog

/// The automatic iCloud backup's trigger, `AutoBackupTrigger` (docs/features/settings-export.md, "iCloud backup and
/// restore" → "The automatic schedule"): one check per opening after the delay, the drop, the lock, the second opening,
/// the start from the switch, and the empty-FitLog guard. Every test builds its own trigger with `init(seams:)` — its
/// own clock, delay, lock flag, sign-in flag and UserDefaults suite (`makeTestDefaults()`) — over its own
/// `ICloudBackupRowModel(seams:)` and an in-memory store. Nothing touches `AutoBackupTrigger.shared`,
/// `ICloudBackupRowModel.shared`, `AutoBackupSettings.store`, `UserDefaults.standard`, the app's store or iCloud. No
/// timed sleep: a held seam the test releases, a check's task awaited, or a bounded `yieldUntil` the test asserts on.
@MainActor
final class AutoBackupTriggerTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Helpers

    /// The iCloud copy the model's `status` seam returns, and how many times it was read.
    @MainActor private final class FakeCopy {
        var copy: ICloudCopy = .absent
        private(set) var readings = 0

        func read() -> ICloudCopy {
            readings += 1
            return copy
        }
    }

    /// A write that counts its calls; with `holds`, the first call holds until `release()`.
    @MainActor private final class CountedWrite {
        private(set) var calls = 0
        private(set) var isHolding = false
        private let holds: Bool
        private var continuation: CheckedContinuation<Void, Never>?

        init(holds: Bool) { self.holds = holds }

        func write() async {
            calls += 1
            guard holds, calls == 1 else { return }
            isHolding = true
            await withCheckedContinuation { continuation = $0 }
            isHolding = false
        }

        /// Lets the held write return. Safe when nothing is held, and more than once.
        func release() {
            continuation?.resume()
            continuation = nil
        }
    }

    /// The delay seam: records each duration asked; with `holds`, each wait holds until `release()`.
    @MainActor private final class Delay {
        private(set) var asked: [Duration] = []
        private let holds: Bool
        private var continuations: [CheckedContinuation<Void, Never>] = []

        init(holds: Bool) { self.holds = holds }

        var isHolding: Bool { !continuations.isEmpty }

        func wait(_ duration: Duration) async {
            asked.append(duration)
            guard holds else { return }
            await withCheckedContinuation { continuations.append($0) }
        }

        /// Lets every held wait return.
        func release() {
            let held = continuations
            continuations = []
            held.forEach { $0.resume() }
        }
    }

    /// The clock, the lock and the sign-in, each set by the test.
    @MainActor private final class World {
        var now: Date
        var isLocked = false
        var isSignedIn = true
        init(now: Date) { self.now = now }
    }

    @MainActor private struct Rig {
        let trigger: AutoBackupTrigger
        let model: ICloudBackupRowModel
        let copy: FakeCopy
        let write: CountedWrite
        let delay: Delay
        let world: World
        let preferences: UserDefaults
        let context: ModelContext

        var attemptDay: String? { preferences.string(forKey: UserDefaultsKeys.autoBackupLastAttemptDay) }
    }

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
        return calendar
    }()

    /// Noon on 2026-03-10 + `days` days, in the test's calendar.
    private func noon(plusDays days: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 10 + days, hour: 12))!
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Inserts and saves one workout session with `status`.
    @discardableResult
    private func addSession(_ status: String, to context: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-03-01", status: status)
        context.insert(session)
        try context.save()
        return session
    }

    /// A trigger and everything around it. By default "due": no copy, one finished session in a fresh store, the
    /// switch on, signed in, unlocked, the clock at noon on 2026-03-10.
    private func makeRig(holdDelay: Bool, holdWrite: Bool = false, switchOn: Bool = true,
                         context: ModelContext? = nil, sessions: [String] = ["finished"]) throws -> Rig {
        let context = try context ?? makeContext()
        for status in sessions { try addSession(status, to: context) }
        let copy = FakeCopy()
        let write = CountedWrite(holds: holdWrite)
        let delay = Delay(holds: holdDelay)
        let world = World(now: noon())
        let preferences = makeTestDefaults()
        preferences.set(switchOn, forKey: UserDefaultsKeys.autoBackupEnabled)
        let model = ICloudBackupRowModel(seams: .init(
            status: { copy.read() },
            sleep: { _ in },
            defaults: makeTestDefaults(),
            settings: makeTestDefaults(),
            write: { _, _ in await write.write() }))
        let calendar = self.calendar
        let trigger = AutoBackupTrigger(seams: .init(
            now: { world.now },
            calendar: { calendar },
            wait: { duration in await delay.wait(duration) },
            isLocked: { world.isLocked },
            isSignedIn: { world.isSignedIn },
            preferences: preferences,
            model: model))
        return Rig(trigger: trigger, model: model, copy: copy, write: write, delay: delay, world: world,
                   preferences: preferences, context: context)
    }

    /// Yields until `condition` holds — bounded, never a timed sleep. False when it never did.
    private func yieldUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<2_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }

    /// An opening (`.active`) whose check is awaited to its end.
    private func openAndAwait(_ rig: Rig) async {
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let check = rig.trigger.check
        XCTAssertNotNil(check, "an opening, unlocked, starts a check")
        await check?.value
    }

    // MARK: - P6: the opening

    func testOpening_startsOneBackupAfterTheDelay_andRecordsTodayAsTheLastAttempt() async throws {
        let rig = try makeRig(holdDelay: true)
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let reached = await yieldUntil { rig.delay.isHolding || rig.write.calls > 0 }
        XCTAssertTrue(reached, "the opening reached its delay (or wrote)")
        XCTAssertEqual(rig.write.calls, 0, "no backup before the delay ends")
        XCTAssertNil(rig.attemptDay, "no attempt recorded before the delay ends")
        XCTAssertEqual(rig.delay.asked, [AutoBackupTrigger.delay], "the delay was asked once")
        XCTAssertEqual(AutoBackupTrigger.delay, .seconds(5), "the delay is 5 seconds")

        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        XCTAssertEqual(rig.delay.asked.count, 1, "a second .active in the same period starts no second delay")

        let check = rig.trigger.check
        XCTAssertNotNil(check)
        rig.delay.release()
        await check?.value
        XCTAssertEqual(rig.write.calls, 1, "exactly one backup after the delay")
        XCTAssertEqual(rig.attemptDay, "2026-03-10", "today recorded as the day of the last automatic attempt")
    }

    func testOpening_leavingTheForegroundOrLockingDuringTheDelay_startsNoBackup() async throws {
        let drops: [(String, @MainActor (Rig) -> Void)] = [
            ("inactive", { $0.trigger.scenePhaseChanged(.inactive, context: $0.context) }),
            ("background", { $0.trigger.scenePhaseChanged(.background, context: $0.context) }),
            ("locked", { rig in
                rig.world.isLocked = true
                rig.trigger.lockChanged(context: rig.context)
            }),
        ]
        for (name, drop) in drops {
            let rig = try makeRig(holdDelay: true)
            rig.trigger.scenePhaseChanged(.active, context: rig.context)
            let holding = await yieldUntil { rig.delay.isHolding }
            XCTAssertTrue(holding, "\(name): the delay holds")
            let check = rig.trigger.check
            XCTAssertNotNil(check, "\(name): a check is pending")

            drop(rig)
            XCTAssertNil(rig.trigger.check, "\(name): the check is dropped")
            rig.delay.release()
            await check?.value
            XCTAssertEqual(rig.write.calls, 0, "\(name): no backup")
            XCTAssertEqual(rig.copy.readings, 0, "\(name): the dropped check read nothing from iCloud")
            XCTAssertNil(rig.attemptDay, "\(name): no attempt recorded")
        }
    }

    func testOpening_whileTheLockShows_theDelayStartsOnlyOnceUnlocked() async throws {
        let rig = try makeRig(holdDelay: true)
        rig.world.isLocked = true
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        XCTAssertNil(rig.trigger.check, "with the lock showing, no check starts")
        let asked = await yieldUntil { !rig.delay.asked.isEmpty }
        XCTAssertFalse(asked, "with the lock showing, the delay is never asked")

        rig.world.isLocked = false
        rig.trigger.lockChanged(context: rig.context)
        let holding = await yieldUntil { rig.delay.isHolding }
        XCTAssertTrue(holding, "unlocked while active, the delay starts")
        XCTAssertEqual(rig.delay.asked.count, 1, "the delay was asked once")
        let check = rig.trigger.check
        XCTAssertNotNil(check)
        rig.delay.release()
        await check?.value
        XCTAssertEqual(rig.write.calls, 1, "exactly one backup")
    }

    func testSecondOpening_whileABackupRuns_startsNoSecondBackup_andRecordsNoAttempt() async throws {
        let rig = try makeRig(holdDelay: false, holdWrite: true)
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let first = rig.trigger.check
        XCTAssertNotNil(first)
        let writing = await yieldUntil { rig.write.isHolding }
        XCTAssertTrue(writing, "the first opening's backup is being written")
        XCTAssertEqual(rig.attemptDay, "2026-03-10", "the first attempt is recorded on day D")

        rig.world.now = noon(plusDays: 1)
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let second = rig.trigger.check
        XCTAssertNotNil(second, "the second opening starts its own check")
        await second?.value
        XCTAssertEqual(rig.write.calls, 1, "a second opening while a backup runs starts no second backup")
        XCTAssertEqual(rig.attemptDay, "2026-03-10", "and records no attempt: the day is still D")

        rig.write.release()
        await first?.value
        XCTAssertEqual(rig.write.calls, 1)
    }

    func testOpening_readsNothingFromICloud_whileTheSwitchIsOffOrSignedOut() async throws {
        let switchOff = try makeRig(holdDelay: false, switchOn: false)
        await openAndAwait(switchOff)
        XCTAssertEqual(switchOff.copy.readings, 0, "switch off: iCloud is not asked")
        XCTAssertEqual(switchOff.write.calls, 0, "switch off: no backup")
        XCTAssertNil(switchOff.attemptDay, "switch off: no attempt recorded")

        let signedOut = try makeRig(holdDelay: false)
        signedOut.world.isSignedIn = false
        await openAndAwait(signedOut)
        XCTAssertEqual(signedOut.copy.readings, 0, "signed out: iCloud is not asked")
        XCTAssertEqual(signedOut.write.calls, 0, "signed out: no backup")
        XCTAssertNil(signedOut.attemptDay, "signed out: no attempt recorded")
    }

    // MARK: - P7: the switch turned on

    func testSwitchTurnedOn_startsOneBackupAtOnceWhenDue_andNoneWhenNotDue() async throws {
        let due = try makeRig(holdDelay: false)
        await due.trigger.switchTurnedOn(context: due.context)
        XCTAssertEqual(due.write.calls, 1, "due: one backup at once")
        XCTAssertTrue(due.delay.asked.isEmpty, "due: no delay")
        XCTAssertEqual(due.attemptDay, "2026-03-10", "due: the attempt is recorded")

        // The same store (one finished session) and the switch on, with a fully uploaded copy made today.
        let notDue = try makeRig(holdDelay: false, context: due.context, sessions: [])
        notDue.copy.copy = .present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: nil,
                                                       failure: nil, madeAt: noon().addingTimeInterval(-3_600)))
        await notDue.trigger.switchTurnedOn(context: notDue.context)
        XCTAssertEqual(notDue.write.calls, 0, "not due: no backup")
        XCTAssertNil(notDue.attemptDay, "not due: no attempt recorded")
        XCTAssertTrue(notDue.delay.asked.isEmpty, "not due: no delay")
    }

    // MARK: - P11: the empty-FitLog guard

    func testEmptyStore_noAutomaticBackupFromTheOpeningOrTheSwitch_oneWorkoutStartsOne_andATapStillWrites() async throws {
        let rig = try makeRig(holdDelay: false, sessions: [])
        let reporter = ErrorReporter.shared
        let tokenBefore = reporter.token
        let messageBefore = reporter.message
        let stateBefore = rig.model.state

        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 0, "an empty store: the opening starts no backup")
        await rig.trigger.switchTurnedOn(context: rig.context)
        XCTAssertEqual(rig.write.calls, 0, "an empty store: turning the switch on starts no backup")
        XCTAssertNil(rig.attemptDay, "an empty store: no attempt recorded")
        XCTAssertEqual(reporter.token, tokenBefore, "no toast")
        XCTAssertEqual(reporter.message, messageBefore, "the toast's message untouched")
        XCTAssertEqual(rig.model.state, stateBefore, "the row is unchanged")

        try addSession("finished", to: rig.context)
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 1, "one finished workout in the store: the opening starts one backup")

        // The tap is not guarded: a fresh model over a fresh, empty store still writes.
        let emptyContext = try makeContext()
        let tapWrite = CountedWrite(holds: false)
        let tapModel = ICloudBackupRowModel(seams: .init(
            status: { .absent },
            sleep: { _ in },
            defaults: makeTestDefaults(),
            settings: makeTestDefaults(),
            write: { _, _ in await tapWrite.write() }))
        _ = await tapModel.backUp(context: emptyContext)
        XCTAssertEqual(tapWrite.calls, 1, "a tap on Back Up to iCloud with an empty store still writes")
    }

    func testWorkoutDeletedDuringTheDelay_startsNoBackup_theStoreIsReadJustBeforeTheStart() async throws {
        let rig = try makeRig(holdDelay: true, sessions: [])
        let session = try addSession("finished", to: rig.context)
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let holding = await yieldUntil { rig.delay.isHolding }
        XCTAssertTrue(holding, "the delay holds")
        let check = rig.trigger.check
        XCTAssertNotNil(check)

        rig.context.delete(session)
        try rig.context.save()
        rig.delay.release()
        await check?.value
        XCTAssertEqual(rig.write.calls, 0, "the store is empty when the delay ends: no backup")
        XCTAssertNil(rig.attemptDay, "no attempt recorded")
    }

    // MARK: - A Restore from iCloud in progress

    func testRestoreFromICloudInProgress_startsNoBackup_untilItEnds() async throws {
        let rig = try makeRig(holdDelay: false)
        rig.trigger.restoreBegan()
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 0, "a Restore from iCloud in progress: the opening starts no backup")
        await rig.trigger.switchTurnedOn(context: rig.context)
        XCTAssertEqual(rig.write.calls, 0, "a Restore from iCloud in progress: turning the switch on starts no backup")
        XCTAssertNil(rig.attemptDay, "a Restore from iCloud in progress: no attempt recorded")

        rig.trigger.restoreEnded()
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 1, "the restore ended: the next opening starts one backup")
        XCTAssertEqual(rig.attemptDay, "2026-03-10", "and records today as the last attempt")
    }

    func testTwoRestoresFromICloud_oneEnding_startsNoBackup_untilBothHaveEnded() async throws {
        let rig = try makeRig(holdDelay: false)
        rig.trigger.restoreBegan()
        rig.trigger.restoreBegan()
        rig.trigger.restoreEnded()
        XCTAssertTrue(rig.trigger.restoreInProgress, "two restores began, one ended: a restore is still in progress")
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 0, "one restore still in progress: the opening starts no backup")
        await rig.trigger.switchTurnedOn(context: rig.context)
        XCTAssertEqual(rig.write.calls, 0, "one restore still in progress: turning the switch on starts no backup")
        XCTAssertNil(rig.attemptDay, "one restore still in progress: no attempt recorded")

        rig.trigger.restoreEnded()
        XCTAssertFalse(rig.trigger.restoreInProgress, "both restores ended: none in progress")
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 1, "both restores ended: the next opening starts one backup")
        XCTAssertEqual(rig.attemptDay, "2026-03-10", "and records today as the last attempt")

        // The count never goes below zero: an extra end, then one beginning, holds the schedule back again.
        rig.trigger.restoreEnded()
        rig.trigger.restoreBegan()
        XCTAssertTrue(rig.trigger.restoreInProgress, "an extra end did not go below zero: one beginning is in progress")
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 1, "a restore in progress after an extra end: still exactly one backup")
    }

    func testRestoreFromICloudBegunDuringTheDelay_startsNoBackup_theHoldIsReadJustBeforeTheStart() async throws {
        let rig = try makeRig(holdDelay: true)
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let holding = await yieldUntil { rig.delay.isHolding }
        XCTAssertTrue(holding, "the delay holds")
        let check = rig.trigger.check
        XCTAssertNotNil(check)
        rig.trigger.restoreBegan()
        rig.delay.release()
        await check?.value
        XCTAssertEqual(rig.write.calls, 0, "a restore begun during the delay: no backup")
        XCTAssertNil(rig.attemptDay, "a restore begun during the delay: no attempt recorded")

        rig.trigger.restoreEnded()
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        rig.trigger.scenePhaseChanged(.active, context: rig.context)
        let holdingAgain = await yieldUntil { rig.delay.isHolding }
        XCTAssertTrue(holdingAgain, "the next opening's delay holds")
        let next = rig.trigger.check
        XCTAssertNotNil(next)
        rig.delay.release()
        await next?.value
        XCTAssertEqual(rig.write.calls, 1, "the restore ended: the next opening starts one backup")
        XCTAssertEqual(rig.attemptDay, "2026-03-10", "and records today as the last attempt")
    }

    // MARK: - A workout in progress

    func testWorkoutInProgress_startsNoBackup_untilItIsFinished() async throws {
        let rig = try makeRig(holdDelay: false, sessions: ["finished"])
        let active = try addSession("active", to: rig.context)
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 0, "a workout in progress: no backup")

        active.status = "finished"
        try rig.context.save()
        rig.trigger.scenePhaseChanged(.inactive, context: rig.context)
        await openAndAwait(rig)
        XCTAssertEqual(rig.write.calls, 1, "the workout finished: the next opening starts one backup")
    }
}
