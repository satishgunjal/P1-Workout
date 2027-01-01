import XCTest
import SwiftData
@testable import FitLog

/// Feature "trust-fixes", slice 2 — A SUCCESS OF THE SAME KIND REMOVES THE MESSAGE (P8; docs/features/settings-export.md
/// SE1): through `CoachModel`, `CoachDataModel` and `AgentMemoryListModel` with a save that fails once, and, for the
/// screens (which can't be unit-tested), by reading the app's source. The set-up of the routine card is copied from
/// `AgentRoutineCardConfirmTests`. These tests use `ErrorReporter.shared`, as the code under test does, and leave it
/// empty. NO network.
@MainActor
final class FailureMessageSuccessTests: XCTestCase {

    private var sandbox: TestSandbox!

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
        ErrorReporter.shared.clear()
    }

    override func tearDown() {
        ErrorReporter.shared.clear()
        super.tearDown()
    }

    // MARK: - Harness

    private struct SaveFault: Error {}

    private struct OKProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            AsyncThrowingStream<LLMEvent, Error> { c in
                c.yield(.textDelta("ok"))
                c.yield(.completed)
                c.finish()
            }
        }
    }

    private let routineText = "Couldn't save the routine — please try again"
    private let noteText = "Couldn't save the note — please try again"
    private let memoryText = "Couldn't save the memory — please try again"
    private let memoryDeleteText = "Couldn't delete the memory — please try again"
    private let coachDataText = "Couldn't delete the Coach data — please try again"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    /// The card the REAL tool `create_routine` records for a "Push Day" with two exercises.
    private func routineCard(_ ctx: ModelContext) async throws -> WriteProposal {
        let bench: [String: Any] = ["exerciseId": "bench_press",
                                    "attributes": ["angle": "Flat", "equipment": "Barbell"]]
        let dip: [String: Any] = ["exerciseId": "dip"]
        let args: [String: Any] = ["name": "Push Day", "entries": [bench, dip]]
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: "create_routine", argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(sink.proposals.first, "the real tool offered a card — got \(out)")
    }

    private func model(_ ctx: ModelContext, _ card: WriteProposal) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { OKProvider() }, phase: .completed,
                   answer: "Here is the routine — confirm below.", question: "make a Push Day routine",
                   pendingWrites: [card], audioDirectoryOverride: sandbox.audio)
    }

    /// Confirm `card` in the exchange that holds it; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ card: WriteProposal) async throws {
        let exchange = try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == card.id } })
        m.confirmWrite(exchange.id, card.id)
        await wait { m.phase != .running }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }

    // MARK: - P8 — through Coach's cards

    /// P8 — the save fails, then a second Confirm saves: the card's text goes, the other kind's stays. PLANT: the success
    /// line gone from `confirmWrite`, or a success that clears everything → RED.
    func testCard_failedThenSaved_removesItsText_leavesTheOtherKinds() async throws {
        let ctx = try makeContext()
        let card = try await routineCard(ctx)
        let m = model(ctx, card)
        m.batchConfirmSaveFault = { throw SaveFault() }

        try await confirm(m, card)
        ErrorReporter.shared.report(noteText)

        XCTAssertEqual(state(m, card.id), .pending, "sanity: the first Confirm failed")
        XCTAssertEqual(ErrorReporter.shared.messages, [routineText, noteText], "both are held")

        m.batchConfirmSaveFault = nil
        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Created"), "sanity: the second Confirm saved")
        XCTAssertEqual(ErrorReporter.shared.messages, [noteText], "only the card's own text went")
    }

    /// P8 — a card that ends rejected saved nothing: a held message of its kind stays. PLANT: `succeeded` called for a
    /// refused card → RED.
    func testCard_rejected_leavesAHeldMessageOfItsKind() async throws {
        let ctx = try makeContext()
        let card = try await routineCard(ctx)
        try WorkoutRepository(context: ctx).createRoutine(name: "Push Day")   // the name is taken meanwhile
        let m = model(ctx, card)
        ErrorReporter.shared.report(routineText)

        try await confirm(m, card)

        guard case .rejected? = state(m, card.id) else {
            return XCTFail("sanity: the card is rejected — got \(String(describing: state(m, card.id)))")
        }
        XCTAssertEqual(ErrorReporter.shared.messages, [routineText], "nothing was saved, so the message stays")
    }

    /// P8 — the memory offer: Remember fails once, then saves.
    func testMemoryOffer_failedThenSaved_removesItsText_leavesTheOtherKinds() throws {
        let ctx = try makeContext()
        var failures = 1
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { OKProvider() },
                           memoryWriter: { _ in
                               if failures > 0 { failures -= 1; throw SaveFault() }
                           },
                           phase: .completed, answer: "Noted. ⟦REMEMBER: Trains in the morning⟧",
                           question: "I train in the morning")
        let id = try XCTUnwrap(m.thread.first?.id)

        m.confirmProposal(id)
        ErrorReporter.shared.report(noteText)
        XCTAssertEqual(ErrorReporter.shared.messages, [memoryText, noteText], "both are held")

        m.confirmProposal(id)
        XCTAssertEqual(m.thread.first?.memoryConfirmed, true, "sanity: the second Remember saved")
        XCTAssertEqual(ErrorReporter.shared.messages, [noteText])
    }

    // MARK: - P8 — through Settings' Coach screens

    /// P8 — Delete All Coach Data fails once, then deletes.
    func testEraseAll_failedThenDone_removesItsText_leavesTheOtherKinds() {
        var failures = 1
        let model = CoachDataModel(erase: {
            if failures > 0 { failures -= 1; throw SaveFault() }
        })

        XCTAssertFalse(model.eraseAll())
        ErrorReporter.shared.report(noteText)
        XCTAssertEqual(ErrorReporter.shared.messages, [coachDataText, noteText], "both are held")

        XCTAssertTrue(model.eraseAll())
        XCTAssertEqual(ErrorReporter.shared.messages, [noteText])
    }

    /// P8 — the Coach Memory list: a saved add, rename and delete each remove their own text only.
    func testMemoryList_eachSavedWrite_removesItsOwnTextOnly() throws {
        let model = AgentMemoryListModel(context: try makeContext())

        ErrorReporter.shared.report(memoryText)
        ErrorReporter.shared.report(memoryDeleteText)
        model.add("Trains in the morning")
        XCTAssertEqual(ErrorReporter.shared.messages, [memoryDeleteText], "a saved add")

        ErrorReporter.shared.report(memoryText)
        let id = try XCTUnwrap(model.items.first?.id)
        model.rename(id, to: "Trains in the evening")
        XCTAssertEqual(ErrorReporter.shared.messages, [memoryDeleteText], "a saved rename")

        ErrorReporter.shared.report(memoryText)
        model.delete(id)
        XCTAssertEqual(ErrorReporter.shared.messages, [memoryText], "a saved delete")
    }

    /// One action that deletes several facts never hides its own failure: the first fails, the second is deleted, and the
    /// message is still held. PLANT: the second's success takes the message away for good → RED.
    func testMemoryList_severalDeletes_oneFailed_theMessageIsHeldAtTheEnd() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        model.add("Fact A")
        model.add("Fact B")
        let positionA = try XCTUnwrap(model.items.firstIndex { $0.text == "Fact A" })
        XCTAssertEqual(positionA, 0, "sanity: A is deleted first")
        let rowA = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentMemory>()).first { $0.text == "Fact A" })
        ctx.delete(rowA)   // behind the model's back: its delete will fail
        try ctx.save()

        model.delete(atOffsets: IndexSet([0, 1]))

        XCTAssertEqual(model.items.map(\.text), ["Fact A"], "sanity: B was deleted, A was not")
        XCTAssertEqual(ErrorReporter.shared.messages, [memoryDeleteText])
    }

    // MARK: - P8 — every screen, read from the source

    /// In every app file, each constant a failed save reports is also passed to `succeeded` there. PLANT: one success
    /// line removed from a file that has no other of its kind → RED, naming the file and the constant.
    func testAppSource_everyReportedConstant_isAlsoSucceeded_inTheSameFile() throws {
        var filesThatReport = 0
        for file in try appSwiftFiles() {
            let source = try String(contentsOf: file, encoding: .utf8)
            let reported = try constants(passedTo: "report", in: source)
            guard !reported.isEmpty else { continue }
            filesThatReport += 1
            let succeeded = try constants(passedTo: "succeeded", in: source)
            for constant in reported.subtracting(succeeded).sorted() {
                XCTFail("\(file.lastPathComponent) reports FailureText.\(constant) but never calls succeeded with it")
            }
        }
        XCTAssertGreaterThanOrEqual(filesThatReport, 13, "the files that report were found")
    }

    /// The app has all its success calls, and the one of Coach's cards that is chosen by the card. Slice 2's list was 43,
    /// each an `ErrorReporter.shared.succeeded(`. Since the capture left the views, the voice notes' four calls are three
    /// in `Views/VoiceNoteCapture*.swift`, made through the capture's reporter (`reporter.succeeded(`, a text that does
    /// not occur inside the other), so the two counts together are 42. PLANT: any one of them removed → RED.
    func testAppSource_hasEverySuccessCall() throws {
        var calls = 0
        var captureCalls = 0
        var cardCalls = 0
        for file in try appSwiftFiles() {
            let source = try String(contentsOf: file, encoding: .utf8)
            calls += source.components(separatedBy: "ErrorReporter.shared.succeeded(").count - 1
            captureCalls += source.components(separatedBy: "reporter.succeeded(").count - 1
            cardCalls += source.components(
                separatedBy: "ErrorReporter.shared.succeeded(Self.failureText(for: proposal.payload))").count - 1
        }
        XCTAssertGreaterThanOrEqual(calls + captureCalls, 42,
                                    "a place whose save can fail no longer removes its message on success: \(calls) calls "
                                    + "through ErrorReporter.shared, \(captureCalls) through a capture's reporter")
        XCTAssertEqual(cardCalls, 1, "a confirmed card, on its one success path")
    }

    /// The names X in every `ErrorReporter.shared.<call>(FailureText.X)` of `source`.
    private func constants(passedTo call: String, in source: String) throws -> Set<String> {
        let regex = try NSRegularExpression(pattern: #"ErrorReporter\.shared\."# + call + #"\(FailureText\.(\w+)\)"#)
        var names: Set<String> = []
        for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            if let range = Range(match.range(at: 1), in: source) { names.insert(String(source[range])) }
        }
        return names
    }

    /// The app's source folder, `FitLog/FitLog`, beside this test target's folder.
    private var appFolder: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // FitLogTests
            .deletingLastPathComponent()   // FitLog (the project folder)
            .appendingPathComponent("FitLog", isDirectory: true)
    }

    private func appSwiftFiles() throws -> [URL] {
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: appFolder, includingPropertiesForKeys: nil))
        return walker.allObjects.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }
}
