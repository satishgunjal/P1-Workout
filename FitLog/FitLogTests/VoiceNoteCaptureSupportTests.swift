import XCTest
import SwiftData
@testable import FitLog

// The stand-ins the `VoiceNoteCapture…Tests` classes share. No microphone, no speech recognition, no real recordings
// folder; every figure and text is invented.

/// A recorder with the real one's phases. A start writes a real temp file with known bytes; Stop hands it over and the
/// recorder holds it no longer; `cancel()` deletes only a file it still holds.
@MainActor
final class StandInRecorder: VoiceNoteRecording {
    private(set) var phase: VoiceNoteRecorder.Phase = .idle
    private(set) var activeKey: String?
    private(set) var elapsed: TimeInterval = 0
    /// What the next recording holds, and how long it is.
    var bytes = Data("an invented recording".utf8)
    var duration = 7.5
    /// The file handed over by the last Stop.
    private(set) var handedOver: URL?
    /// The temp file the last start made, also after it was handed over or deleted.
    private(set) var lastTemp: URL?
    /// Set: the next starts of an idle recorder return it and record nothing.
    var refusal: VoiceNoteRecorder.StartOutcome?
    /// Runs inside a start, just after the recording began and before the start returns.
    var onStart: (@MainActor () -> Void)?

    private let folder: URL
    private var tempURL: URL?

    init(folder: URL) { self.folder = folder }

    func startRecording(for key: String) async -> VoiceNoteRecorder.StartOutcome {
        guard phase == .idle else { return .busy }
        if let refusal { return refusal }
        let url = folder.appendingPathComponent(UUID().uuidString + ".m4a")
        do { try bytes.write(to: url) } catch { return .failed }
        tempURL = url
        lastTemp = url
        activeKey = key
        phase = .recording
        onStart?()
        return .started
    }

    func stopRecording() -> VoiceNoteRecorder.Recording? {
        guard phase == .recording, let url = tempURL else { return nil }
        tempURL = nil
        handedOver = url
        phase = .transcribing
        return VoiceNoteRecorder.Recording(tempURL: url, duration: duration)
    }

    func finishTranscribing() {
        guard phase == .transcribing else { return }
        phase = .idle
        activeKey = nil
    }

    func cancel() {
        guard phase != .transcribing else { return }
        if let url = tempURL { try? FileManager.default.removeItem(at: url) }
        tempURL = nil
        phase = .idle
        activeKey = nil
    }
}

/// A transcription that answers only when the test releases it.
@MainActor
final class HeldTranscription {
    /// The files it was asked to transcribe, in order.
    private(set) var asked: [URL] = []
    /// Runs inside the call, before it is held.
    var onAsked: (@MainActor (URL) -> Void)?
    private var held: [CheckedContinuation<String?, Never>] = []

    func transcribe(_ url: URL) async -> String? {
        asked.append(url)
        onAsked?(url)
        return await withCheckedContinuation { held.append($0) }
    }

    /// Yields — at most 10,000 times, so a capture that never asks ends the test RED instead of hanging it — until a
    /// transcription is held.
    func untilAsked(file: StaticString = #filePath, line: UInt = #line) async {
        var spins = 0
        while held.isEmpty && spins < 10_000 { await Task.yield(); spins += 1 }
        XCTAssertFalse(held.isEmpty, "the transcription was never asked", file: file, line: line)
    }

    func release(_ transcript: String?) {
        let waiting = held
        held = []
        waiting.forEach { $0.resume(returning: transcript) }
    }
}

/// One test's world: an in-memory store, its own recordings folder, its own reporter and on-screen holder, and the
/// seams of a capture with switches that make each of them fail.
@MainActor
final class CaptureBench {
    struct InjectedFault: Error {}

    /// A note as the STORE holds it, copied out of a fresh context.
    struct StoredNote {
        let id: UUID
        let exerciseID: String
        let variationKey: String
        let text: String
        let audioPath: String?
        let durationSec: Double?
    }

    /// A workout as the STORE holds it, copied out of a fresh context.
    struct StoredWorkout {
        let status: String
        let note: String?
        let audioPath: String?
        let durationSec: Double?
    }

    let context: ModelContext
    let audio: URL
    let recorder: StandInRecorder
    let transcription: HeldTranscription
    let reporter: ErrorReporter
    let onScreen: VoiceNoteLoggerOnScreen

    var storeFails = false
    var recordingSaveFails = false
    var textSaveFails = false
    /// A failing save first makes the context process its pending changes, as a real one may.
    var processesPendingChangesFirst = false

    init(sandbox: TestSandbox) throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        audio = sandbox.audio
        // The sandbox's own root, removed at teardown: a temp file a failed store leaves behind goes with it.
        recorder = StandInRecorder(folder: sandbox.audio.deletingLastPathComponent())
        transcription = HeldTranscription()
        reporter = ErrorReporter()
        onScreen = VoiceNoteLoggerOnScreen()
    }

    func store(_ tempURL: URL, _ filename: String) throws -> URL {
        if storeFails { throw InjectedFault() }
        try VoiceNoteStore.store(tempURL: tempURL, as: filename, in: audio, recoveryStore: .inMemory)
        return audio.appendingPathComponent(filename)
    }

    private func save(failing: Bool) throws {
        if failing {
            if processesPendingChangesFirst { context.processPendingChanges() }
            throw InjectedFault()
        }
        try context.save()
    }

    func loggerCapture() -> VoiceNoteCapture {
        VoiceNoteCapture(recorder: recorder,
                         transcribe: { await self.transcription.transcribe($0) },
                         store: { try self.store($0, $1) },
                         saveRecording: { try self.save(failing: self.recordingSaveFails) },
                         saveText: { try self.save(failing: self.textSaveFails) },
                         reporter: reporter,
                         onScreen: onScreen)
    }

    func sessionCapture() -> VoiceNoteSessionCapture {
        VoiceNoteSessionCapture(recorder: recorder,
                                transcribe: { await self.transcription.transcribe($0) },
                                store: { try self.store($0, $1) },
                                saveText: { try self.save(failing: self.textSaveFails) },
                                reporter: reporter)
    }

    /// A later, successful save of the same context with another real change in it (an invented weigh-in).
    func laterSave(file: StaticString = #filePath, line: UInt = #line) throws {
        context.insert(BodyweightEntry(weightKg: 70, loggedAt: Date()))
        try context.save()
        XCTAssertGreaterThan(try ModelContext(context.container).fetchCount(FetchDescriptor<BodyweightEntry>()), 0,
                             "the later save did not store its own change", file: file, line: line)
    }

    func storedNotes() throws -> [StoredNote] {
        let fresh = ModelContext(context.container)
        return try withExtendedLifetime(fresh) {
            try fresh.fetch(FetchDescriptor<ExerciseNote>()).map {
                StoredNote(id: $0.id, exerciseID: $0.exerciseID, variationKey: $0.variationKey, text: $0.text,
                           audioPath: $0.audioPath, durationSec: $0.durationSec)
            }
        }
    }

    func storedWorkout(_ id: UUID) throws -> StoredWorkout? {
        let fresh = ModelContext(context.container)
        return try withExtendedLifetime(fresh) {
            try fresh.fetch(FetchDescriptor<WorkoutSession>()).filter { $0.id == id }.map {
                StoredWorkout(status: $0.status, note: $0.note, audioPath: $0.audioPath, durationSec: $0.durationSec)
            }.first
        }
    }

    /// The bytes of a recording in the folder; nil when it is not there.
    func recording(_ filename: String) -> Data? {
        try? Data(contentsOf: audio.appendingPathComponent(filename))
    }
}
