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
    let angle: String?
    let equipment: String?
    let variation: String?
    let grip: String?
    let position: String?
    let externalLoadKg: Double?
    let reps: Int
    let orderIndex: Int
    let setKind: String
    let loggedAt: Date
}

struct BackupPayload: Codable {
    let schemaVersion: String
    let exportedAt: Date
    let sessions: [SessionBackup]
    let sets: [SetBackup]
}

// MARK: - BackupService

struct BackupService {
    let context: ModelContext

    func export() throws -> Data {
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())

        let payload = BackupPayload(
            schemaVersion: "1.0",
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
                    angle: $0.angle,
                    equipment: $0.equipment,
                    variation: $0.variation,
                    grip: $0.grip,
                    position: $0.position,
                    externalLoadKg: $0.externalLoadKg,
                    reps: $0.reps,
                    orderIndex: $0.orderIndex,
                    setKind: $0.setKind,
                    loggedAt: $0.loggedAt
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
                angle: s.angle,
                equipment: s.equipment,
                variation: s.variation,
                grip: s.grip,
                position: s.position,
                externalLoadKg: s.externalLoadKg,
                reps: s.reps,
                orderIndex: s.orderIndex,
                setKind: s.setKind,
                loggedAt: s.loggedAt
            ))
        }

        try context.save()
    }
}
