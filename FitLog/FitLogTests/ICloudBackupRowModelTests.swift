import XCTest
@testable import FitLog

/// The Back Up to iCloud row's model, `ICloudBackupRowModel` (docs/features/settings-export.md, "iCloud backup and
/// restore" → "Back up"): the tap's states in order, the failures in the row and remembered, the alerts only for not
/// signed in and unavailable, the date from the iCloud copy, and nothing shown when iCloud is not available. Driven by
/// fake states and a sleep that returns at once; every model gets its own UserDefaults suite (`makeTestDefaults()`),
/// never `UserDefaults.standard`, and nothing touches iCloud.
@MainActor
final class ICloudBackupRowModelTests: XCTestCase {

    private let key = ICloudBackupRowModel.failureKey

    // MARK: - Helpers

    private func present(uploaded: Bool = false, uploading: Bool = false, percent: Double? = nil,
                         failure: ICloudBackupFailure? = nil, madeAt: Date) -> ICloudCopy {
        .present(ICloudUploadStatus(isUploaded: uploaded, isUploading: uploading, percentUploaded: percent,
                                    failure: failure, madeAt: madeAt))
    }

    private func makeModel(defaults: UserDefaults, status: @escaping @MainActor () async -> ICloudCopy,
                           sleep: @escaping @MainActor (Duration) async -> Void = { _ in }) -> ICloudBackupRowModel {
        ICloudBackupRowModel(seams: .init(status: status, sleep: sleep, defaults: defaults))
    }

    private struct WriteFailed: Error {}

    /// A fixed locale, calendar and time zone for the texts.
    private let locale = Locale(identifier: "en_US")
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? TimeZone(secondsFromGMT: 3600) ?? c.timeZone
        return c
    }
    private func text(_ state: ICloudBackupRow.State, now: Date) -> String? {
        ICloudBackupRow.text(for: state, now: now, calendar: calendar, locale: locale)
    }

    // MARK: - P3: Preparing, the upload states, the tick, the date

    /// Holds the model for a fake built before the model itself.
    @MainActor private final class ModelHolder {
        var model: ICloudBackupRowModel?
    }

    private enum Entry: Equatable {
        case state(ICloudBackupRow.State)
        case sleep(ICloudBackupRow.State, Duration)
    }

    func testBackUp_showsPreparing_thenTheUploadStates_thenTheTick_thenTheDate() async throws {
        let madeAt = try XCTUnwrap(calendar.date(from: DateComponents(year: 2012, month: 5, day: 8, hour: 9, minute: 41)))
        let readings: [ICloudCopy] = [
            present(madeAt: madeAt),
            present(uploading: true, madeAt: madeAt),
            present(uploading: true, percent: 40, madeAt: madeAt),
            present(uploaded: true, madeAt: madeAt)
        ]
        var calls = 0
        var log: [Entry] = []
        // The sleep fake reads the model's state through a holder, filled once the model exists.
        let holder = ModelHolder()
        let built = makeModel(
            defaults: makeTestDefaults(),
            status: {
                defer { calls += 1 }
                return readings[min(calls, readings.count - 1)]
            },
            sleep: { duration in
                if let model = holder.model { log.append(.sleep(model.state, duration)) }
            })
        holder.model = built

        let alert = await built.backUp { log.append(.state(built.state)) }
        log.append(.state(built.state))
        for _ in 0..<3 {
            await built.refresh()
            log.append(.state(built.state))
        }

        XCTAssertNil(alert, "a successful backup asks for no alert")
        XCTAssertEqual(log, [
            .state(.preparing),
            .state(.waiting),
            .state(.uploading(percent: nil)),
            .state(.uploading(percent: 40)),
            .sleep(.backedUp, .seconds(3)),
            .state(.lastBackedUp(madeAt))
        ], "Preparing, then the upload states, then the tick for exactly 3 seconds, then the copy's date")

        await built.refresh()
        XCTAssertEqual(built.state, .lastBackedUp(madeAt), "a later reading leaves the date")
        let sleeps = log.filter { if case .sleep = $0 { return true } else { return false } }
        XCTAssertEqual(sleeps.count, 1, "no second tick")

        // The six texts, in order.
        let now = madeAt.addingTimeInterval(3600)
        let states: [ICloudBackupRow.State] = log.map {
            switch $0 {
            case .state(let s): return s
            case .sleep(let s, _): return s
            }
        }
        let time = DateFormatter()
        time.locale = locale
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.dateStyle = .none
        time.timeStyle = .short
        XCTAssertEqual(states.map { text($0, now: now) }, [
            "Preparing…", "Waiting to upload", "Uploading…", "Uploading… 40%", "Backed up",
            "Last backed up: Today at \(time.string(from: madeAt))"
        ])
    }

    // MARK: - P4: a failed write shows in the row, is remembered, and raises no toast

    func testFailedWrite_showsInTheRow_remembersIt_andRaisesNoToast() async {
        let tokenBefore = ErrorReporter.shared.token
        let messageBefore = ErrorReporter.shared.message
        let errors: [Error] = [ICloudBackup.CloudError.writeFailed, NSError(domain: "ICloudBackupRowModelTests", code: 7)]
        for error in errors {
            let defaults = makeTestDefaults()
            let model = makeModel(defaults: defaults, status: { .absent })
            let alert = await model.backUp { throw error }
            XCTAssertNil(alert, "\(error): no alert")
            XCTAssertEqual(model.state, .failed(.couldNotBackUp), "\(error): the failure in the row")
            XCTAssertEqual(text(model.state, now: Date(timeIntervalSince1970: 0)), "Couldn't back up — please try again.")
            XCTAssertEqual(defaults.string(forKey: key), "couldNotBackUp", "\(error): the failure is remembered")
            XCTAssertEqual(ErrorReporter.shared.token, tokenBefore, "\(error): no toast")
            XCTAssertEqual(ErrorReporter.shared.message, messageBefore, "\(error): no toast message")
        }
    }

    // MARK: - P4 / decision 10: an alert only for not signed in and unavailable

    func testBackUp_asksForAnAlertOnlyWhenNotSignedInOrUnavailable() async {
        let defaults = makeTestDefaults()
        let model = makeModel(defaults: defaults, status: { .absent })

        let success = await model.backUp {}
        XCTAssertNil(success, "a successful write → no alert")

        let failed = await model.backUp { throw WriteFailed() }
        XCTAssertNil(failed, "a failed write → no alert (the row shows it)")
        XCTAssertEqual(defaults.string(forKey: key), "couldNotBackUp")

        let notSignedIn = await model.backUp { throw ICloudBackup.CloudError.notSignedIn }
        XCTAssertEqual(notSignedIn, .notSignedIn)
        XCTAssertNil(defaults.string(forKey: key), "not signed in remembers nothing")

        let unavailable = await model.backUp { throw ICloudBackup.CloudError.unavailable }
        XCTAssertEqual(unavailable, .unavailable)
        XCTAssertNil(defaults.string(forKey: key), "unavailable remembers nothing")
    }

    // MARK: - P5: a failure stays until the next backup starts

    func testFailure_staysAfterReopeningAndARelaunch_untilTheNextBackupStarts() async {
        let madeAt = Date(timeIntervalSince1970: 1_400_000_000)

        // Part 1 — the row's own failure.
        let suite = makeTestDefaults()
        let a = makeModel(defaults: suite, status: { .absent })
        _ = await a.backUp { throw ICloudBackup.CloudError.writeFailed }
        XCTAssertEqual(a.state, .failed(.couldNotBackUp))
        await a.refresh()
        await a.refresh()
        XCTAssertEqual(a.state, .failed(.couldNotBackUp), "still shown after the screen is closed and opened again")

        let b = makeModel(defaults: suite, status: { self.present(uploaded: true, madeAt: madeAt) })
        await b.refresh()
        XCTAssertEqual(b.state, .failed(.couldNotBackUp), "still shown after a relaunch, whatever the seam says")
        var inside: (ICloudBackupRow.State, String?)?
        _ = await b.backUp { inside = (b.state, suite.string(forKey: self.key)) }
        XCTAssertNotNil(inside, "the write ran")
        XCTAssertEqual(inside?.0, .preparing, "the next backup starts")
        XCTAssertNil(inside?.1, "and clears the remembered failure when it starts")
        XCTAssertEqual(b.state, .lastBackedUp(madeAt))

        let c = makeModel(defaults: suite, status: { self.present(uploaded: true, madeAt: madeAt) })
        await c.refresh()
        XCTAssertEqual(c.state, .lastBackedUp(madeAt), "a relaunch after it shows the copy's date")

        // Part 2 — a failure the seam reported.
        let second = makeTestDefaults()
        var copy = present(failure: .iCloudFull, madeAt: madeAt)
        let x = makeModel(defaults: second, status: { copy })
        await x.refresh()
        XCTAssertEqual(x.state, .failed(.iCloudFull))
        copy = present(uploading: true, madeAt: madeAt)
        await x.refresh()
        XCTAssertEqual(x.state, .failed(.iCloudFull), "the seam's failure stays when the copy later reports none")

        let y = makeModel(defaults: second, status: { self.present(uploaded: true, madeAt: madeAt) })
        await y.refresh()
        XCTAssertEqual(y.state, .failed(.iCloudFull), "and after a relaunch")
        _ = await y.backUp {}
        XCTAssertEqual(y.state, .lastBackedUp(madeAt), "a successful backup clears it")
        XCTAssertNil(second.string(forKey: key))
    }

    // MARK: - P6: the date is the iCloud copy's own; nothing is stored

    func testDate_isTheICloudCopysOwn_withEmptySettings_andNothingIsStored() async {
        let defaults = makeTestDefaults()
        let keysBefore = Set(defaults.dictionaryRepresentation().keys)
        var madeAt = Date(timeIntervalSince1970: 1_700_000_000)
        var sleeps: [Duration] = []
        let model = makeModel(defaults: defaults, status: { self.present(uploaded: true, madeAt: madeAt) },
                              sleep: { sleeps.append($0) })

        await model.refresh()
        XCTAssertEqual(model.state, .lastBackedUp(Date(timeIntervalSince1970: 1_700_000_000)))
        XCTAssertEqual(sleeps, [], "an uploaded copy with no backup awaited shows its date at once, with no tick")

        madeAt = Date(timeIntervalSince1970: 1_710_000_000)
        _ = await model.backUp {}
        XCTAssertEqual(model.state, .lastBackedUp(Date(timeIntervalSince1970: 1_710_000_000)))

        XCTAssertEqual(Set(defaults.dictionaryRepresentation().keys), keysBefore, "the model stored nothing")
        XCTAssertNil(defaults.object(forKey: key))
    }

    // MARK: - P9: not available → nothing shown

    func testNotAvailable_showsNothing_evenWithARememberedFailure() async {
        let defaults = makeTestDefaults()
        defaults.set(ICloudBackupFailure.couldNotBackUp.rawValue, forKey: key)
        let model = makeModel(defaults: defaults, status: { .unavailable })
        await model.refresh()
        XCTAssertEqual(model.state, .hidden)
        XCTAssertNil(text(model.state, now: Date(timeIntervalSince1970: 0)))
    }
}
