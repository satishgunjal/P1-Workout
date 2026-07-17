import Foundation
import SwiftData

// MARK: - Codable transfer structs (parallel to @Model classes)

struct SessionBackup: Codable {
    let id: UUID
    let startedAt: Date
    let finishedAt: Date?
    let dayKey: String
    let status: String
    let lastInteractionAt: Date
    let note: String?
    let bodyweightKg: Double?
}

struct SetBackup: Codable {
    let id: UUID
    let sessionID: UUID
    let exerciseID: String
    let variationKey: String
    let attributes: [String: String]
    let externalLoadKg: Double?
    let reps: Int
    let rir: Int?
    let orderIndex: Int
    let setKind: String
    let loggedAt: Date
}

struct NoteBackup: Codable {
    let id: UUID
    let sessionID: UUID
    let exerciseID: String
    let variationKey: String?   // nil in schema 2.x backups; those notes are skipped on import
    let text: String
    let createdAt: Date
}

struct BackupPayload: Codable {
    let schemaVersion: String
    let exportedAt: Date
    let sessions: [SessionBackup]
    let sets: [SetBackup]
    /// Optional so older backups (schema 2.0, no notes key) decode cleanly as nil.
    let notes: [NoteBackup]?
}

// MARK: - BackupService

struct BackupService {
    let context: ModelContext

    func export() throws -> Data {
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }
        ))
        let finishedIDs = Set(sessions.map { $0.id })
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
            .filter { finishedIDs.contains($0.sessionID) }
        let notes = try context.fetch(FetchDescriptor<ExerciseNote>())
            .filter { finishedIDs.contains($0.sessionID) }

        let payload = BackupPayload(
            schemaVersion: "3.0",
            exportedAt: Date(),
            sessions: sessions.map {
                SessionBackup(
                    id: $0.id,
                    startedAt: $0.startedAt,
                    finishedAt: $0.finishedAt,
                    dayKey: $0.dayKey,
                    status: $0.status,
                    lastInteractionAt: $0.lastInteractionAt,
                    note: $0.note,
                    bodyweightKg: $0.bodyweightKg
                )
            },
            sets: sets.map {
                SetBackup(
                    id: $0.id,
                    sessionID: $0.sessionID,
                    exerciseID: $0.exerciseID,
                    variationKey: $0.variationKey,
                    attributes: $0.attributes,
                    externalLoadKg: $0.externalLoadKg,
                    reps: $0.reps,
                    rir: $0.rir,
                    orderIndex: $0.orderIndex,
                    setKind: $0.setKind,
                    loggedAt: $0.loggedAt
                )
            },
            notes: notes.map {
                NoteBackup(
                    id: $0.id,
                    sessionID: $0.sessionID,
                    exerciseID: $0.exerciseID,
                    variationKey: $0.variationKey,
                    text: $0.text,
                    createdAt: $0.createdAt
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        return try encoder.encode(payload)
    }

    func importData(from data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(BackupPayload.self, from: data)

        // Fetch existing IDs to skip duplicates
        let existingSessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        let existingSessionIDs = Set(existingSessions.map { $0.id })

        let existingSets = try context.fetch(FetchDescriptor<WorkoutSet>())
        let existingSetIDs = Set(existingSets.map { $0.id })

        let existingNotes = try context.fetch(FetchDescriptor<ExerciseNote>())
        let existingNoteIDs = Set(existingNotes.map { $0.id })

        for s in payload.sessions where !existingSessionIDs.contains(s.id) {
            context.insert(WorkoutSession(
                id: s.id,
                startedAt: s.startedAt,
                finishedAt: s.finishedAt,
                dayKey: s.dayKey,
                status: s.status,
                lastInteractionAt: s.lastInteractionAt,
                note: s.note,
                bodyweightKg: s.bodyweightKg
            ))
        }

        for s in payload.sets where !existingSetIDs.contains(s.id) {
            context.insert(WorkoutSet(
                id: s.id,
                sessionID: s.sessionID,
                exerciseID: s.exerciseID,
                variationKey: s.variationKey,
                attributes: s.attributes,
                externalLoadKg: s.externalLoadKg,
                reps: s.reps,
                rir: s.rir,
                orderIndex: s.orderIndex,
                setKind: s.setKind,
                loggedAt: s.loggedAt
            ))
        }

        // Older backups (schema 2.x) have no variationKey → skip those notes entirely.
        // Schema 3.0+ notes carry a variationKey and import normally.
        for n in (payload.notes ?? []) where !existingNoteIDs.contains(n.id) {
            guard let vk = n.variationKey else { continue }
            context.insert(ExerciseNote(
                id: n.id,
                sessionID: n.sessionID,
                exerciseID: n.exerciseID,
                variationKey: vk,
                text: n.text,
                createdAt: n.createdAt
            ))
        }

        try context.save()
    }
}
