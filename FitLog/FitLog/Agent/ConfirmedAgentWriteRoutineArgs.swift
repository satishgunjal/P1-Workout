import Foundation

/// Durable args for the routine-level agent writes (Family 4, B1). IDs + values only, never live objects —
/// the confirm-tap re-resolves an id to a live `Routine` exactly as the session/set tools do. None of these
/// touches an exercise or a variation (that is a later slice).
struct CreateRoutineArgs: Codable, Equatable {
    let name: String            // the new routine's name (trimmed at propose)
}
struct RoutineTargetArgs: Codable, Equatable {
    let routineID: String       // Routine.id as a UUID string — re-resolved fresh
}
struct RenameRoutineArgs: Codable, Equatable {
    let routineID: String
    let newName: String
}
struct ReorderRoutinesArgs: Codable, Equatable {
    let orderedRoutineIDs: [String]   // MUST be an EXACT permutation of the current routine id set
}

/// Durable args for the routine-ENTRY agent writes (Family 4, B2). IDs + option VALUES only — the model
/// supplies a RESOLVED exerciseID (via resolve_exercise) + chosen option values; Swift builds the
/// canonical variationKey (`RoutineEntryKeyBuilder`). The model never authors a key.
struct AddEntryArgs: Codable, Equatable {
    let routineID: String       // parent Routine.id
    let exerciseID: String      // RESOLVED catalog/custom id (never a raw spoken name)
    let attributes: [String: String]   // chosen option value for EVERY dimension; a missing one is REFUSED (never default-filled)
}
struct RemoveEntryArgs: Codable, Equatable {
    let routineID: String       // the routine the entry must belong to (cross-routine scoping guard)
    let entryID: String         // RoutineExercise.id
}
struct ReorderEntriesArgs: Codable, Equatable {
    let routineID: String
    let orderedEntryIDs: [String]   // MUST be an EXACT permutation of THIS routine's entry id set
}
