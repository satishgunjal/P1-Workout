import XCTest
@testable import FitLog

/// The Settings main screen's row values (the Backup and Restore row's among them), Health footnote line and version
/// line, the Coach screen's memory count, and the Backup and Restore screen's "Undo Last Restore" value and Back Up
/// footnote, `SettingsRowValues`
/// (docs/features/settings-export.md, "The Settings screen"). Pure functions: no UserDefaults and no store are touched
/// ((ga)). Every value is compared exactly.
@MainActor
final class SettingsRowValuesTests: XCTestCase {

    func testCount_zeroIsNone_oneAndThreeAreTheirNumbers() {
        XCTAssertEqual(SettingsRowValues.count(0), "None")
        XCTAssertEqual(SettingsRowValues.count(1), "1")
        XCTAssertEqual(SettingsRowValues.count(3), "3")
    }

    func testMemoryFacts_zeroIsNone_oneIsOneFact_andThreeIsThreeFacts() {
        XCTAssertEqual(SettingsRowValues.memoryFacts(0), "None")
        XCTAssertEqual(SettingsRowValues.memoryFacts(1), "1 fact")
        XCTAssertEqual(SettingsRowValues.memoryFacts(3), "3 facts")
    }

    func testBodyWeight_noWeighInIsNone_and80KgReads176Point5Lbs() {
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: nil, unit: "lbs"), "None")
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: nil, unit: "kg"), "None")
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: 80, unit: "lbs"), "176.5 lbs")
        XCTAssertEqual(SettingsRowValues.bodyWeight(latestKg: 80, unit: "kg"), "80 kg")
    }

    func testCoachSpend_pausedAtAZeroLimit_limitReachedAtOrOverIt_elseSpentOfLimit() {
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 0, cap: 0)), "Paused")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 5, cap: 0)), "Paused")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 10, cap: 10)), "Limit reached")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 12.5, cap: 10)), "Limit reached")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 0.19, cap: 10)), "$0.19 of $10")
        XCTAssertEqual(SettingsRowValues.coachSpend(summary(estimate: 9.99, cap: 10)), "$9.99 of $10")
    }

    func testHealth_eachStatesValue_andOnlyConnectedNotConnectedAndOffAreTappable() {
        XCTAssertEqual(SettingsRowValues.health(.connected),
                       SettingsRowValues.HealthRow(value: "Connected", isTappable: true))
        XCTAssertEqual(SettingsRowValues.health(.notConnected),
                       SettingsRowValues.HealthRow(value: "Not Connected", isTappable: true))
        XCTAssertEqual(SettingsRowValues.health(.accessOff),
                       SettingsRowValues.HealthRow(value: "Off", isTappable: true))
        XCTAssertEqual(SettingsRowValues.health(.unavailable),
                       SettingsRowValues.HealthRow(value: "Unavailable", isTappable: false))
        XCTAssertEqual(SettingsRowValues.health(.loading),
                       SettingsRowValues.HealthRow(value: "Reading\u{2026}", isTappable: false))
    }

    func testHealthFootnote_eachStatesLine_andNoneWhileReading() {
        XCTAssertEqual(SettingsRowValues.healthFootnote(.notConnected), "Read sleep, HRV, and heart rate for readiness.")
        XCTAssertEqual(SettingsRowValues.healthFootnote(.connected), "Used for readiness.")
        XCTAssertEqual(SettingsRowValues.healthFootnote(.accessOff), HealthCopy.accessOffGuidance)
        XCTAssertEqual(SettingsRowValues.healthFootnote(.unavailable), "Apple Health isn't available on this device.")
        XCTAssertNil(SettingsRowValues.healthFootnote(.loading))
    }

    func testUndoLastRestore_noSafetyCopyIsNoneYetAndNotTappable_aCopyReadsItsDateAndTimeAndIsTappable() {
        XCTAssertEqual(SettingsRowValues.undoLastRestore(latest: nil),
                       SettingsRowValues.UndoRow(value: "None yet", isTappable: false))

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let row = SettingsRowValues.undoLastRestore(latest: date)
        XCTAssertTrue(row.isTappable, "a safety copy makes the row tappable")
        XCTAssertEqual(row.value, formatter.string(from: date), "its date and time, medium date and short time")
        XCTAssertNotEqual(row.value, "None yet")
    }

    func testVersionLine_isBuiltFromTheBundlesTwoFields() {
        let info: [String: Any] = ["CFBundleShortVersionString": "1.4", "CFBundleVersion": "27"]
        XCTAssertEqual(SettingsRowValues.versionLine(info: info), "Priority One Workout 1.4 (27)")
    }

    // MARK: - The main screen's Backup and Restore row

    private let backupLocale = Locale(identifier: "en_US")
    private var backupCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? calendar.timeZone
        return calendar
    }

    /// A moment in March 2011 in `backupCalendar`.
    private func march(_ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(backupCalendar.date(from: DateComponents(year: 2011, month: 3, day: day, hour: hour, minute: minute)))
    }

    private func backup(_ state: ICloudBackupRow.State, now: Date) -> SettingsRowValues.BackupRow? {
        SettingsRowValues.backup(state, now: now, calendar: backupCalendar, locale: backupLocale)
    }

    func testBackup_eachStatesValue_todayYesterdayAndTheShortDate_neverAPercentage() throws {
        let now = try march(15, 20, 30)
        XCTAssertEqual(backup(.checking, now: now), .text("Checking\u{2026}"), "before the first reading")
        XCTAssertEqual(backup(.iCloudOff, now: now), .text("iCloud Off"), "signed out")
        XCTAssertEqual(backup(.unavailable, now: now), .text("Unavailable"), "no usable answer")
        XCTAssertEqual(backup(.preparing, now: now), .text("Preparing\u{2026}"), "a backup being built")
        XCTAssertEqual(backup(.backedUp(try march(15, 9, 41)), now: now), .text("Today"), "the tick: the copy's date")
        XCTAssertEqual(backup(.uploading(percent: nil), now: now), .text("Uploading…"))
        XCTAssertEqual(backup(.uploading(percent: 40), now: now), .text("Uploading…"), "never a percentage")
        XCTAssertEqual(backup(.waiting, now: now), .text("Waiting to upload"))
        XCTAssertEqual(backup(.notBackedUp, now: now), .text("Not backed up yet"))
        XCTAssertEqual(backup(.failed(.iCloudFull), now: now), .warning("iCloud Full"),
                       "iCloud full: words, not the mark")
        XCTAssertEqual(backup(.failed(.upload), now: now), .failed)
        XCTAssertEqual(backup(.failed(.couldNotBackUp), now: now), .failed)
        let justAfterMidnight = try march(15, 0, 5)
        let lateYesterday = try march(14, 23, 50)
        let twoDaysAgo = try march(13, 12, 0)
        let fiveDaysAgo = try march(10, 21, 41)
        XCTAssertEqual(backup(.lastBackedUp(justAfterMidnight), now: now), .text("Today"))
        XCTAssertEqual(backup(.lastBackedUp(lateYesterday), now: now), .text("Yesterday"))
        XCTAssertEqual(backup(.lastBackedUp(twoDaysAgo), now: now), .text("Mar 13"))
        XCTAssertEqual(backup(.lastBackedUp(fiveDaysAgo), now: now), .text("Mar 10"))

        // Yesterday is a calendar day: 20 minutes earlier, across midnight.
        let justAfterMidnightNow = try march(15, 0, 10)
        XCTAssertEqual(backup(.lastBackedUp(lateYesterday), now: justAfterMidnightNow), .text("Yesterday"))

        XCTAssertEqual(SettingsRowValues.backupFailedMark, "!")
        XCTAssertEqual(SettingsRowValues.backupFailedLabel, "Last backup failed")
    }

    /// P1: while a backup is being built the row reads "Preparing…" — the last character the ellipsis U+2026.
    func testBackup_whileABackupIsBuilt_readsPreparingWithTheEllipsis() throws {
        let now = try march(15, 20, 30)
        XCTAssertEqual(backup(.preparing, now: now), .text("Preparing\u{2026}"))
        XCTAssertNotEqual(backup(.preparing, now: now), .text("Preparing..."), "the ellipsis, not three full stops")
        XCTAssertNotEqual(backup(.preparing, now: now), .text("Uploading\u{2026}"))
    }

    /// P2: during the tick the row reads the copy's own date — exactly what `.lastBackedUp` with the same date reads,
    /// never "Backed up" and never no value.
    func testBackup_duringTheTick_isTheCopysOwnDate_exactlyAsLastBackedUp() throws {
        let now = try march(15, 20, 30)
        let justAfterMidnight = try march(15, 0, 5)
        let lateYesterday = try march(14, 23, 50)
        let twoDaysAgo = try march(13, 12, 0)
        let fiveDaysAgo = try march(10, 21, 41)
        XCTAssertEqual(backup(.backedUp(justAfterMidnight), now: now), .text("Today"))
        XCTAssertEqual(backup(.backedUp(lateYesterday), now: now), .text("Yesterday"))
        XCTAssertEqual(backup(.backedUp(twoDaysAgo), now: now), .text("Mar 13"))
        XCTAssertEqual(backup(.backedUp(fiveDaysAgo), now: now), .text("Mar 10"))

        // Yesterday is a calendar day: 20 minutes earlier, across midnight.
        let justAfterMidnightNow = try march(15, 0, 10)
        XCTAssertEqual(backup(.backedUp(lateYesterday), now: justAfterMidnightNow), .text("Yesterday"))

        for date in [justAfterMidnight, lateYesterday, twoDaysAgo, fiveDaysAgo] {
            let tick = backup(.backedUp(date), now: now)
            XCTAssertNotNil(tick, "\(date): the tick has a value")
            XCTAssertEqual(tick, backup(.lastBackedUp(date), now: now), "\(date): the same value as the copy's date")
            XCTAssertNotEqual(tick, .text("Backed up"), "\(date): never the status line's tick text")
        }
    }

    func testBackup_throughTheRowsModel_followsTheICloudCopy_andARememberedFailureIsTheMark() async throws {
        let now = try march(15, 20, 30)
        let madeAt = try march(15, 9, 41)
        let defaults = makeTestDefaults()
        var copy: ICloudCopy = .unavailable
        let model = ICloudBackupRowModel(seams: .init(status: { copy }, sleep: { _ in }, defaults: defaults,
                                                      settings: makeTestDefaults(), write: { _, _ in }))

        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Unavailable"), "no usable answer from iCloud")

        copy = .absent
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Not backed up yet"))

        copy = .present(ICloudUploadStatus(isUploaded: false, isUploading: false, percentUploaded: nil,
                                           failure: nil, madeAt: madeAt))
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Waiting to upload"))

        copy = .present(ICloudUploadStatus(isUploaded: false, isUploading: true, percentUploaded: 40,
                                           failure: nil, madeAt: madeAt))
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Uploading…"))

        copy = .present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: nil,
                                           failure: nil, madeAt: madeAt))
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Today"))

        // A remembered failure shows while the copy is not fully uploaded.
        copy = .present(ICloudUploadStatus(isUploaded: false, isUploading: false, percentUploaded: nil,
                                           failure: nil, madeAt: madeAt))
        defaults.set(ICloudBackupFailure.upload.rawValue, forKey: ICloudBackupRowModel.failureKey)
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .failed)

        // Once iOS reports the copy fully uploaded, the remembered upload failure clears and the date shows.
        copy = .present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: nil,
                                           failure: nil, madeAt: madeAt))
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Today"))
        XCTAssertNil(defaults.object(forKey: ICloudBackupRowModel.failureKey))

        // No usable answer still reads "Unavailable" — never the mark — even with a failure remembered.
        defaults.set(ICloudBackupFailure.upload.rawValue, forKey: ICloudBackupRowModel.failureKey)
        copy = .unavailable
        await model.refresh()
        XCTAssertEqual(backup(model.state, now: now), .text("Unavailable"))
    }

    // MARK: - The Back Up footnote

    func testBackUpFootnote_endsWithTheAutomaticBackupSentence_onlyWhileTheSwitchIsOn() {
        let base = "iCloud keeps your latest backup. Export saves a copy wherever you choose — "
            + "use it if iCloud is full or off. Voice recordings make a backup larger."
        let signIn = "Sign into iCloud to back up or restore. "
        let automatic = " Priority One Workout backs up when you open it, once your last backup is older than this — "
            + "never during a workout."

        XCTAssertEqual(SettingsRowValues.backUpFootnote(iCloudAvailable: true, automaticBackup: false), base)
        XCTAssertEqual(SettingsRowValues.backUpFootnote(iCloudAvailable: true, automaticBackup: true), base + automatic)
        XCTAssertEqual(SettingsRowValues.backUpFootnote(iCloudAvailable: false, automaticBackup: false), signIn + base)
        XCTAssertEqual(SettingsRowValues.backUpFootnote(iCloudAvailable: false, automaticBackup: true),
                       signIn + base + automatic)
    }

    // MARK: - Helpers

    /// A spend summary with `estimate` spent against `cap`, both in USD; the other figures don't affect the row.
    private func summary(estimate: Double, cap: Double) -> AgentSpendSummary {
        AgentSpendSummary(periodStart: Date(timeIntervalSince1970: 0), resetsAt: Date(timeIntervalSince1970: 86_400),
                          turnCount: 0, inputTokens: 0, outputTokens: 0, reasoningTokens: 0,
                          estimatedUSD: estimate, capUSD: cap)
    }
}
