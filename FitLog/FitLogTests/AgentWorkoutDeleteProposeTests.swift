import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 5 — the delete cards at PROPOSE (P26, P27, P29). Every card is recorded by
/// the REAL tool (`delete_workout` / `delete_workout_exercise`) through `WriteToolExecutor.execute` with a
/// `WriteProposalSink`; "no card" means the sink holds no proposal at all. Expected date lines come from
/// `SessionFormatting.dateLabel(for: WorkoutDay(dayKey:startedAt:))` for the test's own dates — never a literal date.
/// "The store" is read through a fresh `ModelContext` on the same container.
@MainActor
final class AgentWorkoutDeleteProposeTests: XCTestCase {

    private let flatKey = "bench_press|angle=flat|equipment=barbell"
    private let inclineKey = "bench_press|angle=incline|equipment=barbell"
    private let declineKey = "bench_press|angle=decline|equipment=barbell"
    private let squatKey = "squat|bar_position=low_bar"
    private let dipKey = "dip"
    private let startedAt = Date(timeIntervalSince1970: 1_766_300_000)
    private let goneLine = "That workout no longer exists, so nothing was changed."
    private let inProgressLine = "That workout is still in progress. Coach can discard it, or delete its sets one at a time."
    private let notInWorkoutLine = "That exercise isn't in that workout, so nothing was changed."
    private let onlyExerciseNote = "This is that workout's only exercise, so the card deletes the whole workout."

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A workout stored on `dayKey` (default: the local day of `startedAt`), finished unless `active`.
    private func workout(_ ctx: ModelContext, started: Date? = nil, dayKey: String? = nil,
                         active: Bool = false) throws -> WorkoutSession {
        let start = started ?? startedAt
        let s = WorkoutSession(startedAt: start, finishedAt: active ? nil : start.addingTimeInterval(3600),
                               dayKey: dayKey ?? DateFormatter.localDayKey(from: start),
                               status: active ? "active" : "finished", lastInteractionAt: start.addingTimeInterval(3500))
        ctx.insert(s); try ctx.save()
        return s
    }

    private func exerciseID(_ key: String) -> String { String(key.split(separator: "|").first ?? "") }

    /// Sets of `key` at the given `orderIndex`es, saved.
    private func sets(_ ctx: ModelContext, _ s: WorkoutSession, _ key: String, _ orders: [Int]) throws {
        for order in orders {
            ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: exerciseID(key), variationKey: key, externalLoadKg: 60,
                                  reps: 5, orderIndex: order, loadMode: LoadMode.external.rawValue))
        }
        try ctx.save()
    }

    private func note(_ ctx: ModelContext, _ s: WorkoutSession, _ key: String, text: String,
                      audio: String? = nil) throws {
        ctx.insert(ExerciseNote(sessionID: s.id, exerciseID: exerciseID(key), variationKey: key, text: text,
                                audioPath: audio))
        try ctx.save()
    }

    /// {date} for `s`: the app's own stored-day line.
    private func date(_ s: WorkoutSession) -> String {
        SessionFormatting.dateLabel(for: WorkoutDay(dayKey: s.dayKey, startedAt: s.startedAt))
    }

    /// Calls the real tool and returns its result and every proposal the sink holds.
    private func propose(_ ctx: ModelContext, _ name: String, _ args: [String: Any]) async throws
        -> (result: [String: Any], cards: [WriteProposal]) {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("lbs"))
        let json = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let raw = try await exec.execute(name: name, argumentsJSON: json)
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], raw)
        return (result, sink.proposals)
    }

    private func deleteWorkout(_ ctx: ModelContext, _ s: WorkoutSession) async throws
        -> (result: [String: Any], cards: [WriteProposal]) {
        try await propose(ctx, "delete_workout", ["sessionId": s.id.uuidString])
    }

    private func deleteExercise(_ ctx: ModelContext, _ s: WorkoutSession, _ key: String) async throws
        -> (result: [String: Any], cards: [WriteProposal]) {
        try await propose(ctx, "delete_workout_exercise", ["sessionId": s.id.uuidString, "variationKey": key])
    }

    /// The ONE pending card a call recorded, with the result `awaiting_confirmation` carrying its summary.
    private func onlyCard(_ out: (result: [String: Any], cards: [WriteProposal])) throws -> WriteProposal {
        XCTAssertEqual(out.cards.count, 1, "exactly one card — got \(out.cards.count)")
        let card = try XCTUnwrap(out.cards.first)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(out.result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(out.result["summary"] as? String, card.summary, "the result carries the card's text")
        return card
    }

    /// The card's second line.
    private func secondLine(_ card: WriteProposal) -> String {
        let lines = card.summary.components(separatedBy: "\n")
        return lines.count > 1 ? lines[1] : ""
    }

    private struct Counts: Equatable { let sessions: Int; let sets: Int; let notes: Int }

    private func counts(_ ctx: ModelContext) throws -> Counts {
        let fresh = ModelContext(ctx.container)
        return Counts(sessions: try fresh.fetchCount(FetchDescriptor<WorkoutSession>()),
                      sets: try fresh.fetchCount(FetchDescriptor<WorkoutSet>()),
                      notes: try fresh.fetchCount(FetchDescriptor<ExerciseNote>()))
    }

    /// Bench Flat ×5, Squat ×5, Dip ×4 — three exercises, 14 sets — in a finished workout, no note.
    private func threeExerciseWorkout(_ ctx: ModelContext) throws -> WorkoutSession {
        let s = try workout(ctx)
        try sets(ctx, s, flatKey, [1, 2, 3, 4, 5])
        try sets(ctx, s, squatKey, [6, 7, 8, 9, 10])
        try sets(ctx, s, dipKey, [11, 12, 13, 14])
        return s
    }

    /// Flat bench ×4 and incline bench ×2 in a finished workout.
    private func benchWorkout(_ ctx: ModelContext) throws -> WorkoutSession {
        let s = try workout(ctx)
        try sets(ctx, s, flatKey, [1, 2, 3, 4])
        try sets(ctx, s, inclineKey, [5, 6])
        return s
    }

    // MARK: - P26 — the workout delete card

    /// P26a — `delete_workout` for a finished workout records ONE pending card: command `deleteSession`, payload
    /// `deleteWorkout`, title "Delete this workout?"; the store's sessions, sets and notes are unchanged.
    /// PLANT: a delete at propose, or a card under the discard title → RED.
    func testDeleteWorkout_finished_oneCard_deleteSession_deleteWorkoutPayload_title_nothingDeleted() async throws {
        let ctx = try makeContext()
        let s = try threeExerciseWorkout(ctx)
        try note(ctx, s, flatKey, text: "Felt strong")
        let before = try counts(ctx)

        let card = try onlyCard(try await deleteWorkout(ctx, s))

        XCTAssertEqual(card.command, .deleteSession)
        guard case .deleteWorkout(let args) = card.payload else { return XCTFail("a deleteWorkout payload — got \(card.payload)") }
        XCTAssertEqual(args.sessionID, s.id.uuidString)
        XCTAssertEqual(args.snapshot.count, 14, "the snapshot holds every set of the workout")
        XCTAssertEqual(CoachCardTitle.title(for: card), "Delete this workout?")
        XCTAssertEqual(card.finishedWorkoutDate, date(s), "the card carries the workout's date label")
        XCTAssertEqual(try counts(ctx), before, "nothing is deleted at propose")
    }

    /// P26b — three exercises, 14 sets, no note: the summary is exactly "{date} — Bench Press, Squat, Dip" and "This
    /// workout and its 14 sets will be permanently deleted. This cannot be undone." PLANT: names cut short, or note
    /// words for a workout with no note → RED.
    func testDeleteWorkout_threeExercises14Sets_noNote_summaryExact() async throws {
        let ctx = try makeContext()
        let s = try threeExerciseWorkout(ctx)
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertEqual(card.summary, "\(date(s)) — Bench Press, Squat, Dip\n"
                       + "This workout and its 14 sets will be permanently deleted. This cannot be undone.")
    }

    /// P26c — bench in two variations interleaved with another exercise, stored out of order: "Bench Press" is named
    /// once, and the names stand in order of first appearance by ascending `orderIndex`. PLANT: one name per variation,
    /// or names in insertion order → RED.
    func testDeleteWorkout_benchInTwoVariations_namedOnce_orderOfFirstAppearanceByOrderIndex() async throws {
        let ctx = try makeContext()
        let s = try workout(ctx)
        // Inserted in another order than orderIndex: dip first, then incline bench, squat, flat bench.
        try sets(ctx, s, dipKey, [5])
        try sets(ctx, s, inclineKey, [3])
        try sets(ctx, s, squatKey, [2, 4])
        try sets(ctx, s, flatKey, [1])
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        let first = try XCTUnwrap(card.summary.components(separatedBy: "\n").first)
        XCTAssertEqual(first, "\(date(s)) — Bench Press, Squat, Dip")
    }

    /// P26d — a text note (an `ExerciseNote` with text, no audio) → the second line is exactly "This workout and its
    /// {n} sets will be permanently deleted, with its notes. This cannot be undone." The workout's own note counts too.
    /// PLANT: a note not counted → RED.
    func testDeleteWorkout_textNote_withItsNotes() async throws {
        let ctx = try makeContext()
        let s = try threeExerciseWorkout(ctx)
        try note(ctx, s, squatKey, text: "Knees fine")
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertEqual(secondLine(card),
                       "This workout and its 14 sets will be permanently deleted, with its notes. This cannot be undone.")

        let other = try workout(ctx)
        try sets(ctx, other, dipKey, [1, 2])
        other.note = "Great energy today"; try ctx.save()
        let otherCard = try onlyCard(try await deleteWorkout(ctx, other))
        XCTAssertEqual(secondLine(otherCard),
                       "This workout and its 2 sets will be permanently deleted, with its notes. This cannot be undone.",
                       "the workout's own note is a note too")
    }

    /// P26e — a note with an `audioPath` and blank text → ", with its voice recordings". The workout's own recording
    /// counts too. PLANT: a recording not counted, or a blank text counted as a note → RED.
    func testDeleteWorkout_recordingBlankText_withItsVoiceRecordings() async throws {
        let ctx = try makeContext()
        let s = try threeExerciseWorkout(ctx)
        try note(ctx, s, flatKey, text: "", audio: "a.m4a")
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertEqual(secondLine(card), "This workout and its 14 sets will be permanently deleted, with its voice "
                       + "recordings. This cannot be undone.")

        let other = try workout(ctx)
        try sets(ctx, other, dipKey, [1, 2])
        other.audioPath = "\(other.id.uuidString).m4a"; try ctx.save()
        let otherCard = try onlyCard(try await deleteWorkout(ctx, other))
        XCTAssertEqual(secondLine(otherCard), "This workout and its 2 sets will be permanently deleted, with its voice "
                       + "recordings. This cannot be undone.", "the workout's own recording is a recording too")
    }

    /// P26f — a text note and a recording → ", with its notes and voice recordings"; a whitespace-only note with no
    /// audio adds nothing. PLANT: a blank note counted, or the two words not joined → RED.
    func testDeleteWorkout_noteAndRecording_bothWords_blankNoteAddsNothing() async throws {
        let ctx = try makeContext()
        let s = try threeExerciseWorkout(ctx)
        try note(ctx, s, flatKey, text: "Paused reps", audio: "b.m4a")
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertEqual(secondLine(card), "This workout and its 14 sets will be permanently deleted, with its notes and "
                       + "voice recordings. This cannot be undone.")

        let blank = try workout(ctx)
        try sets(ctx, blank, dipKey, [1, 2, 3])
        try note(ctx, blank, dipKey, text: "  \n ")
        let blankCard = try onlyCard(try await deleteWorkout(ctx, blank))
        XCTAssertEqual(secondLine(blankCard),
                       "This workout and its 3 sets will be permanently deleted. This cannot be undone.")
    }

    /// P26g — a workout with one set reads "its 1 set". PLANT: "1 sets" → RED.
    func testDeleteWorkout_oneSet_its1Set() async throws {
        let ctx = try makeContext()
        let s = try workout(ctx)
        try sets(ctx, s, squatKey, [1])
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertEqual(card.summary, "\(date(s)) — Squat\n"
                       + "This workout and its 1 set will be permanently deleted. This cannot be undone.")
    }

    /// P26h — a finished workout with no set: the summary is exactly "{date}" and "This workout will be permanently
    /// deleted. This cannot be undone." PLANT: "its 0 sets" or a dangling " — " → RED.
    func testDeleteWorkout_noSet_dateAlone_workoutWillBeDeleted() async throws {
        let ctx = try makeContext()
        let s = try workout(ctx)
        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertEqual(card.summary, "\(date(s))\nThis workout will be permanently deleted. This cannot be undone.")
    }

    /// P26i — {date} is the workout's stored day: a workout stored on one day whose `startedAt` falls two days later
    /// reads the stored day's label, never the `startedAt` day's. PLANT: the date taken from `startedAt` → RED.
    func testDeleteWorkout_dateIsStoredDay_notStartedAtDay() async throws {
        let ctx = try makeContext()
        let storedDay = DateFormatter.localDayKey(from: startedAt)
        let later = startedAt.addingTimeInterval(2 * 86_400)
        let s = try workout(ctx, started: later, dayKey: storedDay)
        try sets(ctx, s, squatKey, [1, 2])
        let storedLabel = SessionFormatting.dateLabel(for: WorkoutDay(dayKey: storedDay, startedAt: later))
        let startedLabel = SessionFormatting.dateLabel(
            for: WorkoutDay(dayKey: DateFormatter.localDayKey(from: later), startedAt: later))
        XCTAssertNotEqual(storedLabel, startedLabel, "sanity: two different days")

        let card = try onlyCard(try await deleteWorkout(ctx, s))
        XCTAssertTrue(card.summary.hasPrefix(storedLabel + " — "), "the stored day — got \(card.summary)")
        XCTAssertFalse(card.summary.hasPrefix(startedLabel), "never the startedAt day — got \(card.summary)")
    }

    // MARK: - P27 — refused before a card exists

    /// P27a — an unknown id → `unavailable` with exactly "That workout no longer exists, so nothing was changed.", NO
    /// card. PLANT: a card for an unknown id → RED.
    func testDeleteWorkout_unknownID_unavailable_workoutGoneLine_noCard() async throws {
        let ctx = try makeContext()
        let out = try await propose(ctx, "delete_workout", ["sessionId": UUID().uuidString])
        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, goneLine)
        XCTAssertTrue(out.cards.isEmpty, "no card at all")
    }

    /// P27b — the workout in progress → `unavailable` with exactly the in-progress line, NO card, nothing deleted.
    /// PLANT: a delete card offered for the workout in progress → RED.
    func testDeleteWorkout_activeWorkout_unavailable_inProgressLine_noCard() async throws {
        let ctx = try makeContext()
        let s = try workout(ctx, active: true)
        try sets(ctx, s, flatKey, [1, 2])
        let before = try counts(ctx)
        let out = try await deleteWorkout(ctx, s)
        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, inProgressLine)
        XCTAssertTrue(out.cards.isEmpty, "no card at all")
        XCTAssertEqual(try counts(ctx), before)
    }

    // MARK: - P29 — the exercise delete card

    /// P29a — `delete_workout_exercise` for the flat bench of a workout with flat (4) and incline (2): ONE pending card,
    /// command `deleteVariation`, title "Delete this exercise from the workout?", nothing deleted. PLANT: the workout card
    /// for a workout with two variations, or a delete at propose → RED.
    func testDeleteExercise_twoVariations_oneCard_deleteVariation_title_nothingDeleted() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let before = try counts(ctx)

        let card = try onlyCard(try await deleteExercise(ctx, s, flatKey))

        XCTAssertEqual(card.command, .deleteVariation)
        guard case .deleteWorkoutExercise(let args) = card.payload else {
            return XCTFail("a deleteWorkoutExercise payload — got \(card.payload)")
        }
        XCTAssertEqual(args.variationKey, flatKey)
        XCTAssertEqual(args.snapshot.count, 6, "the snapshot holds ALL the workout's sets")
        XCTAssertEqual(CoachCardTitle.title(for: card), "Delete this exercise from the workout?")
        XCTAssertEqual(card.finishedWorkoutDate, date(s), "the card carries the workout's date label")
        XCTAssertEqual(try counts(ctx), before, "nothing is deleted at propose")
    }

    /// P29b — the summary is exactly "{date} — Bench Press · Flat · Barbell" and "Its 4 sets will be permanently
    /// deleted. This cannot be undone." PLANT: the incline sets counted in → RED.
    func testDeleteExercise_summaryExact() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let out = try await deleteExercise(ctx, s, flatKey)
        let card = try onlyCard(out)
        XCTAssertNil(out.result["note"], "no note beside an exercise card")
        XCTAssertEqual(card.summary, "\(date(s)) — Bench Press · Flat · Barbell\n"
                       + "Its 4 sets will be permanently deleted. This cannot be undone.")
    }

    /// P29c — a text note on the flat key → ", with its note". PLANT: the note not counted → RED.
    func testDeleteExercise_textNote_withItsNote() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        try note(ctx, s, flatKey, text: "Felt strong")
        let card = try onlyCard(try await deleteExercise(ctx, s, flatKey))
        XCTAssertEqual(secondLine(card), "Its 4 sets will be permanently deleted, with its note. This cannot be undone.")
    }

    /// P29d — a flat note with audio and blank text → ", with its voice recording". PLANT: blank text counted → RED.
    func testDeleteExercise_recordingBlankText_withItsVoiceRecording() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        try note(ctx, s, flatKey, text: "", audio: "c.m4a")
        let card = try onlyCard(try await deleteExercise(ctx, s, flatKey))
        XCTAssertEqual(secondLine(card),
                       "Its 4 sets will be permanently deleted, with its voice recording. This cannot be undone.")
    }

    /// P29e — both → ", with its note and voice recording". PLANT: one of the two words lost → RED.
    func testDeleteExercise_noteAndRecording_withItsNoteAndVoiceRecording() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        try note(ctx, s, flatKey, text: "Paused reps", audio: "d.m4a")
        let card = try onlyCard(try await deleteExercise(ctx, s, flatKey))
        XCTAssertEqual(secondLine(card),
                       "Its 4 sets will be permanently deleted, with its note and voice recording. This cannot be undone.")
    }

    /// P29f — a note (text and audio) on the INCLINE key only → the flat card's second line has no note words. PLANT:
    /// notes counted over the whole workout → RED.
    func testDeleteExercise_noteOfOtherVariation_addsNoWords() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        try note(ctx, s, inclineKey, text: "Shoulder ok", audio: "e.m4a")
        let card = try onlyCard(try await deleteExercise(ctx, s, flatKey))
        XCTAssertEqual(secondLine(card), "Its 4 sets will be permanently deleted. This cannot be undone.")
    }

    /// P29g — a key no set of the workout has (decline bench, while bench_press IS in the workout) → NO card and
    /// `unavailable` with exactly "That exercise isn't in that workout, so nothing was changed." PLANT: a match by
    /// exercise id → RED.
    func testDeleteExercise_keyNotInWorkout_exerciseIDIs_noCard_notInWorkoutLine() async throws {
        let ctx = try makeContext()
        let s = try benchWorkout(ctx)
        let before = try counts(ctx)
        let out = try await deleteExercise(ctx, s, declineKey)
        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, notInWorkoutLine)
        XCTAssertTrue(out.cards.isEmpty, "no card at all")
        XCTAssertEqual(try counts(ctx), before)
    }

    /// P29h — the workout in progress → NO card and the in-progress line. PLANT: an exercise card for the workout in
    /// progress → RED.
    func testDeleteExercise_activeWorkout_noCard_inProgressLine() async throws {
        let ctx = try makeContext()
        let s = try workout(ctx, active: true)
        try sets(ctx, s, flatKey, [1, 2])
        try sets(ctx, s, inclineKey, [3])
        let out = try await deleteExercise(ctx, s, flatKey)
        XCTAssertEqual(out.result["status"] as? String, "unavailable")
        XCTAssertEqual(out.result["message"] as? String, inProgressLine)
        XCTAssertTrue(out.cards.isEmpty, "no card at all")
    }

    /// P29i — a workout whose only variation is flat bench: the recorded card equals the one `delete_workout` records
    /// for that workout (command `deleteSession`, payload `deleteWorkout`, same summary), and the result's `note` is
    /// exactly "This is that workout's only exercise, so the card deletes the whole workout." PLANT: an exercise card for
    /// a workout's only exercise → RED.
    func testDeleteExercise_onlyVariation_isTheWorkoutCard_withNote() async throws {
        let ctx = try makeContext()
        let s = try workout(ctx)
        try sets(ctx, s, flatKey, [1, 2, 3])
        try note(ctx, s, flatKey, text: "Felt strong")

        let out = try await deleteExercise(ctx, s, flatKey)
        let card = try onlyCard(out)
        let workoutCard = try onlyCard(try await deleteWorkout(ctx, s))

        XCTAssertEqual(card.command, .deleteSession)
        guard case .deleteWorkout = card.payload else { return XCTFail("a deleteWorkout payload — got \(card.payload)") }
        XCTAssertEqual(card.payload, workoutCard.payload, "the same payload delete_workout records")
        XCTAssertEqual(card.summary, workoutCard.summary, "the same text delete_workout records")
        XCTAssertEqual(card.finishedWorkoutDate, workoutCard.finishedWorkoutDate)
        XCTAssertEqual(CoachCardTitle.title(for: card), "Delete this workout?")
        XCTAssertEqual(out.result["note"] as? String, onlyExerciseNote)
    }
}
