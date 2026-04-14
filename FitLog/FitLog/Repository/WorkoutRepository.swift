import Foundation
import SwiftData

struct WorkoutRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Query 1: Previous Workout Context Card

    /// Returns working sets from the most recent finished session before `beforeDayKey`
    /// that contains sets matching `variationKey`, ordered by orderIndex.
    func previousWorkoutSets(variationKey: String, beforeDayKey: String) throws -> [WorkoutSet] {
        let vk = variationKey
        let bdk = beforeDayKey

        // Fetch all working sets matching this variation
        let setDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
        )
        let candidateSets = try context.fetch(setDescriptor)

        // Fetch finished sessions up to and including the given dayKey
        // (current session is "active" so status=="finished" already excludes it)
        let sessionDescriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" && $0.dayKey <= bdk }
        )
        let eligibleSessions = try context.fetch(sessionDescriptor)
        guard !eligibleSessions.isEmpty else { return [] }

        let eligibleSessionIDs = Set(eligibleSessions.map { $0.id })
        let filteredSets = candidateSets.filter { eligibleSessionIDs.contains($0.sessionID) }
        guard !filteredSets.isEmpty else { return [] }

        // Find the session with the highest dayKey that has matching sets
        let sessionIDsWithSets = Set(filteredSets.map { $0.sessionID })
        guard let bestSession = eligibleSessions
            .filter({ sessionIDsWithSets.contains($0.id) })
            .max(by: { $0.dayKey < $1.dayKey }) else {
            return []
        }

        return filteredSets
            .filter { $0.sessionID == bestSession.id }
            .sorted { $0.orderIndex < $1.orderIndex }
    }

    // MARK: - Query 2: Smart Default

    /// Returns (externalLoadKg, reps) for the last working set matching `variationKey`.
    /// Prefers current session; falls back to the most recent finished session.
    /// "Last performed" = highest orderIndex. Returns nil if no history.
    func smartDefault(variationKey: String, currentSessionID: UUID) throws -> (externalLoadKg: Double, reps: Int)? {
        let vk = variationKey
        let csid = currentSessionID

        // Priority 1: last working set in the current session
        let currentDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == csid && $0.variationKey == vk && $0.setKind == "working" }
        )
        let currentSets = try context.fetch(currentDescriptor)
        if let lastSet = currentSets.max(by: { $0.orderIndex < $1.orderIndex }),
           let load = lastSet.externalLoadKg {
            return (load, lastSet.reps)
        }

        // Priority 2: last working set across finished sessions
        let allWorkingDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
        )
        let allWorkingSets = try context.fetch(allWorkingDescriptor)

        let finishedDescriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }
        )
        let finishedSessions = try context.fetch(finishedDescriptor)
        let finishedSessionIDs = Set(finishedSessions.map { $0.id })

        let historySets = allWorkingSets.filter { finishedSessionIDs.contains($0.sessionID) }
        guard !historySets.isEmpty else { return nil }

        let sessionIDsWithHistory = Set(historySets.map { $0.sessionID })
        guard let bestSession = finishedSessions
            .filter({ sessionIDsWithHistory.contains($0.id) })
            .max(by: { $0.dayKey < $1.dayKey }),
              let lastSet = historySets
            .filter({ $0.sessionID == bestSession.id })
            .max(by: { $0.orderIndex < $1.orderIndex }),
              let load = lastSet.externalLoadKg else {
            return nil
        }

        return (load, lastSet.reps)
    }

    // MARK: - Query 3: Filtered Logged Sets

    /// Returns all sets (warmup + working, all variations) for `exerciseID` in the given session,
    /// ordered by orderIndex.
    func loggedSets(exerciseID: String, sessionID: UUID) throws -> [WorkoutSet] {
        let eid = exerciseID
        let sid = sessionID
        let descriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.exerciseID == eid && $0.sessionID == sid },
            sortBy: [SortDescriptor(\.orderIndex)]
        )
        return try context.fetch(descriptor)
    }

    // MARK: - Query 4: Progress Chart

    /// Returns working sets from finished sessions matching `variationKey`,
    /// grouped by the session's dayKey and sorted chronologically.
    func progressSets(variationKey: String) throws -> [(dayKey: String, sets: [WorkoutSet])] {
        let vk = variationKey
        let setDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" }
        )
        let allSets = try context.fetch(setDescriptor)

        let sessionDescriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }
        )
        let finishedSessions = try context.fetch(sessionDescriptor)
        let finishedSessionMap = Dictionary(uniqueKeysWithValues: finishedSessions.map { ($0.id, $0.dayKey) })

        let qualifiedSets = allSets.filter { finishedSessionMap[$0.sessionID] != nil }
        guard !qualifiedSets.isEmpty else { return [] }

        let grouped = Dictionary(grouping: qualifiedSets) { set in
            finishedSessionMap[set.sessionID]!
        }

        return grouped
            .map { (dayKey, sets) in
                (dayKey: dayKey, sets: sets.sorted { $0.orderIndex < $1.orderIndex })
            }
            .sorted { $0.dayKey < $1.dayKey }
    }
}
