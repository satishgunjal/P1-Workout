import XCTest
import SwiftData
@testable import FitLog

/// A backup brought back in with the phone in another time zone keeps each workout's stored day (`dayKey`, the exact
/// text) and each moment (`startedAt`, `finishedAt`) — through `importContainer` and through `restoreReplace` alike,
/// both of which insert through `BackupService.insertPayload` (docs/features/settings-export.md, "Rules for changing
/// it"). The test sets the PROCESS's default time zone itself, the one `DateFormatter.localDayKey(from:)` reads, and
/// puts the old one back in a teardown block registered before the first change. Every moment is on a whole second,
/// as the backup codes dates as ISO 8601. In-memory stores of the full schema; every `BackupService` is
/// `.isolated(sandbox)` and the tripwire is armed ((ga)), so the test never reads or writes the app's real settings
/// or folders.
@MainActor
final class BackupStoredDayTimeZoneTests: XCTestCase {

    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupStoredDayTimeZoneTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// The moment `"yyyy-MM-dd HH:mm"` names on the wall clock of `zone` — a whole minute, so a whole second.
    private func moment(_ text: String, in zone: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return try XCTUnwrap(formatter.date(from: text), "\(text) in \(zone)")
    }

    /// The Gregorian day of `date` in `zone`, as "yyyy-MM-dd" — worked out with the zone named, not the default one.
    private func day(of date: Date, in zone: String) throws -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func setProcessTimeZone(_ zone: String) throws {
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: zone))
    }

    private struct Workout {
        let id: UUID
        let dayKey: String
        let startedAt: Date
        let finishedAt: Date
    }

    /// Seeds `workouts` as finished workouts in a fresh store, exports it with the process in `exportZone`, then — with
    /// the process in `importZone` — brings the backup in through `importContainer` and through `restoreReplace`, each
    /// into a fresh store, and checks each workout's stored day and moments came back exactly.
    private func assertRoundTrip(_ workouts: [Workout], exportZone: String, importZone: String,
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        try setProcessTimeZone(exportZone)
        let src = try makeStore()
        for w in workouts {
            // Each workout is stored on the day it started, in the zone it was logged in.
            XCTAssertEqual(try day(of: w.startedAt, in: exportZone), w.dayKey,
                           "seed: \(w.dayKey) is the start's day in \(exportZone)", file: file, line: line)
            for t in [w.startedAt, w.finishedAt] {
                XCTAssertEqual(t.timeIntervalSince1970, t.timeIntervalSince1970.rounded(),
                               "seed: every moment is on a whole second", file: file, line: line)
            }
            src.insert(WorkoutSession(id: w.id, startedAt: w.startedAt, finishedAt: w.finishedAt, dayKey: w.dayKey,
                                      status: "finished", lastInteractionAt: w.finishedAt))
        }
        try src.save()
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        try setProcessTimeZone(importZone)
        // PRECONDITION — the test can't pass for nothing: in the import zone, the day worked out from each start is NOT
        // the stored day's text, so an import that worked the day out again would be seen. Worked out twice — with the
        // zone named, and as the app does (`localDayKey`, the process's default zone) — and the two must agree, which
        // also proves the default zone is the import zone.
        for w in workouts {
            let named = try day(of: w.startedAt, in: importZone)
            XCTAssertNotEqual(named, w.dayKey,
                              "precondition: in \(importZone) the start's day is not the stored \(w.dayKey)",
                              file: file, line: line)
            XCTAssertEqual(DateFormatter.localDayKey(from: w.startedAt), named,
                           "precondition: the process's default zone is \(importZone)", file: file, line: line)
        }

        let imported = try makeStore()
        try BackupService(context: imported).isolated(sandbox).importContainer(at: container)
        try assertSame(workouts, in: imported, "import \(exportZone) → \(importZone)", file: file, line: line)

        let restored = try makeStore()
        try BackupService(context: restored, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()))
            .isolated(sandbox).restoreReplace(from: container)
        try assertSame(workouts, in: restored, "restore \(exportZone) → \(importZone)", file: file, line: line)
    }

    private func assertSame(_ workouts: [Workout], in ctx: ModelContext, _ label: String,
                            file: StaticString, line: UInt) throws {
        let sessions = try ctx.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.count, workouts.count, "\(label): every workout came back", file: file, line: line)
        for w in workouts {
            let s = try XCTUnwrap(sessions.first { $0.id == w.id }, "\(label): \(w.dayKey) came back",
                                  file: file, line: line)
            XCTAssertEqual(s.dayKey, w.dayKey, "\(label): the stored day's text is kept", file: file, line: line)
            XCTAssertEqual(s.startedAt, w.startedAt, "\(label): the start is kept (\(w.dayKey))", file: file, line: line)
            XCTAssertEqual(s.finishedAt, w.finishedAt, "\(label): the finish is kept (\(w.dayKey))",
                           file: file, line: line)
        }
    }

    func testRestoreInAnotherTimeZone_keepsEachStoredDayAndMoment_eastAndWest() throws {
        // Registered BEFORE the first change, so a failed assertion can't leave the process in another zone.
        let original = NSTimeZone.default
        addTeardownBlock { NSTimeZone.default = original }

        // New York → Kolkata (10 h 30 min ahead in January). One workout started at 11:50 PM in New York and
        // finished after midnight, stored on the day it started; one started in the evening. In Kolkata both
        // starts fall on the next day.
        let ny = "America/New_York"
        try assertRoundTrip([
            Workout(id: UUID(), dayKey: "2026-01-14",
                    startedAt: try moment("2026-01-14 23:50", in: ny), finishedAt: try moment("2026-01-15 00:45", in: ny)),
            Workout(id: UUID(), dayKey: "2026-01-20",
                    startedAt: try moment("2026-01-20 18:00", in: ny), finishedAt: try moment("2026-01-20 19:10", in: ny)),
        ], exportZone: ny, importZone: "Asia/Kolkata")

        // Kolkata → Los Angeles (13 h 30 min behind in February). One workout started just after midnight in Kolkata,
        // one in the morning. In Los Angeles both starts fall on the day before.
        let kolkata = "Asia/Kolkata"
        try assertRoundTrip([
            Workout(id: UUID(), dayKey: "2026-02-11",
                    startedAt: try moment("2026-02-11 00:15", in: kolkata),
                    finishedAt: try moment("2026-02-11 01:05", in: kolkata)),
            Workout(id: UUID(), dayKey: "2026-02-16",
                    startedAt: try moment("2026-02-16 08:00", in: kolkata),
                    finishedAt: try moment("2026-02-16 09:20", in: kolkata)),
        ], exportZone: kolkata, importZone: "America/Los_Angeles")
    }
}
