import Foundation
import SwiftData

/// Builds the plan for copying ONE finished workout in one card (feature "Coach — copy a workout in one card",
/// slice 1): the source's rows, the user's changes, the sets left out, the duration and the note — or the "ask"
/// outcome, or a refusal. PURE apart from READING the store: it fetches the source and its sets and never inserts,
/// saves or reads the clock. `copy_workout` (`AgentWorkoutCopyTool`) calls it.
///
/// The checks run in this order; the first that fails is the outcome:
/// (a) the id names no workout → refused; (b) the workout is not finished → refused; (c) it has no set → refused;
/// (d) a changed or left-out id the source does not have → refused; an id named twice, or the id of a NOT COPIED
/// row → error; a kg load for a stack or band set → refused; (e) no row left to save → refused; (f) a duration out
/// of range → refused; (g) the duration or a usable note choice missing → ask. Otherwise the plan.
/// "A workout is already in progress" is NOT checked here — it belongs to the tool.
enum AgentWorkoutCopyPlanner {

    /// The durations a copy may have, in whole minutes.
    static let durationRange = 1...600

    /// Fetch the source by id, its sets (`WorkoutRepository.orderedSets`) and its whole minutes
    /// (`WorkoutRepository.durationMinutes(for:)`), then plan with `plan(source:sets:sourceDurationMinutes:request:)`.
    static func plan(sourceSessionID: String, request: AgentWorkoutCopyRequest,
                     in context: ModelContext) -> AgentWorkoutCopyOutcome {
        guard let uuid = UUID(uuidString: sourceSessionID) else { return .refused(AgentWorkoutCopyRefusal.sourceGone) }
        let repository = WorkoutRepository(context: context)
        let source: WorkoutSession?
        let sets: [WorkoutSet]
        do {
            source = try context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == uuid })).first
            sets = try repository.orderedSets(forSessionID: uuid)
        } catch {
            return .error("The workout could not be read: \(error.localizedDescription)")
        }
        guard let source else { return .refused(AgentWorkoutCopyRefusal.sourceGone) }
        return plan(source: source, sets: sets, sourceDurationMinutes: repository.durationMinutes(for: source),
                    request: request)
    }

    /// The pure core: checks (b) to (g) and the plan, from the fetched source, its sets (any order — they are
    /// sorted by `orderIndex` here) and its whole minutes.
    static func plan(source: WorkoutSession, sets: [WorkoutSet], sourceDurationMinutes: Int?,
                     request: AgentWorkoutCopyRequest) -> AgentWorkoutCopyOutcome {
        guard source.status == "finished" else { return .refused(AgentWorkoutCopyRefusal.notFinished) }
        let ordered = sets.enumerated()
            .sorted { ($0.element.orderIndex, $0.offset) < ($1.element.orderIndex, $1.offset) }
            .map { $0.element }
        guard !ordered.isEmpty else { return .refused(AgentWorkoutCopyRefusal.noSets) }

        let sourceRows = rows(for: ordered)
        if let stop = checkIDs(request, rows: sourceRows) { return stop }
        let setsByID = Dictionary(ordered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard let planned = apply(request, to: sourceRows, setsByID: setsByID) else {
            return .refused(AgentWorkoutCopyRefusal.noKilogramLoad)
        }
        guard planned.contains(where: \.isSaved) else { return .refused(AgentWorkoutCopyRefusal.nothingLeft) }

        var missing = Set<AgentWorkoutCopyAsk.Missing>()
        let minutes: Int?
        switch request.duration {
        case nil:
            missing.insert(.duration); minutes = nil
        case .minutes(let given):
            guard durationRange.contains(given) else { return .refused(AgentWorkoutCopyRefusal.durationRange) }
            minutes = given
        case .sameAsSource:
            guard let whole = sourceDurationMinutes, durationRange.contains(whole) else {
                return .refused(AgentWorkoutCopyRefusal.durationRange)
            }
            minutes = whole
        }

        let sourceNote = trimmedText(source.note)
        var note: String?
        switch request.note {
        case nil:
            missing.insert(.note)
        case .keep:
            note = sourceNote
            if note == nil { missing.insert(.note) }
        case .replace(let text):
            note = trimmedText(text)
            if note == nil { missing.insert(.note) }
        case .noNote:
            note = nil
        }

        guard missing.isEmpty, let minutes else {
            let known = sourceDurationMinutes.flatMap { durationRange.contains($0) ? $0 : nil }
            return .ask(AgentWorkoutCopyAsk(missing: missing, sourceNote: sourceNote, sourceDurationMinutes: known))
        }
        return .plan(AgentWorkoutCopyPlan(sourceSessionID: source.id, sourceDay: WorkoutDay(source), rows: planned,
                                          durationMinutes: minutes, note: note))
    }

    // MARK: - Rows

    /// One row per set (already in `orderIndex` order): COPIED, or NOT COPIED when the exercise is missing or the
    /// validator refuses the stored key. The position counts the sets sharing the STORED key, as setRefs do.
    private static func rows(for sets: [WorkoutSet]) -> [AgentWorkoutCopyRow] {
        var seen: [String: Int] = [:]
        return sets.map { set in
            let position = (seen[set.variationKey] ?? 0) + 1
            seen[set.variationKey] = position
            var key = set.variationKey
            let state: AgentWorkoutCopyRow.State
            if let exercise = ExerciseCatalog.exercise(id: set.exerciseID) {
                switch VariationKeyValidator.validate(set.variationKey, for: exercise) {
                case .canonical(let canonical): key = canonical; state = .copied
                case .refused:                  state = .notCopied(.variationRefused)   // the stored key, unfilled
                }
            } else {
                state = .notCopied(.exerciseMissing)
            }
            return AgentWorkoutCopyRow(sourceSetID: set.id, exerciseID: set.exerciseID, variationKey: key,
                                       position: position, values: values(of: set), old: nil, state: state)
        }
    }

    /// The set's values as stored, with its resolved load mode.
    private static func values(of set: WorkoutSet) -> AgentWorkoutCopySetValues {
        AgentWorkoutCopySetValues(loadMode: set.resolvedLoadMode.rawValue, externalLoadKg: set.externalLoadKg,
                                  stackPosition: set.stackPosition, bandLabel: set.bandLabel,
                                  reps: set.reps, rir: set.rir, setKind: set.setKind)
    }

    // MARK: - Set ids

    /// Check (d)'s id part: every changed or left-out id must be a source set's (else refused); then no id may be
    /// named twice — in `changes`, in `leaveOut`, or once in each — nor name a NOT COPIED row (else error).
    private static func checkIDs(_ request: AgentWorkoutCopyRequest,
                                 rows: [AgentWorkoutCopyRow]) -> AgentWorkoutCopyOutcome? {
        let known = Set(rows.map(\.sourceSetID))
        let named = request.changes.map(\.setID) + request.leaveOut
        var ids: [UUID] = []
        for raw in named {
            guard let id = UUID(uuidString: raw), known.contains(id) else {
                return .refused(AgentWorkoutCopyRefusal.setNotInWorkout)
            }
            ids.append(id)
        }
        var seen = Set<UUID>()
        for id in ids {
            guard seen.insert(id).inserted else {
                return .error("Set \(id.uuidString) is named more than once across changes and leaveOut; name each set at most once.")
            }
        }
        for row in rows where row.isNotCopied && seen.contains(row.sourceSetID) {
            return .error("Set \(row.sourceSetID.uuidString) cannot be copied, so it cannot be changed or left out.")
        }
        return nil
    }

    // MARK: - Changes and leave-outs

    /// The rows with the changes and leave-outs applied (ids already checked). nil when a change asks a kg load of a
    /// set whose load family has no kilograms (stack or band).
    private static func apply(_ request: AgentWorkoutCopyRequest, to rows: [AgentWorkoutCopyRow],
                              setsByID: [UUID: WorkoutSet]) -> [AgentWorkoutCopyRow]? {
        var changes: [UUID: AgentWorkoutCopyChange] = [:]
        for change in request.changes {
            if let id = UUID(uuidString: change.setID) { changes[id] = change }
        }
        let leftOut = Set(request.leaveOut.compactMap { UUID(uuidString: $0) })
        var result: [AgentWorkoutCopyRow] = []
        for row in rows {
            if leftOut.contains(row.sourceSetID) {
                result.append(with(row, values: row.values, old: nil, state: .leftOut))
            } else if let change = changes[row.sourceSetID], let set = setsByID[row.sourceSetID] {
                guard let new = changedValues(row.values, change: change, set: set) else { return nil }
                result.append(new == row.values ? row : with(row, values: new, old: row.values, state: .changed))
            } else {
                result.append(row)
            }
        }
        return result
    }

    /// `old` with the change's named fields applied. A new kg load follows `ConfirmedAgentWrite.confirmSetEdit`:
    /// the mode is derived from the set's own load family and the new signed kg, and the load fields are normalized
    /// for it. nil when the derived mode carries no kilograms. `rir: .clear` stores nil, never 0.
    private static func changedValues(_ old: AgentWorkoutCopySetValues, change: AgentWorkoutCopyChange,
                                      set: WorkoutSet) -> AgentWorkoutCopySetValues? {
        var loadMode = old.loadMode, kg = old.externalLoadKg, stack = old.stackPosition, band = old.bandLabel
        if let newKg = change.loadKg {
            let derived = resolveLoadMode(loadKind: set.resolvedLoadMode.loadKindFamily, externalLoadKg: newKg)
            guard derived.isKgBearing else { return nil }
            let fields = derived.normalizedLoadFields(
                externalLoadKg: newKg, stackPosition: set.stackPosition, bandLabel: set.bandLabel)
            loadMode = derived.rawValue
            kg = fields.externalLoadKg; stack = fields.stackPosition; band = fields.bandLabel
        }
        let rir: Int?
        switch change.rir {
        case nil:              rir = old.rir
        case .set(let value):  rir = value
        case .clear:           rir = nil
        }
        return AgentWorkoutCopySetValues(loadMode: loadMode, externalLoadKg: kg, stackPosition: stack, bandLabel: band,
                                         reps: change.reps ?? old.reps, rir: rir, setKind: change.setKind ?? old.setKind)
    }

    /// `row` with new values, old values and state; every other field kept.
    private static func with(_ row: AgentWorkoutCopyRow, values: AgentWorkoutCopySetValues,
                             old: AgentWorkoutCopySetValues?, state: AgentWorkoutCopyRow.State) -> AgentWorkoutCopyRow {
        AgentWorkoutCopyRow(sourceSetID: row.sourceSetID, exerciseID: row.exerciseID, variationKey: row.variationKey,
                            position: row.position, values: values, old: old, state: state)
    }

    // MARK: - Text

    /// `text` trimmed of whitespace and newlines; nil when nil or blank.
    private static func trimmedText(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
