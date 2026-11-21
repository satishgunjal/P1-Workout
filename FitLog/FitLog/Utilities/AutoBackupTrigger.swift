import Foundation
import SwiftData
import SwiftUI

/// The automatic iCloud backup's trigger (docs/features/settings-export.md, "iCloud backup and restore" → "The automatic
/// schedule"). It hangs on the root scene-phase observer in `ContentView` and on the Automatic Backup switch; it gathers
/// the facts, asks `AutoBackupSchedule.shouldBackUp`, and — only when that says yes — records today as the day of the
/// last automatic attempt and starts the app's one backup through `ICloudBackupRowModel.backUpAutomatically`.
///
/// THE OPENING. A "period" is the time FitLog is in the foreground (`.active`) and not locked. Exactly one check per
/// period: when a period starts, `check` becomes a task that waits `delay` (5 seconds, so the opening is never slowed)
/// and then runs the conditions. Ending the period — `.inactive`, `.background`, or the lock showing — drops a pending
/// check: when its wait returns it does nothing at all. A backup that already started is not stopped.
///
/// It raises no alert and no toast, shows no text, and writes nothing but the attempt day. Nothing runs while FitLog is
/// closed: no background task.
@MainActor
final class AutoBackupTrigger {

    /// Everything the trigger reaches outside itself, so a test can drive it with its own clock, delay, lock, sign-in,
    /// preferences and model.
    struct Seams {
        /// The clock.
        var now: @MainActor () -> Date
        var calendar: @MainActor () -> Calendar
        /// The delay before an opening's check.
        var wait: @MainActor (Duration) async -> Void
        /// The Face ID app lock is showing.
        var isLocked: @MainActor () -> Bool
        /// iCloud is signed in.
        var isSignedIn: @MainActor () -> Bool
        /// Where the switch, the frequency and the attempt day live.
        var preferences: UserDefaults
        /// The app's one backup model.
        var model: ICloudBackupRowModel
    }

    /// How long after an opening the check runs.
    static let delay: Duration = .seconds(5)

    /// The app's one trigger. Tests build their own with `init(seams:)` and never touch it.
    static let shared = AutoBackupTrigger(seams: Seams(
        now: { Date() },
        calendar: { .current },
        wait: { duration in try? await Task.sleep(for: duration) },
        isLocked: { AppLock.shared.isLocked },
        isSignedIn: { ICloudBackupRowModel.iCloudIsAvailable },
        // Never `.standard` directly: the store's initializer runs the UI-test reset first.
        preferences: AutoBackupSettings.store,
        model: ICloudBackupRowModel.shared))

    /// The current opening's check — its delay, then the conditions; nil when no period is on or its check was dropped.
    private(set) var check: Task<Void, Never>?

    /// How many Restores from iCloud are being confirmed, downloading or running. The Backup and Restore screen adds one
    /// when the tap on Restore from iCloud shows the confirmation and when its restore starts, and takes one away on
    /// Cancel, after the confirmation's Restore, and when its restore ends — so one ending never releases another's hold.
    private var restoresInProgress = 0

    /// A Restore from iCloud is being confirmed, downloading or running (the count is above zero). Handed to
    /// `AutoBackupSchedule.shouldBackUp`, which starts no automatic backup while it is true.
    var restoreInProgress: Bool { restoresInProgress > 0 }

    /// One more Restore from iCloud is being confirmed, downloading or running.
    func restoreBegan() {
        restoresInProgress += 1
    }

    /// One Restore from iCloud request or restore is over. Never below zero.
    func restoreEnded() {
        restoresInProgress = max(0, restoresInProgress - 1)
    }

    private let seams: Seams
    /// The last scene phase seen was `.active`.
    private var isActive = false
    /// A period is on (active and unlocked).
    private var periodIsOn = false
    /// Bumped at every period's start and end, so a check from an earlier period knows it was dropped.
    private var periodGeneration = 0

    init(seams: Seams) {
        self.seams = seams
    }

    // MARK: - The opening

    /// The root scene-phase observer's report. `.active` while unlocked starts a period (once); `.inactive` or
    /// `.background` ends it.
    func scenePhaseChanged(_ phase: ScenePhase, context: ModelContext) {
        isActive = phase == .active
        updatePeriod(context: context)
    }

    /// The lock showed or went away. Unlocked while active starts a period; the lock showing ends it.
    func lockChanged(context: ModelContext) {
        updatePeriod(context: context)
    }

    private func updatePeriod(context: ModelContext) {
        let shouldBeOn = isActive && !seams.isLocked()
        if shouldBeOn && !periodIsOn {
            periodIsOn = true
            periodGeneration += 1
            let generation = periodGeneration
            check = Task {
                await self.seams.wait(Self.delay)
                guard self.isCurrent(generation) else { return }
                await self.runConditions(context: context, stillWanted: { self.isCurrent(generation) })
            }
        } else if !shouldBeOn && periodIsOn {
            periodIsOn = false
            periodGeneration += 1
            check = nil
        }
    }

    /// The period `generation` is still on.
    private func isCurrent(_ generation: Int) -> Bool {
        periodIsOn && periodGeneration == generation
    }

    // MARK: - The switch

    /// The Automatic Backup switch was turned on: the conditions at once, with no delay.
    func switchTurnedOn(context: ModelContext) async {
        await runConditions(context: context, stillWanted: { true })
    }

    // MARK: - The conditions

    /// In order: (1) the switch off or iCloud signed out → stop, asking iCloud for nothing; (2) one reading of the copy,
    /// then stop if `stillWanted` no longer holds (the opening's period ended); (3) with no suspension point from here to
    /// the start, the store read fresh and every input gathered — `restoreInProgress` among them — and
    /// `AutoBackupSchedule.shouldBackUp` asked; (4) yes →
    /// today's day key recorded as the last attempt, then the app's one backup started.
    private func runConditions(context: ModelContext, stillWanted: () -> Bool) async {
        guard switchIsOn, seams.isSignedIn() else { return }
        let copy = await seams.model.readCopy()
        guard stillWanted() else { return }

        // From here to the start: no suspension point.
        let now = seams.now()
        let calendar = seams.calendar()
        let inputs = AutoBackupSchedule.Inputs(
            now: now,
            calendar: calendar,
            copy: copy,
            rememberedFailure: seams.model.rememberedFailure,
            lastAttemptDay: seams.preferences.string(forKey: UserDefaultsKeys.autoBackupLastAttemptDay),
            frequencyDays: frequencyDays,
            switchOn: switchIsOn,
            signedIn: seams.isSignedIn(),
            workoutInProgress: AutoBackupStore.workoutInProgress(in: context),
            backupRunning: seams.model.isBackingUp,
            restoreInProgress: restoreInProgress,
            holdsAWorkout: AutoBackupStore.holdsAWorkout(in: context))
        guard AutoBackupSchedule.shouldBackUp(inputs) else { return }
        seams.preferences.set(AutoBackupSchedule.dayKey(for: now, calendar: calendar),
                              forKey: UserDefaultsKeys.autoBackupLastAttemptDay)
        await seams.model.backUpAutomatically(context: context)
    }

    /// The switch, absent read as off.
    private var switchIsOn: Bool {
        seams.preferences.bool(forKey: UserDefaultsKeys.autoBackupEnabled)
    }

    /// The frequency in days, absent read as `AutoBackupSettings.defaultFrequencyDays`.
    private var frequencyDays: Int {
        (seams.preferences.object(forKey: UserDefaultsKeys.autoBackupFrequencyDays) as? Int)
            ?? AutoBackupSettings.defaultFrequencyDays
    }
}
