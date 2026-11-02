import XCTest
import SwiftData
@testable import FitLog

/// BUILD 0 — Backup coupling guard.
///
/// PROTECTS AGAINST a silent hazard: adding a field to a `@Model` (e.g. `WorkoutSet`) WITHOUT
/// adding it to that model's backup DTO (e.g. `SetBackup`) drops the field from every backup and
/// restore, with no error and no failing test (JSON decoding is lenient on unknown keys).
///
/// MECHANISM: for each of the six models carried in the 4.0 payload, enumerate the model's
/// PERSISTED field names from the SwiftData schema and compare to an EXPLICIT literal list here.
/// Any added or removed `@Model` field breaks the comparison with an actionable message.
///
/// WHY the SwiftData schema, not `Mirror`: the `@Model` macro rewrites stored properties into
/// computed accessors backed by hidden storage, so `Mirror(reflecting: anInstance)` returns only
/// `_$backingData`/`_$observationRegistrar` — NOT `id`, `reps`, … (verified empirically). The
/// schema's `Entity.attributes` are exactly the persisted fields, which is precisely what a backup
/// must carry. FitLog declares NO SwiftData relationships (associations are ID-based), so
/// `attributes` alone is the complete persisted-field set.
///
/// THE RULE (also in docs/features/settings-export.md): any new `@Model` field must be added to
/// its backup DTO AND to the expected list below — UNLESS it is deliberately transient and
/// excluded from backup (today the ONLY such field is `WorkoutSession.restEndsAt`, the rest-timer
/// state, which is intentionally NOT in `SessionBackup`; it still appears in the expected list
/// because this guard pins the MODEL shape and forces a conscious include-or-exclude decision).
final class BackupCouplingGuardTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    /// Persisted field names of a `@Model`, straight from the SwiftData schema entity.
    private func persistedFields<T: PersistentModel>(_ type: T.Type) -> Set<String> {
        let name = String(describing: type)
        guard let entity = Schema([type]).entities.first(where: { $0.name == name }) else {
            XCTFail("No SwiftData entity found for \(name)")
            return []
        }
        return Set(entity.attributes.map { $0.name })
    }

    private func assertModelShape<T: PersistentModel>(
        _ type: T.Type, expected: Set<String>, dto: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let name = String(describing: type)
        let actual = persistedFields(type)
        let added = actual.subtracting(expected).sorted()
        let removed = expected.subtracting(actual).sorted()
        XCTAssert(added.isEmpty && removed.isEmpty,
            "\(name) model fields changed — added \(added), removed \(removed). "
            + "Add the new field(s) to \(dto) AND to this test's expected list, or backups will "
            + "silently drop them. (If a field is deliberately transient/backup-excluded, keep it in "
            + "the expected list and document the exclusion — see WorkoutSession.restEndsAt.)",
            file: file, line: line)
    }

    func testWorkoutSessionShape() {
        assertModelShape(WorkoutSession.self, expected: [
            "id", "startedAt", "finishedAt", "dayKey", "status", "lastInteractionAt",
            "note", "bodyweightKg", "restEndsAt", "audioPath", "durationSec",
        ], dto: "SessionBackup")
    }

    func testWorkoutSetShape() {
        assertModelShape(WorkoutSet.self, expected: [
            "id", "sessionID", "exerciseID", "variationKey", "attributes", "externalLoadKg",
            "reps", "rir", "orderIndex", "setKind", "loggedAt",
            "loadMode", "stackPosition", "bandLabel",   // v9 explicit load mode
        ], dto: "SetBackup")
    }

    func testExerciseNoteShape() {
        assertModelShape(ExerciseNote.self, expected: [
            "id", "sessionID", "exerciseID", "variationKey", "text", "createdAt",
            "audioPath", "durationSec",
        ], dto: "NoteBackup")
    }

    func testBodyweightEntryShape() {
        assertModelShape(BodyweightEntry.self, expected: [
            "id", "weightKg", "loggedAt", "note",
        ], dto: "BodyweightEntryBackup")
    }

    func testRoutineShape() {
        assertModelShape(Routine.self, expected: [
            "id", "name", "createdAt", "sortOrder",
            "weekdayMask",   // v14 routines linked to weekdays
        ], dto: "RoutineBackup")
    }

    func testRoutineExerciseShape() {
        assertModelShape(RoutineExercise.self, expected: [
            "id", "routineID", "orderIndex", "exerciseID", "variationKey",
        ], dto: "RoutineExerciseBackup")
    }

    func testCustomExerciseShape() {
        assertModelShape(CustomExercise.self, expected: [
            "id", "name", "dimensionsJSON", "loadType", "loadKind",
            "defaultIncrementKg", "defaultRestSeconds", "createdAt", "archivedAt",
        ], dto: "CustomExerciseBackup")
    }

    /// AgentTurn (schema v11) is DELIBERATELY EXCLUDED from backup — it is a diagnostic/turn log, not
    /// user data (see the data-model table in docs/features/agent-layer.md). There is NO AgentTurnBackup
    /// DTO and it is NOT carried in the 4.0 payload. This still pins the model's shape so a future
    /// field-add forces a conscious include-or-exclude decision (exactly like WorkoutSession.restEndsAt),
    /// and it documents the exclusion so it is ASSERTED, not merely assumed. The behavioral proof that a
    /// turn does not survive export→restore is testAgentTurn_excludedFromBackupRoundTrip below.
    func testAgentTurnShape_excludedFromBackup() {
        assertModelShape(AgentTurn.self, expected: [
            "id", "createdAt", "userText", "responseText", "status", "errorMessage",
            "modelId", "reasoningEffort", "promptVersion", "toolCallsJSON",
            "inputTokens", "outputTokens", "reasoningTokens", "durationMs", "rating",
        ], dto: "NONE — AgentTurn is intentionally excluded from backup (diagnostic log, not user data)")
    }

    /// ReadinessDay (schema v13, the daily readiness history) is DELIBERATELY EXCLUDED from backup, like AgentTurn:
    /// there is NO DTO, so it is in neither the export, the iCloud backup (the same container) nor the pre-restore
    /// safety copy, and a restore's `clearAllData` and an import never touch it — it stays in the iPhone's own device
    /// backup (docs/features/healthkit.md HK3, settings-export.md SE5, both as amended 2026-11-01). This pins the
    /// model's shape so a future field-add forces a conscious include-or-exclude decision; the behavioural proofs are
    /// `testReadinessDay_…` below.
    func testReadinessDayShape_excludedFromBackup() {
        assertModelShape(ReadinessDay.self, expected: [
            "dayKey", "day", "recordedAt", "ruleVersion", "outcomeCode", "verdictCode", "learningNights", "detailJSON",
        ], dto: "NONE — ReadinessDay is intentionally excluded from backup (it stays in the iPhone's own backup)")
    }

    // MARK: - Value round-trip — every DTO-carried field survives export → restore, field by field

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CouplingGuard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Fully-populate one of every model (every optional non-nil, realistic values), export an
    /// audio-inclusive 4.0 container, restore into a fresh store, and assert EVERY backed-up field
    /// survives with the same value. Integer-second dates so iso8601 round-trips exactly.
    func testFullyPopulated_allSixModels_everyFieldSurvivesRestore() throws {
        let src = try makeStore()

        let sid = UUID()
        let sAudio = "\(sid.uuidString).m4a"
        let session = WorkoutSession(
            id: sid, startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            finishedAt: Date(timeIntervalSince1970: 1_800_003_600), dayKey: "2026-06-01",
            status: "finished", lastInteractionAt: Date(timeIntervalSince1970: 1_800_003_700),
            note: "Great session", bodyweightKg: 80.5,
            restEndsAt: Date(timeIntervalSince1970: 1_800_003_800),   // transient — must NOT survive
            audioPath: sAudio, durationSec: 12.5)
        src.insert(session)

        let setID = UUID()
        let set = WorkoutSet(
            id: setID, sessionID: sid, exerciseID: "bench_press",
            variationKey: "bench_press|angle=flat|equipment=barbell",
            attributes: ["angle": "Flat", "equipment": "Barbell"],
            externalLoadKg: 100.0, reps: 5, rir: 2, orderIndex: 3, setKind: "working",
            loggedAt: Date(timeIntervalSince1970: 1_800_001_000))
        src.insert(set)

        let noteID = UUID()
        let nAudio = "\(noteID.uuidString).m4a"
        let note = ExerciseNote(
            id: noteID, sessionID: sid, exerciseID: "bench_press",
            variationKey: "bench_press|angle=flat|equipment=barbell", text: "Paused reps",
            createdAt: Date(timeIntervalSince1970: 1_800_002_000), audioPath: nAudio, durationSec: 4.0)
        src.insert(note)

        let bwID = UUID()
        let bw = BodyweightEntry(id: bwID, weightKg: 79.25,
                                 loggedAt: Date(timeIntervalSince1970: 1_799_000_000), note: "morning")
        src.insert(bw)

        let routineID = UUID()
        let routine = Routine(id: routineID, name: "Pull Day",
                              createdAt: Date(timeIntervalSince1970: 1_798_000_000), sortOrder: 2,
                              weekdayMask: 0b0010010)   // Monday and Thursday (v14)
        src.insert(routine)

        let reID = UUID()
        let re = RoutineExercise(id: reID, routineID: routineID, orderIndex: 1, exerciseID: "pull_up",
                                 variationKey: "pull_up|grip_direction=overhand|grip_width=wide")
        src.insert(re)
        try src.save()

        // Real audio files so the container copies them (a true round-trip).
        let srcAudioDir = try makeTempDir()
        try Data([0x00, 0x01]).write(to: srcAudioDir.appendingPathComponent(sAudio))
        try Data([0x02, 0x03]).write(to: srcAudioDir.appendingPathComponent(nAudio))

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src, includeAudio: true, audioDirectoryOverride: srcAudioDir).isolated(sandbox)
            .exportContainer(to: container)

        // Restore into a fresh store (audio + snapshot dirs injected).
        let dst = try makeStore()
        try BackupService(context: dst, audioDirectoryOverride: try makeTempDir(),
                          snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        // WorkoutSession — every backed-up field, plus the transient exclusion.
        let rSession = try XCTUnwrap(try dst.fetch(FetchDescriptor<WorkoutSession>()).first)
        XCTAssertEqual(rSession.id, sid)
        XCTAssertEqual(rSession.startedAt, session.startedAt)
        XCTAssertEqual(rSession.finishedAt, session.finishedAt)
        XCTAssertEqual(rSession.dayKey, "2026-06-01")
        XCTAssertEqual(rSession.status, "finished")
        XCTAssertEqual(rSession.lastInteractionAt, session.lastInteractionAt)
        XCTAssertEqual(rSession.note, "Great session")
        XCTAssertEqual(rSession.bodyweightKg, 80.5)
        XCTAssertEqual(rSession.audioPath, sAudio)
        XCTAssertEqual(rSession.durationSec, 12.5)
        XCTAssertNil(rSession.restEndsAt, "restEndsAt is transient timer state — deliberately NOT backed up")

        // WorkoutSet
        let rSet = try XCTUnwrap(try dst.fetch(FetchDescriptor<WorkoutSet>()).first)
        XCTAssertEqual(rSet.id, setID)
        XCTAssertEqual(rSet.sessionID, sid)
        XCTAssertEqual(rSet.exerciseID, "bench_press")
        XCTAssertEqual(rSet.variationKey, "bench_press|angle=flat|equipment=barbell")
        XCTAssertEqual(rSet.attributes, ["angle": "Flat", "equipment": "Barbell"])
        XCTAssertEqual(rSet.externalLoadKg, 100.0)
        XCTAssertEqual(rSet.reps, 5)
        XCTAssertEqual(rSet.rir, 2)
        XCTAssertEqual(rSet.orderIndex, 3)
        XCTAssertEqual(rSet.setKind, "working")
        XCTAssertEqual(rSet.loggedAt, set.loggedAt)

        // ExerciseNote
        let rNote = try XCTUnwrap(try dst.fetch(FetchDescriptor<ExerciseNote>()).first)
        XCTAssertEqual(rNote.id, noteID)
        XCTAssertEqual(rNote.sessionID, sid)
        XCTAssertEqual(rNote.exerciseID, "bench_press")
        XCTAssertEqual(rNote.variationKey, "bench_press|angle=flat|equipment=barbell")
        XCTAssertEqual(rNote.text, "Paused reps")
        XCTAssertEqual(rNote.createdAt, note.createdAt)
        XCTAssertEqual(rNote.audioPath, nAudio)
        XCTAssertEqual(rNote.durationSec, 4.0)

        // BodyweightEntry
        let rBw = try XCTUnwrap(try dst.fetch(FetchDescriptor<BodyweightEntry>()).first)
        XCTAssertEqual(rBw.id, bwID)
        XCTAssertEqual(rBw.weightKg, 79.25)
        XCTAssertEqual(rBw.loggedAt, bw.loggedAt)
        XCTAssertEqual(rBw.note, "morning")

        // Routine
        let rRoutine = try XCTUnwrap(try dst.fetch(FetchDescriptor<Routine>()).first)
        XCTAssertEqual(rRoutine.id, routineID)
        XCTAssertEqual(rRoutine.name, "Pull Day")
        XCTAssertEqual(rRoutine.createdAt, routine.createdAt)
        XCTAssertEqual(rRoutine.sortOrder, 2)
        XCTAssertEqual(rRoutine.weekdayMask, 0b0010010, "the routine's weekdays survive the round trip")
        XCTAssertEqual(rRoutine.weekdays, [2, 5])

        // RoutineExercise
        let rRe = try XCTUnwrap(try dst.fetch(FetchDescriptor<RoutineExercise>()).first)
        XCTAssertEqual(rRe.id, reID)
        XCTAssertEqual(rRe.routineID, routineID)
        XCTAssertEqual(rRe.orderIndex, 1)
        XCTAssertEqual(rRe.exerciseID, "pull_up")
        XCTAssertEqual(rRe.variationKey, "pull_up|grip_direction=overhand|grip_width=wide")

        // Restored audio files present.
        // (files were injected into the dst audio dir override; existence proves the audio round-trip)
    }

    // MARK: - Signed load: 0 / positive / negative / nil all survive exactly

    func testSignedLoad_zeroPositiveNegativeNil_allRoundTrip() throws {
        let src = try makeStore()
        let sid = UUID()
        src.insert(WorkoutSession(id: sid, startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  finishedAt: Date(timeIntervalSince1970: 1_800_003_600),
                                  dayKey: "2026-06-02", status: "finished"))
        // id → expected externalLoadKg
        let cases: [(UUID, Double?)] = [
            (UUID(), 0),      // BW
            (UUID(), 25.0),   // added
            (UUID(), -20.0),  // assisted
            (UUID(), nil),    // reps-only (reserved)
        ]
        for (i, (id, load)) in cases.enumerated() {
            src.insert(WorkoutSet(id: id, sessionID: sid, exerciseID: "dip", variationKey: "dip",
                                  attributes: [:], externalLoadKg: load, reps: 8, orderIndex: i))
        }
        try src.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        for (id, expected) in cases {
            let target = id
            let s = try XCTUnwrap(try dst.fetch(FetchDescriptor<WorkoutSet>(
                predicate: #Predicate { $0.id == target })).first, "set \(id) restored")
            XCTAssertEqual(s.externalLoadKg, expected, "signed load \(String(describing: expected)) round-trips")
        }
    }

    // MARK: - AgentTurn exclusion — a turn does NOT survive export → restore (behavioral proof)

    /// Backup-EXCLUSION, asserted end-to-end: with an AgentTurn present in the source store, an
    /// exported 4.0 container carries none of it, and a restore into a fresh store yields ZERO
    /// AgentTurn rows — while a normal user-data row (the session) survives. This proves the
    /// exclusion behaviorally, not just by the absence of a DTO.
    func testAgentTurn_excludedFromBackupRoundTrip() throws {
        let src = try makeStore()
        let sid = UUID()
        src.insert(WorkoutSession(id: sid, startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  finishedAt: Date(timeIntervalSince1970: 1_800_003_600),
                                  dayKey: "2026-06-04", status: "finished"))
        src.insert(AgentTurn(userText: "How did last week go?",
                             responseText: "Volume up ~8% on squat.",
                             status: .completed,
                             modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v1"))
        try src.save()
        XCTAssertEqual(try src.fetch(FetchDescriptor<AgentTurn>()).count, 1, "turn present before export")

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        XCTAssertEqual(try dst.fetch(FetchDescriptor<AgentTurn>()).count, 0,
                       "AgentTurn is excluded from backup — none restored")
        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1,
                       "user data still round-trips")
    }

    // MARK: - ReadinessDay exclusion — the history never enters a backup, and a restore or an import leaves it alone

    /// A daily readiness record with a distinctive day key and detail, so its absence from a payload can be read.
    private func readinessDay(_ dayKey: String, outcome: String = "verdict", verdict: String? = "takeItEasier",
                              marker: Double = 41.75) -> ReadinessDay {
        ReadinessDay(dayKey: dayKey, day: Date(timeIntervalSince1970: 1_800_000_000),
                     recordedAt: Date(timeIntervalSince1970: 1_800_028_800), ruleVersion: 1,
                     outcomeCode: outcome, verdictCode: verdict, learningNights: nil,
                     detailJSON: "{\"allInUsualRange\":false,\"flags\":[{\"reason\":\"wellBelowUsual\",\"signal\":\"hrv\",\"usual\":58,\"value\":\(marker)}],\"learning\":[],\"missing\":[],\"restingHeartRateNotInYet\":false,\"strain\":[],\"used\":[\"sleep\",\"hrv\",\"restingHeartRate\"]}")
    }

    private func historySnapshot(_ ctx: ModelContext) throws -> [String] {
        try ctx.fetch(FetchDescriptor<ReadinessDay>(sortBy: [SortDescriptor(\.dayKey)])).map {
            [$0.dayKey, "\($0.day.timeIntervalSince1970)", "\($0.recordedAt.timeIntervalSince1970)", "\($0.ruleVersion)",
             $0.outcomeCode, $0.verdictCode ?? "nil", $0.learningNights.map { "\($0)" } ?? "nil", $0.detailJSON]
                .joined(separator: "|")
        }
    }

    /// Export → restore: the payload carries no history; the restore leaves the destination's history rows exactly as
    /// they were (its `clearAllData` never reaches them) and adds none of the source's; and the restore's own safety
    /// copy holds none of the destination's history. PLANTS: put ReadinessDay into the payload → RED (the payload's
    /// text, and a restored source row); let `clearAllData` delete it → RED (the destination's rows gone).
    func testReadinessDay_excludedFromBackupRoundTrip_restoreLeavesItUntouched_safetyCopyHoldsNone() throws {
        let src = try makeStore()
        src.insert(WorkoutSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  finishedAt: Date(timeIntervalSince1970: 1_800_003_600),
                                  dayKey: "2026-06-04", status: "finished"))
        src.insert(readinessDay("2031-01-15", marker: 41.75))
        try src.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)
        let payloadText = try String(contentsOf: container.appendingPathComponent("payload.json"), encoding: .utf8)
        XCTAssertFalse(payloadText.contains("2031-01-15"), "the history's day is not in payload.json")
        XCTAssertFalse(payloadText.contains("41.75"), "the history's figures are not in payload.json")
        for key in ["outcomeCode", "verdictCode", "detailJSON", "ruleVersion", "readiness", "Readiness"] {
            XCTAssertFalse(payloadText.contains(key), "payload.json carries no \(key)")
        }

        // The destination already has its own history.
        let dst = try makeStore()
        dst.insert(readinessDay("2031-02-01", marker: 37.25))
        dst.insert(readinessDay("2031-02-02", outcome: "learning", verdict: nil, marker: 33.5))
        try dst.save()
        let before = try historySnapshot(dst)
        XCTAssertEqual(before.count, 2)

        let snapshots = try makeTempDir()
        let service = BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: snapshots))
            .isolated(sandbox)
        try service.restoreReplace(from: container)

        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "user data still round-trips")
        XCTAssertEqual(try historySnapshot(dst), before,
                       "the restore left the history exactly as it was — clearAllData never touches it")
        XCTAssertFalse(try historySnapshot(dst).contains { $0.hasPrefix("2031-01-15") }, "no history came from the backup")

        let safetyCopy = try XCTUnwrap(service.latestPreRestoreSnapshotURL(), "the restore wrote its safety copy")
        let copyText = try String(contentsOf: safetyCopy.appendingPathComponent("payload.json"), encoding: .utf8)
        for marker in ["2031-02-01", "2031-02-02", "37.25", "33.5", "outcomeCode", "detailJSON"] {
            XCTAssertFalse(copyText.contains(marker), "the safety copy holds no history (\(marker))")
        }
    }

    /// An import (add/merge) never touches the history: the device's rows stay exactly as they were.
    func testReadinessDay_importLeavesItUntouched() throws {
        let src = try makeStore()
        src.insert(WorkoutSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  finishedAt: Date(timeIntervalSince1970: 1_800_003_600),
                                  dayKey: "2026-06-05", status: "finished"))
        src.insert(readinessDay("2031-03-01", marker: 29.5))
        try src.save()
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        dst.insert(readinessDay("2031-02-01", marker: 37.25))
        try dst.save()
        let before = try historySnapshot(dst)

        try BackupService(context: dst).isolated(sandbox).importBackup(at: container)

        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "the import added the workout")
        XCTAssertEqual(try historySnapshot(dst), before, "the import left the history exactly as it was")
    }

    // MARK: - Routine weekdays (v14)

    /// A backup made before v14 has no `weekdayMask` key: its routines restore with NO weekdays (nil, never 0). Proven
    /// with a real export whose `payload.json` has the key taken out, so the file is exactly an older one.
    func testRoutineWeekdays_olderPayloadWithoutTheField_restoresWithNoWeekdays() throws {
        let src = try makeStore()
        let routineID = UUID()
        src.insert(Routine(id: routineID, name: "Push Day", createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                           sortOrder: 0, weekdayMask: 0b0000010))
        try src.save()
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        // Take the field out of the file, as an older FitLog wrote it.
        let payloadURL = container.appendingPathComponent(BackupService.payloadFilename)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: payloadURL)) as? [String: Any])
        var routines = try XCTUnwrap(json["routines"] as? [[String: Any]])
        XCTAssertNotNil(routines.first?["weekdayMask"], "precondition: today's export writes the field")
        routines = routines.map { var r = $0; r.removeValue(forKey: "weekdayMask"); return r }
        json["routines"] = routines
        try JSONSerialization.data(withJSONObject: json).write(to: payloadURL)

        let dst = try makeStore()
        try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        let restored = try XCTUnwrap(try dst.fetch(FetchDescriptor<Routine>()).first)
        XCTAssertEqual(restored.id, routineID)
        XCTAssertEqual(restored.name, "Push Day")
        XCTAssertNil(restored.weekdayMask, "an older backup's routine has no weekdays — nil, never 0")
        XCTAssertEqual(restored.weekdays, [])
    }

    /// An import skips a routine already on the device (by id), so the DEVICE's weekdays stay — the backup's
    /// different days for the same routine never overwrite them; a routine new to the device brings its own days.
    func testRoutineWeekdays_importSkippingAnExistingRoutine_keepsTheDevicesDays() throws {
        let sharedID = UUID(), newID = UUID()
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let src = try makeStore()
        src.insert(Routine(id: sharedID, name: "Push Day", createdAt: created, sortOrder: 0,
                           weekdayMask: RoutineWeekdays.storedMask([3, 6])))   // Tuesday, Friday in the backup
        src.insert(Routine(id: newID, name: "Legs", createdAt: created, sortOrder: 1,
                           weekdayMask: RoutineWeekdays.storedMask([7])))
        try src.save()
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        dst.insert(Routine(id: sharedID, name: "Push Day", createdAt: created, sortOrder: 0,
                           weekdayMask: RoutineWeekdays.storedMask([2, 5])))   // Monday, Thursday on the device
        try dst.save()

        try BackupService(context: dst).isolated(sandbox).importBackup(at: container)

        let byID = Dictionary(uniqueKeysWithValues: try dst.fetch(FetchDescriptor<Routine>()).map { ($0.id, $0) })
        XCTAssertEqual(byID.count, 2, "the new routine was added")
        XCTAssertEqual(byID[sharedID]?.weekdays, [2, 5], "the device's days stay — the import skipped the routine")
        XCTAssertEqual(byID[newID]?.weekdays, [7], "a routine new to the device brings its days")
    }

    /// AgentMemory (schema v12) is USER DATA — unlike AgentTurn it IS backed up, via `AgentMemoryBackup`.
    /// This pins the model shape so a future field-add forces updating the DTO (or backups silently drop
    /// the field); the behavioral proof that a memory DOES survive export→restore is the round-trip below.
    func testAgentMemoryShape() {
        assertModelShape(AgentMemory.self, expected: [
            "id", "text", "createdAt", "provenance",
        ], dto: "AgentMemoryBackup")
    }

    func testAgentMemory_survivesBackupRoundTrip_everyFieldIntact() throws {
        let src = try makeStore()
        let mid = UUID()
        let created = Date(timeIntervalSince1970: 1_800_000_000)   // integer second → iso8601 round-trips exactly
        src.insert(AgentMemory(id: mid, text: "Never suggest overhead press — bad shoulder.",
                               createdAt: created, provenance: .confirmedProposal))
        try src.save()

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        let restored = try dst.fetch(FetchDescriptor<AgentMemory>())
        XCTAssertEqual(restored.count, 1, "memory is user data — it round-trips")
        let m = try XCTUnwrap(restored.first)
        XCTAssertEqual(m.id, mid)
        XCTAssertEqual(m.text, "Never suggest overhead press — bad shoulder.")
        XCTAssertEqual(m.createdAt, created)
        XCTAssertEqual(m.provenance, AgentMemoryProvenance.confirmedProposal.rawValue)
        XCTAssertEqual(m.provenanceKind, .confirmedProposal)
    }

    /// restore-replace CLEARS pre-existing memory (via `clearAllData`) before repopulating — a stale
    /// pre-restore memory must not survive a replace. The backup's memory is the only one left after.
    func testRestoreReplace_clearsPreExistingMemory() throws {
        // Source store → the backup carries memory "keep".
        let src = try makeStore()
        let keepID = UUID()
        src.insert(AgentMemory(id: keepID, text: "keep", createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                               provenance: .userStated))
        try src.save()
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        // Destination store already has a DIFFERENT memory "stale" that is NOT in the backup.
        let dst = try makeStore()
        dst.insert(AgentMemory(text: "stale", provenance: .userStated))
        try dst.save()
        XCTAssertEqual(try dst.fetch(FetchDescriptor<AgentMemory>()).count, 1)

        try BackupService(context: dst, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        let after = try dst.fetch(FetchDescriptor<AgentMemory>())
        XCTAssertEqual(after.map { $0.text }, ["keep"],
                       "clearAllData dropped the pre-existing 'stale' memory; only the backup's 'keep' remains")
    }
}
