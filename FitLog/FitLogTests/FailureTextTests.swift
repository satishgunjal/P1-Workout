import XCTest
import SwiftData
@testable import FitLog

/// Feature "trust-fixes", slice 1 — THE TWENTY TEXTS (P1; docs/features/settings-export.md SE2). Each constant of
/// `FailureText` is compared with its text typed out here, never with another constant; the app's source is read from
/// the repo (through `#filePath`) to show that no generic text is left and that no call site passes a text of its own.
@MainActor
final class FailureTextTests: XCTestCase {

    /// The three texts the feature replaced: none may stand anywhere in the app's source, comments included.
    private let oldGenericTexts = [
        "Couldn't save — please try again",
        "Couldn't delete — please try again",
        "Couldn't discard — please try again",
    ]

    // MARK: - The texts

    /// P1 — each constant, by name, character for character. PLANT: one word, the dash or the apostrophe changed in any
    /// of them → RED.
    func testEachConstant_byName_isItsText() {
        XCTAssertEqual(FailureText.setSave, "Couldn't save the set — please try again")
        XCTAssertEqual(FailureText.setDelete, "Couldn't delete the set — please try again")
        XCTAssertEqual(FailureText.rirSave, "Couldn't save the RIR — please try again")
        XCTAssertEqual(FailureText.noteSave, "Couldn't save the note — please try again")
        XCTAssertEqual(FailureText.recordingSave, "Couldn't save the recording — please try again")
        XCTAssertEqual(FailureText.recordingStart, "Couldn't start the recording — please try again")
        XCTAssertEqual(FailureText.workoutStart, "Couldn't start the workout — please try again")
        XCTAssertEqual(FailureText.workoutSave, "Couldn't save the workout — please try again")
        XCTAssertEqual(FailureText.workoutDiscard, "Couldn't discard the workout — please try again")
        XCTAssertEqual(FailureText.workoutDelete, "Couldn't delete the workout — please try again")
        XCTAssertEqual(FailureText.exerciseDelete, "Couldn't delete the exercise — please try again")
        XCTAssertEqual(FailureText.exerciseSave, "Couldn't save the exercise — please try again")
        XCTAssertEqual(FailureText.routineSave, "Couldn't save the routine — please try again")
        XCTAssertEqual(FailureText.routineDelete, "Couldn't delete the routine — please try again")
        XCTAssertEqual(FailureText.weighInSave, "Couldn't save the weigh-in — please try again")
        XCTAssertEqual(FailureText.weighInDelete, "Couldn't delete the weigh-in — please try again")
        XCTAssertEqual(FailureText.memorySave, "Couldn't save the memory — please try again")
        XCTAssertEqual(FailureText.memoryDelete, "Couldn't delete the memory — please try again")
        XCTAssertEqual(FailureText.ratingSave, "Couldn't save your rating — please try again")
        XCTAssertEqual(FailureText.coachDataDelete, "Couldn't delete the Coach data — please try again")
    }

    /// P1 — `all` is exactly the twenty texts in their order, none twice.
    func testAll_isTheTwentyTexts_inOrder_noDouble() {
        let expected = [
            "Couldn't save the set — please try again",
            "Couldn't delete the set — please try again",
            "Couldn't save the RIR — please try again",
            "Couldn't save the note — please try again",
            "Couldn't save the recording — please try again",
            "Couldn't start the recording — please try again",
            "Couldn't start the workout — please try again",
            "Couldn't save the workout — please try again",
            "Couldn't discard the workout — please try again",
            "Couldn't delete the workout — please try again",
            "Couldn't delete the exercise — please try again",
            "Couldn't save the exercise — please try again",
            "Couldn't save the routine — please try again",
            "Couldn't delete the routine — please try again",
            "Couldn't save the weigh-in — please try again",
            "Couldn't delete the weigh-in — please try again",
            "Couldn't save the memory — please try again",
            "Couldn't delete the memory — please try again",
            "Couldn't save your rating — please try again",
            "Couldn't delete the Coach data — please try again",
        ]
        XCTAssertEqual(FailureText.all, expected)
        XCTAssertEqual(FailureText.all.count, 20)
        XCTAssertEqual(Set(FailureText.all).count, 20, "no text stands twice")
    }

    /// P1 — the source file declares exactly twenty `static let`s with a string literal, and nothing else but `all`.
    /// PLANT: a twenty-first constant → RED.
    func testSourceFile_declaresExactlyTwentyTexts() throws {
        let file = appFolder.appendingPathComponent("Utilities/FailureText.swift")
        let declarations = try String(contentsOf: file, encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("static let ") }
        XCTAssertEqual(declarations.filter { $0.contains("\"") }.count, 20, "one line per text: \(declarations)")
        XCTAssertEqual(declarations.filter { !$0.contains("\"") }, ["static let all: [String] = ["],
                       "the only other constant is the list")
    }

    // MARK: - The app's source

    /// No app file holds an old generic text, and no `ErrorReporter.shared.report(` is followed by a string literal —
    /// the debug-only key tool (`AgentKeyDebugStore.swift`) apart. PLANT: a call site that passes its own text → RED.
    func testAppSource_noGenericText_andNoCallSitePassesALiteral() throws {
        let literalCall = try NSRegularExpression(pattern: #"ErrorReporter\.shared\.report\(\s*#*""#)
        let files = try appSwiftFiles()
        XCTAssertGreaterThan(files.count, 200, "the app folder was read: \(appFolder.path)")

        var constantCalls = 0
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for text in oldGenericTexts {
                XCTAssertFalse(source.contains(text), "\(file.lastPathComponent) still holds \"\(text)\"")
            }
            constantCalls += source.components(separatedBy: "ErrorReporter.shared.report(FailureText.").count - 1
            if file.lastPathComponent == "AgentKeyDebugStore.swift" { continue }
            let literals = literalCall.numberOfMatches(in: source, range: NSRange(source.startIndex..., in: source))
            XCTAssertEqual(literals, 0, "\(file.lastPathComponent) passes a string literal to report(_:)")
        }
        XCTAssertGreaterThan(constantCalls, 35, "the call sites were found")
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

    // MARK: - Coach Memory, a row the store no longer has

    /// Renaming a fact whose row is gone from the store reports the memory's save text.
    func testMemoryRename_rowGone_saysCouldntSaveTheMemory() throws {
        let (model, id) = try memoryListWithItsRowGone()
        let token = ErrorReporter.shared.token

        model.rename(id, to: "Trains in the evening")

        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one message")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save the memory — please try again")
    }

    /// Deleting a fact whose row is gone from the store reports the memory's delete text.
    func testMemoryDelete_rowGone_saysCouldntDeleteTheMemory() throws {
        let (model, id) = try memoryListWithItsRowGone()
        let token = ErrorReporter.shared.token

        model.delete(id)

        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one message")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't delete the memory — please try again")
    }

    /// The set-up of `AgentMemoryListTests`: one fact in the list, its row then deleted behind the model's back.
    private func memoryListWithItsRowGone() throws -> (AgentMemoryListModel, UUID) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let model = AgentMemoryListModel(context: ctx)
        model.add("Trains in the morning")
        let id = try XCTUnwrap(model.items.first?.id)
        let row = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentMemory>()).first)
        ctx.delete(row)
        try ctx.save()
        return (model, id)
    }
}
