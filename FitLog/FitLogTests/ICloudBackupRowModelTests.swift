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
        ICloudBackupRowModel(seams: .init(status: status, sleep: sleep, defaults: defaults,
                                          settings: makeTestDefaults(), write: { _, _ in }))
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
            .sleep(.backedUp(madeAt), .seconds(3)),
            .state(.lastBackedUp(madeAt))
        ], "Preparing, then the upload states, then the tick (carrying the copy's date) for exactly 3 seconds, then the "
            + "copy's date")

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

    /// The main screen's Backup and Restore row's value for a state, in this class's calendar and locale — the model
    /// takes no `now`, so the test gives one.
    private func row(_ state: ICloudBackupRow.State, now: Date) -> SettingsRowValues.BackupRow? {
        SettingsRowValues.backup(state, now: now, calendar: calendar, locale: locale)
    }

    func testBackUp_theMainRowsValue_preparing_thenTheTickCarriesTheReadingsCopyDate_thenTheSameValue() async throws {
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2012, month: 5, day: 8, hour: 20, minute: 30)))
        let cases: [(made: DateComponents, expected: String)] = [
            (DateComponents(year: 2012, month: 5, day: 8, hour: 9, minute: 41), "Today"),
            (DateComponents(year: 2012, month: 5, day: 7, hour: 23, minute: 50), "Yesterday"),
            (DateComponents(year: 2012, month: 5, day: 6, hour: 9, minute: 41), "May 6")
        ]
        for (made, expected) in cases {
            let madeAt = try XCTUnwrap(calendar.date(from: made))
            var log: [(state: ICloudBackupRow.State, duration: Duration, value: SettingsRowValues.BackupRow?)] = []
            // The sleep fake reads the model's state through a holder, filled once the model exists.
            let holder = ModelHolder()
            let model = makeModel(
                defaults: makeTestDefaults(),
                status: { self.present(uploaded: true, madeAt: madeAt) },
                sleep: { duration in
                    if let model = holder.model {
                        log.append((model.state, duration, self.row(model.state, now: now)))
                    }
                })
            holder.model = model

            var inside: (state: ICloudBackupRow.State, value: SettingsRowValues.BackupRow?)?
            let alert = await model.backUp { inside = (model.state, self.row(model.state, now: now)) }

            let during = try XCTUnwrap(inside, "\(expected): the write ran")
            XCTAssertEqual(during.state, .preparing, "\(expected): the backup is being built")
            XCTAssertEqual(during.value, .text("Preparing\u{2026}"), "\(expected): the main row reads Preparing…")

            XCTAssertEqual(log.count, 1, "\(expected): exactly one tick")
            let tick = try XCTUnwrap(log.first, "\(expected): the tick's wait")
            XCTAssertEqual(tick.state, .backedUp(madeAt), "\(expected): the tick carries the reading's copy date exactly")
            XCTAssertEqual(tick.duration, .seconds(3), "\(expected): the tick lasts 3 seconds")
            XCTAssertEqual(tick.value, .text(expected), "\(expected): the main row reads the copy's date during the tick")

            XCTAssertEqual(model.state, .lastBackedUp(madeAt), "\(expected): then the copy's date")
            XCTAssertEqual(row(model.state, now: now), .text(expected), "\(expected): the same value after the tick")
            XCTAssertEqual(row(model.state, now: now), tick.value, "\(expected): unchanged from the tick's value")
            XCTAssertNil(alert, "\(expected): a successful backup asks for no alert")
        }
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

        let y = makeModel(defaults: second, status: { self.present(uploading: true, madeAt: madeAt) })
        await y.refresh()
        XCTAssertEqual(y.state, .failed(.iCloudFull), "and after a relaunch, while the copy is not fully uploaded")
        _ = await y.backUp {}
        XCTAssertEqual(y.state, .uploading(percent: nil), "a successful backup clears it; the row shows the copy's state")
        XCTAssertNil(second.string(forKey: key))
    }

    // MARK: - A remembered upload failure clears once iOS reports the copy fully uploaded

    /// The sleeps a model took, each with the state it was taken in.
    @MainActor private final class SleepLog {
        var entries: [Entry] = []
    }

    /// A model whose sleep returns at once and records itself, with the model's state at the time, in the log.
    private func makeRecordingModel(defaults: UserDefaults, status: @escaping @MainActor () async -> ICloudCopy)
        -> (ICloudBackupRowModel, SleepLog) {
        let log = SleepLog()
        let holder = ModelHolder()
        let model = makeModel(defaults: defaults, status: status, sleep: { duration in
            if let model = holder.model { log.entries.append(.sleep(model.state, duration)) }
        })
        holder.model = model
        return (model, log)
    }

    func testRememberedUploadFailure_clearsOnceTheCopyIsFullyUploaded_theRowsOwnFailureStays() async {
        let madeAt = Date(timeIntervalSince1970: 1_500_000_000)

        // Part A — an upload failure the seam reported, then the copy fully uploaded.
        for failure in [ICloudBackupFailure.upload, .iCloudFull] {
            let defaults = makeTestDefaults()
            var copy = present(failure: failure, madeAt: madeAt)
            let (model, log) = makeRecordingModel(defaults: defaults, status: { copy })

            await model.refresh()
            XCTAssertEqual(model.state, .failed(failure), "\(failure): the seam's failure shows")
            XCTAssertEqual(defaults.string(forKey: key), failure.rawValue, "\(failure): and is remembered")

            copy = present(uploading: true, madeAt: madeAt)
            await model.refresh()
            XCTAssertEqual(model.state, .failed(failure), "\(failure): still shown while the copy uploads")
            XCTAssertEqual(defaults.string(forKey: key), failure.rawValue, "\(failure): still remembered")

            copy = present(uploaded: true, madeAt: madeAt)
            await model.refresh()
            XCTAssertEqual(model.state, .lastBackedUp(madeAt), "\(failure): fully uploaded → the copy's date")
            XCTAssertNil(defaults.object(forKey: key), "\(failure): the remembered failure is cleared")
            XCTAssertEqual(log.entries, [], "\(failure): no backup awaited, so no tick")

            copy = present(madeAt: madeAt)
            await model.refresh()
            XCTAssertEqual(model.state, .waiting, "\(failure): a later reading shows the copy's state, no failure")

            let relaunched = makeModel(defaults: defaults, status: { self.present(uploaded: true, madeAt: madeAt) })
            await relaunched.refresh()
            XCTAssertEqual(relaunched.state, .lastBackedUp(madeAt), "\(failure): a relaunch shows the date")
        }

        // Part B — remembered before the model exists (a relaunch), the copy fully uploaded.
        let earlier = makeTestDefaults()
        earlier.set("upload", forKey: key)
        let b = makeModel(defaults: earlier, status: { self.present(uploaded: true, madeAt: madeAt) })
        await b.refresh()
        XCTAssertEqual(b.state, .lastBackedUp(madeAt))
        XCTAssertNil(earlier.object(forKey: key))

        // Part C — a fully uploaded reading that also carries a failure remembers nothing.
        let empty = makeTestDefaults()
        let c = makeModel(defaults: empty,
                          status: { self.present(uploaded: true, failure: .upload, madeAt: madeAt) })
        await c.refresh()
        XCTAssertEqual(c.state, .lastBackedUp(madeAt))
        XCTAssertNil(empty.object(forKey: key))

        // Part D — the row's own failure stays until the next backup, whatever the copy reports.
        let own = makeTestDefaults()
        own.set("couldNotBackUp", forKey: key)
        var ownCopy = present(uploaded: true, madeAt: madeAt)
        let d = makeModel(defaults: own, status: { ownCopy })
        await d.refresh()
        await d.refresh()
        XCTAssertEqual(d.state, .failed(.couldNotBackUp))
        XCTAssertEqual(own.string(forKey: key), "couldNotBackUp")
        ownCopy = present(uploaded: true, failure: .iCloudFull, madeAt: madeAt)
        await d.refresh()
        XCTAssertEqual(d.state, .failed(.couldNotBackUp))
        XCTAssertEqual(own.string(forKey: key), "couldNotBackUp")

        // Part E — this model's own backup: the failure, then fully uploaded → the tick, then the date.
        let mine = makeTestDefaults()
        var myCopy = present(failure: .upload, madeAt: madeAt)
        let (e, log) = makeRecordingModel(defaults: mine, status: { myCopy })
        _ = await e.backUp {}
        XCTAssertEqual(e.state, .failed(.upload))
        XCTAssertEqual(mine.string(forKey: key), "upload")
        myCopy = present(uploaded: true, madeAt: madeAt)
        await e.refresh()
        XCTAssertEqual(log.entries, [.sleep(.backedUp(madeAt), .seconds(3))],
                       "exactly one tick, of 3 seconds, carrying the copy's date")
        XCTAssertEqual(e.state, .lastBackedUp(madeAt))
        XCTAssertNil(mine.object(forKey: key))
    }

    // MARK: - Offline: the row waits, nothing is remembered, and the upload runs to the date

    func testOffline_theRowWaits_remembersNothing_thenRunsToTheDateOnceUploaded() async throws {
        let madeAt = try XCTUnwrap(calendar.date(from: DateComponents(year: 2012, month: 5, day: 8, hour: 9, minute: 41)))
        let now = madeAt.addingTimeInterval(3600)
        let time = DateFormatter()
        time.locale = locale
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.dateStyle = .none
        time.timeStyle = .short

        let notConnected = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError,
                              userInfo: [NSUnderlyingErrorKey: notConnected])
        let offline: [(String, NSError)] = [("not connected", notConnected), ("wrapped", wrapped)]

        for (name, error) in offline {
            let defaults = makeTestDefaults()
            var reading = ICloudBackup.UploadReading(isUploaded: false, isUploading: false, uploadingError: error,
                                                     percentUploaded: nil, madeAt: madeAt)
            let (model, log) = makeRecordingModel(defaults: defaults, status: {
                ICloudBackup.copyState(available: { true }, present: { true }, read: { reading })
            })

            let alert = await model.backUp {}
            XCTAssertNil(alert, "\(name): no alert")
            XCTAssertEqual(model.state, .waiting, "\(name): no internet → waiting")
            XCTAssertEqual(text(model.state, now: now), "Waiting to upload", "\(name)")
            XCTAssertNil(defaults.object(forKey: key), "\(name): nothing remembered")

            await model.refresh()
            XCTAssertEqual(model.state, .waiting, "\(name): still waiting")
            XCTAssertNil(defaults.object(forKey: key), "\(name): still nothing remembered")

            reading = ICloudBackup.UploadReading(isUploaded: false, isUploading: true, uploadingError: nil,
                                                 percentUploaded: 40, madeAt: madeAt)
            await model.refresh()
            XCTAssertEqual(model.state, .uploading(percent: 40), "\(name): back online → uploading")

            reading = ICloudBackup.UploadReading(isUploaded: true, isUploading: false, uploadingError: nil,
                                                 percentUploaded: nil, madeAt: madeAt)
            await model.refresh()
            XCTAssertEqual(log.entries, [.sleep(.backedUp(madeAt), .seconds(3))],
                           "\(name): exactly one tick, of 3 seconds, carrying the copy's date")
            XCTAssertEqual(model.state, .lastBackedUp(madeAt), "\(name): then the copy's date")
            XCTAssertEqual(text(model.state, now: now), "Last backed up: Today at \(time.string(from: madeAt))",
                           "\(name)")
            XCTAssertNil(defaults.object(forKey: key), "\(name): nothing remembered")
        }

        // Control — an error that is not offline or network is an upload failure, remembered.
        let defaults = makeTestDefaults()
        let failing = ICloudBackup.UploadReading(
            isUploaded: false, isUploading: false,
            uploadingError: NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError),
            percentUploaded: nil, madeAt: madeAt)
        let (control, _) = makeRecordingModel(defaults: defaults, status: {
            ICloudBackup.copyState(available: { true }, present: { true }, read: { failing })
        })
        _ = await control.backUp {}
        XCTAssertEqual(control.state, .failed(.upload))
        XCTAssertEqual(text(control.state, now: now), "The backup couldn't upload. Please try again later.")
        XCTAssertEqual(defaults.string(forKey: key), "upload")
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

    // MARK: - follow(): the loop the Settings sheet runs; watch(): the same loop inside the watching seams

    /// What a followed model did: the readings, the sleeps and the watching seams' calls.
    @MainActor private final class Tally {
        var readings = 0
        var sleeps: [Duration] = []
        var starts = 0
        var stops = 0
    }

    /// Builds a model whose status returns, in turn, no copy, a present copy that is not uploaded and not uploading, and
    /// a fully uploaded copy (and that one after), and whose sleep cancels the task it runs in on its THIRD call — so
    /// the loop ends by cancellation, never by a real wait. Runs `loop` on it in a Task and awaits the Task.
    private func runLoop(madeAt: Date, _ loop: @escaping @MainActor (ICloudBackupRowModel) async -> Void)
        async -> (Tally, ICloudBackupRow.State) {
        let tally = Tally()
        let readings: [ICloudCopy] = [
            .absent,
            present(madeAt: madeAt),
            present(uploaded: true, madeAt: madeAt)
        ]
        let model = ICloudBackupRowModel(seams: .init(
            status: {
                defer { tally.readings += 1 }
                return readings[min(tally.readings, readings.count - 1)]
            },
            sleep: { duration in
                tally.sleeps.append(duration)
                if tally.sleeps.count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            },
            defaults: makeTestDefaults(),
            settings: makeTestDefaults(),
            write: { _, _ in },
            startWatching: { tally.starts += 1 },
            stopWatching: { tally.stops += 1 }))
        let task = Task { await loop(model) }
        await task.value
        return (tally, model.state)
    }

    func testFollow_readsTheCopyEveryPollInterval_untilCancelled_withoutTheWatchingSeams() async {
        let madeAt = Date(timeIntervalSince1970: 1_300_000_000)
        let threeSleeps = Array(repeating: ICloudBackupRowModel.pollInterval, count: 3)

        let (followed, followedState) = await runLoop(madeAt: madeAt) { await $0.follow() }
        XCTAssertEqual(followed.readings, 3, "follow(): a reading before each sleep, three in all")
        XCTAssertEqual(followed.sleeps, threeSleeps, "follow(): each sleep is one poll interval")
        XCTAssertEqual(followedState, .lastBackedUp(madeAt), "follow(): the state is the last reading's")
        XCTAssertEqual(followed.starts, 0, "follow() does not start the watching seams")
        XCTAssertEqual(followed.stops, 0, "follow() does not stop them")

        let (watched, watchedState) = await runLoop(madeAt: madeAt) { await $0.watch() }
        XCTAssertEqual(watched.readings, 3, "watch(): the same three readings")
        XCTAssertEqual(watched.sleeps, threeSleeps, "watch(): the same sleeps")
        XCTAssertEqual(watchedState, .lastBackedUp(madeAt), "watch(): the same state")
        XCTAssertEqual(watched.starts, 1, "watch() starts the watching seams once")
        XCTAssertEqual(watched.stops, 1, "watch() stops them once, when it ends")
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
