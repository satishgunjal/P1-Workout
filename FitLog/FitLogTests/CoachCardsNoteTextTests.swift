import XCTest
@testable import FitLog

/// P7 — THE CARDS NOTE'S TEXT (feature "coach-cards-whole-request", decisions 9 and 10; agent-layer.md A50). Pure:
/// `CoachModel.Exchange` values built directly with `WriteProposal` values; no store, no provider, no network.
///
/// A note that calls a waiting card saved, that drops the lost question, or that lists a card outside the last 10
/// exchanges must turn a test RED.
@MainActor
final class CoachCardsNoteTextTests: XCTestCase {

    // MARK: - Fixtures

    /// The six head lines, word for word — literals, never the constant.
    private let head = [
        "CARDS — written by the app just now, not by the user. Each card below was shown to the user in this conversation, with what the user did with it:",
        "WAITING = nothing is saved yet; the user must tap Confirm or Cancel on the card. A typed \"yes\" or \"ok\" is NOT a tap and saves nothing: tell the user to tap Confirm on the card, and do NOT call the tool again for it.",
        "SAVED = the user tapped Confirm and the app saved it. Never propose it again.",
        "CANCELLED = the user tapped Cancel; nothing was saved.",
        "REFUSED = the app refused it at the tap; nothing was saved. The line the user saw follows.",
        "OUT OF DATE = a newer card replaced it, or what it showed has changed; nothing was saved.",
    ]

    private func logCard(reps: Int = 8, _ state: WriteProposal.State = .pending) -> WriteProposal {
        let args = LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              reps: reps, rir: nil, setKind: "warmup", loadKg: 60)
        return WriteProposal(command: .logSet, payload: .logSet(args),
                             summary: ConfirmedAgentWrite.summary(for: args, displayUnit: "kg"), state: state)
    }

    /// The start card as the real handler words it.
    private func startCard(_ state: WriteProposal.State) -> WriteProposal {
        WriteProposal(command: .startSession, payload: .startSession(StartSessionArgs()),
                      summary: "Start workout for today (\(SessionFormatting.dateLabel(Date())))", state: state)
    }

    private func deleteSetCard(_ state: WriteProposal.State) -> WriteProposal {
        WriteProposal(command: .deleteSet, payload: .deleteSet(SetTargetArgs(setID: UUID().uuidString)),
                      summary: "Bench Press · Flat · Barbell: 60 kg × 8 · warmup", state: state)
    }

    private func exchange(user userText: String = "log a bench set", answer: String = "Confirm below.",
                          _ proposals: [WriteProposal]) -> CoachModel.Exchange {
        CoachModel.Exchange(id: UUID(), userText: userText, answer: answer, rating: nil, proposals: proposals)
    }

    private func cardLines(_ note: String) -> [String] {
        note.components(separatedBy: "\n").filter { $0.hasPrefix("Card ") }
    }

    // MARK: - (a)

    /// PLANT: call a waiting card SAVED, or change a head line → RED.
    func testNote_waitingAndSaved_headLinesAndCards() throws {
        let waiting = logCard(.pending)
        let saved = startCard(.confirmed(verb: "Started"))
        let thread = [exchange([waiting]), exchange(user: "start my workout", [saved])]

        let note = try XCTUnwrap(CoachCardsNote.text(for: thread))

        let expected = (head + ["", "Card 1 — Log this set? — WAITING", waiting.summary,
                                "", "Card 2 — Start a workout? — SAVED", saved.summary]).joined(separator: "\n")
        XCTAssertEqual(note, expected)
    }

    // MARK: - (b)

    /// PLANT: name a cancelled card anything but CANCELLED → RED.
    func testNote_cancelledCard_readsCancelled() throws {
        let card = logCard(.cancelled)
        let note = try XCTUnwrap(CoachCardsNote.text(for: [exchange([card])]))
        XCTAssertEqual(cardLines(note), ["Card 1 — Log this set? — CANCELLED"])
        XCTAssertTrue(note.hasSuffix("\n\nCard 1 — Log this set? — CANCELLED\n" + card.summary), note)
    }

    // MARK: - (c)

    /// PLANT: drop the refusal's line, or give a gone card another line → RED.
    func testNote_refusedCard_readsRefusedWithLine_goneCard_readsSetGoneLine() throws {
        let refusedLine = "That workout has finished, so nothing was changed."
        let refused = logCard(.rejected(refusedLine))
        let gone = deleteSetCard(.gone)
        let note = try XCTUnwrap(CoachCardsNote.text(for: [exchange([refused, gone])]))
        XCTAssertEqual(cardLines(note), [
            "Card 1 — Log this set? — REFUSED: That workout has finished, so nothing was changed.",
            "Card 2 — Delete this set? — REFUSED: That set no longer exists — nothing was changed.",
        ])
    }

    // MARK: - (d)

    /// PLANT: read the out-of-date line as a plain refusal → RED.
    func testNote_outOfDateCard_readsOutOfDate() throws {
        let card = logCard(.rejected("This card is out of date — nothing was changed."))
        let note = try XCTUnwrap(CoachCardsNote.text(for: [exchange([card])]))
        XCTAssertEqual(cardLines(note), ["Card 1 — Log this set? — OUT OF DATE"])
        XCTAssertFalse(note.contains("REFUSED: This card is out of date"), note)
    }

    // MARK: - (e)

    /// PLANT: keep only a summary's first line → RED.
    func testNote_multiLineSummary_keptWhole() throws {
        let summary = "Create routine “Push Day” with 3 exercises\n\n1. Bench Press · Flat · Barbell\n2. Overhead Press · Standing · Barbell\n3. Dip"
        let card = WriteProposal(command: .createRoutine, payload: .createRoutine(CreateRoutineArgs(name: "Push Day")),
                                 summary: summary)
        let note = try XCTUnwrap(CoachCardsNote.text(for: [exchange(user: "make me a push day", [card])]))
        XCTAssertTrue(note.hasSuffix("\n\nCard 1 — Create this routine? — WAITING\n" + summary), note)
    }

    // MARK: - (f)

    /// PLANT: return the head lines (or "") when no write card is in the window → RED.
    func testNote_noWriteCardInWindow_isNil() {
        var health = exchange(user: "Am I ready to train today?", answer: "A normal session looks fine.", [])
        health.healthCard = .pending
        var memory = exchange(user: "I train at 6am", answer: "Noted.", [])
        memory.proposedMemory = "Trains at 6am"
        XCTAssertNil(CoachCardsNote.text(for: [health, memory, exchange(user: "hi", answer: "Hello.", [])]))
        XCTAssertNil(CoachCardsNote.text(for: []))
    }

    // MARK: - (g)

    /// PLANT: read the whole thread, or one exchange too few → RED.
    func testNote_window_11thNewestOut_10thNewestIn() throws {
        let outside = logCard(reps: 3)
        let inside = logCard(reps: 4)
        var thread = [exchange([outside]), exchange([inside])]
        for n in 0..<9 { thread.append(exchange(user: "question \(n)", answer: "answer \(n)", [])) }
        XCTAssertEqual(thread.count, 11)

        let note = try XCTUnwrap(CoachCardsNote.text(for: thread))
        XCTAssertEqual(cardLines(note), ["Card 1 — Log this set? — WAITING"], "one card: the 10th-newest exchange's")
        XCTAssertTrue(note.contains(inside.summary), note)
        XCTAssertFalse(note.contains(outside.summary), note)
        XCTAssertEqual(CoachCardsNote.text(for: thread, window: 10), note, "the default window is 10")
    }

    // MARK: - (h)

    /// PLANT: drop the lost question, or put it before every card → RED.
    func testNote_lostQuestion_onlyForFirstCardOfUnansweredExchange() throws {
        let first = logCard(reps: 5), second = logCard(reps: 6)
        let answered = logCard(reps: 7)
        let continued = startCard(.pending)
        let thread = [exchange(user: "log two warmup sets", answer: "", [first, second]),
                      exchange(user: "log one more", answer: "Confirm below.", [answered]),
                      exchange(user: "", answer: "", [continued])]

        let note = try XCTUnwrap(CoachCardsNote.text(for: thread))

        let expected = (head + [
            "", "The user's message for this card was: \u{201C}log two warmup sets\u{201D}",
            "Card 1 — Log this set? — WAITING", first.summary,
            "", "Card 2 — Log this set? — WAITING", second.summary,
            "", "Card 3 — Log this set? — WAITING", answered.summary,
            "", "Card 4 — Start a workout? — WAITING", continued.summary,
        ]).joined(separator: "\n")
        XCTAssertEqual(note, expected)
        XCTAssertEqual(note.components(separatedBy: "The user's message for this card was:").count, 2, "exactly one")
    }
}
