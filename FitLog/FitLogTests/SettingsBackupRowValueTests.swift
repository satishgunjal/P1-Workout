import XCTest
@testable import FitLog

/// The main Settings screen's Backup and Restore row always has a value (docs/features/settings-export.md, "The Settings
/// screen"): the three grey values "iCloud Off" (signed out), "Checking…" (signed in, before the first reading) and
/// "Unavailable" (signed in, no usable answer) — from `SettingsRowValues.backup` directly, and through the row's model,
/// `ICloudBackupRowModel`, with a remembered failure of each kind never shown in those states; and the iCloud-full
/// failure's orange "iCloud Full" (the other failures keep the "!"), directly and through the model — remembered, kept
/// across a relaunch, ended by the next backup's start or a fully uploaded reading. The model is driven by a
/// fake status and a sleep that returns at once; every model gets its own UserDefaults suite (`makeTestDefaults()`),
/// never `UserDefaults.standard`, and nothing touches iCloud. Every value is compared exactly.
@MainActor
final class SettingsBackupRowValueTests: XCTestCase {

    private let locale = Locale(identifier: "en_US")
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? calendar.timeZone
        return calendar
    }

    /// Every kind of remembered failure.
    private let failures: [ICloudBackupFailure] = [.iCloudFull, .upload, .couldNotBackUp]

    private func value(_ state: ICloudBackupRow.State, now: Date) -> SettingsRowValues.BackupRow {
        SettingsRowValues.backup(state, now: now, calendar: calendar, locale: locale)
    }

    /// A moment in March 2011 in `calendar`.
    private func march(_ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2011, month: 3, day: day, hour: hour, minute: minute)))
    }

    /// A model over a status seam that answers `copy` and counts its calls, with `isSignedIn` answering `signedIn`.
    private func makeModel(signedIn: Bool, copy: ICloudCopy, defaults: UserDefaults,
                           readings: ReadingCount) -> ICloudBackupRowModel {
        ICloudBackupRowModel(seams: .init(status: { readings.calls += 1; return copy }, sleep: { _ in },
                                          defaults: defaults, settings: makeTestDefaults(), write: { _, _ in },
                                          isSignedIn: { signedIn }))
    }

    @MainActor private final class ReadingCount {
        var calls = 0
    }

    // MARK: - P5: the three grey values, exactly

    func testBackup_theThreeGreyValues_iCloudOff_checkingWithTheEllipsis_andUnavailable_exactly() throws {
        let now = try march(15, 20, 30)
        let off = value(.iCloudOff, now: now)
        let checking = value(.checking, now: now)
        let unavailable = value(.unavailable, now: now)

        XCTAssertEqual(off, .text("iCloud Off"))
        XCTAssertEqual(checking, .text("Checking\u{2026}"))
        XCTAssertEqual(unavailable, .text("Unavailable"))

        for row in [off, checking, unavailable] {
            XCTAssertNotEqual(row, .text("iCloud off"), "\(row): not 'iCloud off'")
            XCTAssertNotEqual(row, .text("Checking..."), "\(row): not three full stops")
            XCTAssertNotEqual(row, .text("Not Available"), "\(row): not 'Not Available'")
            XCTAssertNotEqual(row, .failed, "\(row): text, never the mark")
        }

        guard case .text(let checkingText) = checking else {
            return XCTFail("before the first reading: a text value — got \(checking)")
        }
        XCTAssertEqual(checkingText.unicodeScalars.last?.value, 0x2026, "the last character is the ellipsis U+2026")
        XCTAssertEqual(checkingText.count, 9, "\"Checking\" and one ellipsis character")
    }

    // MARK: - P6: through the model

    func testThroughTheModel_signedOut_isICloudOff_beforeAndAfterARefresh_evenWithARememberedFailure() async throws {
        let now = try march(15, 20, 30)
        let madeAt = try march(15, 9, 41)
        let uploaded = ICloudCopy.present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: nil,
                                                             failure: nil, madeAt: madeAt))

        // Nothing remembered.
        let readings = ReadingCount()
        let model = makeModel(signedIn: false, copy: uploaded, defaults: makeTestDefaults(), readings: readings)
        XCTAssertEqual(value(model.state, now: now), .text("iCloud Off"), "signed out: before any reading")
        await model.refresh()
        XCTAssertEqual(value(model.state, now: now), .text("iCloud Off"), "signed out: after a refresh")
        XCTAssertEqual(readings.calls, 0, "signed out: no reading")

        // Each kind of remembered failure, stored before the model is built.
        for failure in failures {
            let defaults = makeTestDefaults()
            defaults.set(failure.rawValue, forKey: ICloudBackupRowModel.failureKey)
            let counted = ReadingCount()
            let signedOut = makeModel(signedIn: false, copy: uploaded, defaults: defaults, readings: counted)
            XCTAssertEqual(value(signedOut.state, now: now), .text("iCloud Off"), "\(failure): before any reading")
            XCTAssertNotEqual(value(signedOut.state, now: now), .failed, "\(failure): never the mark")
            XCTAssertNotEqual(value(signedOut.state, now: now), .warning("iCloud Full"),
                              "\(failure): never 'iCloud Full'")
            await signedOut.refresh()
            XCTAssertEqual(value(signedOut.state, now: now), .text("iCloud Off"), "\(failure): after a refresh")
            XCTAssertNotEqual(value(signedOut.state, now: now), .failed, "\(failure): never the mark")
            XCTAssertNotEqual(value(signedOut.state, now: now), .warning("iCloud Full"),
                              "\(failure): never 'iCloud Full'")
            XCTAssertEqual(counted.calls, 0, "\(failure): signed out, no reading")
        }
    }

    func testThroughTheModel_signedIn_isCheckingBeforeTheFirstReading_thenTheReadingsValue() async throws {
        let madeAt = try march(15, 9, 41)
        let now = try march(15, 20, 30)

        // No copy.
        let none = makeModel(signedIn: true, copy: .absent, defaults: makeTestDefaults(), readings: ReadingCount())
        XCTAssertEqual(value(none.state, now: now), .text("Checking\u{2026}"), "signed in: before the first reading")
        await none.refresh()
        XCTAssertEqual(value(none.state, now: now), .text("Not backed up yet"), "no copy: the reading's value")

        // A fully uploaded copy, made on `now`'s day.
        let uploaded = ICloudCopy.present(ICloudUploadStatus(isUploaded: true, isUploading: false, percentUploaded: nil,
                                                             failure: nil, madeAt: madeAt))
        let copy = makeModel(signedIn: true, copy: uploaded, defaults: makeTestDefaults(), readings: ReadingCount())
        XCTAssertEqual(value(copy.state, now: now), .text("Checking\u{2026}"), "signed in: before the first reading")
        await copy.refresh()
        XCTAssertEqual(value(copy.state, now: now), .text("Today"), "a fully uploaded copy: its date")
    }

    func testThroughTheModel_signedInWithNoUsableAnswer_isUnavailable_evenWithEachRememberedFailure() async throws {
        let now = try march(15, 20, 30)

        // Nothing remembered.
        let readings = ReadingCount()
        let model = makeModel(signedIn: true, copy: .unavailable, defaults: makeTestDefaults(), readings: readings)
        await model.refresh()
        XCTAssertEqual(value(model.state, now: now), .text("Unavailable"), "signed in, no usable answer")
        XCTAssertEqual(readings.calls, 1, "one reading")

        // Each kind of remembered failure.
        for failure in failures {
            let defaults = makeTestDefaults()
            defaults.set(failure.rawValue, forKey: ICloudBackupRowModel.failureKey)
            let unusable = makeModel(signedIn: true, copy: .unavailable, defaults: defaults, readings: ReadingCount())
            await unusable.refresh()
            let row = value(unusable.state, now: now)
            XCTAssertEqual(row, .text("Unavailable"), "\(failure): no usable answer")
            XCTAssertNotEqual(row, .failed, "\(failure): never the mark")
            XCTAssertNotEqual(row, .text("iCloud Full"), "\(failure): never 'iCloud Full'")
            XCTAssertNotEqual(row, .warning("iCloud Full"), "\(failure): never 'iCloud Full'")
            XCTAssertEqual(defaults.string(forKey: ICloudBackupRowModel.failureKey), failure.rawValue,
                           "\(failure): still remembered")
        }
    }

    // MARK: - P10: iCloud full reads "iCloud Full"; the other failures keep the mark

    func testBackup_iCloudFull_isTheWarningICloudFull_exactly_andTheOtherFailuresKeepTheMark() throws {
        let now = try march(15, 20, 30)
        let full = value(.failed(.iCloudFull), now: now)
        XCTAssertEqual(full, .warning("iCloud Full"))
        XCTAssertNotEqual(full, .failed, "iCloud full: never the mark")
        XCTAssertNotEqual(full, .warning("iCloud full"), "a capital F")
        XCTAssertNotEqual(full, .warning("iCloud is full"))
        XCTAssertNotEqual(full, .text("iCloud Full"), "in orange, not the secondary colour")

        for failure in [ICloudBackupFailure.upload, .couldNotBackUp] {
            let row = value(.failed(failure), now: now)
            XCTAssertEqual(row, .failed, "\(failure): the mark")
            XCTAssertNotEqual(row, .warning("iCloud Full"), "\(failure): never 'iCloud Full'")
        }

        XCTAssertEqual(SettingsRowValues.backupFailedMark, "!")
        XCTAssertEqual(SettingsRowValues.backupFailedLabel, "Last backup failed")
    }

    // MARK: - P11: through the model, "iCloud Full" comes and goes as the failure does

    /// The copy the status seam answers, changed by the test between readings.
    @MainActor private final class CopyBox {
        var copy: ICloudCopy
        init(_ copy: ICloudCopy) { self.copy = copy }
    }

    /// A model signed in by the seam's default, over `box`'s copy, with a sleep that returns at once.
    private func makeSignedInModel(box: CopyBox, defaults: UserDefaults) -> ICloudBackupRowModel {
        ICloudBackupRowModel(seams: .init(status: { box.copy }, sleep: { _ in }, defaults: defaults,
                                          settings: makeTestDefaults(), write: { _, _ in }))
    }

    private func copy(uploaded: Bool, failure: ICloudBackupFailure?, madeAt: Date) -> ICloudCopy {
        .present(ICloudUploadStatus(isUploaded: uploaded, isUploading: false, percentUploaded: nil,
                                    failure: failure, madeAt: madeAt))
    }

    func testThroughTheModel_iCloudFull_isRemembered_outlivesARelaunch_andTheNextBackupsStartIsPreparing() async throws {
        let now = try march(15, 20, 30)
        let madeAt = try march(15, 9, 41)
        let defaults = makeTestDefaults()
        let key = ICloudBackupRowModel.failureKey

        // A reading of a copy not fully uploaded that carries iCloud full.
        let box = CopyBox(copy(uploaded: false, failure: .iCloudFull, madeAt: madeAt))
        let first = makeSignedInModel(box: box, defaults: defaults)
        await first.refresh()
        XCTAssertEqual(value(first.state, now: now), .warning("iCloud Full"), "the reading's iCloud-full failure")
        XCTAssertEqual(defaults.string(forKey: key), ICloudBackupFailure.iCloudFull.rawValue, "remembered")

        // A relaunch: a new model on the same defaults, whose first reading carries no failure.
        let relaunchBox = CopyBox(copy(uploaded: false, failure: nil, madeAt: madeAt))
        let relaunched = makeSignedInModel(box: relaunchBox, defaults: defaults)
        await relaunched.refresh()
        XCTAssertEqual(value(relaunched.state, now: now), .warning("iCloud Full"),
                       "after a relaunch's first reading, still iCloud full")

        // The next backup's start.
        var inside: SettingsRowValues.BackupRow?
        let alert = await relaunched.backUp { inside = self.value(relaunched.state, now: now) }
        XCTAssertNil(alert)
        XCTAssertEqual(inside, .text("Preparing\u{2026}"), "during the write: Preparing…")
        XCTAssertNotEqual(inside, .warning("iCloud Full"), "the next backup's start ends iCloud full")
        XCTAssertNil(defaults.object(forKey: key), "the next backup's start cleared the remembered failure")
        XCTAssertNotEqual(value(relaunched.state, now: now), .warning("iCloud Full"), "and it does not come back")
    }

    func testThroughTheModel_iCloudFullRemembered_aFullyUploadedReading_isTheCopysDate_andClearsIt() async throws {
        let now = try march(15, 20, 30)
        let madeAt = try march(15, 9, 41)
        let defaults = makeTestDefaults()
        let key = ICloudBackupRowModel.failureKey
        defaults.set(ICloudBackupFailure.iCloudFull.rawValue, forKey: key)

        let box = CopyBox(copy(uploaded: false, failure: nil, madeAt: madeAt))
        let model = makeSignedInModel(box: box, defaults: defaults)
        await model.refresh()
        XCTAssertEqual(value(model.state, now: now), .warning("iCloud Full"), "remembered: iCloud full shows")

        box.copy = copy(uploaded: true, failure: nil, madeAt: madeAt)
        await model.refresh()
        XCTAssertEqual(value(model.state, now: now), .text("Today"), "a fully uploaded copy: its date")
        XCTAssertNotEqual(value(model.state, now: now), .warning("iCloud Full"))
        XCTAssertNil(defaults.object(forKey: key), "the fully uploaded reading cleared iCloud full")
    }
}
